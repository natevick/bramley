root=../..
[ -e /cdm/libwidevinecdm.so ] || fail "no Widevine CDM in the container"
mkdir -p /opt/google/chrome/WidevineCdm/_platform_specific
[ -e /opt/google/chrome/WidevineCdm/_platform_specific/linux_x64 ] || ln -s /cdm /opt/google/chrome/WidevineCdm/_platform_specific/linux_x64
page() {
  mkdir -p "$1"
  cp $root/pkg/drm/testdata/tears-audio-cbcs.m3u8 "$1/"
  sed -e "s#BASE#$2#" -e 's#LICENSE_URL#https://proxy.uat.widevine.com/proxy?video_id=2015_tears\&provider=widevine_test#' $root/pkg/player/gate/fake-musickit.js >"$1/musickit.js"
}
stand_in() {
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 2 -subj /CN=bramley-live-test \
    -addext subjectAltName=DNS:js-cdn.music.apple.com,DNS:api.music.apple.com,DNS:a1.mzstatic.com -keyout "$HOME/front.key" -out "$HOME/front.pem" 2>/dev/null
  cat "$HOME/front.pem" >>/etc/ssl/certs/ca-certificates.crt
  python3 -I "$tools/front.py" "$HOME/front.port" "$HOME/front.log" "$HOME/front.pem" "$HOME/front.key" "$base" "$HOME/cdn" 2>"$out/front.err" &
  pids="$pids $!"
  for _ in $(seq 100); do [ -s "$HOME/front.port" ] && break; sleep 0.1; done
  export https_proxy=http://127.0.0.1:$(cat "$HOME/front.port")
}
