#!/usr/bin/env bash
# Deploys (or updates) the YABET stack on a Docker Swarm, and waits until it runs.
#
# Run by .github/workflows/deploy.yml, which has the settings: they come from the
# environment, and deploy/stack.yaml says which. The Docker context to deploy to is
# DEPLOY_CONTEXT, and YABET_IMAGE the image.
set -euo pipefail

cd "$(dirname "$0")/.."

: "${DEPLOY_CONTEXT:?set DEPLOY_CONTEXT to the Docker context of the server}"
: "${YABET_IMAGE:?set YABET_IMAGE to the image to deploy}"
stack="${STACK_NAME:-yabet}"

missing=()
for name in DB_USER DB_PASSWORD DB_NAME SECRET_KEY_BASE TOKEN_SIGNING_SECRET PHX_HOST; do
  [[ -n "${!name:-}" ]] || missing+=("$name")
done
if ((${#missing[@]})); then
  echo "::error::Not set, or not of the right kind (secret or variable, see the README): ${missing[*]}"
  exit 1
fi

# A password can hold characters that mean something in a URL.
encode() {
  local LC_ALL=C text="$1" out="" char i
  for ((i = 0; i < ${#text}; i++)); do
    char="${text:i:1}"
    case "$char" in
      [a-zA-Z0-9._~-]) out+="$char" ;;
      *) printf -v char '%%%02X' "$(($(printf '%d' "'$char") & 255))"; out+="$char" ;;
    esac
  done
  printf '%s' "$out"
}

# Not taken from the outside: in the stack, the database is always at db:5432.
DATABASE_URL="ecto://$(encode "$DB_USER"):$(encode "$DB_PASSWORD")@db:5432/$(encode "$DB_NAME")"
export DATABASE_URL

remote() { docker --context "$DEPLOY_CONTEXT" "$@"; }

remote stack deploy \
  --with-registry-auth \
  --resolve-image always \
  --prune \
  --detach=true \
  -c deploy/stack.yaml \
  "$stack"

# Swarm answers before anything has started, and puts the previous version back when the
# new one does not become healthy. Neither shows unless it is looked for.
echo "Waiting for ${stack}_app to be healthy..."
deadline=$((SECONDS + ${DEPLOY_TIMEOUT:-300}))
while ((SECONDS < deadline)); do
  read -r image state < <(remote service inspect "${stack}_app" --format \
    '{{.Spec.TaskTemplate.ContainerSpec.Image}} {{if .UpdateStatus}}{{.UpdateStatus.State}}{{else}}none{{end}}')

  if [[ "$state" == rollback* || "$state" == paused || "$image" != "$YABET_IMAGE"* ]]; then
    break
  fi

  # A task only counts as running once its health check has passed. Its image is checked
  # too, since for a moment after the update was asked for there is only the old one.
  tasks=$(remote service ps "${stack}_app" --no-trunc --filter desired-state=running --format '{{.Image}} {{.CurrentState}}')
  if [[ "$state" != updating && "$tasks" == *"$YABET_IMAGE Running"* ]]; then
    echo "Deployed $YABET_IMAGE"
    exit 0
  fi
  sleep 3
done

echo "::error::The new version did not become healthy. Its state and last tries:"
remote service ps "${stack}_app" --no-trunc --format '{{.Name}} {{.CurrentState}} {{.Error}}' | head -10
echo "Its log is on the server: docker service logs ${stack}_app"
exit 1
