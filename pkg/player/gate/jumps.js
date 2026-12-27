(() => {
  const BASE = "BASE_URL", LICENSE = "LICENSE_URL", DELAY = [DELAY_LOW, DELAY_HIGH], BUSY = BUSY_MS;
  const WIDEVINE = "com.widevine.alpha", TYPE = 'audio/mp4; codecs="mp4a.40.2"', MEDIA = BASE + "/tears.mp4";
  const handlers = {};
  const audio = document.createElement("audio");
  const once = (target, type) => new Promise(resolve => target.addEventListener(type, resolve, { once: true }));
  const mark = (what, facts) => console.log("MARK " + JSON.stringify({ what, at: Math.round(performance.now()), ...facts }));
  const song = id => ({ id, title: "Tears of Steel " + id, artistName: "Widevine test stream", attributes: { durationInMillis: Number(id.split("-")[0]) } });
  const seconds = item => item.attributes.durationInMillis / 1000;
  const spin = ms => { const end = performance.now() + ms; while (performance.now() < end); };
  let segments = [], pssh = null, head = null;
  let source, buffer, playing, loading, jumped = false, full = false, trimAt = 10, turn = 0, wake = () => {};

  const readPlaylist = async () => {
    const lines = (await (await fetch(BASE + "/tears-audio-cbcs.m3u8")).text()).split("\n");
    let start = 0, length = 0, range = "";
    for (const line of lines) {
      if (line.startsWith("#EXT-X-KEY")) pssh = Uint8Array.from(atob(line.match(/base64,([^"]+)"/)[1]), c => c.charCodeAt(0));
      if (line.startsWith("#EXTINF:")) length = parseFloat(line.slice(8));
      if (line.startsWith("#EXT-X-BYTERANGE:")) {
        const [size, from] = line.slice(17).split("@").map(Number);
        range = "bytes=" + from + "-" + (from + size - 1);
      }
      if (line.startsWith("http")) { segments.push({ start, end: start + length, range }); start += length; }
    }
  };
  const license = async () => {
    const access = await navigator.requestMediaKeySystemAccess(WIDEVINE, [{ initDataTypes: ["cenc"], audioCapabilities: [{ contentType: TYPE, robustness: "SW_SECURE_CRYPTO" }] }]);
    const keys = await access.createMediaKeys();
    await audio.setMediaKeys(keys);
    const session = keys.createSession();
    const usable = once(session, "keystatuseschange");
    session.addEventListener("message", async e => session.update(await (await fetch(LICENSE, { method: "POST", body: e.message })).arrayBuffer()));
    await session.generateRequest("cenc", pssh);
    await usable;
  };
  const get = async (range, slow) => {
    const delay = slow ? DELAY[0] + Math.random() * (DELAY[1] - DELAY[0]) : 0;
    const from = performance.now();
    const bytes = await (await fetch(MEDIA + "?delay=" + delay.toFixed(0), { headers: { Range: range } })).arrayBuffer();
    return { bytes, delay, took: performance.now() - from };
  };
  const settled = async f => { if (buffer.updating) await once(buffer, "updateend"); const done = once(buffer, "updateend"); f(); await done; };
  const holds = t => { const b = buffer.buffered; for (let i = 0; i < b.length; i++) if (t >= b.start(i) && t <= b.end(i)) return b.end(i); return null; };
  const put = async (track, bytes) => {
    if (buffer.updating) await once(buffer, "updateend");
    buffer.timestampOffset = track.offset;
    buffer.appendWindowEnd = track.offset + seconds(track.item);
    await settled(() => buffer.appendBuffer(bytes));
  };
  const following = track => {
    const item = m.queue.items[track.index + 1];
    const b = buffer.buffered;
    return item && { item, index: track.index + 1, offset: b.end(b.length - 1), next: 0 };
  };
  const fill = async mine => {
    let early = null;
    while (mine === turn) {
      const track = loading;
      const segment = segments[track.next];
      if (!segment || segment.start >= seconds(track.item)) {
        if (track !== playing) {
          await new Promise(resolve => { wake = resolve; });
          continue;
        }
        const next = following(track);
        if (!next) { source.endOfStream(); return; }
        await put(next, head);
        if (mine !== turn) return;
        loading = playing.after = next;
        continue;
      }
      const got = await (early && early.at === track.next ? early.got : get(segment.range, jumped));
      if (mine !== turn) return;
      if (BUSY && track.landing !== undefined) {
        early = { at: track.next + 1, got: get(segments[track.next + 1].range, true) };
        spin(BUSY);
      }
      try { await put(track, got.bytes); } catch (e) {
        if (e.name !== "QuotaExceededError") throw e;
        if (track.landing !== undefined) {
          const b = buffer.buffered;
          await settled(() => buffer.remove(0, b.end(b.length - 1)));
          continue;
        }
        full = true;
        await new Promise(resolve => { wake = resolve; });
        continue;
      }
      full = false;
      if (track.landing !== undefined && holds(track.offset + track.landing) !== null) {
        const t = track.offset + track.landing;
        track.landing = undefined;
        audio.currentTime = t;
        mark("landed", { took: Math.round(got.took) });
      } else if (jumped && track === playing) mark("segment", { took: Math.round(got.took), delay: Math.round(got.delay) });
      track.next++;
    }
  };
  audio.addEventListener("timeupdate", async () => {
    const t = audio.currentTime;
    if (playing.after && t >= playing.after.offset) {
      playing = playing.after;
      jumped = false;
      m.queue.position = playing.index;
      m.nowPlayingItem = playing.item;
      mark("change", {});
      wake();
    }
    if (full && t > trimAt) {
      full = false;
      const until = trimAt;
      trimAt += 10;
      await settled(() => buffer.remove(0, until));
      wake();
    }
  });
  const ahead = () => Math.round(1000 * ((holds(audio.currentTime) ?? audio.currentTime) - audio.currentTime));
  audio.addEventListener("playing", () => { m.playbackState = 2; if (playing) mark("resumed", { ahead: ahead() }); });
  audio.addEventListener("waiting", () => { m.playbackState = 8; if (playing && !audio.seeking) mark("waiting", { ahead: ahead() }); });
  audio.addEventListener("pause", () => { m.playbackState = 3; });

  const m = {
    isAuthorized: false, previewOnly: false, playbackState: 0, nowPlayingItem: null, bitrate: 0, shuffleMode: 0, repeatMode: 0,
    queue: { position: -1, length: 0, items: [] },
    api: { music: async () => ({}) },
    addEventListener(type, f) { (handlers[type] = handlers[type] || []).push(f); },
    get volume() { return audio.volume; },
    set volume(v) { audio.volume = v; },
    get currentPlaybackTime() { return audio.currentTime - (playing ? playing.offset : 0); },
    async setQueue(options) {
      m.queue = { position: options.startWith, length: options.songs.length, items: options.songs.map(song) };
      m.nowPlayingItem = m.queue.items[options.startWith];
      await readPlaylist();
      head = (await get("bytes=0-1002", false)).bytes;
      source = new MediaSource();
      audio.src = URL.createObjectURL(source);
      await once(source, "sourceopen");
      buffer = source.addSourceBuffer(TYPE);
      await license();
      playing = loading = { item: m.nowPlayingItem, index: options.startWith, offset: 0, next: 0 };
      await put(playing, head);
      fill(turn).catch(e => console.error("fill: " + e));
    },
    async play() { await audio.play(); },
    async pause() { audio.pause(); },
    async stop() { audio.pause(); m.playbackState = 0; },
    async seekToTime(t) {
      const mine = ++turn;
      const rebases = playing.after !== undefined;
      const next = segments.findIndex(s => t < s.end);
      jumped = true;
      wake();
      if (rebases) {
        const b = buffer.buffered;
        if (b.length) await settled(() => buffer.remove(0, b.end(b.length - 1)));
        playing.offset = 0;
        playing.after = undefined;
        await put(playing, head);
      } else if (full) await settled(() => buffer.remove(0, t));
      full = false;
      trimAt = 10 * Math.floor(t / 10);
      playing.next = next;
      playing.landing = t;
      loading = playing;
      mark("jump", { rebases, left: Math.round(1000 * (Math.min(segments[next].end, seconds(playing.item)) - t)) });
      const landed = once(audio, "seeked");
      fill(mine).catch(e => console.error("fill: " + e));
      await landed;
    },
  };
  globalThis.MusicKit = {
    PlaybackBitrate: { HIGH: 256 }, PlayerRepeatMode: { none: 0, one: 1, all: 2 },
    getInstance: () => m,
    async configure(options) {
      const claims = JSON.parse(atob(options.developerToken.split(".")[1]));
      m.isAuthorized = localStorage.getItem("music." + claims.iss.toLowerCase() + ".media-user-token") === "gate-user-token-not-real";
    },
  };
  setTimeout(() => document.dispatchEvent(new Event("musickitloaded")), 0);
})();
