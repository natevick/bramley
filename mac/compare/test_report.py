import contextlib, copy, io, json, os, sys, tempfile, unittest

sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import report


def good(app, kind, slower=1.0):
    files = {'about.json': {'app': app, 'kind': kind, 'sha256': app, 'bytes': 4e6 * slower, 'power': "Now drawing from 'AC Power'", 'wasMuted': True, 'macos': 'a'},
             'watch.json': {'polls': 9, 'touched': 0, 'loud': 0, 'locked': 0, 'battery': 0, 'mutedAfter': True}, 'errors.json': {}}
    if kind == 'short':
        files['open.json'] = [{'frameMs': 100 * slower, 'coversMs': 4000, 'cpuS': 0.5}] * 10
        files['search.json'] = [{'wallMs': 300, 'uiMs': 500}] * 5
        files['song.json'] = [{'audioMs': 1500}] * 5
        files['main.json'] = {'rounds': [{'anotherMs': 600, 'pauseMs': 20, 'resumeMs': 200, 'nextMs': 400, 'prevMs': 400}] * 5, 'browsing': [100 * slower] * 20,
                              'playing': [120] * 60, 'cpu': {s: {'percent': [1.0] * 30, 'state': s} for s in ('Playing', 'Paused')}}
    else:
        files['soak.json'] = {'samples': [{'m': i / 6, 'footprint': 130, 'state': 'Playing', 'pid': 7} for i in range(182)], 'jumps': [300] * 8, 'footprintMax': 200}
    return files


class Report(unittest.TestCase):
    def outcome(self, spoil=lambda runs: None):
        runs = {name: good(app, kind, 2.0 if app == 'rust' else 1.0) for kind, order in report.ORDER.items() for name, app in order}
        runs = copy.deepcopy(runs)
        spoil(runs)
        with tempfile.TemporaryDirectory() as root:
            for name, files in runs.items():
                os.makedirs(os.path.join(root, name))
                for f, v in files.items():
                    with open(os.path.join(root, name, f), 'w') as out:
                        json.dump(v, out)
            text = io.StringIO()
            with contextlib.redirect_stdout(text):
                code = report.report(root)
        return code, text.getvalue()

    def test_clean_runs_give_a_table_that_names_the_better_app(self):
        code, text = self.outcome()
        self.assertEqual(code, 0, text)
        row = lambda name: next(line for line in text.splitlines() if line.startswith(f'| {name}'))
        self.assertTrue(row('Open: first picture').endswith('| Blood |'))
        self.assertTrue(row('Memory browsing').endswith('| Blood |'))
        self.assertTrue(row('Pause').endswith('| about the same |'))
        self.assertEqual(text.count('\n| '), len(report.SHORT) + len(report.SOAK) + 1)

    def test_a_spoiled_run_gives_no_table(self):
        def put(run, name, *path, value):
            def go(runs):
                x = runs[run][name]
                for k in path[:-1]:
                    x = x[k]
                x[path[-1]] = value
            return go
        cases = {'not muted': put('short-1', 'watch.json', 'loud', value=1),
                 'someone used the Mac': put('soak-2', 'watch.json', 'touched', value=1),
                 'screen locked': put('soak-3', 'watch.json', 'locked', value=1),
                 'unplugged': put('soak-3', 'watch.json', 'battery', value=1),
                 'macOS changed': put('short-3', 'about.json', 'macos', value='b'),
                 'nobody watched': put('short-2', 'watch.json', 'polls', value=0),
                 'mute setting not put back': put('short-2', 'watch.json', 'mutedAfter', value=False),
                 'on battery': put('short-3', 'about.json', 'power', value="Now drawing from 'Battery Power'"),
                 'errors': put('short-4', 'errors.json', 'main', value='x'),
                 'rust changed': put('short-4', 'about.json', 'sha256', value='other'),
                 'holds blood': put('short-1', 'about.json', 'app', value='blood'),
                 '9 of 10 repeats': put('short-1', 'open.json', 3, value={'coversMs': 4000, 'cpuS': 0.5}),
                 '4 of 5 repeats': lambda runs: runs['short-1']['search.json'].pop(),
                 'wrong state': put('short-1', 'main.json', 'cpu', 'Playing', 'state', value='Paused'),
                 'did not play for 30 minutes': put('soak-1', 'soak.json', 'samples', 90, 'state', value='Paused'),
                 'in one process': put('soak-1', 'soak.json', 'samples', 90, 'pid', value=8),
                 '6 of 7 repeats': lambda runs: runs['soak-3']['soak.json'].update(jumps=[300] * 6),
                 'not run': lambda runs: runs['soak-4'].clear()}
        for why, spoil in cases.items():
            with self.subTest(why):
                code, text = self.outcome(spoil)
                self.assertEqual(code, 1)
                self.assertIn(why, text)
                self.assertIn('NO RESULT', text)
                self.assertNotIn('| Measure', text)

    def test_a_difference_needs_both_runs_and_the_floor(self):
        self.assertEqual(report.judge([100, 110], [80, 85], (10, 0.05)), 'Blood')
        self.assertEqual(report.judge([80, 85], [100, 110], (10, 0.05)), 'Rust')
        self.assertEqual(report.judge([100, 110], [80, 105], (10, 0.05)), 'about the same')
        self.assertEqual(report.judge([100, 101], [94, 95], (10, 0.05)), 'about the same')
        self.assertEqual(report.judge([1000, 1001], [960, 961], (10, 0.05)), 'about the same')


if __name__ == '__main__':
    unittest.main()
