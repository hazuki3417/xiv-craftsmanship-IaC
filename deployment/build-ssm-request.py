#!/usr/bin/env python3
"""Build a small, secret-free Run Command request from reviewed release files."""
import base64
import io
import json
import os
from pathlib import Path
import re
import shlex
import sys
import tarfile

ROOT = Path(__file__).resolve().parent
REPOS = {
    "CADDY_IMAGE": "docker.io/library/caddy",
    "WEB_IMAGE": "ghcr.io/hazuki3417/xiv-craftsmanship-web",
    "API_IMAGE": "ghcr.io/hazuki3417/xiv-craftsmanship-api",
    "DB_IMAGE": "ghcr.io/hazuki3417/xiv-craftsmanship-db",
}


def build():
    operation = os.environ["OPERATION"]
    if operation not in {"deploy", "rollback", "recover", "suspend", "resume"}:
        raise ValueError("Invalid operation")
    instance = os.environ["EC2_INSTANCE_ID"]
    if not re.fullmatch(r"i-(?:[0-9a-f]{8}|[0-9a-f]{17})", instance):
        raise ValueError("Invalid instance ID")
    entries = {"deploy.sh": (ROOT / "deploy.sh").read_bytes()}
    if operation == "deploy":
        domain = os.environ["DOMAIN_NAME"]
        if not re.fullmatch(r"(?=.{1,253}$)(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?", domain):
            raise ValueError("Invalid domain")
        release = os.environ["RELEASE_ID"]
        if not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9._-]{0,79}", release):
            raise ValueError("Invalid release ID")
        values = [f"DOMAIN_NAME={domain}"]
        for key, repo in REPOS.items():
            digest = os.environ[key.replace("_IMAGE", "_DIGEST")]
            if not re.fullmatch(r"sha256:[0-9a-f]{64}", digest) or digest == "sha256:" + "0" * 64:
                raise ValueError(f"Invalid {key} digest")
            values.append(f"{key}={repo}@{digest}")
        entries["release.env"] = ("\n".join(values) + "\n").encode()
        for name in ("compose.yaml", "Caddyfile", "db-ready.sh", "validate-release.sh"):
            entries[name] = (ROOT / name).read_bytes()

    archive = io.BytesIO()
    with tarfile.open(fileobj=archive, mode="w:gz") as tar:
        for name, content in entries.items():
            info = tarfile.TarInfo(name)
            info.size = len(content)
            info.mode = 0o600
            tar.addfile(info, io.BytesIO(content))
    payload = base64.b64encode(archive.getvalue()).decode("ascii")
    script = [
        "set -eu",
        "umask 077",
        "timeout 300 cloud-init status --wait",
        "work=$(mktemp -d /opt/xiv-craftsmanship/.cd.XXXXXXXX)",
        """trap 'rm -rf -- "$work"' EXIT""",
        f"printf %s {shlex.quote(payload)} | base64 -d | tar -xz -C \"$work\"",
    ]
    if operation == "deploy":
        script.extend([
            'cp "$work/release.env" "$work/.env"',
            # Generate the password on the host; never include it in SSM parameters.
            """printf 'DB_PASSWORD=%s\\n' "$(openssl rand -hex 32)" >> "$work/.env" """,
            f'bash "$work/deploy.sh" deploy {shlex.quote(release)} "$work"',
        ])
    else:
        script.append(f'bash "$work/deploy.sh" {operation}')
    # AWS-RunShellScript uses a shell; explicitly invoke bash for the wrapper.
    command = "bash -c " + shlex.quote("\n".join(script))
    if len(command.encode()) > 20000:
        raise ValueError("Run Command payload exceeds conservative size limit")
    return {
        "DocumentName": "AWS-RunShellScript",
        "InstanceIds": [instance],
        "Comment": f"xiv-craftsmanship {operation}",
        "TimeoutSeconds": 120,
        "Parameters": {"commands": [command], "executionTimeout": ["3300"]},
    }


if __name__ == "__main__":
    try:
        json.dump(build(), sys.stdout)
    except (KeyError, ValueError) as exc:
        sys.exit(f"Invalid release request: {exc}")
