unset DISPLAY WAYLAND_DISPLAY PULSE_SERVER PULSE_SINK PULSE_SOURCE PULSE_COOKIE PULSE_RUNTIME_PATH PIPEWIRE_REMOTE DBUS_SESSION_BUS_ADDRESS
fail() { echo "GATE FAIL: $*"; exit 1; }
[ -f /.dockerenv ] || fail "this is not the container"

bin=../../pkg/build
name=${1:?a name for the run}
shift
out=out/$name
rm -rf "$out"
mkdir -p "$out"
XDG_RUNTIME_DIR=$(mktemp -d)
chmod 700 "$XDG_RUNTIME_DIR"
export XDG_RUNTIME_DIR
pids=
finish() {
  [ -z "$pids" ] || kill $pids 2>/dev/null
  wait 2>/dev/null
  rm -rf "$XDG_RUNTIME_DIR"
}
trap finish EXIT

copy_libs() {
  mkdir -p "$1"
  cp -a /usr/lib/x86_64-linux-gnu/lib*.so* /usr/lib/x86_64-linux-gnu/pulseaudio/lib*.so* /opt/wgpu-native/lib/libwgpu_native.so "$1"/
  cp -rL /usr/lib/x86_64-linux-gnu/dri /usr/lib/x86_64-linux-gnu/gbm "$1"/
}
app_libs=$XDG_RUNTIME_DIR/libs
copy_libs "$app_libs"
server_libs=$app_libs
if [ -n "${UNSHARED:-}" ]; then
  server_libs=$XDG_RUNTIME_DIR/server-libs
  copy_libs "$server_libs"
fi
app_path=${APP_LIBS:+$APP_LIBS:}$app_libs

start_weston() {
  LD_LIBRARY_PATH=$server_libs LIBGL_DRIVERS_PATH=$server_libs/dri GBM_BACKENDS_PATH=$server_libs/gbm \
    weston --backend=headless --renderer="${WESTON_DRAWS:-gl}" --width=1280 --height=${WESTON_H:-1200} --socket=gate3 --idle-time=0 --debug >"$out/weston.log" 2>&1 &
  pids="$pids $!"
  for _ in $(seq 100); do [ ! -S "$XDG_RUNTIME_DIR/gate3" ] || break; sleep 0.1; done
  [ -S "$XDG_RUNTIME_DIR/gate3" ] || { cat "$out/weston.log"; fail "weston did not start"; }
  export WAYLAND_DISPLAY=gate3
}

wait_for_line() {
  for _ in $(seq "$2"); do
    if grep -q "$1" "$out/app.log"; then return; fi
    kill -0 "$app" 2>/dev/null || break
    sleep 0.1
  done
  cat "$out/app.log"
  fail "the app never printed: $1"
}
