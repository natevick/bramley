import json, os, statistics, sys

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(REPO, 'acceptance', 'scripts', 'acceptance'))
import gate

ROOT = os.path.join(REPO, 'acceptance', 'target', 'compare')
ORDER = {'short': [('short1', 'rust'), ('short2', 'blood'), ('short3', 'blood'), ('short4', 'rust')],
         'soak': [('soak1', 'blood'), ('soak2', 'rust'), ('soak3', 'rust'), ('soak4', 'blood')]}
MIB = 1048576
TIME, NET, MEM, CPU, OPEN_CPU, BYTES = (10, .05), (10, .10), (2, 0), (.2, 0), (.05, 0), (0, .05)


def rows(run, name):
    return gate.load(run, name) or {}


def pss(samples, key='pss'):
    return [r.get(key) for r in samples]


def minute(samples, lo, hi, key='pss'):
    return [r.get(key) for r in samples if lo <= r['m'] < hi]


def landings(run):
    ev = rows(run, 'soak.r3.json')
    return [gate.seek_landing(ev.get('samples') or [], t) for t in (ev.get('seekTimes') or [])[::2]]


def data(run, a, b):
    ev = rows(run, 'data.json')
    return [(ev[b]['down'] - ev[a]['down']) / MIB] if ev.get(b) and ev.get(a) else [None]


def f5(run, *keys):
    return [r.get(c, {}).get(k) for r in rows(run, 'f5.json').get('rounds', []) for c, k in keys]


def soak(run):
    return rows(run, 'soak.r3.json').get('samples') or []


SHORT = [
    ('Open: first picture (ms)', TIME, 10, lambda r: [x['frameMs'] for x in rows(r, 'open.json') or []]),
    ('Open: 50 covers shown (ms)', NET, 10, lambda r: [x['coversMs'] for x in rows(r, 'open.json') or []]),
    ('Open: processor time (s)', OPEN_CPU, 10, lambda r: [x['cpuS'] for x in rows(r, 'open.json') or []]),
    ('Search: terminal (ms)', NET, 5, lambda r: [x['wallMs'] if x['exit'] == 0 and x['songs'] else None for x in rows(r, 'f3.json').get('reps', [])]),
    ('Search: window (ms)', NET, 5, lambda r: [x['uiMs'] for x in rows(r, 'f3.json').get('reps', [])]),
    ('First song after opening (ms)', NET, 5, lambda r: [x['audioMs'] for x in rows(r, 'f4.json').get('reps', [])]),
    ('Another song (ms)', NET, 5, lambda r: [x['audioMs'] for x in rows(r, 'f4warm.json').get('reps', [])]),
    ('Pause (ms)', TIME, 5, lambda r: f5(r, ('pause', 'effectMs'))),
    ('Resume (ms)', TIME, 5, lambda r: f5(r, ('resume', 'effectMs'))),
    ('Next or previous track (ms)', NET, 10, lambda r: f5(r, ('next', 'advancingMs'), ('prev', 'advancingMs'))),
    ('Memory browsing, PSS (MiB)', MEM, 20, lambda r: pss(rows(r, 'shipped.r2.json').get('samples', []))),
    ('Memory browsing, USS (MiB)', MEM, 20, lambda r: pss(rows(r, 'shipped.r2.json').get('samples', []), 'uss')),
    ('Memory playing, PSS (MiB)', MEM, 60, lambda r: pss(rows(r, 'shipped.r1.json').get('samples', []))),
    ('Memory playing, USS (MiB)', MEM, 60, lambda r: pss(rows(r, 'shipped.r1.json').get('samples', []), 'uss')),
    ('Processor playing (%)', CPU, 30, lambda r: rows(r, 'r4.json').get('cpu', [])),
    ('Processor paused (%)', CPU, 30, lambda r: rows(r, 'r5.json').get('cpu', [])),
    ('Data: opening (MiB)', BYTES, 1, lambda r: data(r, 'start', 'opened')),
    ('Data: 150 s of a song (MiB)', BYTES, 1, lambda r: data(r, 'opened', 'played')),
    ('Data: a jump and 30 s more (MiB)', BYTES, 1, lambda r: data(r, 'played', 'moved')),
    ('Installed size (MiB)', BYTES, 1, lambda r: [sum(rows(r, 'about.json').get('size', {'': 0}).values()) / MIB]),
]
SOAK = [
    ('Jump lands, long run (ms)', NET, 11, lambda r: [x if x is None else x * 1000 for x in landings(r)]),
    ('Memory at minute 30, PSS (MiB)', MEM, 5, lambda r: minute(soak(r), 29, 30.01)),
    ('Memory at minute 30, USS (MiB)', MEM, 5, lambda r: minute(soak(r), 29, 30.01, 'uss')),
    ('Highest memory in 30 minutes, PSS (MiB)', MEM, 1, lambda r: [max(pss(soak(r)), default=None)]),
    ('Growth from minute 5 to 30, PSS (MiB)', MEM, 1, lambda r: [gate.growth(soak(r), 5, 30).get('pss')]),
]


def problems(run, kind):
    found = []
    if not os.path.isdir(run):
        return ['not run']
    if gate.load(run, 'errors.json') != {}:
        found.append(f"errors: {gate.load(run, 'errors.json')}")
    shared = rows(run, 'cotenants.json')
    if not shared.get('polls') or shared.get('seen'):
        found.append('another graphics program, or no check for one')
    sess = rows(run, 'session.verdict.json')
    if not sess.get('sinkGone') or not sess.get('defaultAtStart') or sess.get('defaultAtStart') != sess.get('defaultAtEnd') or 'defaultRestored' in sess:
        found.append('default output changed, or the silent one was left behind')
    guards = [f for f in os.listdir(run) if f.endswith('.guard.json')]
    if not guards or any(rows(run, f).get('killed') or not rows(run, f).get('polls') for f in guards):
        found.append('sound guard fired or never ran')
    real = rows(run, 'realstate.json')
    if not real or real.get('before') != real.get('after'):
        found.append('real settings changed')
    if not gate.pacing(run)['ok']:
        found.append('too many licence requests')
    if any('llvmpipe' in str(x) or not x for x in renderers(run, kind)) or not renderers(run, kind):
        found.append('software drawing, or renderer unknown')
    for name, _, want, get in SHORT if kind == 'short' else SOAK:
        got = get(run)
        if len(got) < want or any(x is None for x in got):
            found.append(f'{name}: {sum(x is not None for x in got)} of {want} repeats')
    if kind == 'soak':
        ev = rows(run, 'soak.r3.json')
        samples = ev.get('samples') or []
        if not samples or samples[-1]['m'] < 30 or any(s.get('pid') != ev.get('pid') or s.get('state') != 'Playing' for s in samples):
            found.append('did not play for 30 minutes in one process')
    return found


def renderers(run, kind):
    if kind == 'soak':
        return rows(run, 'soak.r3.json').get('renderers') or []
    return [x.get('renderer') for x in rows(run, 'open.json') or []] + [rows(run, 'data.json').get('renderer')]


def faults(run):
    total = {}
    for f in sorted(os.listdir(run)):
        if f.endswith('.status.json') and not f.startswith('open-'):
            for k in ('outputUnderflows', 'readinessDips', 'decryptFails', 'drainTimeouts'):
                v = rows(run, f).get(k)
                total[k] = None if v is None or total.get(k, 0) is None else total.get(k, 0) + v
    return total


def judge(rust, blood, floor):
    a, b = statistics.mean(rust), statistics.mean(blood)
    gap = abs(a - b)
    if (max(rust) < min(blood) or max(blood) < min(rust)) and gap >= max(floor[0], floor[1] * min(a, b)):
        return 'Blood' if b < a else 'Rust'
    return 'about the same'


def main():
    bad, table = False, []
    for kind, measures in (('short', SHORT), ('soak', SOAK)):
        runs = [(os.path.join(ROOT, n), app) for n, app in ORDER[kind]]
        for run, app in runs:
            why = problems(run, kind)
            print(f"{os.path.basename(run)} {app}: {'VOID ' + '; '.join(why) if why else 'ok'}", '' if why == ['not run'] else f'faults {faults(run)} drew with {sorted(set(map(str, renderers(run, kind))))}')
            bad |= bool(why)
        shas = {app: {rows(r, 'about.json').get('sha256') for r, x in runs if x == app} for app in ('rust', 'blood')}
        if any(len(s) != 1 for s in shas.values()):
            bad = True
            print('the program changed between runs', shas)
        if bad:
            continue
        for name, floor, _, get in measures:
            med = {app: [statistics.median(get(r)) for r, x in runs if x == app] for app in ('rust', 'blood')}
            every = {app: [v for r, x in runs if x == app for v in get(r)] for app in ('rust', 'blood')}
            table.append((name, med, every, judge(med['rust'], med['blood'], floor)))
    if bad:
        print('NO RESULT: fix the voided runs first')
        sys.exit(1)
    show = lambda x: f'{x:.0f}' if abs(x) >= 200 else f'{x:.1f}' if abs(x) >= 10 else f'{x:.2f}'
    print('| Measure | Rust, two runs | Blood, two runs | Rust range | Blood range | Better |\n|---|---|---|---|---|---|')
    for name, med, every, who in table:
        print('|', name, '|', ' | '.join(' and '.join(map(show, med[a])) for a in ('rust', 'blood')), '|', ' | '.join(f'{show(min(every[a]))} to {show(max(every[a]))}' for a in ('rust', 'blood')), '|', who, '|')


if __name__ == '__main__':
    main()
