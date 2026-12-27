(() => {
  const HLS = "https://cdn.jsdelivr.net/npm/hls.js@1.7.3/dist/hls.min.js";
  const PLAYLIST = "BASE/tears-audio-cbcs.m3u8";
  const LICENSE = "LICENSE_URL";
  const handlers = {};
  const audio = document.createElement("audio");
  const once = (target, type) => new Promise(resolve => target.addEventListener(type, resolve, { once: true }));
  const load = src => new Promise((resolve, reject) => {
    const script = document.createElement("script");
    script.src = src;
    script.onload = resolve;
    script.onerror = () => reject(new Error("could not load " + src));
    document.head.appendChild(script);
  });
  const song = id => ({ id, title: "Tears of Steel " + id, artistName: "Widevine test stream", attributes: { durationInMillis: 734000 } });
  let hls = null;
  const open = async at => {
    if (hls) hls.destroy();
    m.queue.position = at;
    m.nowPlayingItem = m.queue.items[at];
    m.playbackState = 1;
    hls = new Hls({ enableWorker: false, emeEnabled: true, drmSystems: { "com.widevine.alpha": { licenseUrl: LICENSE } }, startPosition: 0, maxBufferLength: 30 });
    hls.on(Hls.Events.ERROR, (type, data) => { if (data.fatal) (handlers.mediaPlaybackError || []).forEach(f => f({ name: "MEDIA_ERROR", message: data.details })); });
    const parsed = new Promise(resolve => hls.on(Hls.Events.MANIFEST_PARSED, resolve));
    hls.attachMedia(audio);
    hls.loadSource("data:application/vnd.apple.mpegurl;base64," + btoa("#EXTM3U\n#EXT-X-VERSION:6\n#EXT-X-STREAM-INF:BANDWIDTH=140000,CODECS=\"mp4a.40.2\"\n" + PLAYLIST + "\n"));
    await parsed;
  };
  const m = {
    isAuthorized: false, previewOnly: false, playbackState: 0, nowPlayingItem: null, bitrate: 0, shuffleMode: 0, repeatMode: 0,
    queue: { position: -1, length: 0, items: [] },
    api: { music: async () => ({}) },
    addEventListener(type, f) { (handlers[type] = handlers[type] || []).push(f); },
    get volume() { return audio.volume; },
    set volume(v) { audio.volume = v; },
    get currentPlaybackTime() { return audio.currentTime; },
    async setQueue(options) {
      m.queue = { position: options.startWith, length: options.songs.length, items: options.songs.map(song) };
      await open(options.startWith);
    },
    async playLater(options) {
      m.queue.items.push(...options.songs.map(song));
      m.queue.length = m.queue.items.length;
    },
    async skipToNextItem() {
      if (m.queue.position + 1 >= m.queue.length) return;
      await open(m.queue.position + 1);
      await audio.play();
    },
    async play() { await audio.play(); },
    async pause() { audio.pause(); },
    async stop() { audio.pause(); m.playbackState = 0; },
    async seekToTime(t) { const landed = once(audio, "seeked"); audio.currentTime = t; await landed; },
  };
  audio.addEventListener("playing", () => { m.playbackState = 2; });
  audio.addEventListener("waiting", () => { m.playbackState = 8; });
  audio.addEventListener("pause", () => { m.playbackState = 3; });
  globalThis.MusicKit = {
    PlaybackBitrate: { HIGH: 256 }, PlayerRepeatMode: { none: 0, one: 1, all: 2 },
    getInstance: () => m,
    async configure(options) {
      const claims = JSON.parse(atob(options.developerToken.split(".")[1]));
      m.isAuthorized = localStorage.getItem("music." + claims.iss.toLowerCase() + ".media-user-token") === "gate-user-token-not-real";
    },
  };
  load(HLS).then(() => document.dispatchEvent(new Event("musickitloaded")));
})();
