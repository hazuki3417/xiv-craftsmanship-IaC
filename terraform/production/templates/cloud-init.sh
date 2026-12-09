#!/usr/bin/env bash
set -Eeuo pipefail
export DEBIAN_FRONTEND=noninteractive
umask 022

# Ubuntu official AWS images normally include the SSM Agent snap.
if ! snap list amazon-ssm-agent >/dev/null 2>&1; then
  snap install amazon-ssm-agent --classic
fi
snap start --enable amazon-ssm-agent

apt-get update -o Acquire::Retries=5
apt-get install -y ca-certificates curl python3 util-linux openssl
install -m 0755 -d /etc/apt/keyrings
curl --fail --silent --show-error --location --retry 5 \
  https://download.docker.com/linux/ubuntu/gpg \
  -o /etc/apt/keyrings/docker.asc
chmod a+r /etc/apt/keyrings/docker.asc

. /etc/os-release
printf 'deb [arch=%s signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu %s stable\n' \
  "$(dpkg --print-architecture)" "$VERSION_CODENAME" \
  > /etc/apt/sources.list.d/docker.list

apt-get update -o Acquire::Retries=5
apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

# Bound Docker stdout/stderr logs to avoid exhausting the root disk.
install -d -m 0755 /etc/docker
cat > /etc/docker/daemon.json <<'JSON'
{
  "log-driver": "local"
}
JSON
systemctl enable --now docker.service containerd.service
systemctl restart docker.service
install -d -m 0700 -o root -g root /opt/xiv-craftsmanship
docker info >/dev/null
docker compose version
