#!/bin/sh
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
lean=$here/lean
mkdir -p "$lean"
[ -d "$lean/wgpu-native" ] || git clone -q --depth 1 --branch v29.0.1.1 --recurse-submodules --shallow-submodules \
  https://github.com/gfx-rs/wgpu-native "$lean/wgpu-native"
curl_tar=$lean/curl-8.5.0.tar.gz
[ -f "$curl_tar" ] || curl -fsSL -o "$curl_tar" https://curl.se/download/curl-8.5.0.tar.gz
echo "05fc17ff25b793a437a0906e0484b82172a9f4de02be5ed447e0cab8c3475add  $curl_tar" | sha256sum -c -

docker run --rm --init --network host --label bramley-blood -v "$lean:/lean" -w /lean/wgpu-native rust:1.93-bookworm sh -euc '
  apt-get update -qq && apt-get install -y -qq --no-install-recommends libclang-dev clang >/dev/null
  export RUSTUP_TOOLCHAIN=$(rustup toolchain list | head -1 | cut -d" " -f1)
  build() {
    out=$1
    shift
    cargo build --release --locked --target-dir /lean/target "$@" 2>&1 | tail -2
    mkdir -p "/lean/$out"
    cp /lean/target/release/libwgpu_native.so "/lean/$out/"
  }
  conv=src/conv.rs
  sed -i "s/memory_hints: wgt::MemoryHints::MemoryUsage/memory_hints: Default::default()/" $conv
  build wgpu-stock
  build wgpu-nogl --no-default-features --features wgsl,vulkan
  sed -i "s/memory_hints: Default::default()/memory_hints: wgt::MemoryHints::MemoryUsage/" $conv
  grep -q "MemoryHints::MemoryUsage" $conv
  build wgpu-mem
  build wgpu-both --no-default-features --features wgsl,vulkan
'
docker run --rm --init --network host --label bramley-blood -v "$lean:/lean" -w /lean bramley-blood sh -euc '
  rm -rf curl-8.5.0 curl-install curl
  tar -xzf curl-8.5.0.tar.gz
  cd curl-8.5.0
  ./configure --quiet CC=clang-19 CFLAGS=-O2 --prefix=/lean/curl-install --enable-versioned-symbols --with-openssl \
    --with-ca-bundle=/etc/ssl/certs/ca-certificates.crt --disable-static --enable-http --disable-ftp --disable-file --disable-ldap \
    --disable-ldaps --disable-rtsp --disable-dict --disable-telnet --disable-tftp --disable-pop3 --disable-imap --disable-smb \
    --disable-smtp --disable-gopher --disable-mqtt --disable-manual --disable-ntlm --disable-negotiate-auth --disable-aws \
    --disable-docs --without-nghttp2 --without-libidn2 --without-libpsl --without-librtmp --without-libssh2 --without-libssh \
    --without-gssapi --without-brotli --without-zstd
  make -s -j16 -C lib && make -s -C lib install && make -s -C include install
  mkdir -p ../curl
  cp -L ../curl-install/lib/libcurl.so.4 ../curl/
  readelf -d ../curl/libcurl.so.4 | grep NEEDED
'
ls -l "$lean"/*/libwgpu_native.so "$lean/curl/libcurl.so.4"
