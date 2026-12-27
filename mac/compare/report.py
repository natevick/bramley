import json, os, statistics, sys

ORDER = {'short': [('short-1', 'rust'), ('short-2', 'blood'), ('short-3', 'blood'), ('short-4', 'rust')],
         'soak': [('soak-1', 'blood'), ('soak-2', 'rust'), ('soak-3', 'rust'), ('soak-4', 'blood')]}
LOCAL, NET, MEMORY = (10, 0.05), (10, 0.10), (5, 0.05)


def load(run, name):
    try:
        with open(os.path.join(run, name)) as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


def column(name, key):
    return lambda run: [r.get(key) for r in load(run, name) or []]


def rounds(*keys):
    return lambda run: [r.get(k) for r in (load(run, 'main.json') or {}).get('rounds', []) for k in keys]


def main_list(key):
    return lambda run: (load(run, 'main.json') or {}).get(key) or []


def processor(state):
    return lambda run: ((load(run, 'main.json') or {}).get('cpu') or {}).get(state, {}).get('percent') or []


def minute(lo, hi):
    return lambda run: [s['footprint'] for s in (load(run, 'soak.json') or {}).get('samples', []) if lo <= s['m'] < hi]


def growth(run):
    early, late = minute(5, 6)(run), minute(29, 30.01)(run)
    return [round(statistics.median(late) - statistics.median(early), 2)] if early and late else []


def highest(run):
    top = (load(run, 'soak.json') or {}).get('footprintMax')
    return [] if top is None else [top]


SHORT = [('Open: first picture (ms)', LOCAL, 10, column('open.json', 'frameMs')),
         ('Open: 50 covers shown (ms)', NET, 10, column('open.json', 'coversMs')),
         ('Open: processor time (s)', (0.05, 0), 10, column('open.json', 'cpuS')),
         ('Search: terminal (ms)', NET, 5, column('search.json', 'wallMs')),
         ('Search: window (ms)', NET, 5, column('search.json', 'uiMs')),
         ('First song after opening (ms)', NET, 5, column('song.json', 'audioMs')),
         ('Another song (ms)', NET, 5, rounds('anotherMs')),
         ('Pause (ms)', LOCAL, 5, rounds('pauseMs')),
         ('Resume (ms)', LOCAL, 5, rounds('resumeMs')),
         ('Next or previous track (ms)', NET, 10, rounds('nextMs', 'prevMs')),
         ('Memory browsing (MB)', MEMORY, 20, main_list('browsing')),
         ('Memory playing (MB)', MEMORY, 60, main_list('playing')),
         ('Processor playing (%)', (0.2, 0), 30, processor('Playing')),
         ('Processor paused (%)', (0.2, 0), 30, processor('Paused')),
         ('App size (MB)', (0, 0.05), 1, lambda run: [round((load(run, 'about.json') or {}).get('bytes', 0) / 1e6, 2)])]
SOAK = [('Jump lands, long run (ms)', NET, 7, lambda run: (load(run, 'soak.json') or {}).get('jumps') or []),
        ('Memory at minute 30 (MB)', MEMORY, 5, minute(29, 30.01)),
        ('Memory growth, minute 5 to 30 (MB)', (5, 0), 1, growth),
        ('Highest memory in 30 minutes (MB)', MEMORY, 1, highest)]


def problems(run, app, kind):
    about, watch, errors, found = load(run, 'about.json'), load(run, 'watch.json'), load(run, 'errors.json'), []
    if not about:
        return ['not run']
    if about.get('app') != app or about.get('kind') != kind:
        found.append(f"holds {about.get('app')} {about.get('kind')}")
    if errors != {}:
        found.append(f'errors: {errors}')
    if 'AC Power' not in about.get('power', ''):
        found.append('on battery')
    if not watch or not watch.get('polls'):
        found.append('nobody watched the sound')
    else:
        found += [why for key, why in (('loud', 'not muted'), ('touched', 'someone used the Mac'), ('locked', 'screen locked'), ('battery', 'unplugged')) if watch.get(key) != 0]
        if watch.get('mutedAfter') != about.get('wasMuted'):
            found.append('mute setting not put back')
    for name, _, want, get in SHORT if kind == 'short' else SOAK:
        got = get(run)
        if len(got) < want or any(x is None for x in got):
            found.append(f'{name}: {sum(x is not None for x in got)} of {want} repeats')
    if kind == 'short':
        cpu = (load(run, 'main.json') or {}).get('cpu') or {}
        if any((cpu.get(s) or {}).get('state') != s for s in ('Playing', 'Paused')):
            found.append('processor measured in the wrong state')
    else:
        samples = (load(run, 'soak.json') or {}).get('samples') or []
        if not samples or samples[-1]['m'] < 30 or any(s['state'] != 'Playing' for s in samples) or len({s['pid'] for s in samples}) != 1:
            found.append('did not play for 30 minutes in one process')
    return found


def judge(rust, blood, floor):
    a, b = statistics.mean(rust), statistics.mean(blood)
    if (max(rust) < min(blood) or max(blood) < min(rust)) and abs(a - b) >= max(floor[0], floor[1] * min(a, b)):
        return 'Blood' if b < a else 'Rust'
    return 'about the same'


def report(root):
    bad, table = False, []
    for kind, measures in (('short', SHORT), ('soak', SOAK)):
        runs = [(os.path.join(root, name), app) for name, app in ORDER[kind]]
        for run, app in runs:
            why = problems(run, app, kind)
            print(f"{os.path.basename(run)} {app}: {'VOID ' + '; '.join(why) if why else 'ok'}")
            bad |= bool(why)
        for app in ('rust', 'blood'):
            if len({(load(r, 'about.json') or {}).get('sha256') for r, x in runs if x == app}) != 1:
                bad = True
                print(f'{app} changed between runs')
        if len({(load(r, 'about.json') or {}).get('macos') for r, _ in runs}) != 1:
            bad = True
            print('macOS changed between runs')
        if bad:
            continue
        for name, floor, _, get in measures:
            med = {app: [statistics.median(get(r)) for r, x in runs if x == app] for app in ('rust', 'blood')}
            every = {app: [v for r, x in runs if x == app for v in get(r)] for app in ('rust', 'blood')}
            table.append((name, med, every, judge(med['rust'], med['blood'], floor)))
    if bad:
        print('NO RESULT: fix the voided runs first')
        return 1
    show = lambda x: f'{x:.0f}' if abs(x) >= 200 else f'{x:.1f}' if abs(x) >= 10 else f'{x:.2f}'
    print('| Measure | Rust, two runs | Blood, two runs | Rust range | Blood range | Better |\n|---|---|---|---|---|---|')
    for name, med, every, who in table:
        cells = [' and '.join(map(show, med[a])) for a in ('rust', 'blood')] + [f'{show(min(every[a]))} to {show(max(every[a]))}' for a in ('rust', 'blood')]
        print('|', ' | '.join([name, *cells, who]), '|')
    return 0


if __name__ == '__main__':
    sys.exit(report(os.path.expanduser(sys.argv[1])))
