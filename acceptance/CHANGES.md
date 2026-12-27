# What differs from Rust Bramley's harness

The copies were taken from Rust Bramley at commit b1fce1b. `./acceptance/diff.sh` compares them with the originals and fails on any difference that is not in a `diff` block below. In each block `<` is the original line and `>` is the copy.

`gate.py` holds every threshold and verdict. It has three differences, each approved by Nate. These are identical: `test_harness_api.py`, `s6-shots.py`, `s9-session.py` and `check-shipped-features.sh`. They sit under `acceptance/scripts/` in the same layout, so their own idea of the root folder becomes `acceptance/` and all evidence goes to `acceptance/target/`.

## run.sh (from scripts/acceptance.sh)

1. The root is this folder, not the one above it.
2. The usage line names the new script.
3. The message about the missing reference binary says where the file is now.
4. `build.sh --check` runs before the lock is taken. It refuses when a binary's source, a tool, the CDM, the container image or a token file is missing.
5. `build.sh` replaces the three `cargo` builds. It leaves the same three names in `bin/`.
6. The driver starts with `LD_LIBRARY_PATH` set to `bin/`. It held `libwgpu_native.so` until 2026-12-26. The app no longer needs it, so the folder now holds only the programs and the setting does nothing.

```diff run.sh
3,4c3,4
< ROOT="$(cd "$(dirname "$0")/.." && pwd)"
< RUN="${1:?usage: acceptance.sh <run-name> [--llvmpipe | --controls | --soak <minutes>]}"
---
> ROOT="$(cd "$(dirname "$0")" && pwd)"
> RUN="${1:?usage: run.sh <run-name> [--llvmpipe | --controls | --soak <minutes>]}"
11c11,12
< [ -f "$REFERENCE_BIN" ] || { echo "refusing: $REFERENCE_BIN is missing; copy it from another worktree (sha256 starts 1a72eb4b2880ac5a)" >&2; exit 2; }
---
> [ -f "$REFERENCE_BIN" ] || { echo "refusing: $REFERENCE_BIN is missing; copy it from target/reference in Rust Bramley (sha256 starts 1a72eb4b2880ac5a)" >&2; exit 2; }
> "$ROOT/build.sh" --check >&2 || exit 2
22,28c23
< build() {
<   cargo build --release --quiet -p bramley "${@:2}"
<   cp target/release/bramley "$BIN/$1"
< }
< build bramley-sabotage --features gate-sabotage
< build bramley-dev --features dev
< build bramley
---
> "$ROOT/build.sh" "$BIN"
39c34
< sg render -c "python3 -I '$ROOT/scripts/acceptance/drive.py' --out '$OUT' --mode $MODE $([ "$MODE" = soak ] && echo --soak-minutes "$SOAK_MIN")"
---
> sg render -c "LD_LIBRARY_PATH='$BIN' python3 -I '$ROOT/scripts/acceptance/drive.py' --out '$OUT' --mode $MODE $([ "$MODE" = soak ] && echo --soak-minutes "$SOAK_MIN")"
```

## scripts/acceptance/drive.py

The leak check searches every committed file for library names with `git grep ... -- .`. Here `.` would mean only `acceptance/`, so most of the repo would go unchecked. `:/` means the whole repo from any folder.

The songs are Radiohead's. Nate, 2026-12-24: "only play songs from radiohead". `SONG` is over 300 s, as F4 needs. `ALBUM` is 18 tracks of one album, as before, each over 180 s. `SECOND` is from another album. The search term is the title of `SONG`. The ids come from Apple's public catalogue lookup for the US store. No run has played them yet.

The software-drawing control also sets `VK_DRIVER_FILES` to lavapipe, Mesa's software Vulkan driver. The original sets only `LIBGL_ALWAYS_SOFTWARE`, which Vulkan ignores, so the Blood app kept drawing on the GPU and the control could not fail. The path is the same on this machine and in the container. The reference program uses OpenGL and still reads the first variable.

```diff scripts/acceptance/drive.py
15,18c15,18
< SONG, SECOND = '6781024437', '6781079518'
< ALBUM = ['6781024028', '6781024424', '6781024426', '6781024428', '6781024429', '6781024431', '6781024433', '6781024434', '6781024435',
<          '6781024436', '6781024437', '6781024440', '6781024441', '6781024442', '6781024443', '6781024444', '6781024445', '6781024448']
< F8_ORDER, TERM, BAD_ID = [ALBUM[9], ALBUM[0], ALBUM[6], ALBUM[3]], 'bohemian rhapsody', '1'
---
> SONG, SECOND = '1239489062', '1109715309'
> ALBUM = ['1239489061', '1239489062', '1239489064', '1239489065', '1239489067', '1239489069', '1239489581', '1239489584', '1239489599',
>          '1239489607', '1239489609', '1239489610', '1239489762', '1239489763', '1239489765', '1239489768', '1239489769', '1239489770']
> F8_ORDER, TERM, BAD_ID = [ALBUM[9], ALBUM[0], ALBUM[6], ALBUM[3]], 'paranoid android', '1'
28c28
< ALBUM_ID, STOP_S, HOLD_S, BALLAST_TRIGGER = '6781024026', 3, 0.3, 'ballast.trigger'
---
> ALBUM_ID, STOP_S, HOLD_S, BALLAST_TRIGGER = '1239489060', 3, 0.3, 'ballast.trigger'
56c56
<     tree_hits = sum(len(git('grep', '-n', '-i', '-w', '-F', n, 'HEAD', '--', '.').splitlines()) for n in private)
---
>     tree_hits = sum(len(git('grep', '-n', '-i', '-w', '-F', n, 'HEAD', '--', ':/').splitlines()) for n in private)
793a794
>         env['VK_DRIVER_FILES'] = '/usr/share/vulkan/icd.d/lvp_icd.json'
```

## scripts/acceptance/gate.py

Nate, 2026-12-24: "yes radv is fine". The rule accepted only `radeonsi`, the OpenGL driver. The Blood app draws with Vulkan, whose driver on this GPU is RADV, so an honest name failed every check. Either name now passes. Software drawing (`llvmpipe`) and any other driver still void the run. No threshold changed.

Nate, 2026-12-26, asked whether the check may also accept Bramley's own processor drawing: "do it!". The app may now name itself exactly `Bramley (processor)`. The compositor may not. No threshold changed.

Nate, 2026-12-26, answering "May I make that one change to the jump check in Blood Bramley's acceptance script?": "yes". A jump goes to 10 s before the end of a song. If the next reading already shows the next song, the original calls the jump lost. The copy counts it when the next song starts between 1 s early and 15 s late, and records how late it was. A skipped song, a stuck song and a jump that never moved still fail. The 15 s limit is the original's. Runs `paint-1` and `paint-2` failed on this alone; of 374 recorded jumps judged both ways, one changed.

`diff.sh` holds the hash of these differences, so listing another change here does not allow it.

```diff scripts/acceptance/gate.py
172,173c172,173
<     bad = sorted({str(g) for g in renderers if 'radeonsi' not in str(g) or 'llvmpipe' in str(g).lower()})
<     return [f'{what} renderer is not radeonsi: {bad}'] if bad or not renderers else []
---
>     bad = sorted({str(g) for g in renderers if (what == 'weston' or str(g) != 'Bramley (processor)') and (not any(n in str(g) for n in ('radeonsi', 'RADV')) or 'llvmpipe' in str(g).lower())})
>     return [f'{what} renderer is not radeonsi, RADV or Bramley (processor): {bad}'] if bad or not renderers else []
383c383,385
<             return None
---
>             left = prior[-1]['duration'] - target
>             early = r['t'] - seek
>             return round(max(0.0, early - left), 2) if left - 1 <= early <= left + LANDING_MAX_S else None
```

## scripts/acceptance/mutants.py

The first mutant follows the new line. Five are new: refusing RADV, accepting any driver, refusing our own drawing, accepting it beside another name, and accepting it as the compositor.

Two jump mutants follow the new lines, and seven are new: each edge of the time the next song may start in, and what is recorded.

```diff scripts/acceptance/mutants.py
8c8,13
<     ('llvmpipe alongside radeonsi', "'radeonsi' not in str(g) or 'llvmpipe' in str(g).lower()", "'radeonsi' not in str(g)"),
---
>     ('llvmpipe alongside radeonsi', "('radeonsi', 'RADV')) or 'llvmpipe' in str(g).lower()", "('radeonsi', 'RADV'))"),
>     ('RADV refused', "('radeonsi', 'RADV')", "('radeonsi',)"),
>     ('any other driver accepted', "not any(n in str(g) for n in ('radeonsi', 'RADV'))", "False"),
>     ('our own drawing refused', "str(g) != 'Bramley (processor)'", "True"),
>     ('our own drawing beside another', "str(g) != 'Bramley (processor)'", "'Bramley (processor)' not in str(g)"),
>     ('our own drawing as the compositor', "what == 'weston' or str(g)", "str(g)"),
163,164c168,176
<     ('seek landing across an item change', "        if r.get('itemId') != item:\n            return None\n", ""),
<     ('seek landing resumes after an item change', "        if r.get('itemId') != item:\n            return None\n", "        if r.get('itemId') != item:\n            continue\n"),
---
>     ('seek landing across an item change', "        if r.get('itemId') != item:\n            left = prior[-1]['duration'] - target\n            early = r['t'] - seek\n            return round(max(0.0, early - left), 2) if left - 1 <= early <= left + LANDING_MAX_S else None\n", ""),
>     ('seek landing resumes after an item change', "        if r.get('itemId') != item:\n            left = prior[-1]['duration'] - target\n            early = r['t'] - seek\n            return round(max(0.0, early - left), 2) if left - 1 <= early <= left + LANDING_MAX_S else None\n", "        if r.get('itemId') != item:\n            continue\n"),
>     ('a jump into the next song never lands', "if left - 1 <= early <= left + LANDING_MAX_S else None", "if False else None"),
>     ('a skipped song counts as a landed jump', "left - 1 <= early", "0 <= early"),
>     ('a next song a second early is refused', "left - 1 <= early", "left - 1 < early"),
>     ('a next song long after the end counts', "early <= left + LANDING_MAX_S", "True"),
>     ('a next song at the landing limit is refused', "early <= left + LANDING_MAX_S", "early < left + LANDING_MAX_S"),
>     ('a late next song reads as on time', "round(max(0.0, early - left), 2)", "0.0"),
>     ('an early next song reads as less than nothing', "max(0.0, early - left)", "(early - left)"),
```

## scripts/acceptance/test_gate.py

New cases: complete evidence passes with RADV and with our own drawing; either beside `llvmpipe` is void; so is a compositor that claims our drawing. For jumps: the next song on time counts; a skipped song, a stuck song and a jump that never moved do not.

```diff scripts/acceptance/test_gate.py
8c8
< RADEONSI, LLVMPIPE, SINK, SONG = 'AMD Radeon RX 5700 XT (radeonsi, navi10)', 'llvmpipe (LLVM 21.1.8, 256 bits)', 'null-1', '6781024437'
---
> RADEONSI, RADV, OURS, LLVMPIPE, SINK, SONG = 'AMD Radeon RX 5700 XT (radeonsi, navi10)', 'AMD Radeon RX 5700 XT (RADV NAVI10)', 'Bramley (processor)', 'llvmpipe (LLVM 21.1.8, 256 bits)', 'null-1', '6781024437'
217a218,220
>     ('weston claims our own drawing', weston_says(f'GL renderer: {OURS}'), 'R2', 'VOID', 'weston renderer'),
>     ('app renderer llvmpipe beside our own drawing', every('shipped', 'glRenderer', f'{OURS} {LLVMPIPE}'), 'R1', 'VOID', 'shipped renderer'),
>     ('app renderer llvmpipe beside RADV', every('shipped', 'glRenderer', f'{RADV} {LLVMPIPE}'), 'R1', 'VOID', 'shipped renderer'),
508a512,521
>     def test_complete_evidence_passes_when_the_app_draws_with_radv(self):
>         write_valid(SCRATCH, RADV)
>         v = gate.verdict(SCRATCH)
>         self.assertEqual(({n: c['verdict'] for n, c in v['checks'].items() if c['verdict'] != 'PASS'}, v['gate']), ({}, 'PASS'))
> 
>     def test_complete_evidence_passes_when_the_app_draws_with_the_processor(self):
>         write_valid(SCRATCH, OURS)
>         v = gate.verdict(SCRATCH)
>         self.assertEqual(({n: c['verdict'] for n, c in v['checks'].items() if c['verdict'] != 'PASS'}, v['gate']), ({}, 'PASS'))
> 
1126,1127c1139,1156
<     def test_a_sample_on_another_item_is_not_a_landing(self):
<         self.assertIsNone(self.landing(194.0, item='b'))
---
>     def test_the_next_song_starting_when_the_old_one_should_end_is_a_landing(self):
>         self.assertEqual(self.landing(190.1, t=1010.05, item='b'), 0.05)
>         self.assertEqual(self.landing(0.0, t=1009.0, item='b'), 0.0)
>         self.assertEqual(self.landing(2.0, t=1012.5, item='b'), 2.5)
>         self.assertEqual(self.landing(0.0, t=1025.0, item='b'), 15.0)
> 
>     def test_a_skipped_song_is_not_a_landing(self):
>         for t in (1000.5, 1005.0, 1008.99):
>             self.assertIsNone(self.landing(0.0, t=t, item='b'))
> 
>     def test_a_jump_that_never_moved_is_not_a_landing_when_the_song_ends_by_itself(self):
>         rows = [sample(1000.0 + n, 'a', 70.0 + n, 200.0) for n in range(0, 130, 10)] + [sample(1130.0, 'b', 0.0, 200.0)]
>         self.assertIsNone(gate.seek_landing(rows, 1000.0))
>         self.assertIsNone(self.landing(0.0, t=1025.01, item='b'))
> 
>     def test_a_stuck_song_is_not_a_landing(self):
>         rows = [sample(1000.0 + n, 'a', 190.0, 200.0) for n in range(0, 60, 10)]
>         self.assertIsNone(gate.seek_landing(rows, 1000.0))
1141c1170
<     RECORDED = '/home/norm/projects/Personal/bramley-wt-v012/target/acceptance/v012-counted-1/r3.json'
---
>     RECORDED = os.environ.get('BRAMLEY_RECORDED_R3', '')
```

## scripts/app/covers-session.py

The same song as `SONG` above.

```diff scripts/app/covers-session.py
4c4
< SONG = '6781024437'
---
> SONG = '1239489062'
```

## scripts/acceptance/leak-allowlist.sha256

This list holds the names the leak check may find in the repo. The new search term and the artist's name are added, because this repo names both. The old search term stays, because this file still quotes it.

```diff scripts/acceptance/leak-allowlist.sha256
2a3,4
> cbb7ac34d6a46e24982be781e65c0c9aa48b2b01062c5229ab2a67a186210c19 catalog-constant
> 3f3371c759cd4d39b5d9ac571fdde1007568391d621b0f799fde70f0f245a6e1 catalog-constant
```

## New files

- `build.sh`: checks that a run can start (`--check`), or builds the three binaries in the container and copies the library beside them.
- `diff.sh`: compares the copies with the originals.
- `test.sh`: runs the harness's own tests, with the mutants split across cores. Takes another copy's root as an argument.
- `shard.py`: runs one share of `mutants.py`'s list, plus its no-op control.
- `.gitignore`: ignores `target/` and Python caches.
- `CHANGES.md`: this file.
- `HOOKS.md`: what the harness needs from the binaries.
