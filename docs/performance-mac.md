# Rust and Blood compared on the Mac

Nate, 2026-12-26: "Once you have a working build you will want to do all the same comparisons and optimization runs on Mac as we did on Linux." Everything down to "First comparison" was written before the first number. The current numbers are in "Comparison after both passes", at the end.

**What is compared:** Rust Bramley 0.7.3 with one fix, and the Blood build. The released 0.7.3 cannot start a song on macOS 27.3: Apple's MusicKit refuses the first `play()` of a queue that names its first song. The fix asks once more, as the Blood build does (Rust branch `natevick/mac-first-play`, built on this Mac with the release's compiler, Rust 1.99.1). Same Mac (M4 Max, macOS 27.3), account and Radiohead songs, with the Mac muted.

`mac/compare/measure.py` runs one of them, and `mac/compare/report.py` checks and judges all eight. It prints no table until every run is complete and clean. `mac/compare/night.py` starts them overnight, only while the Mac is plugged in, unlocked and untouched for 10 minutes.

**Order:** two short runs and two 30-minute runs of each. Short: Rust, Blood, Blood, Rust. Long: Blood, Rust, Rust, Blood. Covers and pages are downloaded again on every opening.

## Measures

The same as on Linux (`docs/performance.md`), with these changes:

- **Memory** is macOS's "physical footprint", the figure Activity Monitor shows. PSS does not exist there. In MB, not MiB.
- **Data** is not measured. MusicKit downloads songs in Apple's own processes, and macOS's per-app counter (`nettop`) only sees connections that are still open: a trial read 0.08 MB for Rust and 1.6 MB for Blood for the same 50 covers.
- **Jumps:** about 8 in each long run.

Wake-ups and frames drawn are recorded for the later passes. They are not judged.

## What counts as a difference

Each run gives one median. A difference is **clear** only if both of one program's runs beat both of the other's, and the gap is at least:

- 10 ms and 5% for times, or 10% where the network is involved;
- 5 MB and 5% for memory;
- 0.2 points for processor use, or 0.05 s for opening;
- 5% for data and size.

Anything else is **about the same**. Losses are reported like wins.

## What voids a run

Sound not muted at any check, someone using the Mac during the run, the screen locked, running on battery, a missing repeat, or any error. An app or macOS changing between the short runs voids all four, and the same goes for the long ones. A voided run is repeated once in the same place; a second void goes to Nate.

## Known unlike things

- Apple's own processes play the sound for both apps. Their processor time and memory are in neither figure.
- The Rust app is signed again with Nate's development certificate, the one the Blood app has. macOS ties the Apple Music permission to the signature, and two signatures for one app name would ask Nate again at every switch. The signature changes no program code.

## First comparison (2026-12-26)

Run on 2026-12-26 from 17:16 to 20:58. All eight counted runs are clean. The last one was voided the first time, because someone touched the Mac a minute before its end, and was repeated once (`soak-4-void` is kept). The raw files are on the Mac in `~/bramley-blood/compare/night`, and `mac/compare/report.py` prints this table from them.

| Measure | Rust, two runs | Blood, two runs | Rust range | Blood range | Better |
|---|---|---|---|---|---|
| Open: first picture (ms) | 202 and 194.0 | 190.0 and 190.0 | 173.0 to 1192 | 170.0 to 210 | about the same |
| Open: 50 covers shown (ms) | 4151 and 4857 | 4715 and 4760 | 3861 to 6248 | 4429 to 5563 | about the same |
| Open: processor time (s) | 0.77 and 0.77 | 0.58 and 0.57 | 0.69 to 0.82 | 0.50 to 0.64 | Blood |
| Search: terminal (ms) | 272 and 571 | 245 and 301 | 268 to 1252 | 203 to 820 | about the same |
| Search: window (ms) | 506 and 1462 | 531 and 554 | 501 to 2118 | 415 to 1111 | about the same |
| First song after opening (ms) | 1809 and 1779 | 1797 and 1999 | 1588 to 5262 | 1530 to 2121 | about the same |
| Another song (ms) | 755 and 674 | 674 and 827 | 667 to 1619 | 652 to 1457 | about the same |
| Pause (ms) | 40.0 and 20.0 | 42.0 and 39.0 | 17.0 to 46.0 | 31.0 to 46.0 | about the same |
| Resume (ms) | 308 and 310 | 303 and 301 | 284 to 312 | 273 to 306 | about the same |
| Next or previous track (ms) | 330 and 352 | 350 and 330 | 310 to 562 | 308 to 576 | about the same |
| Memory browsing (MB) | 86.8 and 86.5 | 117.1 and 117.2 | 86.5 to 91.0 | 116.7 to 117.4 | Rust |
| Memory playing (MB) | 546 and 548 | 393 and 393 | 546 to 548 | 392 to 561 | Blood |
| Processor playing (%) | 3.19 and 3.21 | 2.04 and 2.05 | 2.98 to 3.31 | 1.92 to 2.19 | Blood |
| Processor paused (%) | 0.30 and 0.30 | 0.73 and 0.73 | 0.27 to 0.47 | 0.67 to 0.78 | Rust |
| App size (MB) | 16.1 and 16.1 | 4.24 and 4.24 | 16.1 to 16.1 | 4.24 to 4.24 | Blood |
| Jump lands, long run (ms) | 349 and 363 | 352 and 352 | 341 to 374 | 338 to 367 | about the same |
| Memory at minute 30 (MB) | 549 and 549 | 396 and 395 | 549 to 549 | 395 to 396 | Blood |
| Memory growth, minute 5 to 30 (MB) | 0.05 and 0.07 | 0.38 and 0.19 | 0.05 to 0.07 | 0.19 to 0.38 | about the same |
| Highest memory in 30 minutes (MB) | 549 and 550 | 565 and 565 | 549 to 550 | 565 to 565 | about the same |

**Blood is better at:** memory while playing and after 30 minutes (28% less), processor use while playing (36% less) and while opening (25% less), and app size.

**Rust is better at:** memory while browsing (Blood uses 35% more) and processor use while paused (0.73% against 0.30%).

**About the same:** everything else.

How to read four of them:
- **Memory while playing** starts at about 560 MB in Blood and falls to 393 within the first minute, in all four runs. Rust stays at 547. That is why the highest memory is about the same.
- **Memory while paused** (recorded, not judged): Rust falls to 121 MB, Blood to 151.
- **Search** in Rust's second run was slow (571 and 1,462 ms). It depends on Apple's servers, on Linux too.
- **Frames drawn while playing** (recorded, not judged): Rust 7.8 a second, Blood 2.3. Wake-ups: Rust 12 a second, Blood 26. Paused, 5 and 15.

**Programs (sha256):**
- Rust `bramley`, 0.7.3 with the fix, signed again: `7f6f0ffff3e5b7781a7d89072ce5df6d0a0a9fe806144e666d0bf741f2326238`
- Blood `bramley`, first Mac build (536c8c7): `8228634ce5f6999ac28ffec9cdb9017f1e5a8b836f3c83f0c7ca45153cde69a9`

## Memory pass: our own drawing (limits set 2026-12-26, before the work)

Where Blood's memory goes on the real account (`footprint`, MB): browsing 114, of which graphics 66 (window pictures 44, graphics driver 22). Playing 376, of which graphics 293. The driver keeps about 400 MB for any window that is drawn every second and lets go about 1.5 s after the last frame. Rust pays the same.

So the window is drawn by the processor, as on Linux. It is accepted only if:

- **Memory:** at most 80 MB browsing and 150 playing, on the real account, measured by `measure.py`.
- **Looks:** the same as Metal's drawing. Of any test picture's pixels, at most 0.05% may differ by more than 3 levels of 255. That is the Linux limit.
- **Scrolling:** made-up covers in a double-scale window scroll at no less than 90% of Metal's frames a second.
- **Processor:** no more than now while playing (2.05%), paused (0.73%) and opening (0.58 s), by the margins above.
- **Linux is untouched:** the Linux `bramley` program built before and after is the same, byte for byte.

### What was built (2026-12-26)

The toolkit's `metal_mac.m` still shapes every frame, but the device it talks to is ours (`pkg/paint/paint_mac.m`). The painters in `pkg/paint/brush.h` are shared with Linux. Each frame is an IOSurface shown by a plain `CALayer`; up to three are kept, and all but the shown one are dropped about a second after the last frame. `spikes/window/vendor.sh` puts it in the toolkit and stops if the toolkit starts asking for Metal somewhere new.

Measured on made-up data. The real account is in "Comparison after both passes".

| Check | Metal | Ours | Command |
| --- | --- | --- | --- |
| 780 random pictures, scales 1, 1.5 and 2: worst share of pixels over 3 levels | | 0.0026% | `REAL=DIR bash mac/check/same.sh` |
| 47 app pages, dark and light, scales 1 and 2: most levels any pixel is off | | 2 | `python3 mac/check/pages.py WANT GOT` |
| Frames in 9 s of scrolling covers at scale 2 | 1067 | 1079 | `window --secs 10 --leg 4` |
| Processor time a frame in that run, all threads, start included | 3.2 ms | 9.5 ms | `/usr/bin/time -l` |
| Peak footprint in that run | 546 MB | 118 MB | the same |
| Footprint while scrolling | 355 MB | 112 MB | `footprint -p PID` |
| of which IOSurface | 43 MB | 42 MB | |
| of which graphics driver | 279 MB | 80 KB | |

- `DIR` holds the toolkit's own `metal_mac.m`: `git -C .blood-src show v0.0.21:pkg/ui/mac/metal_mac.m`.
- The 80 KB is AppKit's: an empty AppKit window has the same two regions of the same size. The driver's code is still mapped, because AppKit and the toolkit link Metal.
- Scrolling takes about three times Metal's processor time, spread over up to 8 threads.
- `same.sh` fails when the triangle, emoji, icon or frost painter is broken, when a changed picture goes unnoticed, and when frosted tiles are not repainted.
- `mac/check/layer.sh` draws 50 frames through the layer (scrolling, frost, resizing, 1x to 2x and back, after a rest) and takes a screenshot. Each frame must match a fresh drawing within 1 level; moved tiles round differently by that much.
- `mac/check/moves.m`, loaded into the `window` program, resizes, drags an edge, fills the screen, hides and minimises the real window. The picture fitted the view after every step, and photographs of the window were right. Until 8f43fc8 it checked only the picture, and missed that the page kept its old layout. It now checks both.
- Moving to a real second display was not tried: the Mac has one. Only the change of scale was.
- Live textures from other programs, custom shaders and drawing hooks are refused. Bramley uses none.

## Processor pass: paused (limit set 2026-12-26, before the work)

Paused, Blood takes 0.73% of a core and wakes 15 times a second; Rust 0.30% and 5. The aim is Rust's figure or less, with a pause or play from a media key still shown within 0.5 s.

What changed (ea221db):

- The window's wait gives its place in Blood's scheduler back, as on Linux.
- The Mac no longer looks for an Omarchy theme file once a second.
- After 10 s without a change, MusicKit is asked every 400 ms instead of 250.

Result: 0.34 and 0.35% of a core and 3.5 wake-ups a second. Rust takes 0.31% and 5.3. By the rules that is a tie, so the aim of "Rust's figure or less" is just missed. Most of what is left is another program on that Mac reading every app's menus. A real media key during a pause was not tried.

## Comparison after both passes (2026-12-27)

All eight counted runs are clean. Rust's four are from 22:06 to 01:17 in the night of 26 to 27 December. Blood's four are from 03:44 to 05:15, all with the final build (d31b018). The raw files are on the Mac in `~/bramley-blood/compare/night2`.

**The planned order was not kept.** Blood was changed twice after its first runs that night, so its four runs were repeated and Rust's were kept. The two programs did not take turns, which matters for anything that waits on Apple's servers.

| Measure | Rust, two runs | Blood, two runs | Rust range | Blood range | Better |
|---|---|---|---|---|---|
| Open: first picture (ms) | 209 and 211 | 206 and 206 | 191.0 to 983 | 192.0 to 214 | about the same |
| Open: 50 covers shown (ms) | 4402 and 4370 | 4700 and 4618 | 3512 to 9731 | 4405 to 5374 | about the same |
| Open: processor time (s) | 0.78 and 0.77 | 0.56 and 0.55 | 0.73 to 0.84 | 0.50 to 0.62 | Blood |
| Search: terminal (ms) | 241 and 246 | 263 and 220 | 203 to 489 | 186.0 to 429 | about the same |
| Search: window (ms) | 436 and 435 | 487 and 412 | 365 to 707 | 350 to 646 | about the same |
| First song after opening (ms) | 1939 and 1790 | 1544 and 1711 | 1619 to 2195 | 1514 to 2096 | Blood |
| Another song (ms) | 1460 and 679 | 743 and 707 | 646 to 1812 | 632 to 1530 | about the same |
| Pause (ms) | 38.0 and 37.0 | 38.0 and 43.0 | 17.0 to 42.0 | 33.0 to 45.0 | about the same |
| Resume (ms) | 302 and 306 | 302 and 297 | 279 to 307 | 269 to 306 | about the same |
| Next or previous track (ms) | 352 and 358 | 329 and 345 | 308 to 576 | 303 to 563 | about the same |
| Memory browsing (MB) | 87.2 and 87.0 | 74.9 and 73.8 | 87.0 to 91.4 | 68.6 to 75.4 | Blood |
| Memory playing (MB) | 547 and 547 | 111.0 and 104.1 | 546 to 547 | 104.0 to 120.8 | Blood |
| Processor playing (%) | 3.25 and 3.25 | 1.88 and 1.89 | 3.13 to 3.37 | 1.77 to 2.03 | Blood |
| Processor paused (%) | 0.31 and 0.31 | 0.34 and 0.35 | 0.28 to 0.36 | 0.29 to 0.39 | about the same |
| App size (MB) | 16.1 and 16.1 | 4.33 and 4.33 | 16.1 to 16.1 | 4.33 to 4.33 | Blood |
| Jump lands, long run (ms) | 359 and 354 | 350 and 357 | 329 to 371 | 330 to 370 | about the same |
| Memory at minute 30 (MB) | 549 and 550 | 122.2 and 109.1 | 549 to 550 | 109.1 to 122.2 | Blood |
| Memory growth, minute 5 to 30 (MB) | 0.02 and 0.01 | 0.25 and 0.23 | 0.01 to 0.02 | 0.23 to 0.25 | about the same |
| Highest memory in 30 minutes (MB) | 550 and 550 | 141.2 and 126.9 | 550 to 550 | 126.9 to 141.2 | Blood |

**Blood is better at:** memory while browsing (15% less), playing (80% less), at its highest (76% less) and after 30 minutes (79% less); processor use while playing (42% less) and opening (28% less); app size (73% less); and starting the first song (13% sooner). The last one waits on Apple's servers and was a tie in the first comparison, so don't lean on it.

**Rust is better at:** nothing by these rules. Blood's middle values are a little higher for the 50 covers, a pause and the processor while paused.

Recorded, not judged:
- **Memory while paused:** Rust falls to 121 MB, Blood to 90 and 97.
- **Frames drawn while playing:** Rust 7.8 a second, Blood 2.3. Wake-ups: Rust 12 and 13 a second, Blood 21.

### Against the limits

| Limit | Result | |
| --- | --- | --- |
| Memory browsing, at most 80 MB | 74.9 and 73.8 | met |
| Memory playing, at most 150 MB | 111.0 and 104.1 | met |
| Looks, at most 0.05% of pixels | 0.0026% | met |
| Scrolling, at least 90% of Metal's frames | 101% | met |
| Processor playing, 2.05% and 0.2 points of margin | 1.88 and 1.89 | met |
| Processor paused, 0.73% and 0.2 points of margin | 0.34 and 0.35 | met |
| Processor opening, 0.58 s and 0.05 s of margin | 0.56 and 0.55 | met |
| Linux program unchanged by the drawing work | the same, byte for byte | met |

The Linux program has changed since then, on purpose: the two fixes below are shared. They were not measured on Linux.

### The two earlier rounds that night

- **First round, void.** Blood's status file stopped at 49 of 50 covers in about 1 launch in 10, though all 50 were on screen. The file was one pass behind the window. Fixed in 4814bf8; 0 of 50 launches since. Its runs are in `compare/night2-status-behind`.
- **Second round, clean, but opening took 0.64 s of processor time.** Every arriving cover redrew the window. Covers that arrive together are now drawn together (d31b018): 21 frames instead of 56. Its runs are in `compare/night2-56-frames`.

**Programs (sha256):**
- Rust `bramley`: the same file as in the first comparison
- Blood `bramley` (d31b018): `e5d44d5db9179b987133edae4c12eb5c61f973a988f12fb8ef80753b11fd8c07`
