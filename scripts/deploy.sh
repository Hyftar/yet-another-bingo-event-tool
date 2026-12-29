#!/usr/bin/env bash
# Asks the server to deploy a commit. Run by .github/workflows/deploy.yml.
#
# The deploy key can only do one thing on the server, which is to run its bingo-deploy
# script (declared in the server's own NixOS configuration). That takes the SHA of a
# commit on main as the command and the settings on stdin, as KEY="value" lines, then
# deploys deploy/stack.yaml and the image of that commit, and waits until it runs.
#
#   GITHUB_SHA       the commit
#   DEPLOY_HOST      address of the server, reachable from the internet
#   DEPLOY_SSH_KEY   private key, without a passphrase
#   DEPLOY_HOST_KEY  public key of the server ("ssh-ed25519 AAAA..."), so that the
#                    settings are not handed to a machine posing as it
#   DEPLOY_USER      defaults to "bingo-deploy"
#   DEPLOY_PORT      defaults to 22
set -euo pipefail

# What deploy/stack.yaml reads. The server refuses names it does not know, so a new one
# has to be added to its script as well.
settings=(
  DB_USER DB_PASSWORD DB_NAME
  SECRET_KEY_BASE TOKEN_SIGNING_SECRET CLOAK_KEY
  PHX_HOST PHX_SCHEME PHX_PORT PHX_CHECK_ORIGIN APP_PORT
  DISCORD_BOT_TOKEN
  WOM_API_KEY WOM_COMPETITION_ID
)

for name in GITHUB_SHA DEPLOY_HOST DEPLOY_SSH_KEY DEPLOY_HOST_KEY; do
  if [[ -z "${!name:-}" ]]; then
    echo "::error::$name is not set in the Production environment (see the README)."
    exit 1
  fi
done

# Blank ones are left out: the stack has a default, or the server says what is missing.
lines=""
for name in "${settings[@]}"; do
  value="${!name:-}"
  # Pasting can leave a line break at the end. One in the middle is a mistake.
  value="${value%$'\n'}"
  value="${value%$'\r'}"
  if [[ "$value" == *$'\n'* ]]; then
    echo "::error::The setting $name has several lines."
    exit 1
  fi
  # The server takes off one pair of quotes, and everything inside literally.
  [[ -z "$value" ]] || lines+="$name=\"$value\""$'\n'
done

umask 077
files="$(mktemp -d)"
# A key pasted on Windows, or without its last line break, is refused as malformed.
printf '%s\n' "$DEPLOY_SSH_KEY" | tr -d '\r' > "$files/key"
printf 'yabet-server %s\n' "$DEPLOY_HOST_KEY" > "$files/known_hosts"

printf '%s' "$lines" | ssh \
  -i "$files/key" \
  -p "${DEPLOY_PORT:-22}" \
  -o IdentitiesOnly=yes \
  -o BatchMode=yes \
  -o ConnectTimeout=20 \
  -o ServerAliveInterval=30 \
  -o HostKeyAlias=yabet-server \
  -o UserKnownHostsFile="$files/known_hosts" \
  -o StrictHostKeyChecking=yes \
  "${DEPLOY_USER:-bingo-deploy}@$DEPLOY_HOST" "$GITHUB_SHA"
