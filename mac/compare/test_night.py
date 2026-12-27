import contextlib, io, json, os, sys, tempfile, unittest

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import night, report
from test_report import good

def judged(root):
    with contextlib.redirect_stdout(io.StringIO()):
        return report.report(root)


ORDER = ['short-1', 'short-2', 'short-3', 'short-4', 'soak-1', 'soak-2', 'soak-3', 'soak-4']


class Night(unittest.TestCase):
    def go(self, root, spoil=(), ready=lambda: True, writes=True):
        ran, said, spoil = [], [], list(spoil)

        def measure(name, app, kind):
            ran.append(name)
            if not writes:
                return
            files = good(app, kind)
            if name in spoil:
                spoil.remove(name)
                files['watch.json']['touched'] = 1
            os.makedirs(os.path.join(root, name))
            for f, v in files.items():
                with open(os.path.join(root, name, f), 'w') as out:
                    json.dump(v, out)
        return night.night(root, ready, measure, said.append), ran, '\n'.join(said)

    def test_the_eight_runs_go_in_the_written_order_and_pass_the_report(self):
        with tempfile.TemporaryDirectory() as root:
            done, ran, _ = self.go(root)
            self.assertTrue(done)
            self.assertEqual(ran, ORDER)
            self.assertEqual(judged(root), 0)

    def test_a_void_run_is_repeated_once_in_its_place_and_kept(self):
        with tempfile.TemporaryDirectory() as root:
            _, ran, said = self.go(root, ['short-2'])
            self.assertEqual(ran, ORDER[:2] + ORDER[1:])
            self.assertIn('someone used the Mac', said)
            self.assertTrue(os.path.exists(os.path.join(root, 'short-2-void', 'about.json')))

    def test_a_second_void_is_left_for_nate(self):
        with tempfile.TemporaryDirectory() as root:
            _, ran, said = self.go(root, ['soak-1', 'soak-1'])
            self.assertEqual(ran.count('soak-1'), 2)
            self.assertIn('soak-1 blood: void twice', said)
            self.assertEqual(judged(root), 1)

    def test_out_of_time_stops_and_the_next_night_goes_on_from_there(self):
        with tempfile.TemporaryDirectory() as root:
            left = [True] * 3
            done, ran, said = self.go(root, ready=lambda: bool(left) and left.pop())
            self.assertFalse(done)
            self.assertIn('stopped before short-4', said)
            self.assertEqual(ran, ORDER[:3])
            self.assertEqual(self.go(root)[1], ORDER[3:])

    def test_a_run_that_leaves_nothing_stops_the_night(self):
        with tempfile.TemporaryDirectory() as root:
            done, ran, said = self.go(root, writes=False)
            self.assertFalse(done)
            self.assertEqual(ran, ['short-1'])
            self.assertIn('left nothing behind', said)

    def test_it_waits_for_a_quiet_unlocked_plugged_in_mac(self):
        free = {'battery': False, 'locked': False, 'idle': 600, 'bramley': False}
        self.assertEqual(night.blocked(free, 100, 100), [])
        self.assertEqual(night.blocked(free, 101, 100), ['before the start time'])
        for key, value, why in (('battery', True, 'on battery'), ('locked', True, 'screen locked'), ('idle', 599, 'someone is using the Mac'), ('bramley', True, 'a Bramley is open')):
            self.assertEqual(night.blocked({**free, key: value}, 100, 100), [why])


if __name__ == '__main__':
    unittest.main()
