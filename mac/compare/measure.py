import contextlib, ctypes, hashlib, json, os, shutil, signal, struct, subprocess, sys, threading, time

BASE = os.path.expanduser('~/bramley-blood')
SONG, SECOND, TERM = '1239489062', '1109715309', 'paranoid android'
ALBUM = ['1239489061', '1239489062', '1239489064', '1239489065', '1239489067', '1239489069', '1239489581', '1239489584', '1239489599',
         '1239489607', '1239489609', '1239489610', '1239489762', '1239489763', '1239489765', '1239489768', '1239489769', '1239489770']
COVERS, SEEK_FROM_END_S, SEEK_TO_S = 50, 10, 60
FULL = dict(opens=10, reps=5, browsing=20, playing=60, cpu_s=300, soak_s=1800, every_s=10, jump_s=200, settle_s=10)
SMOKE = dict(opens=2, reps=1, browsing=3, playing=5, cpu_s=15, soak_s=60, every_s=5, jump_s=30, settle_s=3)
MB = 1e6

libproc = ctypes.CDLL('/usr/lib/libproc.dylib', use_errno=True)
libc = ctypes.CDLL('/usr/lib/libSystem.dylib')
RUSAGE = ('user system pkgIdleWakes interruptWakes pageins wired resident footprint started exited childUser childSystem childPkgIdleWakes '
          'childInterruptWakes childPageins childElapsed bytesRead bytesWritten qosDefault qosMaintenance qosBackground qosUtility qosLegacy '
          'qosInitiated qosInteractive billedSystem servicedSystem logicalWrites footprintMax instructions cycles energy servicedEnergy '
          'footprintIntervalMax runnable').split()


def timebase():
    pair = (ctypes.c_uint32 * 2)()
    libc.mach_timebase_info(pair)
    return pair[0] / pair[1]


TICK = timebase()


def usage(pid):
    raw = ctypes.create_string_buffer(16 + 8 * len(RUSAGE))
    if libproc.proc_pid_rusage(pid, 4, raw) != 0:
        raise RuntimeError(f'no usage for process {pid}')
    row = dict(zip(RUSAGE, struct.unpack_from(f'{len(RUSAGE)}Q', raw, 16)))
    row['cpuS'] = (row['user'] + row['system']) * TICK / 1e9
    return row


def started(pid):
    raw = ctypes.create_string_buffer(136)
    if libproc.proc_pidinfo(pid, 3, ctypes.c_uint64(0), raw, 136) != 136:
        raise RuntimeError(f'no start time for process {pid}')
    s, us = struct.unpack_from('QQ', raw, 120)
    return s + us / 1e6


def text(*args):
    return subprocess.run(args, capture_output=True, text=True, timeout=30).stdout.strip()


def muted():
    return text('/usr/bin/osascript', '-e', 'output muted of (get volume settings)') == 'true'


def mute(on):
    text('/usr/bin/osascript', '-e', f'set volume output muted {str(on).lower()}')


def idle_s():
    for line in text('/usr/sbin/ioreg', '-c', 'IOHIDSystem', '-d', '4').splitlines():
        if '"HIDIdleTime"' in line:
            return int(line.split('=')[1]) / 1e9
    return 0.0


def locked():
    return '"IOConsoleLocked" = No' not in text('/usr/sbin/ioreg', '-n', 'Root', '-d1')


def battery():
    return 'AC Power' not in text('/usr/bin/pmset', '-g', 'batt')


class Watch(threading.Thread):
    def __init__(self):
        super().__init__(daemon=True)
        self.polls, self.touched, self.loud, self.locked, self.battery, self.load, self.stop = 0, 0, 0, 0, 0, [], False

    def run(self):
        while not self.stop:
            self.touched += idle_s() < 5
            self.loud += not muted()
            self.locked += locked()
            self.battery += battery()
            self.load.append(round(os.getloadavg()[0], 2))
            self.polls += 1
            time.sleep(4)


class App:
    def __init__(self, bundle, home, out, name):
        self.binary, self.bundle, self.home = os.path.join(bundle, 'Contents/MacOS/bramley'), bundle, home
        self.st = os.path.join(out, f'{name}.status.json')
        dirs = {'BRAMLEY_CONFIG_DIR': 'c', 'XDG_CACHE_HOME': 'k', 'XDG_DATA_HOME': 'd', 'HOME': 'h'}
        self.vars = {k: os.path.join(home, v) for k, v in dirs.items()}
        for d in self.vars.values():
            os.makedirs(d, 0o700, exist_ok=True)
        for sub in ('art', 'api'):
            shutil.rmtree(os.path.join(self.vars['XDG_CACHE_HOME'], 'bramley', sub), ignore_errors=True)
        self.env = {**os.environ, **self.vars}
        if subprocess.run([self.binary, 'now'], env=self.env, capture_output=True).returncode != 3:
            raise RuntimeError(f'{name}: a Bramley is already running')
        envs = [x for k, v in self.vars.items() for x in ('--env', f'{k}={v}')]
        log = os.path.join(out, f'{name}.log')
        self.asked = time.time()
        opened = subprocess.Popen(['/usr/bin/open', '-n', *envs, '--stdout', log, '--stderr', log, bundle, '--args', '--status', self.st])
        end, self.pid = time.time() + 20, None
        while not self.pid and time.time() < end:
            self.pid = self.snap().get('pid')
            time.sleep(0.002)
        if opened.wait(20) or not self.pid:
            raise RuntimeError(f'{name}: did not open')
        self.t0 = started(self.pid)

    def snap(self):
        try:
            with open(self.st) as f:
                return json.load(f)
        except (OSError, ValueError):
            return {}

    def cli(self, *args):
        if args[0] in ('play', 'queue', 'next', 'prev') and not muted():
            raise RuntimeError('the Mac is not muted; refusing to play')
        t = time.time()
        r = subprocess.run([self.binary, *args], env=self.env, capture_output=True, text=True, timeout=30)
        try:
            reply = json.loads(r.stdout.splitlines()[0])
        except (IndexError, ValueError):
            reply = {}
        return t, r.returncode, reply, round((time.time() - t) * 1000)

    def until(self, pred, timeout, step=0.005):
        end = time.time() + timeout
        while time.time() < end:
            s = self.snap()
            if s and pred(s):
                return s, time.time()
            time.sleep(step)
        return self.snap(), None

    def ready(self):
        return self.until(lambda s: (s.get('texturesUploaded') or 0) >= COVERS, 60)[1]

    def plays(self, song, timeout=30):
        def moving(s):
            return s.get('itemId') == song and s.get('state') == 'Playing' and (s.get('position') or 0) > 0.05
        first, seen = self.until(moving, timeout)
        if not seen:
            return None
        return self.until(lambda s: moving(s) and s['position'] > first['position'], 5)[1] and seen

    def close(self):
        for sig, wait in ((signal.SIGTERM, 10), (signal.SIGKILL, 5)):
            with contextlib.suppress(ProcessLookupError):
                os.kill(self.pid, sig)
                end = time.time() + wait
                while time.time() < end:
                    os.kill(self.pid, 0)
                    time.sleep(0.05)


def ms(seen, t):
    return seen and round((seen - t) * 1000)


class Run:
    def __init__(self, bundle, home, out, size):
        self.bundle, self.home, self.out, self.n = bundle, home, out, size

    def save(self, name, value):
        with open(os.path.join(self.out, name), 'w') as f:
            json.dump(value, f, indent=1)

    @contextlib.contextmanager
    def app(self, name):
        a = App(self.bundle, self.home, self.out, name)
        try:
            yield a
        finally:
            a.close()

    def open(self):
        rows = []
        for i in range(self.n['opens']):
            with self.app(f'open-{i}') as a:
                _, frame = a.until(lambda s: (s.get('framesPainted') or 0) > 0, 15, 0.002)
                full = a.ready()
                cpu = usage(a.pid)['cpuS']
                s = a.snap()
                rows.append({'frameMs': ms(frame, a.t0), 'coversMs': ms(full, a.t0), 'askedMs': ms(frame, a.asked), 'cpuS': round(cpu, 3),
                             'renderer': s.get('glRenderer'), 'banner': s.get('banner')})
                self.save('open.json', rows)

    def song(self):
        rows = []
        for i in range(self.n['reps']):
            with self.app(f'song-{i}') as a:
                a.ready()
                t, code, _, _ = a.cli('play', SONG)
                rows.append({'exit': code, 'audioMs': ms(a.plays(SONG), t)})
                a.cli('pause')
                self.save('song.json', rows)

    def search(self):
        rows = []
        with self.app('search') as a:
            a.ready()
            for _ in range(self.n['reps']):
                mark = (a.snap().get('search') or {}).get('seq') or 0
                t, code, reply, wall = a.cli('search', TERM)

                def found(s):
                    x = s.get('search') or {}
                    return s.get('route') == 'Search' and x.get('state') == 'results' and (x.get('results') or 0) > 0 and (x.get('seq') or 0) > mark
                _, seen = a.until(found, 5)
                songs = ((reply.get('results') or {}).get('songs') or {}).get('items') or []
                rows.append({'exit': code, 'wallMs': wall, 'songs': len(songs), 'uiMs': ms(seen, t)})
                time.sleep(1)
        self.save('search.json', rows)

    def main(self):
        ev = {'browsing': [], 'playing': [], 'rounds': [], 'cpu': {}}
        with self.app('main') as a:
            a.ready()
            time.sleep(self.n['settle_s'])
            foot = lambda: round(usage(a.pid)['footprint'] / MB, 2)
            for _ in range(self.n['browsing']):
                ev['browsing'].append(foot())
                time.sleep(1)
            a.cli('play', SONG)
            if not a.plays(SONG):
                raise RuntimeError('the first song never played')
            time.sleep(self.n['settle_s'])
            for _ in range(self.n['playing']):
                ev['playing'].append(foot())
                time.sleep(1)
            for _ in range(self.n['reps']):
                row = {}
                t = a.cli('play', SECOND)[0]
                row['anotherMs'] = ms(a.plays(SECOND), t)
                t = a.cli('play', SONG)[0]
                a.plays(SONG)
                a.cli('queue', 'add', SECOND)
                a.until(lambda s: (s.get('queueLength') or 0) >= 2, 5)
                time.sleep(2)
                t = a.cli('pause')[0]
                row['pauseMs'] = ms(a.until(lambda s: s.get('state') == 'Paused', 5)[1], t)
                time.sleep(1)
                a.cli('seek', str(SEEK_TO_S))
                a.until(lambda s: abs((s.get('position') or 0) - SEEK_TO_S) < 2, 5)
                at = a.snap().get('position') or 0
                t = a.cli('play')[0]
                row['resumeMs'] = ms(a.until(lambda s: s.get('state') == 'Playing' and (s.get('position') or 0) > at, 10)[1], t)
                t = a.cli('next')[0]
                row['nextMs'] = ms(a.plays(SECOND), t)
                t = a.cli('prev')[0]
                row['prevMs'] = ms(a.plays(SONG), t)
                ev['rounds'].append(row)
                self.save('main.json', ev)
            a.cli('play', SONG)
            a.plays(SONG)
            [a.cli('queue', 'add', i) for i in ALBUM[2:4]]
            time.sleep(self.n['settle_s'])
            for state in ('Playing', 'Paused'):
                if state == 'Paused':
                    a.cli('pause')
                    time.sleep(self.n['settle_s'])
                rows, shown = [usage(a.pid)], a.snap().get('framesPainted') or 0
                t = [time.time()]
                for _ in range(max(1, self.n['cpu_s'] // 10)):
                    time.sleep(10)
                    rows.append(usage(a.pid))
                    t.append(time.time())
                s = a.snap()
                took = t[-1] - t[0]
                per = lambda k: round((rows[-1][k] - rows[0][k]) / took, 3)
                ev['cpu'][state] = {'percent': [round((y['cpuS'] - x['cpuS']) / (b - z) * 100, 3) for x, y, z, b in zip(rows, rows[1:], t, t[1:])], 'state': s.get('state'),
                                    'framesPerS': round(((s.get('framesPainted') or 0) - shown) / took, 2), 'wakesPerS': per('interruptWakes'),
                                    'footprint': round(rows[-1]['footprint'] / MB, 2)}
            ev['footprintMax'] = round(usage(a.pid)['footprintMax'] / MB, 2)
        self.save('main.json', ev)

    def soak(self):
        ev = {'samples': [], 'jumps': []}
        with self.app('soak') as a:
            a.ready()
            a.cli('play', ALBUM[0])
            if not a.plays(ALBUM[0]):
                raise RuntimeError('the first song never played')
            [a.cli('queue', 'add', i) for i in ALBUM[1:]]
            t0, jumped = time.time(), time.time()
            while time.time() - t0 <= self.n['soak_s'] + self.n['every_s']:
                s, u = a.snap(), usage(a.pid)
                ev['samples'].append({'m': round((time.time() - t0) / 60, 3), 'footprint': round(u['footprint'] / MB, 2), 'cpuS': round(u['cpuS'], 2), 'state': s.get('state'), 'pid': s.get('pid')})
                if time.time() - jumped > self.n['jump_s'] and s.get('duration') and s['duration'] - (s.get('position') or 0) > 30:
                    item, target = s.get('itemId'), round(s['duration'] - SEEK_FROM_END_S, 1)
                    jumped, _, _, _ = a.cli('seek', str(target))
                    _, seen = a.until(lambda s: s.get('itemId') == item and s.get('state') == 'Playing' and (s.get('position') or 0) > target + 0.05, 15)
                    ev['jumps'].append(ms(seen, jumped))
                self.save('soak.json', ev)
                time.sleep(self.n['every_s'])
            ev['footprintMax'] = round(usage(a.pid)['footprintMax'] / MB, 2)
        self.save('soak.json', ev)


KINDS = {'open': ['open'], 'song': ['song'], 'main': ['main'], 'short': ['open', 'song', 'search', 'main'], 'soak': ['soak']}


def main():
    name, which, kind, size = sys.argv[1], sys.argv[2], sys.argv[3], SMOKE if sys.argv[4:] == ['smoke'] else FULL
    bundle = os.environ.get('BRAMLEY_BUNDLE') or {'rust': f'{BASE}/out/rust/Bramley.app', 'blood': f'{BASE}/out/app/Bramley.app'}[which]
    out = os.path.join(f'{BASE}/compare', name)
    os.makedirs(out)
    with open(f'{bundle}/Contents/MacOS/bramley', 'rb') as f:
        sha = hashlib.sha256(f.read()).hexdigest()
    tree = sum(os.path.getsize(os.path.join(d, f)) for d, _, files in os.walk(bundle) for f in files)
    run, errors, watch, was = Run(bundle, f'{BASE}/r/{which}', out, size), {}, Watch(), muted()
    run.save('about.json', {'app': which, 'kind': kind, 'sha256': sha, 'bytes': tree, 'power': text('/usr/bin/pmset', '-g', 'batt').splitlines()[0], 'macos': text('/usr/bin/sw_vers', '-buildVersion'), 'started': time.time(), 'wasMuted': was, 'idleS': idle_s()})
    awake = subprocess.Popen(['/usr/bin/caffeinate', '-d', '-i'])
    try:
        mute(True)
        watch.start()
        for step in KINDS[kind]:
            print(time.strftime('%H:%M:%S'), step, flush=True)
            try:
                getattr(run, step)()
            except Exception as e:
                errors[step] = f'{type(e).__name__}: {e}'
            run.save('errors.json', errors)
    finally:
        mute(was)
        awake.terminate()
        watch.stop = True
        run.save('watch.json', {'polls': watch.polls, 'touched': watch.touched, 'loud': watch.loud, 'locked': watch.locked, 'battery': watch.battery, 'load': watch.load, 'mutedAfter': muted()})
    print(errors or 'no errors')
    sys.exit(bool(errors))


if __name__ == '__main__':
    main()
