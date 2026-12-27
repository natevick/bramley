import datetime, os, subprocess, sys, threading, time

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import report

QUIET_S, POLL_S = 600, 20


def plan():
    return [(name, app, kind) for kind in ('short', 'soak') for name, app in report.ORDER[kind]]


def night(root, ready, measure, say):
    for name, app, kind in plan():
        run, spare = os.path.join(root, name), os.path.join(root, f'{name}-void')
        while True:
            why = report.problems(run, app, kind) if os.path.exists(run) else None
            if why == []:
                say(f'{name} {app}: ok')
                break
            if why and os.path.exists(spare):
                say(f'{name} {app}: void twice: {"; ".join(why)}')
                break
            if not ready():
                say(f'stopped before {name}: out of time')
                return False
            if why:
                say(f'{name} {app}: void, once more: {"; ".join(why)}')
                os.rename(run, spare)
            say(f'{name} {app}: started')
            measure(name, app, kind)
            if not os.path.exists(run):
                say(f'stopped: {name} left nothing behind')
                return False
    say('all runs done')
    return True


def blocked(state, opens_at, now):
    checks = (('before the start time', now < opens_at), ('on battery', state['battery']), ('screen locked', state['locked']),
              ('someone is using the Mac', state['idle'] < QUIET_S), ('a Bramley is open', state['bramley']))
    return [why for why, wrong in checks if wrong]


def main():
    import measure as m
    root, opens, closes = os.path.expanduser(sys.argv[1]), float(sys.argv[2]), float(sys.argv[3])
    os.makedirs(root, exist_ok=True)

    def say(line):
        print(datetime.datetime.now().strftime('%m-%d %H:%M:%S'), line, flush=True)

    def keep_awake():
        child = None
        while True:
            battery = m.battery()
            if child and battery:
                child.terminate()
                child.wait()
                child = None
            elif not child and not battery:
                child = subprocess.Popen(['/usr/bin/caffeinate', '-d', '-i', '-w', str(os.getpid())])
            time.sleep(POLL_S)

    def ready():
        told = None
        while time.time() < closes:
            state = {'battery': m.battery(), 'locked': m.locked(), 'idle': m.idle_s(), 'bramley': m.text('/usr/bin/pgrep', '-x', 'bramley') != ''}
            why = blocked(state, opens, time.time())
            if not why:
                return True
            if why != told:
                say(f'waiting: {", ".join(why)}')
                told = why
            time.sleep(POLL_S)
        return False

    def measure(name, app, kind):
        with open(os.path.join(root, f'{name}.out'), 'a') as log:
            subprocess.run([sys.executable, '-B', os.path.join(HERE, 'measure.py'), os.path.join(root, name), app, kind], stdin=subprocess.DEVNULL, stdout=log, stderr=log)

    threading.Thread(target=keep_awake, daemon=True).start()
    say(f'process {os.getpid()}')
    sys.exit(not night(root, ready, measure, say))


if __name__ == '__main__':
    main()
