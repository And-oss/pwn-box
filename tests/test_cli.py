"""CLI regression checks using a Docker stub; no daemon or network needed."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

CLI = Path(__file__).resolve().parents[1] / 'pwn'

STUB = '''#!/usr/bin/env python3
import json, os, sys
args = sys.argv[1:]
if args[:1] == ['--context']: args = args[2:]
with open(os.environ['CALLS'], 'a') as f: f.write(json.dumps(args) + '\\n')
case = os.environ['SCENARIO']
if args[0] in ('pull', 'build'): sys.exit(90)
if args[0] == 'info': sys.exit(1 if case == 'offline-daemon' else 0)
if args[:2] == ['image', 'inspect']: print('sha256:local'); sys.exit(0)
if args[:2] == ['container', 'inspect']:
    if case == 'new': sys.exit(1)
    print('exited' if case == 'stopped' else 'running')
    print('sha256:old' if case == 'image-changed' else 'sha256:local')
    print('/old' if case in ('changed', 'run-fail', 'rename-fail') else os.environ['WORKSPACE'])
    sys.exit(0)
if args[0] == 'run': sys.exit(1 if case == 'run-fail' else 0)
if args[0] == 'rename' and '-next-' in args[1] and case == 'rename-fail': sys.exit(1)
if args[0] == 'exec' and case == 'tool-fail': sys.exit(23)
if args[0] in ('run', 'rename', 'rm', 'start', 'exec'): sys.exit(0)
sys.exit(92)
'''

class CLIRegression(unittest.TestCase):
    def invoke(self, scenario, *args):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp).resolve()
            workspace = root / 'spaces, and "quotes"'
            workspace.mkdir()
            docker = root / 'docker'
            docker.write_text(STUB)
            docker.chmod(0o755)
            log = root / 'calls'
            env = dict(os.environ, PATH=str(root) + os.pathsep + os.environ['PATH'],
                       CALLS=str(log), SCENARIO=scenario, WORKSPACE=str(workspace),
                       PWN_CONTAINER='test-box', PWN_BOX_HOME='/missing-assets')
            result = subprocess.run(['bash', str(CLI), '--path', str(workspace), *args],
                                    env=env, capture_output=True, text=True)
            calls = [json.loads(x) for x in log.read_text().splitlines()] if log.exists() else []
            self.assertNotIn('\x1b', result.stderr)
            self.assertFalse(any(x[0] in ('pull', 'build') for x in calls))
            return result, calls

    def test_fast_reuse_and_arguments(self):
        r, calls = self.invoke('running', 'shell', '--', 'printf', '%s', 'hello world')
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(len(calls), 3)
        self.assertEqual(calls[-1], ['exec', '-i', 'test-box', 'printf', '%s', 'hello world'])

    def test_tool_shortcuts(self):
        cases = [
            (['gdb', '-q', '--args', './binary with spaces', '-h'], ['gdb', '-q', '--args', './binary with spaces', '-h']),
            (['python', '-c', 'print("hello world")', '--path', 'literal'], ['python3', '-c', 'print("hello world")', '--path', 'literal']),
            (['checksec', './binary with spaces'], ['pwn', 'checksec', './binary with spaces']),
            (['checksec', '--help'], ['pwn', 'checksec', '--help']),
            (['gdb'], ['gdb']),
            (['python'], ['python3']),
            (['python', '--', '-V'], ['python3', '-V']),
        ]
        for args, expected in cases:
            with self.subTest(args=args):
                r, calls = self.invoke('running', *args)
                self.assertEqual(r.returncode, 0, r.stderr)
                self.assertEqual(calls[-1], ['exec', '-i', 'test-box', *expected])
                self.assertEqual(len(calls), 3)

    def test_tool_exit_status(self):
        r, calls = self.invoke('tool-fail', 'python', '-c', 'raise SystemExit(23)')
        self.assertEqual(r.returncode, 23)

    def test_stopped(self):
        r, calls = self.invoke('stopped', 'shell')
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn(['start', 'test-box'], calls)

    def test_creation_and_replacement(self):
        for case in ('new', 'changed', 'image-changed'):
            r, calls = self.invoke(case, 'shell')
            self.assertEqual(r.returncode, 0, r.stderr)
            run = next(c for c in calls if c[0] == 'run')
            self.assertIn('--pull=never', run)
            self.assertIn('sha256:local', run)
            import csv
            mount = next(csv.reader([run[run.index('--mount') + 1]]))
            self.assertTrue(mount[1].endswith('spaces, and "quotes"'))
            if case in ('changed', 'image-changed'):
                actions = [c[0] for c in calls]
                self.assertLess(actions.index('run'), actions.index('rename'))
                self.assertLess(actions.index('rename'), actions.index('rm'))

    def test_failed_replacement_preserves_old(self):
        for case in ('run-fail', 'rename-fail'):
            r, calls = self.invoke(case, 'shell')
            self.assertNotEqual(r.returncode, 0)
            for call in calls:
                if call[0] == 'rm': self.assertIn('-next-', call[-1])
            if case == 'rename-fail':
                self.assertTrue(any(c[0] == 'rename' and '-previous-' in c[1] and c[2] == 'test-box' for c in calls))

    def test_status_does_not_start_daemon(self):
        r, calls = self.invoke('offline-daemon', 'status')
        self.assertEqual(r.returncode, 0)
        self.assertEqual(calls, [['info']])
        self.assertIn('unavailable', r.stdout)

    def test_help_and_validation_without_assets(self):
        for args, code in [(('help',), 0), (('config',), 0), (('status', 'typo'), 1), (('start',), 1)]:
            r, calls = self.invoke('running', *args)
            self.assertEqual(r.returncode, code, r.stderr)
            self.assertEqual(calls, [])

if __name__ == '__main__':
    unittest.main()
