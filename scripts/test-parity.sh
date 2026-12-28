#!/usr/bin/env bash
# Offline parity check. Use only trusted copies of the installers.
# bash test-parity.sh path/to/upstream.sh path/to/getting-started.sh
set -euo pipefail
if [[ $# != 2 ]]; then
  echo "Usage: bash $0 upstream.sh getting-started.sh" >&2
  exit 2
fi

base=$(cd "${TMPDIR:-/tmp}" && pwd -P)
tmp=$(mktemp -d "$base/netbird-parity.XXXXXXXX")
trap '[[ $tmp == "$base"/netbird-parity.???????? ]] && rm -rf -- "$tmp"' EXIT
cp -- "$1" "$tmp/upstream.sh"
cp -- "$2" "$tmp/ru.sh"

# Start each run with an empty environment. Never contact DNS, Docker or the network.
cat > "$tmp/run.sh" <<'STUBS'
set -e
export NETBIRD_NON_INTERACTIVE=true NETBIRD_DOMAIN=nb.example.test
export NETBIRD_LETSENCRYPT_EMAIL=admin@example.test DASHBOARD_IMAGE=example/dashboard:test
export DOCKER_HOST=unix://"$PWD/mock.sock"
getent() { :; }
sleep() { :; }
jq() { :; }
curl() { printf 'curl %s\n' "$*" >> calls.trace; }
openssl() {
  printf 'openssl %s\n' "$*" >> calls.trace
  case "$*" in
    'rand -base64 32') echo AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA= ;;
    'rand -hex 32') printf '%064d\n' 0 ;;
    *) return 1 ;;
  esac
}
docker() {
  printf 'docker %s\n' "$*" >> calls.trace
  case "$*" in
    'ps '*) printf 'mock\ttraefik\t*:443->443/tcp\n' ;;
    'compose exec -T netbird-server '*) echo 'Token: test-token' ;;
    'compose exec -T crowdsec cscli bouncers add '*) echo test-key ;;
    'compose version'|'compose up -d'*|'compose exec -T crowdsec cscli lapi status') ;;
    *) return 1 ;;
  esac
}
# Minimal Git Bash distributions lack these two coreutils.
if ! command -v install >/dev/null; then install() { [[ $3 == /dev/null ]] && : > "$4"; }; fi
if ! command -v chmod >/dev/null; then chmod() { :; }; fi
source "$1"
init_environment
grep -qF "image: $DASHBOARD_IMAGE" docker-compose.yml
grep -qF 'docker compose up -d' calls.trace
test -s dashboard.env && test -s config.yaml
STUBS

compare() {
  local name=$1 variant
  shift
  for variant in upstream ru; do
    mkdir "$tmp/$name-$variant"
    (
      cd "$tmp/$name-$variant"
      env -i PATH=/usr/bin:/bin "$@" "$BASH" ../run.sh "../$variant.sh"
    ) > "$tmp/$name-$variant.log" 2>&1 || {
      cat "$tmp/$name-$variant.log" >&2
      exit 1
    }
  done
  diff -ru "$tmp/$name-upstream" "$tmp/$name-ru"
  echo "OK $name"
}

for mode in 0 1 2 3 4 5; do
  compare "proxy-$mode" NETBIRD_REVERSE_PROXY_TYPE="$mode"
done
for mode in 2 3 4; do
  compare "proxy-$mode-network" NETBIRD_REVERSE_PROXY_TYPE="$mode" NETBIRD_EXTERNAL_PROXY_NETWORK=edge
done
compare traefik-external NETBIRD_REVERSE_PROXY_TYPE=1 NETBIRD_TRAEFIK_EXTERNAL_NETWORK=edge \
  NETBIRD_TRAEFIK_ENTRYPOINT=secure NETBIRD_TRAEFIK_CERTRESOLVER=letsencrypt
compare agent NETBIRD_AGENT_NETWORK=true
compare crowdsec NETBIRD_ENABLE_PROXY=true NETBIRD_ENABLE_CROWDSEC=true
compare appsec NETBIRD_ENABLE_PROXY=true NETBIRD_ENABLE_CROWDSEC=true NETBIRD_ENABLE_CROWDSEC_APPSEC=true
