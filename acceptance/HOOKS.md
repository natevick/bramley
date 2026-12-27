# What the harness needs from the binaries

Checked against `work/shell` at 5c724f9 plus the dev and sabotage hooks. `drive`, `gate` and `cs` are `drive.py`, `gate.py` and `covers-session.py` under `acceptance/scripts/`.

The last column says whether today's programs have it, and what showed it:

- **live**: `pkg/apps/bramley/live.sh MODE` in the container, on the built programs. The mode is named. `hooks` passes the flags as `drive.py` does, with `live/front.py` standing in for Apple's addresses.
- **test** or **proved**: a test on fake services. See the end.
- **reading**: from the code only.

No row has been checked against Apple. That needs a live run.

**Binaries.** `build.sh` builds three programs, and all three are the whole app. Each `main` provides the machine and calls `bramley.program`. The service `bramley.Extra` is what differs: it is asked once per pass of the app loop, and in the shipped app it does nothing.

| Name in `bin/` | Built from | What it is |
|---|---|---|
| `bramley` | `bramley.main` | The shipped app. |
| `bramley-dev` | `bramley_dev.main` | The shipped app plus D1 to D8, and our own flags for the fake server and made-up pictures. |
| `bramley-sabotage` | `bramley_sabotage.main` | The shipped app plus G1 to G5. |

| Binary | Hooks | Yes | Part | No |
|---|---|---|---|---|
| Shipped (dev and sabotage need these too) | 58 | 58 | 0 | 0 |
| Dev only | 8 | 8 | 0 | 0 |
| Sabotage only | 5 | 5 | 0 | 0 |

## Shipped: starting and stopping

| # | Hook, exactly | Used by | Has it |
|---|---|---|---|
| S1 | The text `bramley-linked:engine` in the binary, findable with `strings`. Without it no check runs. | every check: check-shipped-features.sh:11, gate:197 | **Yes**, live `hooks`. A C constant in pkg/apps/bramley/c/shell.c. It needs `retain` as well as `used`, or the linker drops it. |
| S2 | No text starting `bramley-unshipped-feature:` anywhere in the binary. | every check: check-shipped-features.sh:12, gate:197 | **Yes**, live `hooks`: `check-shipped-features.sh` exits 0 on `bramley` and 1 on the other two. |
| S3 | `--status PATH`: write the status file there. Works together with any dev flag. | every check except R4 and R5: drive:152 | **Yes**, live, every mode. |
| S4 | No arguments: open the window, take the instance slot, answer commands. | R4, R5: drive:152, 499 | **Yes**, live `out`. |
| S5 | The whole app is one process with no children. | R1, R2, R3, R4, R5: gate:323, 416, 715 | **Yes**, live `hooks`: no child process while playing, for all three programs. Only the sign-in page starts another program. |
| S6 | Exit within 15 s of SIGTERM. | every session: drive:196 | **Yes**, live: a clean exit in under 3 s, while playing (`play`) and with a request stuck (`out`). |
| S7 | Built in the container, runs on this machine with nothing added. | every check: build.sh | **Yes.** `build.sh FOLDER` runs `ldd` here on all three and refuses anything else. |
| S8 | A PulseAudio stream whose `application.process.id` is the app's pid. | the audio guard and every play check: cs:57 | **Yes**, live `hooks`. |

## Shipped: environment

| # | Hook, exactly | Used by | Has it |
|---|---|---|---|
| S9 | `BRAMLEY_CONFIG_DIR`: the config folder. | every session: cs:30 | **Yes.** pkg/app/tokens.blood:9 |
| S10 | Files `developer-token` and `music-user-token` in it, one token each. | every signed-in session: cs:33 | **Yes.** pkg/desk/devtoken.blood:151, credentials.blood:67 |
| S11 | `BRAMLEY_KEYRING_SERVICE`: keyring items carry `service` = this. The harness deletes by that attribute. | every session: cs:30, 38; drive:966 | **Yes.** pkg/desk/credentials.blood:33, keyring.blood:210 |
| S12 | `XDG_CACHE_HOME`: caches in `bramley/art` and `bramley/api` below it. The harness empties both before each launch. | every session: drive:138 | **Yes.** pkg/api/store.blood:31, pkg/core/office.blood:119 |
| S13 | `XDG_STATE_HOME`: where the Omarchy theme is looked up. | every session: cs:22 | **Yes.** pkg/apps/bramley/theme.blood:192 |
| S14 | `XDG_RUNTIME_DIR`: a private folder per session. The instance slot goes there. | every session: drive:789 | **Yes.** pkg/desk/instance.blood:247 |
| S15 | `DBUS_SESSION_BUS_ADDRESS` finds the keyring, because S14 no longer points at the real bus. | every session: drive:789 | **Yes.** pkg/desk/keyring.blood:216 |
| S16 | `WAYLAND_DISPLAY` as an absolute path, with `DISPLAY` unset. | every session: drive:789, 791 | **Yes**, live `hooks`. |
| S17 | `PULSE_SERVER` as an absolute `unix:` path. | every play check: drive:789 | **Yes**, live `hooks`. |
| S18 | `PULSE_SINK`: read it and pass it as the output device, so the stream is pinned to that sink. A sink that does not exist gives the banner in S36. | the `noStream` control and the guard: drive:543, 789, 863 | **Yes**, live `play`: the stream is pinned to the named sink, the server refuses to move it, and a missing sink gives S36. |
| S19 | `LIBGL_ALWAYS_SOFTWARE=1`: draw with llvmpipe and say so in S35. | the llvmpipe control: drive:793, gate:886 | **No longer applies.** The app loads no graphics driver, so nothing can force `llvmpipe` on it, and `run.sh NAME --llvmpipe` can only fail. The unit tests still prove that `llvmpipe` voids a run. |

## Shipped: commands

Each is `bramley WORDS...`. It sends one line to the running app and prints one line of JSON, the reply. Exit 0 is done, 1 failed, 2 bad usage, 3 not running, 5 refused. A reply carries the status keys below, plus `error` or `refused` when it was not done.

| # | Hook, exactly | Used by | Has it |
|---|---|---|---|
| S20 | `now`: the full status. Exit 3 when no app is running, in a fresh `XDG_RUNTIME_DIR`. | every session: drive:148, 227 | **Yes** (proved, below) |
| S21 | `play ID` | F4, F5, F6, F8, F10, R1, R3: drive:281, 332, 390, 670 | **Yes.** pkg/desk/cli.blood:140 |
| S22 | `play` resumes | F5: drive:329 | **Yes.** cli.blood:127 |
| S23 | `pause` | F5, R5: drive:329, 504 | **Yes.** cli.blood:128 |
| S24 | `seek SECONDS`, decimals allowed | F5, F6, F8, R3: drive:329, 367, 418, 455 | **Yes.** cli.blood:141 |
| S25 | `next`, `prev` | F5, the cut control: drive:329, 381 | **Yes.** cli.blood:130, 131 |
| S26 | `queue add ID` | F5, F6, F8, R3: drive:337, 392, 449 | **Yes.** cli.blood:119 |
| S27 | `search WORDS...`: reply `{"results":{"songs":{"items":[...]}}}`, and the window opens Search with the same term | F3, F10: drive:636, 702 | **Yes** (proved, below) |
| S28 | `open home`, `open playlist:ID` | F7, F10: drive:679, 712 | **Yes.** cli.blood:144, 187 |
| S29 | `scroll end` | F7: drive:679 | **Yes.** cli.blood:148 |
| S30 | `play ID` while signed out exits 5 and starts nothing. | F2: drive:573, gate:625 | **Yes.** Test `play is refused while signed out and starts no player`. |
| S31 | `mcp`: MCP over stdin and stdout, until stdin closes. | F7, F9: drive:581 | **Yes**, live `out`. |
| S32 | `tools/list` returns exactly the 14 names in gate:21. | F9: gate:645 | **Yes** (proved, below) |
| S33 | Tool results in `structuredContent`: `search` has `songs[].id`, `library_playlists` has `total`; `play` and `pause` have `isError` false or absent. | F7, F9: drive:612, 620, 662 | **Yes.** `pkg/mcp/drive.py` matches 255 replies recorded from Rust. |

## Shipped: the status

One JSON object, both in the file from S3 and in the reply to `now`. The file is replaced in one step, never half-written, at least once a second and at once on a change. It never holds `title`, `artist`, `queue`, `queuePosition` or `queueLength`. All in pkg/core/status.blood unless it says otherwise.

| # | Key and shape | Used by | Has it |
|---|---|---|---|
| S34 | `framesPainted`: whole number of frames drawn, above 0 after the first is on screen | F1 and the start of almost every session: drive:300, 512, 561, 655, 775 | **Yes**, live, every mode. |
| S35 | `glRenderer`: string naming the renderer. It must contain `radeonsi` or `RADV`, or be exactly `Bramley (processor)`; never `llvmpipe`. | every check, else VOID: drive:193, gate:171 | **Yes**, live `out` and `hooks`: `Bramley (processor)`, whatever driver is forced. |
| S36 | `banner`: null, `SignInNeeded`, or `Error("...")`. The text must contain `developer token was rejected` for a bad token and `the audio output could not be opened` for a missing sink. | F2, F10, R1, R3, controls: gate:317, 623, 832, 835, 836 | **Yes**, live `hooks` for the bad token, `play` for the missing sink. |
| S37 | `pid`: number | R1, R2, R3, F10: gate:227, 294, 416 | **Yes** (proved) |
| S38 | `state`: `Stopped`, `Loading`, `Playing`, `Paused` | every play check: gate:317, 717 | **Yes** (proved) |
| S39 | `position`, `duration`: seconds, or null | F4, F5, F6, R1, R3: gate:304, 566, 594 | **Yes** (proved) |
| S40 | `itemId`: the catalog id asked for, or null | F4, F5, F6, F8, R3: drive:282, 376, 412 | **Yes** (proved) |
| S41 | `engineStarted`: false until the first play | F2, R2: drive:574, gate:298 | **Yes** (proved) |
| S42 | `seq`, `applied`, `engine`: numbers. A reply's `seq` is the command's own; `applied` reaches it when it took effect. | F4, F5, F6, F9: drive:246 | **Yes** (proved) |
| S43 | `texturesUploaded`: Home covers uploaded to the GPU; reaches 50 | R1, R2, R3, F10: gate:321, 420; drive:715 | **Yes**, live `hooks` and `home`: counts the covers held on the GPU, and reaches 50. |
| S44 | `coversFailed`: number | session start: drive:300, 512 | **Yes** (proved) |
| S45 | `decodedBytesKept`: bytes of cover pixels kept in memory after upload | ballast: gate:785 | **Yes** (proved) |
| S46 | `decryptedMs` | F4, F9: gate:559 | **Yes** (proved) |
| S47 | `sentMs` | F6: gate:605 | **Yes** (proved) |
| S48 | `skippedMs` | F4, F6, F9: gate:561, 605 | **Yes** (proved) |
| S49 | `decryptFails` | F4, F9: gate:563 | **Yes** (proved) |
| S50 | `drainsAcked`, `drainTimeouts` | F6: gate:604 | **Yes** (proved) |
| S51 | `readinessDips` | R3: gate:429 | **Yes** (proved) |
| S52 | `outputUnderflows` | R3 and the stall control: gate:424, 845 | **Yes** (proved) |
| S53 | `queueLength`, in the `now` reply only | F5, F6, F8: drive:338, 393. It is read from the file, where it is missing in Rust too, so those waits run out and go on. | **Yes** (proved) |
| S54 | `route`: `Home`, `Search`, `Playlist` | F1, F3, F7: gate:619, drive:639, 681 | **Yes** (proved for `Home`) |
| S55 | `search`: `{"state":"results"\|"error"\|...,"results":N,"seq":N}`; `seq` rises with each search | F3, F10: drive:634, 638, 703 | **Yes** (proved) |
| S56 | `library.playlists`: `{"loaded":N,"pages":N}` | F1: drive:562, 655 | **Yes** (proved) |
| S57 | `library.tracks`: `{"loaded":N,"total":N,"pages":N}`, `library.shownTo`, `library.artTextures` | F7: drive:680, 684 | **Yes** (proved). `shownTo` moves only when the window calls `Library.drew`. |
| S58 | `shuffleMode`, `repeatMode`: `off` at the start | every session: gate:23, 236 | **Yes** (proved) |

## Dev only

| # | Hook, exactly | Used by | Has it |
|---|---|---|---|
| D1 | The text `bramley-unshipped-feature:app/dev` in the binary | keeps dev code out of a release: check-shipped-features.sh:12 | **Yes**, live `hooks`. pkg/apps/bramley_dev/c/marker.c |
| D2 | `--screenshot PATH`: save the window as a PNG, then exit by itself. The harness waits 120 s. | screenshots: drive:758, 763 | **Yes**, live `hooks`: a 1100 by 800 PNG and exit 0. It is the frame the window really showed, copied just before it goes to the screen (pkg/apps/bramley_dev/c/snap.c), because the toolkit saves only offscreen pictures. So it can show no cover the window did not: with the storefront check refused it has none. |
| D3 | `--after SECONDS`: when to take it, counted since launch | screenshots: drive:751, 752 | **Yes**, live `hooks`: 10 s and 50 s, each within 0.3 s. |
| D4 | `--route search` and `--route playlist:ID`: open there | screenshots: drive:751, 752 | **Yes**, live `hooks`. pkg/apps/bramley_dev/flags.blood |
| D5 | `--search WORDS`: search once signed in | screenshots: drive:751 | **Yes**, live `hooks`. |
| D6 | `--scroll-end SECONDS`: scroll the list to its end after that long | screenshots: drive:752 | **Yes**, live `hooks`: row 15 before 6 s, row 250 of 250 after. |
| D7 | `--developer-token-url URL`: fetch the developer token from there | the bad-token control: drive:830 | **Yes**, live `hooks`. |
| D8 | That URL is `http://127.0.0.1:PORT/developer-token.json`, so this build alone must allow plain http to this machine | the bad-token control: drive:830 | **Yes**, live `hooks`. Any other plain http address is refused at the start, with exit 64. The fetch opens its own connection to 127.0.0.1 and follows no redirect, so libcurl stays https-only. The player thread does too: before it starts, the token is put in the cache it reads. |

Nothing may let these into the shipped app. The shipped program refuses each flag by name, and holds none of their text.

## Sabotage only

| # | Hook, exactly | Used by | Has it |
|---|---|---|---|
| G1 | The text `bramley-unshipped-feature:app/gate-sabotage` in the binary, **and** S1's text. The check must exit 1. Without S1 it exits 2 and the control fails. | ballast and leak controls: gate:795, 827 | **Yes**, live `hooks`. pkg/apps/bramley_sabotage/c/weight.c |
| G2 | `BRAMLEY_GATE_BALLAST_FILE=PATH`: when that file appears, read a whole number of MiB from it, allocate that much once, write to every 4 KiB page and keep it. Look on every pass of the app loop. | the ballast control: drive:492, 884 | **Yes**, live `hooks`. While the file is missing the window also wakes once a second to look. |
| G3 | Status key `ballastMiB`: 0 before, then the MiB touched, within 30 s. Private memory must rise by the same amount, give or take 3 MiB. | the ballast control: drive:495, gate:791, 796 | **Yes**, live `hooks`: 60 MiB asked, private memory up by 60, reported within 1 s. |
| G4 | `BRAMLEY_GATE_LEAK_MIB=3`: each time `itemId` changes to another song, the first included, allocate 3 MiB, touch it and keep it | the leak control: drive:864, gate:841 | **Yes**, live `hooks`: 3, 6 and 9 MiB held after three songs, and no more after a pause. |
| G5 | Neither variable set: behave exactly like the shipped app | the ballast launch's first minute: gate:789, 803 | **Yes**, live `hooks`. The only difference is the key `ballastMiB`, always 0. Rust's has it too. |

The Rust versions are in `crates/app/src/main.rs:43-117`.

## How the "Yes" answers marked proved were proved

1. **Status keys.** At 59b8c86, before the join, a scratch test in `pkg/core` started the real app loop on fake services, played a song and read both the socket reply and the file. Every key marked proved was in both, except `queueLength`, which is only in the reply. `framesPainted`, `glRenderer` and `ballastMiB` were in neither: the window adds the first two, the sabotage program the third. `title` was in the reply and not in the file.
2. **Commands.** `build/bramley-mcp` was run with each command the harness sends and no app running: exit 3 every time, and exit 2 for a word it does not know. The scratch test sent `search paper lanterns` and got `results.songs.items`.
3. **MCP.** The harness's own handshake was sent to `bramley-mcp mcp`. It listed the same 14 tools as `gate.TOOLS` and exited 0 when stdin closed.

The rest of the "Yes" answers rest on the named test or on reading the code.
