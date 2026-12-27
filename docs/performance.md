# Rust and Blood compared

Nate asked for this on 2026-12-25. Everything down to "Results" was written before the first number.

**What is compared:** Rust Bramley v0.7.3, the released Linux download (sha256 in the results), against Blood Bramley at b3e551b, the exact program that passed `blood-4`. Same machine, account, Radiohead songs, silent output and test harness.

`compare/run.sh` runs one of them and `compare/report.py` checks and judges all eight. It prints no table until every run is complete and clean.

**Order:** two short runs and two 30-minute runs of each. Short: Rust, Blood, Blood, Rust. Long: Blood, Rust, Rust, Blood. Every run starts on a quiet machine with empty caches.

## Measures
| Measure | Repeats per run | Depends on the network |
|---|---|---|
| Open: first picture on screen | 10 | no |
| Open: all 50 covers shown | 10 | yes |
| Open: processor time until the covers are shown | 10 | no |
| Search: answer in the terminal, and in the window | 5 | yes |
| First song after opening, until it plays | 5 | yes |
| Another song, player already running | 5 | yes |
| Pause, resume | 5 | no |
| Next and previous track, until it plays | 10 | yes |
| Jump near the end of a song, until it lands there (long run) | 11 | yes |
| Memory (PSS) browsing | 20 samples | no |
| Memory (PSS) playing | 60 samples | no |
| Memory (PSS) at minute 30, and growth from minute 5 (long run) | about 6 samples each | no |
| Highest memory (PSS) in 30 minutes (long run) | 1 | no |
| Processor playing, processor paused | 5 minutes each | no |
| Data downloaded: opening, 150 s of a song, then a jump and 30 s of the next | 1 | yes |
| Installed size: the program and the libraries shipped with it | 1 | no |
| Faults: dropouts, dips, failed decryptions | whole run | no |

## What counts as a difference
Each run gives one median. A difference is **clear** only if both of one program's runs beat both of the other's, and the gap is at least:
- 10 ms and 5% for times, or 10% where the network is involved;
- 2 MiB for memory;
- 0.2 points for processor use, or 0.05 s for opening;
- 5% for data and size.

Anything else is reported as **about the same**. Losses are reported like wins.

## What voids a run
Another program using the graphics card, sound leaving the silent output, drawing by the stand-in driver `llvmpipe`, a changed default output, a missing repeat, or any error. A voided run is repeated once in the same place in the order; a second void goes to Nate.

## Known unlike things
- Rust draws through OpenGL here and Blood through Vulkan. Each uses what it picks by itself.
- Rust carries its libraries inside the program. Blood ships one beside it and uses the system's curl, PulseAudio and font libraries, which count toward neither size.
- The memory figure shares the cost of system libraries between the programs using them, so Blood benefits slightly on a busy desktop. Private memory (USS) is given too.
- The jump measure starts when the command is sent and ends when the reported position moves past the target.

## Results
Run on 2026-12-25 from 16:42 to 20:59. All eight runs were complete and clean, so none was voided or repeated. `python3 compare/report.py` prints this table again from `acceptance/target/compare/`.

| Measure | Rust, two runs | Blood, two runs | Rust range | Blood range | Better |
|---|---|---|---|---|---|
| Open: first picture (ms) | 85.0 and 81.5 | 79.0 and 77.0 | 68.0 to 90.0 | 74.0 to 142.0 | about the same |
| Open: 50 covers shown (ms) | 4108 and 3371 | 4113 and 4111 | 2746 to 4780 | 3656 to 5027 | about the same |
| Open: processor time (s) | 0.20 and 0.18 | 0.22 and 0.21 | 0.17 to 0.22 | 0.21 to 0.29 | about the same |
| Search: terminal (ms) | 346 and 279 | 208 and 199.0 | 237 to 471 | 181.0 to 678 | Blood |
| Search: window (ms) | 648 and 535 | 418 and 416 | 478 to 812 | 351 to 939 | Blood |
| First song after opening (ms) | 1787 and 1720 | 1468 and 1561 | 1362 to 1946 | 1331 to 1670 | Blood |
| Another song (ms) | 554 and 655 | 803 and 640 | 480 to 952 | 510 to 1250 | about the same |
| Pause (ms) | 18.0 and 24.0 | 17.0 and 20.0 | 18.0 to 51.0 | 16.0 to 23.0 | about the same |
| Resume (ms) | 270 and 268 | 276 and 277 | 268 to 274 | 272 to 281 | about the same |
| Next or previous track (ms) | 376 and 504 | 398 and 398 | 356 to 694 | 363 to 625 | about the same |
| Memory browsing, PSS (MiB) | 85.0 and 84.9 | 79.3 and 78.4 | 84.8 to 85.0 | 76.2 to 79.3 | Blood |
| Memory browsing, USS (MiB) | 56.4 and 56.2 | 55.2 and 54.3 | 56.1 to 56.4 | 51.6 to 55.2 | about the same |
| Memory playing, PSS (MiB) | 181.6 and 181.7 | 166.2 and 171.4 | 181.4 to 181.7 | 163.8 to 171.6 | Blood |
| Memory playing, USS (MiB) | 152.9 and 153.0 | 141.9 and 147.2 | 152.8 to 153.0 | 139.1 to 147.3 | Blood |
| Processor playing (%) | 2.50 and 2.50 | 3.30 and 3.30 | 2.30 to 2.80 | 3.10 to 3.50 | Rust |
| Processor paused (%) | 0.30 and 0.30 | 0.40 and 0.40 | 0.20 to 0.40 | 0.20 to 0.50 | about the same |
| Data: opening (MiB) | 1.19 and 1.20 | 1.20 and 1.21 | 1.19 to 1.20 | 1.20 to 1.21 | about the same |
| Data: 150 s of a song (MiB) | 13.9 and 14.0 | 13.9 and 14.0 | 13.9 to 14.0 | 13.9 to 14.0 | about the same |
| Data: a jump and 30 s more (MiB) | 6.06 and 6.09 | 6.05 and 6.07 | 6.06 to 6.09 | 6.05 to 6.07 | about the same |
| Installed size (MiB) | 22.5 and 22.5 | 14.5 and 14.5 | 22.5 to 22.5 | 14.5 to 14.5 | Blood |
| Jump lands, long run (ms) | 300 and 270 | 290 and 280 | 200 to 8340 | 190.0 to 8300 | about the same |
| Memory at minute 30, PSS (MiB) | 191.6 and 190.9 | 166.8 and 168.0 | 190.8 to 192.4 | 165.9 to 169.7 | Blood |
| Memory at minute 30, USS (MiB) | 163.0 and 162.3 | 141.6 and 143.3 | 162.3 to 163.8 | 141.2 to 145.5 | Blood |
| Highest memory in 30 minutes, PSS (MiB) | 192.4 and 191.6 | 169.7 and 171.1 | 191.6 to 192.4 | 169.7 to 171.1 | Blood |
| Growth from minute 5 to 30, PSS (MiB) | 6.90 and 5.50 | -0.80 and 0.70 | 5.50 to 6.90 | -0.80 to 0.70 | Blood |

**These numbers are for the first build. The processor row is out of date: see "Processor use, fixed" below.**

**Blood is better at:** the first song after opening, memory while playing and over 30 minutes, and installed size.

**Rust is better at:** processor use while playing, 2.5% of one core against 3.3%, so Blood uses about a third more.

**About the same:** everything else, including search, opening, pausing, skipping, jumping and data downloaded.

How to read four of them:
- **Search** says Blood in the table, but it depends on Apple's servers. Six more runs the same evening, taking turns, gave window medians of 546 and 496 ms (first build), 564 and 399 ms (fixed build), 481 and 1,675 ms (Rust).
- **Memory browsing** is a win only on PSS. Private memory (USS) differs by 1.5 MiB, under the 2 MiB floor, so most of that gap is shared system libraries.
- **Memory over 30 minutes:** minute by minute, Rust climbs from about 182 to 191 MiB and then levels off. Blood stays between 165 and 169.
- **Jumps:** in all four long runs the eighth jump took about 8 s and the last took 2 to 4 s. Every other jump landed within 0.4 s. Both programs do it (issue 15).

**Faults:** no dropouts and no failed decryptions in any run. Each short run, in both programs, had one brief dip. No long run had any.

**Processor use, fixed (2026-12-25, evening).** Percent of one core, per thread, 120 s playing and 60 s paused, the same Radiohead song.

| | Rust, two runs | Blood, first build | Blood, fixed |
|---|---|---|---|
| Playing, whole program | 2.60 and 2.61 | 3.37 | 1.70 |
| Playing, player thread | 1.74 and 1.73 | 2.48 | 1.02 |
| Playing, window thread | 0.47 and 0.47 | 0.42 | 0.23 |
| Playing, frames a second | 8.0 and 8.0 | 4.0 | 1.75 |
| Playing, wake-ups a second | 404 and 404 | 316 | 122 |
| Paused, whole program | 0.24 and 0.26 | 0.44 | 0.31 |

A full short run of the fixed build agrees: median 1.6% playing (3.3% before, Rust 2.5%) and 0.2% paused. Its pause, resume, skip and memory figures are within the earlier ranges, with no dropouts and the usual one dip. The 30-minute run was not repeated.

What changed:
- The player slept 5 ms at a time although sound is queued 1.5 s ahead. It now sleeps until something is due, and goes back to 5 ms when data runs low, in a seek, or in the last second of a song.
- Each call into the script built C strings that Blood guards with system calls. Calls now pass pointer and length.
- Script memory was cleaned every 2 s. It is now cleaned when it has grown by 512 KiB, or after 10 s.
- The window draws only when the clock, the bar by a whole pixel, or anything else on screen changes.
- The window's wait goes through Blood, which lets the pool's monitor thread sleep.

Paused, Blood is still a little above Rust in the per-thread run. At least 0.02% of that is the thread writing the status file the measurement asks for; the pool's monitor is another 0.08%.

To repeat it: `bash compare/run.sh NAME rust|blood threads`.

## Memory, second pass (2026-12-26)
About 40 of Blood's 79 MiB while browsing was the graphics stack. `pkg/paint/paint.c` now draws the window with the processor instead, and nothing graphics-related is loaded. Set before the work: at most 50 MiB browsing and 135 playing, the same looks, smooth scrolling, and no more processor use.

Real account, Radiohead, PSS in MiB, one run per column (`compare/run.sh NAME APP memory`):

| | Rust | Blood before | Blood now | Blood now, repeat |
|---|---|---|---|---|
| Browsing | 84.0 | 78.7 | 38.3 | 38.3 |
| Playing | 181.0 | 170.5 | 134.8 | 134.7 |
| Playing, without Widevine's own 79 | about 102 | about 92 | about 56 | about 56 |

"Playing" is 30 s after the first reading, or 60 s in the two older columns. At 10 s one of the new runs read 135.2.

Processor use: 1.57% playing and 0.27% paused (before: 1.70 and 0.31; Rust 2.61 and 0.26).

Fast scroll through 1,000 made-up covers, 1280x1062, one 16 s sample each:

| | Frames a second | Program, ms a frame | Longest gap |
|---|---|---|---|
| Graphics card, normal size | 40 | 2.8 | 25 ms |
| Processor, normal size | 37 | 3.6 | 26 ms |
| Graphics card, double scale | 40 | 2.7 | 25 ms |
| Processor, double scale | 36 | 5.6 | 28 ms |

**Looks:** `./b bash pkg/paint/same.sh` draws 600 random pictures with the real library and with ours. At most 0.05% of a picture's pixels may differ by more than 3 levels of 255; the worst is 0.005%. All 47 app pages were also compared in the dark theme: 43 match, and 4 differ in 6 pixels at a focus ring's corner, where two graphics drivers also disagree with each other.

**Costs:**
- The window's picture now sits in normal memory, shared with the desktop: 3.4 MiB at 1100x800, about 32 MiB for a full 4K window. The graphics card held it before, where these figures don't count it.
- Scrolling takes 1.3 to 2 times the processor time a frame.
- Lists now scroll in whole screen pixels.

**Acceptance check: passed**, 16 of 16 in two counted runs in a row (`paint-3`, `paint-4`), then the control runs. Playing 133.4 and 134.2 MiB, browsing 38.6 and 39.0, growth over 30 minutes 0.8 and 0.1, processor 1.5% playing and 0.2% paused.

**Programs (sha256):**
- Rust `bramley`: `05347b11992277973ec1a663e5eb53712be945ccb75c8058829072bfb49ec038`
- Blood `bramley`, first build: `899ec42d3c78639ba6b211093a4646f93f9769c6a6d79dde6cac48baef9bfafe`
- Blood `bramley`, fixed: `f39472be5c48222e003a0d7549ead085c4e3e885d329eed412b2b3438f13496d`
- Blood `bramley`, processor drawing: `54a1be863d639f44d796c8c3f1e3127b39b34531cacd8e4ba2e5db7adb56b7cb`
- Blood `libwgpu_native.so`: `be0d8270dd9d78e1039eeb413ee21be8a89776a752e56d6b0f57eefbbc2d749c`
