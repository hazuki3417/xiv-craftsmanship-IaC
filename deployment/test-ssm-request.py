import base64
import io
import os
from pathlib import Path
import shlex
import subprocess
import tarfile
import unittest
from unittest.mock import patch
import importlib.util

spec = importlib.util.spec_from_file_location("builder", Path(__file__).with_name("build-ssm-request.py"))
builder = importlib.util.module_from_spec(spec)
spec.loader.exec_module(builder)
ENV = {
    "OPERATION": "deploy",
    "EC2_INSTANCE_ID": "i-0123456789abcdef0",
    "DOMAIN_NAME": "xiv-craftsmanship.com",
    "RELEASE_ID": "test-1",
    **{key.replace("_IMAGE", "_DIGEST"): "sha256:" + "a" * 64 for key in builder.REPOS},
}


class RequestTest(unittest.TestCase):
    def request(self, **overrides):
        with patch.dict(os.environ, ENV | overrides, clear=True):
            return builder.build()

    def test_deploy_payload(self):
        request = self.request()
        self.assertEqual(request["InstanceIds"], [ENV["EC2_INSTANCE_ID"]])
        command = request["Parameters"]["commands"][0]
        args = shlex.split(command)
        self.assertEqual(args[:2], ["bash", "-c"])
        subprocess.run(["bash", "-n", "-c", args[2]], check=True)
        line = next(line for line in args[2].splitlines() if line.startswith("printf %s "))
        payload = shlex.split(line)[2]
        with tarfile.open(fileobj=io.BytesIO(base64.b64decode(payload))) as archive:
            self.assertEqual(set(archive.getnames()), {
                "deploy.sh", "release.env", "compose.yaml", "Caddyfile",
                "db-ready.sh", "validate-release.sh",
            })
            env = archive.extractfile("release.env").read().decode()
            self.assertNotIn("DB_PASSWORD", env)
            self.assertIn(ENV["WEB_DIGEST"], env)

    def test_non_deploy_operations(self):
        for operation in ("rollback", "recover", "suspend", "resume"):
            with self.subTest(operation=operation):
                with patch.dict(os.environ, {"OPERATION": operation, "EC2_INSTANCE_ID": ENV["EC2_INSTANCE_ID"]}, clear=True):
                    request = builder.build()
                command = request["Parameters"]["commands"][0]
                script = shlex.split(command)[2]
                subprocess.run(["bash", "-n", "-c", script], check=True)
                self.assertTrue(script.endswith(operation))
                line = next(line for line in script.splitlines() if line.startswith("printf %s "))
                with tarfile.open(fileobj=io.BytesIO(base64.b64decode(shlex.split(line)[2]))) as archive:
                    self.assertEqual(archive.getnames(), ["deploy.sh"])
                self.assertEqual(request["Comment"], f"xiv-craftsmanship {operation}")

    def test_invalid_input(self):
        for overrides in (
            {"WEB_DIGEST": "latest"}, {"DB_DIGEST": "sha256:" + "0" * 64},
            {"DOMAIN_NAME": "evil.example; command"}, {"RELEASE_ID": "../bad"},
            {"EC2_INSTANCE_ID": "invalid"}, {"OPERATION": "other"},
        ):
            with self.subTest(overrides=overrides), self.assertRaises(ValueError):
                self.request(**overrides)


if __name__ == "__main__":
    unittest.main()
