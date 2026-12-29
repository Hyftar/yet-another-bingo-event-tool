#!/usr/bin/env bash
# Sets up a GitHub Actions runner to reach the server: an SSH host and a Docker
# context, both called "yabet-server". Run by .github/workflows/deploy.yml.
#
#   DEPLOY_HOST      address of the server, reachable from the internet
#   DEPLOY_SSH_KEY   private key, without a passphrase, of a user allowed to use Docker
#   DEPLOY_HOST_KEY  public key of the server ("ssh-ed25519 AAAA..."), so that the
#                    settings are not handed to a machine posing as it
#   DEPLOY_USER      defaults to "hyftar"
#   DEPLOY_PORT      defaults to 22
set -euo pipefail

for name in DEPLOY_HOST DEPLOY_SSH_KEY DEPLOY_HOST_KEY; do
  if [[ -z "${!name:-}" ]]; then
    echo "::error::$name is not set in the Production environment (see the README)."
    exit 1
  fi
done

umask 077
mkdir -p ~/.ssh

# A key pasted on Windows, or without its last line break, is refused as malformed.
printf '%s\n' "$DEPLOY_SSH_KEY" | tr -d '\r' > ~/.ssh/yabet_deploy
printf 'yabet-server %s\n' "$DEPLOY_HOST_KEY" > ~/.ssh/yabet_known_hosts

# One connection is kept open and shared, because Docker opens many.
cat >> ~/.ssh/config <<EOF
Host yabet-server
  HostName ${DEPLOY_HOST}
  User ${DEPLOY_USER:-hyftar}
  Port ${DEPLOY_PORT:-22}
  IdentityFile ~/.ssh/yabet_deploy
  IdentitiesOnly yes
  BatchMode yes
  HostKeyAlias yabet-server
  UserKnownHostsFile ~/.ssh/yabet_known_hosts
  StrictHostKeyChecking yes
  ConnectTimeout 15
  ControlMaster auto
  ControlPath ~/.ssh/yabet-%C
  ControlPersist 60
EOF

if ! ssh yabet-server docker version --format '{{.Server.Version}}'; then
  echo "::error::Cannot use Docker on the server over SSH. The reason is just above."
  exit 1
fi

docker context create yabet-server --docker "host=ssh://yabet-server"
