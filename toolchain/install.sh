#!/bin/sh
# POSIX installer for Blood compiler toolchains.
#
# Layout under $HOME/.blood (or --root DIR):
#   default -> toolchains/v<ver>
#   bin/blood -> ../default/blood
#   bin/blood-dev -> ../default/blood-dev   (when present in the archive)
#   toolchains/v<ver>/{blood, blood-dev, std-store/, ...}
#
# Features:
#   - Verifies SHA-256 against SHA256SUMS.txt fail-closed before extracting any bytes.
#   - Rejects missing, malformed, or conflicting SHA256SUMS.txt entries.
#   - Inspects archive members (names and entry types) before extracting, rejecting
#     absolute paths, Windows drive letters, '..' segments, and non-regular entries
#     (symlinks, hard links, fifos, devices).
#   - Uses HTTPS-only curl with timeouts first, falling back to `gh release download`.
#   - Extracts into a same-volume staging directory (preserving pax nanosecond mtimes
#     under std-store/), smoke-runs staged `blood --version`, and publishes atomically under
#     a per-version lock directory.
#   - Guard-safe: refuses to overwrite any non-symlink file or real directory at shim
#     paths (including $HOME/.local/bin/blood).
set -eu

say() { printf '%s\n' "$*"; }
err() { printf 'blood-install: %s\n' "$*" >&2; }
die() { err "$*"; exit 1; }

usage() {
  cat <<'EOF'
usage: install.sh [options]
  --version VER      Install exact X.Y.Z version (or "latest"; default: BLOOD_VERSION or latest)
  --repo OWNER/REPO  GitHub release repository (default: BLOOD_TOOLCHAIN_REPO, BLOOD_RELEASE_REPO, or anomalyco/blood)
  --root DIR         Toolchain root directory (default: BLOOD_HOME or $HOME/.blood; note: `blood` auto-dispatch reads $HOME/.blood)
  --archive FILE     Install from a local .tar.gz archive instead of downloading
  --checksums FILE   Local SHA256SUMS.txt to verify --archive against
  --no-default       Install into toolchains/v<ver> without updating default/bin symlinks
  -h, --help         Show this help
EOF
}

is_semver() {
  case "$1" in
    *[!0-9.]*|""|.*|*.|*..*) return 1 ;;
  esac
  old_ifs=$IFS
  IFS=.
  # shellcheck disable=SC2086
  set -- $1
  IFS=$old_ifs
  [ $# -eq 3 ] || return 1
  for seg in "$1" "$2" "$3"; do
    case "$seg" in
      ""|0[0-9]*) return 1 ;;
    esac
  done
  return 0
}

is_repo_slug() {
  case "$1" in
    ""|*..*|*/*/*|*[!A-Za-z0-9._/-]*) return 1 ;;
    */*)
      owner=${1%%/*}
      name=${1#*/}
      [ -n "$owner" ] && [ -n "$name" ]
      ;;
    *) return 1 ;;
  esac
}

detect_host() {
  platform=$(uname -sm) || die "failed to detect host platform (uname -sm)"
  case "$platform" in
    "Darwin arm64") printf '%s\n' "macos-arm64" ;;
    "Linux x86_64") printf '%s\n' "linux-x86_64" ;;
    "Linux aarch64") printf '%s\n' "linux-arm64" ;;
    *) die "no prebuilt Blood toolchain for $platform (supported: macOS arm64, Linux x86_64, Linux arm64)" ;;
  esac
}

is_install_complete() {
  dir=$1
  [ -d "$dir" ] && [ ! -L "$dir" ] &&
    [ -f "$dir/blood" ] && [ ! -L "$dir/blood" ] && [ -x "$dir/blood" ] &&
    [ -d "$dir/std-store" ] && [ ! -L "$dir/std-store" ] &&
    [ -f "$dir/std-store/sysroot.k2" ] && [ ! -L "$dir/std-store/sysroot.k2" ] && [ -s "$dir/std-store/sysroot.k2" ]
}

is_provenance_match() {
  dir=$1
  want_repo=$2
  [ -f "$dir/.source-repo" ] && [ ! -L "$dir/.source-repo" ] &&
    [ "$(cat "$dir/.source-repo" 2>/dev/null || true)" = "$want_repo" ]
}

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | awk '{print tolower($1)}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$1" | awk '{print tolower($1)}'
  else
    die "neither sha256sum nor shasum is available on PATH"
  fi
}

parse_sha256sums() {
  sums_file=$1
  want_name=$2
  found=""
  while IFS= read -r raw_line || [ -n "$raw_line" ]; do
    line=$(printf '%s' "$raw_line" | tr -d '\r')
    case "$line" in
      "") continue ;;
    esac
    digest=$(printf '%s' "$line" | cut -c1-64)
    sep=$(printf '%s' "$line" | cut -c65-66)
    name=$(printf '%s' "$line" | cut -c67-)
    [ "${#digest}" -eq 64 ] || die "malformed SHA256SUMS.txt line"
    case "$digest" in
      *[!0-9a-fA-F]*) die "malformed SHA256SUMS.txt digest" ;;
    esac
    case "$sep" in
      "  "|" *") ;;
      *) die "malformed SHA256SUMS.txt separator" ;;
    esac
    case "$name" in
      ./*) name=${name#./} ;;
    esac
    [ "$name" = "$want_name" ] || continue
    lower=$(printf '%s' "$digest" | tr 'A-F' 'a-f')
    if [ -z "$found" ]; then
      found=$lower
    elif [ "$found" != "$lower" ]; then
      die "conflicting SHA-256 entries for $want_name in SHA256SUMS.txt"
    fi
  done < "$sums_file"
  [ -n "$found" ] || die "SHA256SUMS.txt has no entry for $want_name"
  printf '%s\n' "$found"
}

check_archive_safe() {
  archive_file=$1
  list_tmp=$2
  verb_tmp=$3
  tar_z=${4-}
  tar -t"${tar_z}"f "$archive_file" > "$verb_tmp" 2>/dev/null || die "failed to inspect archive: $archive_file"
  tr '\\' '/' < "$verb_tmp" > "$list_tmp"
  while IFS= read -r member || [ -n "$member" ]; do
    case "$member" in
      "") continue ;;
      /*) die "archive contains unsafe absolute path: $member" ;;
      [A-Za-z]:*) die "archive contains unsafe drive-qualified path: $member" ;;
    esac
    case "/$member/" in
      */../*) die "archive contains unsafe parent traversal path: $member" ;;
    esac
  done < "$list_tmp"
  tar -tv"${tar_z}"f "$archive_file" > "$verb_tmp" 2>/dev/null || die "failed to inspect archive entry types: $archive_file"
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in
      "") continue ;;
      -*|d*) ;;
      *) die "archive contains unsafe non-regular entry (only files and directories are permitted): $line" ;;
    esac
  done < "$verb_tmp"
}

parse_release_tag_url() {
  url=${1%%[?#]*}
  case "$url" in
    https://github.com/*/releases/tag/*)
      cand=${url##*/releases/tag/}
      case "$cand" in
        ""|*/*) return 1 ;;
        *) printf '%s\n' "$cand" ;;
      esac
      ;;
    *) return 1 ;;
  esac
}

parse_release_tag_json() {
  printf '%s\n' "$1" | tr '\r\n' '  ' | awk '
    {
      if (match($0, /(^|[{, \t])"tag_name"[ \t]*:[ \t]*"[^"]+"/)) {
        m = substr($0, RSTART, RLENGTH)
        sub(/^.*"tag_name"[ \t]*:[ \t]*"/, "", m)
        sub(/"$/, "", m)
        print m
        exit
      }
    }
  '
}

curl_fetch() {
  curl -q --proto '=https' --tlsv1.2 --max-redirs 5 "$@"
}

resolve_latest_version() {
  r=$1
  tag=""
  if command -v curl >/dev/null 2>&1; then
    latest_url="https://github.com/$r/releases/latest"
    if eff_url=$(curl_fetch -fsSLI --connect-timeout 30 --max-time 60 -o /dev/null -w '%{url_effective}' -- "$latest_url" 2>/dev/null) && [ -n "$eff_url" ]; then
      tag=$(parse_release_tag_url "$eff_url" || true)
    fi
    if [ -z "$tag" ]; then
      api_url="https://api.github.com/repos/$r/releases/latest"
      if body=$(curl_fetch -fsSL --connect-timeout 30 --max-time 60 -- "$api_url") && [ -n "$body" ]; then
        tag=$(parse_release_tag_json "$body" || true)
      fi
    fi
  fi
  if [ -z "$tag" ] && command -v gh >/dev/null 2>&1; then
    tag=$(gh release view -R "$r" --json tagName --jq '.tagName' 2>/dev/null || true)
  fi
  [ -n "$tag" ] || die "could not resolve latest release version for $r (pass --version X.Y.Z)"
  printf '%s\n' "${tag#v}"
}

download_asset() {
  r=$1
  tag=$2
  file=$3
  dest_dir=$4
  dest="$dest_dir/$file"
  url="https://github.com/$r/releases/download/$tag/$file"
  if command -v curl >/dev/null 2>&1; then
    if curl_fetch -fsSL --connect-timeout 30 --max-time 600 --retry 3 --retry-delay 2 -o "$dest" -- "$url"; then
      return 0
    fi
    rm -f "$dest"
  fi
  if command -v gh >/dev/null 2>&1; then
    if gh release download "$tag" -R "$r" -p "$file" --dir "$dest_dir" --clobber >/dev/null 2>&1; then
      return 0
    fi
  fi
  die "could not download $file from release $tag of $r (tried curl and gh release download)"
}

probe_mv_swap_flag() {
  probe_base=$1
  mv_swap_flag="ln"
  for cand in -Tf -hf; do
    rm -rf -- "${probe_base:?}/p"
    mkdir -p -- "$probe_base/p/d"
    : > "$probe_base/p/f"
    ln -s -- d "$probe_base/p/dst"
    ln -s -- f "$probe_base/p/src"
    if mv "$cand" -- "$probe_base/p/src" "$probe_base/p/dst" >/dev/null 2>&1 \
      && [ ! -L "$probe_base/p/src" ] \
      && [ -L "$probe_base/p/dst" ] \
      && [ -f "$probe_base/p/dst" ] \
      && [ ! -L "$probe_base/p/d/src" ]; then
      mv_swap_flag=$cand
      break
    fi
  done
  rm -rf -- "${probe_base:?}/p"
}

swap_symlink() {
  target=$1
  link_path=$2
  parent=$(dirname -- "$link_path")
  [ ! -L "$parent" ] || die "refusing to write into symlinked directory $parent"
  if [ -e "$link_path" ] && [ ! -L "$link_path" ]; then
    die "refusing to overwrite existing non-symlink $link_path"
  fi
  if [ "${mv_swap_flag:-}" != "ln" ]; then
    tdir=$(mktemp -d "$parent/.tc-link.XXXXXX")
    swap_tmp=$tdir
    if [ -z "${mv_swap_flag:-}" ]; then
      probe_mv_swap_flag "$tdir"
    fi
  fi
  if [ "$mv_swap_flag" = "ln" ]; then
    ln -sfn -- "$target" "$link_path"
  else
    ln -s -- "$target" "$tdir/link"
    mv "$mv_swap_flag" -- "$tdir/link" "$link_path"
  fi
  if [ -n "${swap_tmp:-}" ]; then
    rmdir -- "$swap_tmp" 2>/dev/null || rm -rf -- "$swap_tmp"
    swap_tmp=""
  fi
}

normalize_root_tail() {
  _np=$1
  [ -n "$_np" ] || { root_norm="/"; return; }
  while :; do
    case "$_np" in
      / | .) break ;;
      */) _np=${_np%/} ;;
      */.) _np=${_np%/.} ;;
      *) break ;;
    esac
    [ -n "$_np" ] || _np="/"
  done
  root_norm=$_np
}

main() {
  ver="${BLOOD_VERSION:-latest}"
  repo="${BLOOD_TOOLCHAIN_REPO:-${BLOOD_RELEASE_REPO:-anomalyco/blood}}"
  root="${BLOOD_HOME:-}"
  local_archive=""
  local_sums=""
  set_default=1

  while [ $# -gt 0 ]; do
    case "$1" in
      --version) [ $# -ge 2 ] || die "--version requires a value"; ver=$2; shift 2 ;;
      --repo) [ $# -ge 2 ] || die "--repo requires a value"; repo=$2; shift 2 ;;
      --root) [ $# -ge 2 ] || die "--root requires a value"; root=$2; shift 2 ;;
      --archive) [ $# -ge 2 ] || die "--archive requires a value"; local_archive=$2; shift 2 ;;
      --checksums) [ $# -ge 2 ] || die "--checksums requires a value"; local_sums=$2; shift 2 ;;
      --no-default) set_default=0; shift ;;
      -h|--help) usage; exit 0 ;;
      *) die "unknown option: $1 (run with --help)" ;;
    esac
  done

  if [ -n "$local_archive" ] || [ -n "$local_sums" ]; then
    [ -n "$local_archive" ] && [ -n "$local_sums" ] || die "--archive and --checksums must be passed together"
    [ "$ver" != "latest" ] || die "--version X.Y.Z is required when using --archive"
  fi

  if [ -z "$root" ]; then
    [ -n "${HOME:-}" ] || die "HOME is unset; pass --root DIR"
    root="$HOME/.blood"
  fi
  case "$root" in
    *'
'*) die "toolchain root must not contain a newline" ;;
  esac
  case "$root" in
    -*) root="./$root" ;;
  esac
  normalize_root_tail "$root"
  root=$root_norm
  [ "$root" != "/" ] || die "toolchain root must not be '/'"
  [ ! -L "$root" ] || die "toolchain root $root must be a directory, not a symlink"
  case "$root" in
    */..)
      _rc=$root
      _up=0
      while :; do
        case "$_rc" in
          */..)
            _up=$((_up + 1))
            normalize_root_tail "${_rc%/..}"
            _rc=$root_norm
            ;;
          / | . | ..) break ;;
          *)
            [ "$_up" -gt 0 ] || break
            [ ! -L "$_rc" ] || break
            _up=$((_up - 1))
            case "$_rc" in
              */*) normalize_root_tail "${_rc%/*}"; _rc=$root_norm ;;
              *) _rc="." ;;
            esac
            ;;
        esac
      done
      if [ "$_up" -eq 0 ] && [ -L "$_rc" ]; then
        die "toolchain root $root must be a directory, not a symlink"
      fi
      ;;
  esac
  if [ -d "$root" ]; then
    root_phys=$(CDPATH='' cd -P -- "$root" 2>/dev/null && pwd -P) || die "cannot resolve toolchain root: $root"
    normalize_root_tail "$root_phys"
    [ "$root_norm" != "/" ] || die "toolchain root must not be '/'"
  else
    case "/$root/" in
      */../*)
        case "$root" in
          .. | */..) die "toolchain root parent does not exist: $root" ;;
        esac
        _pre=$root
        while :; do
          case "$_pre" in
            .. | */..) break ;;
            /) _pre=""; break ;;
            */*) normalize_root_tail "${_pre%/*}"; _pre=$root_norm ;;
            *) _pre=""; break ;;
          esac
        done
        [ -n "$_pre" ] && [ -d "$_pre" ] || die "toolchain root parent does not exist: $root"
        ;;
    esac
  fi
  [ ! -L "$root/toolchains" ] || die "$root/toolchains must be a directory, not a symlink"
  [ ! -L "$root/bin" ] || die "$root/bin must be a directory, not a symlink"

  is_repo_slug "$repo" || die "invalid repository '$repo': expected owner/repo"

  if [ "$ver" = "latest" ]; then
    ver=$(resolve_latest_version "$repo")
  fi
  ver=${ver#v}
  is_semver "$ver" || die "invalid version '$ver': expected X.Y.Z (e.g. 0.1.0)"

  host=$(detect_host)
  archive_name="blood-$ver-$host.tar.gz"
  target_dir="$root/toolchains/v$ver"

  dl_tmp=""
  stage_tmp=""
  swap_tmp=""
  list_tmp=""
  verb_tmp=""
  tar_tmp=""
  lock_dir=""
  mv_swap_flag=""
  release_lock() {
    if [ -n "$lock_dir" ]; then
      _rel_lock=$lock_dir
      lock_dir=""
      if [ ! -L "$_rel_lock" ] && [ -d "$_rel_lock" ]; then
        rmdir -- "$_rel_lock" 2>/dev/null || :
      fi
    fi
  }
  cleanup() {
    rc=$?
    for f in "$list_tmp" "$verb_tmp" "$tar_tmp"; do
      [ -n "$f" ] && rm -f -- "$f" 2>/dev/null || :
    done
    for d in "$dl_tmp" "$stage_tmp" "$swap_tmp"; do
      if [ -n "$d" ] && [ ! -L "$d" ] && [ -d "$d" ]; then
        find -P "$d" -type d -exec chmod u+w {} + 2>/dev/null || :
        rm -rf -- "$d" 2>/dev/null || :
      fi
    done
    release_lock
    return "$rc"
  }
  trap cleanup EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM

  if is_install_complete "$target_dir" && is_provenance_match "$target_dir" "$repo"; then
    say "blood $ver is already installed at $target_dir"
  else
    if [ -n "$local_archive" ]; then
      [ -f "$local_archive" ] || die "archive not found: $local_archive"
      [ -f "$local_sums" ] || die "checksums file not found: $local_sums"
      archive_path=$local_archive
      sums_path=$local_sums
    else
      dl_tmp=$(mktemp -d "${TMPDIR:-/tmp}/blood-install.XXXXXX")
      say "Downloading blood $ver ($host) from $repo..."
      download_asset "$repo" "v$ver" "SHA256SUMS.txt" "$dl_tmp"
      download_asset "$repo" "v$ver" "$archive_name" "$dl_tmp"
      archive_path="$dl_tmp/$archive_name"
      sums_path="$dl_tmp/SHA256SUMS.txt"
    fi

    expected=$(parse_sha256sums "$sums_path" "$archive_name")
    actual=$(sha256_of "$archive_path")
    [ "$actual" = "$expected" ] || die "SHA-256 mismatch for $archive_name (got $actual, expected $expected)"

    list_tmp=$(mktemp "${TMPDIR:-/tmp}/blood-tarlist.XXXXXX")
    verb_tmp=$(mktemp "${TMPDIR:-/tmp}/blood-tarverb.XXXXXX")
    if command -v gzip >/dev/null 2>&1; then
      tar_tmp=$(mktemp "${TMPDIR:-/tmp}/blood-tar.XXXXXX")
      gzip -dc < "$archive_path" > "$tar_tmp" 2>/dev/null || die "failed to unpack archive: $archive_name"
      tar_src=$tar_tmp
      tar_z=""
    else
      tar_src=$archive_path
      tar_z="z"
    fi
    check_archive_safe "$tar_src" "$list_tmp" "$verb_tmp" "$tar_z"

    mkdir -p "$root/toolchains"
    stage_tmp=$(mktemp -d "$root/toolchains/.stage-$ver.XXXXXX")
    tar -x"${tar_z}"f "$tar_src" -C "$stage_tmp"
    if [ -n "$tar_tmp" ]; then
      rm -f "$tar_tmp"
      tar_tmp=""
    fi

    [ -f "$stage_tmp/blood" ] && [ ! -L "$stage_tmp/blood" ] || die "$archive_name did not unpack a regular blood executable"
    chmod +x "$stage_tmp/blood"
    if [ -f "$stage_tmp/blood-dev" ] && [ ! -L "$stage_tmp/blood-dev" ]; then
      chmod +x "$stage_tmp/blood-dev"
    fi
    is_install_complete "$stage_tmp" || die "$archive_name did not unpack a complete toolchain (blood + std-store/sysroot.k2)"
    stage_abs=$(CDPATH='' cd -P -- "$stage_tmp" && pwd -P) || die "cannot resolve staging directory: $stage_tmp"
    smoke_cwd=$(CDPATH='' cd -P -- "${TMPDIR:-/tmp}" && pwd -P) || die "cannot resolve temporary directory: ${TMPDIR:-/tmp}"
    smoke_err="$stage_abs/.smoke.err"
    smoke_rc=0
    smoke_out=$(CDPATH='' cd -- "$smoke_cwd" && unset BLOOD_DB BLOOD_HOME BLOOD_STD_STORE && TMPDIR="$smoke_cwd" BLOOD_TOOLCHAIN=local BLOOD_TOOLCHAIN_AUTO=0 BLOOD_CALLS=off "$stage_abs/blood" --version 2>"$smoke_err") || smoke_rc=$?
    smoke_stderr=$(cat "$smoke_err" 2>/dev/null || true)
    rm -f "$smoke_err"
    if [ "$smoke_rc" -ne 0 ]; then
      smoke_detail=${smoke_stderr:-$smoke_out}
      die "staged blood binary failed to run --version (exit $smoke_rc; incompatible CPU/libc or corrupt archive): $smoke_detail"
    fi
    smoke_first=$(printf '%s\n' "$smoke_out" | head -n 1)
    case "$smoke_first" in
      "blood $ver" | "blood $ver "*) ;;
      *) die "staged blood --version produced unexpected output: ${smoke_first:-<empty>}" ;;
    esac
    rm -f "$stage_tmp/.source-repo"
    printf '%s\n' "$repo" > "$stage_tmp/.source-repo"
    rm -f "$stage_tmp/.archive-sha256"
    printf '%s\n' "$actual" > "$stage_tmp/.archive-sha256"
    chmod 0755 "$stage_tmp"

    # Serialize install.sh publication per version using an atomic POSIX mkdir lock.
    # Uses a distinct .lock.d directory so it does not collide with manage.blood's
    # persistent flock file at .install-<ver>.lock; this serializes install.sh
    # instances only (not manage.blood), so the nested-mv recovery below cleans up
    # any concurrent publish race with `blood update` / `blood toolchain install`.
    want_lock="$root/toolchains/.install-$ver.lock.d"
    tries=0
    while ! mkdir -- "$want_lock" 2>/dev/null; do
      if [ -L "$want_lock" ] || [ -f "$want_lock" ] || [ -p "$want_lock" ] || [ -S "$want_lock" ] || [ -b "$want_lock" ] || [ -c "$want_lock" ]; then
        die "install lock path $want_lock exists and is not a directory"
      fi
      tries=$((tries + 1))
      if [ "$tries" -ge 300 ]; then
        die "timed out waiting for install lock $want_lock (remove if stale)"
      fi
      sleep 1
    done
    lock_dir=$want_lock

    published_concurrent=0
    if [ -e "$target_dir" ] || [ -L "$target_dir" ]; then
      if is_install_complete "$target_dir" && is_provenance_match "$target_dir" "$repo"; then
        say "blood $ver was installed concurrently at $target_dir"
        published_concurrent=1
      else
        if [ ! -L "$target_dir" ] && [ -d "$target_dir" ]; then
          find -P "$target_dir" -type d -exec chmod u+w {} + 2>/dev/null || :
        fi
        rm -rf -- "$target_dir"
      fi
    fi
    if [ "$published_concurrent" -eq 0 ]; then
      stage_base=${stage_tmp##*/}
      mv -- "$stage_tmp" "$target_dir"
      if [ -L "$target_dir" ]; then
        stage_tmp=""
        die "concurrent installation raced while publishing $target_dir; please retry"
      elif [ -e "$target_dir/$stage_base" ] || [ -L "$target_dir/$stage_base" ]; then
        stage_tmp="${target_dir:?}/${stage_base:?}"
        if [ ! -L "$stage_tmp" ] && [ -d "$stage_tmp" ]; then
          find -P "$stage_tmp" -type d -exec chmod u+w {} + 2>/dev/null || :
        fi
        rm -rf -- "${target_dir:?}/${stage_base:?}" || die "failed to remove nested staging directory ${target_dir:?}/${stage_base:?}"
        if [ -e "${target_dir:?}/${stage_base:?}" ] || [ -L "${target_dir:?}/${stage_base:?}" ]; then
          die "failed to remove nested staging directory ${target_dir:?}/${stage_base:?}"
        fi
        stage_tmp=""
        if is_install_complete "$target_dir" && is_provenance_match "$target_dir" "$repo"; then
          say "blood $ver was installed concurrently at $target_dir"
        else
          die "concurrent installation raced while publishing $target_dir; please retry"
        fi
      else
        stage_tmp=""
        say "Installed blood $ver to $target_dir"
      fi
    fi
    release_lock
  fi

  if [ "$set_default" -eq 1 ]; then
    mkdir -p "$root/bin"
    has_dev=0
    if [ -f "$target_dir/blood-dev" ] && [ ! -L "$target_dir/blood-dev" ] && [ -x "$target_dir/blood-dev" ]; then
      has_dev=1
    fi
    # Prepare shims before atomically committing the default symlink.
    swap_symlink "../default/blood" "$root/bin/blood"
    if [ "$has_dev" -eq 1 ]; then
      swap_symlink "../default/blood-dev" "$root/bin/blood-dev"
    fi
    swap_symlink "toolchains/v$ver" "$root/default"
    if [ "$has_dev" -eq 0 ] && [ -L "$root/bin/blood-dev" ]; then
      rm -f "$root/bin/blood-dev"
    fi
    say "Set default toolchain to $ver ($root/bin/blood)"
  fi

  if [ -n "${HOME:-}" ] && [ -f "$HOME/.local/bin/blood" ] && [ ! -L "$HOME/.local/bin/blood" ]; then
    say "Note: $HOME/.local/bin/blood already exists and may shadow this install; remove it or put $root/bin first in PATH."
  fi

  case ":${PATH:-}:" in
    *":$root/bin:"*) ;;
    *)
      say ""
      say "Add Blood to your PATH:"
      say "  export PATH=\"$root/bin:\$PATH\""
      ;;
  esac
}

main "$@"
