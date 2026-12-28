#!/usr/bin/env bash
# No daemon or network. Requires Bash, jq, sha256sum and a Compose v2+ CLI.
set -eo pipefail
script=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
root=$(cd "$script/.." && pwd -P)
installer="$root/getting-started.sh"
export NETBIRD_RU_ARCHIVE="$root/installer/dashboard-ru.tar.gz"
temp=$(mktemp -d)
trap 'rm -rf -- "$temp"' EXIT
cd "$temp"
export DOCKER_HOST="unix://$temp/nonexistent"
export NETBIRD_NON_INTERACTIVE=true NETBIRD_DOMAIN=nb.example.test NETBIRD_LETSENCRYPT_EMAIL=admin@example.test
unset DASHBOARD_IMAGE COMPOSE_FILE COMPOSE_PROJECT_NAME
source "$installer"
if command -v docker-compose >/dev/null; then
  real_compose() { command docker-compose "$@"; }
else
  real_compose() { command docker compose "$@"; }
fi
sleep() { :; }
getent() { :; }
openssl() { echo AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=; }
curl() {
  case "$1" in
    -sk) return 0 ;;
    -fsSL) [[ "$4" == "$RU_URL" && "$5" == -o ]] && cp "$root/installer/dashboard-ru.tar.gz" "$6" ;;
    *) return 1 ;;
  esac
}
docker() {
  echo "$*" >> trace
  case "$*" in
    'compose config --format json') real_compose config --format json ;;
    'compose ps -q dashboard') echo mock-container ;;
    'inspect --format {{.Config.Image}} mock-container') echo netbirdio/dashboard:latest ;;
    'inspect --format {{.Image}} mock-container'|'image inspect --format {{.Id}} netbirdio/dashboard:latest') echo sha256:old ;;
    *'project.config_files'*) echo "$PWD/docker-compose.yml" ;;
    'compose up --help') echo --wait-timeout ;;
    'ps -a --filter '*) echo "${OTHER_CONTAINER:-}" ;;
    'image inspect '*'ru.naitlab.dashboard.sha256'*) [[ -e built ]] && echo "$RU_SHA256" ;;
    'build '*)
      test -s "${!#}/dashboard.tar.gz"
      grep -q '^FROM netbirdio/dashboard:.*@sha256:' "${!#}/Dockerfile"
      [[ "${FAIL_BUILD:-}" != yes ]] && touch built
      ;;
    'image inspect '*|'compose version'|'compose up -d') ;;
    'compose up -d --no-deps --no-build --pull never --wait --wait-timeout 60 dashboard')
      [[ "${FAIL_UP:-}" != yes || ! -e compose.override.yaml ]] ;;
    *) echo "Unexpected command: docker $*" >&2; return 1 ;;
  esac
}

for proxy in 0 1 2 3 4 5; do
  mkdir "$proxy"
  (
    cd "$proxy"
    export NETBIRD_REVERSE_PROXY_TYPE=$proxy
    ru_main > log
    real_compose config --format json | jq -e --arg img "$RU_IMAGE" \
      '.services.dashboard | .image == $img and .pull_policy == "never"' >/dev/null
    test -s config.yaml && test -s dashboard.env
    grep -q 'Готово' log
  )
  echo "OK Compose $proxy"
done

mkdir occupied
(
  cd occupied
  set +e
  ( set -e; OTHER_CONTAINER=netbird-dashboard ru_main ) > rejected.log 2>&1
  status=$?
  set -e
  [[ $status != 0 && ! -e docker-compose.yml && ! -e built ]]
  grep -q 'уже есть контейнеры' rejected.log
)
echo "OK existing server in another folder"

mkdir existing
cd existing
cat > docker-compose.yml <<'YAML'
services:
  dashboard:
    image: netbirdio/dashboard:latest
    environment:
      AUTH_CLIENT_ID: unchanged
    ports:
      - "127.0.0.1:8080:80"
  netbird-server:
    image: netbirdio/netbird-server:latest
YAML
cp docker-compose.yml original
# Run failures in a separate shell: "if ru_main" would disable Bash errexit.
reject() {
  local status=0
  set +e
  ( set -e; ru_main "$@" ) > rejected.log 2>&1
  status=$?
  set -e
  if [[ $status == 0 ]]; then echo "Unexpected success: $*" >&2; exit 1; fi
  cmp original docker-compose.yml
}
reject
test ! -e trace
echo "OK protecting existing files"
NETBIRD_RU_ARCHIVE=original reject --dashboard-only
grep -q 'Контрольная сумма' rejected.log
test ! -e compose.override.yaml
if grep -q '^build ' trace; then exit 1; fi
echo "OK rejected corrupt archive"
FAIL_BUILD=yes reject --dashboard-only
test ! -e compose.override.yaml
if grep -q '^compose up -d' trace; then exit 1; fi
echo "OK failed build"
FAIL_UP=yes reject --dashboard-only
test ! -e compose.override.yaml
test "$(grep -c '^compose up -d' trace)" = 2
rm -f built
echo "OK rollback"
NETBIRD_RU_ARCHIVE='' ru_main --dashboard-only
cmp original docker-compose.yml
test -s compose.override.yaml
test "$(grep -c '^compose up -d' trace)" = 3
cp compose.override.yaml kept
reject --dashboard-only
cmp kept compose.override.yaml
test "$(grep -c '^compose up -d' trace)" = 3
echo "OK existing server and repeat run"
