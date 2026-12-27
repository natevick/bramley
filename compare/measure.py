import contextlib, importlib.util, os, shutil, signal, subprocess, sys, time

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
spec = importlib.util.spec_from_file_location('drive', os.path.join(REPO, 'acceptance', 'scripts', 'acceptance', 'drive.py'))
d = importlib.util.module_from_spec(spec)
spec.loader.exec_module(d)
gate, cs = d.gate, d.cs
OPENS, DATA_SONG_S, DATA_NEXT_S, SETTLE_S = 10, 150, 30, 10


def smoke():
    global OPENS, DATA_SONG_S, DATA_NEXT_S, SETTLE_S
    OPENS, DATA_SONG_S, DATA_NEXT_S, SETTLE_S = 2, 12, 5, 3
    gate.REPS, gate.CPU_SAMPLES, gate.R1_SAMPLES, gate.R2_SAMPLES, d.SOAK_S = 1, 1, 3, 3, 60


def opens(out, binary, env, sink):
    rows = []
    for i in range(OPENS):
        with d.app(out, f'open-{i}', binary, env, sink) as a:
            ms = lambda seen: seen and round((seen - a.t_exec) * 1000)
            _, frame = a.until(lambda s: s.get('framesPainted', 0) > 0, 10, 0.002)
            s, full = a.until(lambda s: (s.get('texturesUploaded') or 0) >= gate.COVERS, 60, 0.005)
            rows.append({'frameMs': ms(frame), 'coversMs': ms(full), 'cpuS': round(d.ticks(a.pid) / d.TICK, 2), 'renderer': s.get('glRenderer')})
            gate.save(out, 'open.json', rows)


def search(out, binary, env, sink):
    with d.app(out, 'search', binary, env, sink) as a:
        a.until(lambda s: s.get('framesPainted', 0) > 0 and (s.get('library') or {}).get('playlists', {}).get('pages'), 30)
        d.f3(a, '')


@contextlib.contextmanager
def counted_network(out):
    resolv = os.path.join(out, 'resolv.conf')
    with open(resolv, 'w') as f:
        f.write('nameserver 10.0.2.3\n')
    holder = subprocess.Popen(['bwrap', '--dev-bind', '/', '/', '--ro-bind', resolv, '/etc/resolv.conf', '--unshare-net', '--die-with-parent', '--', 'sleep', '3600'],
                              stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    slirp = inside = None
    try:
        inside = cs.wait_for(lambda: cs.children(holder.pid), 10, 'the private network')[0]
        slirp = subprocess.Popen(['slirp4netns', '--configure', '--mtu=65520', '--disable-host-loopback', str(inside), 'tap0'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        enter = ('nsenter', '-t', str(inside), '-U', '-m', '-n', '--preserve-credentials', '--')
        reach = [*enter, 'python3', '-I', '-c', 'import socket; socket.create_connection(("api.music.apple.com", 443), 5)']
        cs.wait_for(lambda: subprocess.run(reach, capture_output=True).returncode == 0, 20, 'the private network to reach Apple')

        def read():
            fields = next(line for line in open(f'/proc/{inside}/net/dev') if 'tap0:' in line).split(':')[1].split()
            return {'down': int(fields[0]), 'up': int(fields[8])}
        yield enter, read
    finally:
        if slirp:
            slirp.terminate()
            slirp.wait(10)
        if inside:
            os.kill(inside, signal.SIGKILL)
        else:
            holder.terminate()
        holder.wait(10)
        if inside and os.path.exists(f'/proc/{inside}'):
            raise RuntimeError('the private network was left running')


def data(out, binary, env, sink):
    first, second = d.ALBUM[0], d.ALBUM[1]
    with counted_network(out) as (enter, read):
        ev = {'start': read()}
        with d.app(out, 'data', binary, env, sink, wrap=enter) as a:
            _, full = a.until(lambda s: (s.get('texturesUploaded') or 0) >= gate.COVERS, 60)
            time.sleep(SETTLE_S)
            ev.update(covers=full is not None, opened=read())
            a.cli('play', first)
            _, played = a.until(lambda s: s.get('itemId') == first and s.get('state') == 'Playing' and (s.get('position') or 0) > DATA_SONG_S, DATA_SONG_S + 60, 0.1)
            ev.update(song=played is not None, played=read())
            a.cli('queue', 'add', second)
            time.sleep(3)
            d.PACER.take('seek-to-end')
            a.cli('seek', str(gate.seek_target(a.snap()['duration'])))
            s, moved = a.until(lambda s: s.get('itemId') == second and s.get('state') == 'Playing' and (s.get('position') or 0) > DATA_NEXT_S, DATA_NEXT_S + 60, 0.1)
            ev.update(next=moved is not None, moved=read(), renderer=s.get('glRenderer'), **{k: s.get(k) for k in d.COUNTERS})
            gate.save(out, 'data.json', ev)


def threads_now(pid):
    rows = {}
    for tid in os.listdir(f'/proc/{pid}/task'):
        with contextlib.suppress(FileNotFoundError, ProcessLookupError):
            base = f'/proc/{pid}/task/{tid}/'
            text = lambda name: open(base + name).read()
            wakes = sum(int(line.split()[1]) for line in text('status').splitlines() if 'ctxt_switches' in line)
            rows[tid] = {'name': text('comm').strip(), 'ns': int(text('schedstat').split()[0]), 'wakes': wakes}
    return rows


def thread_use(a, seconds):
    first, t0 = threads_now(a.pid), time.time()
    shown = a.snap().get('framesPainted') or 0
    time.sleep(seconds)
    last, took = threads_now(a.pid), time.time() - t0
    none = {'ns': 0, 'wakes': 0}
    rows = [{'name': r['name'], 'percent': round((r['ns'] - first.get(t, none)['ns']) / took / 1e7, 3),
             'wakesPerS': round((r['wakes'] - first.get(t, none)['wakes']) / took, 1)} for t, r in last.items()]
    s = a.snap()
    return {'state': s.get('state'), 'seconds': round(took, 1), 'framesPerS': round(((s.get('framesPainted') or 0) - shown) / took, 2),
            'total': round(sum(r['percent'] for r in rows), 3), 'threads': sorted(rows, key=lambda r: -r['percent'])}


def threads(out, binary, env, sink):
    with d.app(out, 'threads', binary, env, sink) as a:
        a.until(lambda s: (s.get('texturesUploaded') or 0) >= gate.COVERS, 60)
        a.cli('play', d.SONG)
        a.until(lambda s: s.get('itemId') == d.SONG and s.get('state') == 'Playing' and (s.get('position') or 0) > 10, 40)
        ev = {'playing': thread_use(a, 120)}
        a.cli('pause')
        time.sleep(3)
        ev['paused'] = thread_use(a, 60)
        gate.save(out, 'threads.json', ev)


def maps_now(pid):
    rows, name = {}, None
    for line in open(f'/proc/{pid}/smaps'):
        parts = line.split()
        if '-' in parts[0] and not parts[0].endswith(':'):
            name = ' '.join(parts[5:]) or f'anon {parts[0]} {parts[1]}'
            row = rows.setdefault(name, {})
        elif len(parts) == 3 and parts[2] == 'kB':
            row[parts[0][:-1]] = row.get(parts[0][:-1], 0) + int(parts[1])
    keep = ('Size', 'Rss', 'AnonHugePages', 'Pss', 'Shared_Clean', 'Private_Clean', 'Private_Dirty', 'Anonymous')
    return {n: {k: r.get(k, 0) for k in keep} for n, r in rows.items() if r.get('Rss')}


def memory(out, binary, env, sink):
    ev = {}
    with d.app(out, 'memory', binary, env, sink) as a:
        a.until(lambda s: (s.get('texturesUploaded') or 0) >= gate.COVERS, 60)
        time.sleep(10)
        ev['browsing'] = maps_now(a.pid)
        a.cli('play', d.SONG)
        a.until(lambda s: s.get('itemId') == d.SONG and s.get('state') == 'Playing' and (s.get('position') or 0) > 10, 40)
        for at in ('playing10', 'playing30'):
            ev[at] = maps_now(a.pid)
            time.sleep(20 if at == 'playing10' else 0)
        a.cli('pause')
        time.sleep(5)
        ev['paused'] = maps_now(a.pid)
        gate.save(out, 'memory.json', ev)


def main():
    out, binary, kind = sys.argv[1], sys.argv[2], sys.argv[3]
    if len(sys.argv) > 4:
        smoke()
    d.PACER = gate.Pacer(d.prior_actions(), keep=d.keep_actions)
    os.makedirs(out)
    run, errors, before, watch = os.path.basename(out), {}, d.real_state(), d.Cotenants()
    folder = os.path.dirname(binary)
    size = {f: os.path.getsize(os.path.join(folder, f)) for f in sorted(os.listdir(folder))}
    gate.save(out, 'about.json', {'binary': binary, 'sha256': d.sha(binary), 'size': size, 'kind': kind, 'started': time.time()})
    session = lambda steps, pre: lambda e: d.main_session(out, binary, e, sink, pre, steps)
    watch.start()
    with cs.session(out, 'bramley-gate') as (sock, sink, _):
        phases = {'threads': [('threads', lambda e: threads(out, binary, e, sink))],
                  'memory': [('memory', lambda e: memory(out, binary, e, sink))],
                  'search': [('search', lambda e: search(out, binary, e, sink))],
                  'soak': [('soak', session(('r3',), 'soak.'))],
                  'short': [('open', lambda e: opens(out, binary, e, sink)), ('song', lambda e: d.f4_cold(out, binary, e, sink)),
                            ('main', session(('r2', 'r1', 'f4', 'f5', 'f6'), '')), ('search', lambda e: search(out, binary, e, sink)),
                            ('cpu', lambda e: d.cpu_session(out, binary, e, sink)), ('data', lambda e: data(out, binary, e, sink))]}
        for name, go in [p for k in kind.split(',') for p in phases[k]]:
            print(time.strftime('%H:%M:%S'), name, flush=True)
            try:
                if d.guard_fired(out):
                    raise RuntimeError('skipped: sound reached the wrong output')
                with cs.isolated(f'{run}-{name}', True) as (iso, _):
                    go(d.env_for(sock, sink, **iso))
            except Exception as e:
                errors[name] = d.phase_error(e)
            gate.save(out, 'errors.json', errors)
    watch.stop = True
    gate.save(out, 'cotenants.json', {'polls': watch.polls, 'seen': watch.seen})
    gate.save(out, 'realstate.json', {'before': before, 'after': d.real_state()})
    gate.save(out, 'pacing.json', {'limit': gate.LICENSE_LIMIT, 'windowS': gate.LICENSE_WINDOW_S, 'prior': d.PACER.prior, 'actions': d.PACER.actions, 'waits': d.PACER.waits})
    shutil.rmtree(d.RUNTIME, ignore_errors=True)
    print(errors or 'no errors')
    sys.exit(bool(errors))


if __name__ == '__main__':
    main()
