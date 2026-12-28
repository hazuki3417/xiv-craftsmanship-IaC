"""Exercise deploy.sh against a disposable release tree and mocked processes."""
import fcntl
import json
import os
from pathlib import Path
import shlex
import subprocess
import tempfile
import unittest


DOCKER = '''#!/usr/bin/env python3
import json, os, sys
from pathlib import Path
args = sys.argv[1:]
root = Path(os.environ["TEST_ROOT"])
state = root / "mock-caddy"
with (root / "mock-log").open("a") as log:
    log.write(json.dumps(args) + "\\n")
if args[0] == "inspect":
    print({"running": "true false", "restarting": "false true", "stopped": "false false"}[state.read_text()])
    sys.exit(0)
if args[0] == "ps":
    sys.exit(0)
assert args[0] == "compose", args
command = args[args.index("-f") + 2:]
op = command[0]
if op == "ps":
    if state.exists():
        print("mock-caddy-id")
elif op == "stop":
    if os.environ.get("TEST_STOP_FAIL") == "1":
        sys.exit(1)
    if state.exists() and os.environ.get("TEST_STOP_STUCK") != "1":
        state.write_text("stopped")
elif op in ("rm", "pull"):
    pass
elif op == "down":
    state.unlink(missing_ok=True)
elif op == "up":
    if command[-3:] == ["db", "api", "web"]:
        if os.environ.get("TEST_PRIVATE_FAIL") == "1" and "releases/new/" in args[args.index("-f") + 1]:
            sys.exit(1)
    else:
        if os.environ.get("TEST_START_FAIL") == "1":
            sys.exit(1)
        state.write_text("running")
elif op == "config":
    print(json.dumps({"services": {"caddy": {"environment": {"DOMAIN_NAME": "xiv-craftsmanship.com"}}}}))
else:
    raise AssertionError(command)
'''

CURL = '''#!/usr/bin/env bash
[[ -f "$TEST_ROOT/mock-caddy" ]] && [[ $(cat "$TEST_ROOT/mock-caddy") == running ]] || exit 7
[[ ${TEST_CURL_FAIL:-0} != 1 ]] || exit 60
printf '%s' "${TEST_HTTP_CODE:-200}"
'''


class PublicationTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.bin = self.root / "bin"
        self.bin.mkdir()
        for name, contents in {"docker": DOCKER, "curl": CURL, "sleep": "#!/bin/sh\nexit 0\n"}.items():
            path = self.bin / name
            path.write_text(contents)
            path.chmod(0o700)
        self.env = os.environ | {"PATH": f"{self.bin}:{os.environ['PATH']}", "TEST_ROOT": str(self.root)}
        # Substitute only the production root and root-user guard in this copy.
        # Never allow test configuration to override either in the deployed script.
        script = Path(__file__).with_name("deploy.sh").read_text()
        for old, new in (
            ("ROOT=/opt/xiv-craftsmanship", f"ROOT={shlex.quote(str(self.root))}"),
            ('[[ $EUID -eq 0 ]] || die "Run as root."', ":"),
        ):
            self.assertEqual(script.count(old), 1)
            script = script.replace(old, new)
        self.script = self.root / "deploy.sh"
        self.script.write_text(script)
        for name in ("current", "previous"):
            self.bundle(self.root / "releases" / name)
        self.bundle(self.root / "bundle")
        self.state = self.root / "state"
        self.state.write_text("current previous\n")
        self.marker = self.root / "suspended"
        self.pending = self.root / "pending"
        self.caddy = self.root / "mock-caddy"
        self.caddy.write_text("running")

    def bundle(self, path):
        path.mkdir(parents=True)
        for name in ("compose.yaml", "Caddyfile", "db-ready.sh", ".env"):
            (path / name).write_text("fixture\n")
        (path / "validate-release.sh").write_text("#!/bin/bash\nexit 0\n")

    def run_op(self, *args, success=True, **env):
        result = subprocess.run(["bash", str(self.script), *args], env=self.env | env, capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode == 0, success, result.stdout + result.stderr)
        return result

    def commands(self):
        path = self.root / "mock-log"
        return [json.loads(line) for line in path.read_text().splitlines()] if path.exists() else []

    def compose_commands(self):
        return [args[args.index("-f") + 2:] for args in self.commands() if args[0] == "compose"]

    def assert_suspended(self):
        self.assertTrue(self.marker.exists())
        self.assertFalse(self.caddy.exists() and self.caddy.read_text() != "stopped")

    def test_suspend_resume_and_repeat(self):
        self.run_op("suspend")
        self.assert_suspended()
        self.run_op("suspend")
        self.assert_suspended()
        self.run_op("resume")
        self.assertFalse(self.marker.exists())
        self.assertEqual(self.caddy.read_text(), "running")
        self.run_op("resume")
        self.assertEqual(self.state.read_text(), "current previous\n")
        mutations = [c for c in self.compose_commands() if c[0] not in ("ps", "config")]
        self.assertEqual(mutations, [["stop", "caddy"], ["stop", "caddy"], ["up", "-d", "--no-deps", "--pull", "never", "caddy"]])

    def test_suspend_failure_keeps_marker(self):
        self.run_op("suspend", success=False, TEST_STOP_FAIL="1")
        self.assertTrue(self.marker.exists())
        self.run_op("suspend", success=False, TEST_STOP_STUCK="1")
        self.assertTrue(self.marker.exists())
        self.run_op("suspend")
        self.assert_suspended()

    def test_resume_failure_stops_caddy(self):
        self.run_op("suspend")
        for env in ({"TEST_START_FAIL": "1"}, {"TEST_CURL_FAIL": "1"}, {"TEST_HTTP_CODE": "302"}):
            with self.subTest(env=env):
                self.run_op("resume", success=False, **env)
                self.assert_suspended()
        self.run_op("resume")
        self.assertFalse(self.marker.exists())

    def test_suspended_deploy_rollback_and_recover(self):
        self.run_op("suspend")
        self.run_op("deploy", "new", str(self.root / "bundle"))
        self.assertEqual(self.state.read_text(), "new current\n")
        self.assert_suspended()
        self.run_op("rollback")
        self.assertEqual(self.state.read_text(), "current new\n")
        self.assert_suspended()
        self.pending.write_text("new\n")
        self.run_op("recover")
        self.assertFalse(self.pending.exists())
        self.assert_suspended()
        self.assertEqual(self.state.read_text(), "current new\n")
        for cmd in [c for c in self.compose_commands() if c[0] == "up"]:
            self.assertEqual(cmd[-3:], ["db", "api", "web"])
        self.run_op("resume")
        self.assertEqual(self.caddy.read_text(), "running")

    def test_failed_suspended_deploy_recovers_without_publication(self):
        self.run_op("suspend")
        self.run_op("deploy", "new", str(self.root / "bundle"), success=False, TEST_PRIVATE_FAIL="1")
        self.assert_suspended()
        self.assertEqual(self.state.read_text(), "current previous\n")
        self.assertFalse(self.pending.exists())

    def test_pending_and_lock_block_publication_changes(self):
        self.pending.write_text("previous\n")
        for op in ("suspend", "resume"):
            self.run_op(op, success=False)
        self.assertFalse(self.marker.exists())
        self.pending.unlink()
        with (self.root / "deploy.lock").open("w") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            for op in ("suspend", "resume"):
                self.run_op(op, success=False)
        self.assertEqual(self.commands(), [])

    def test_missing_release_and_extra_arguments_rejected(self):
        for op in ("suspend", "resume"):
            self.run_op(op, "unexpected", success=False)
        self.state.unlink()
        for op in ("suspend", "resume"):
            self.run_op(op, success=False)
        self.assertEqual(self.commands(), [])

    def test_normal_deploy_still_publishes(self):
        self.run_op("deploy", "new", str(self.root / "bundle"))
        self.assertEqual(self.state.read_text(), "new current\n")
        self.assertEqual(self.caddy.read_text(), "running")
        self.assertFalse(self.marker.exists())


if __name__ == "__main__":
    unittest.main()
