#!/bin/bash
# NetBird Dashboard RU — неофициальная русская версия установщика NetBird.
# Based on https://github.com/netbirdio/netbird/releases/download/v0.86.1/getting-started.sh
# SHA256 4adf89892b2806521f36ea20cf985d04695314d6a5a7b2112253db90dee28b11
# Changes: Russian messages, local dashboard image, safe path for existing installations.
# SPDX-License-Identifier: BSD-3-Clause
# Copyright (c) 2022-2026 NetBird GmbH & AUTHORS
#
# Redistribution and use in source and binary forms, with or without modification, are permitted provided that the following conditions are met:
#
# 1. Redistributions of source code must retain the above copyright notice, this list of conditions and the following disclaimer.
#
# 2. Redistributions in binary form must reproduce the above copyright notice, this list of conditions and the following disclaimer in the documentation and/or other materials provided with the distribution.
#
# 3. Neither the name of the copyright holder nor the names of its contributors may be used to endorse or promote products derived from this software without specific prior written permission.
#
# THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

set -e

# NetBird Getting Started with Embedded IdP (Dex)
# This script sets up NetBird with the embedded Dex identity provider
# No separate Dex container or reverse proxy needed - IdP is built into management server

# Sed pattern to strip base64 padding characters
SED_STRIP_PADDING='s/=//g'

# Constants for repeated string literals
readonly MSG_STARTING_SERVICES="\nЗапуск сервисов NetBird\n"
readonly MSG_DONE="\nГотово!\n"
readonly MSG_NEXT_STEPS="Что дальше"
readonly MSG_SEPARATOR="=========================================="

############################################
# Utility Functions
############################################

check_docker_sock_perms() {
  local sock="${DOCKER_HOST:-unix:///var/run/docker.sock}"
  sock="${sock#unix://}"

  if [[ ! -S "$sock" ]]; then
    return 0
  fi

  if [[ ! -r "$sock" ]] || [[ ! -w "$sock" ]]; then
    local group
    if [[ "${OSTYPE}" == "darwin"* ]]; then
      group="$(stat -f '%Sg' "$sock")"
    else
      group="$(stat -c '%G' "$sock")"
    fi

    echo "Нет доступа к сокету Docker $sock" > /dev/stderr
    echo "" > /dev/stderr
    echo "Права доступа к сокету" > /dev/stderr
    ls -l "$sock" > /dev/stderr
    echo "" > /dev/stderr

    if [[ "$group" == "docker" ]]; then
      echo "Возможно, вам нужно добавить свою учётную запись в группу '$group'." > /dev/stderr
      echo "  sudo usermod -aG $group \"$USER\"" > /dev/stderr
      echo "Затем войдите в систему заново или выполните следующую команду в текущем сеансе." > /dev/stderr
      echo "  newgrp $group" > /dev/stderr
      echo "Команда newgrp действует только в текущем сеансе. После usermod членство в группе сохраняется и при следующих входах." > /dev/stderr
    else
      echo "Сокет Docker принадлежит группе '$group'. Стандартная группа для Docker — 'docker'." > /dev/stderr
      echo "В целях безопасности установщик не предлагает добавлять вашу учётную запись в группу '$group'." > /dev/stderr
      echo "Запустите скрипт с нужными правами (например, через sudo) или настройте доступ через группу 'docker' по инструкции Docker." > /dev/stderr
      echo "  https://docs.docker.com/engine/install/linux-postinstall/" > /dev/stderr
    fi

    exit 1
  fi
  return 0
}

check_docker_compose() {
  if ! command -v docker &> /dev/null && ! command -v docker-compose &> /dev/null; then
    echo "Docker не установлен или отсутствует в PATH. См. инструкцию по установке https://docs.docker.com/engine/install/" > /dev/stderr
    exit 1
  fi

  if docker compose version &> /dev/null; then
    echo "docker compose"
    return
  fi
  if command -v docker-compose &> /dev/null && docker-compose version &> /dev/null; then
    echo "docker-compose"
    return
  fi

  echo "Docker Compose не установлен или отсутствует в PATH. См. инструкцию по установке https://docs.docker.com/compose/install/" > /dev/stderr
  exit 1
}

check_jq() {
  if ! command -v jq &> /dev/null
  then
    echo "Утилита jq не установлена или отсутствует в PATH. Установите её через пакетный менеджер, например командой sudo apt install jq" > /dev/stderr
    exit 1
  fi
  return 0
}

check_traefik_image() {
  local image="${TRAEFIK_IMAGE##*/}" major minor patch

  # A version tag cannot establish which release a digest points to.
  if [[ "$TRAEFIK_IMAGE" == *@* ||
    ! "$image" =~ ^[^:@]+:v?([0-9]+)(\.([0-9]+)(\.([0-9]+))?)?$ ]]; then
    echo "Не удалось проверить TRAEFIK_IMAGE=$TRAEFIK_IMAGE." >&2
    echo "Укажите числовой тег версии Traefik (v3.7.13 или новее) без хеша образа." >&2
    return 1
  fi
  major=$((10#${BASH_REMATCH[1]}))
  minor=$((10#${BASH_REMATCH[3]:-0}))
  patch=$((10#${BASH_REMATCH[5]:-0}))
  if (( major < 3 || (major == 3 && minor < 7) || (major == 3 && minor == 7 && patch < 13) )); then
    echo "Образ TRAEFIK_IMAGE=$TRAEFIK_IMAGE несовместим с этой конфигурацией." >&2
    echo "Используйте Traefik v3.7.13 или новее. В этой версии есть aliasHeadersStrategy и исправлена ошибка очистки заголовков." >&2
    return 1
  fi
  return 0
}

get_main_ip_address() {
  if [[ "$OSTYPE" == "darwin"* ]]; then
    interface=$(route -n get default | grep 'interface:' | awk '{print $2}')
    ip_address=$(ifconfig "$interface" | grep 'inet ' | awk '{print $2}')
  else
    interface=$(ip route | grep default | awk '{print $5}' | head -n 1)
    ip_address=$(ip addr show "$interface" | grep 'inet ' | awk '{print $2}' | cut -d'/' -f1)
  fi

  echo "$ip_address"
  return 0
}

check_nb_domain() {
  local domain="$1"

  if [[ -z "$domain" ]]; then
    echo "Укажите домен NetBird. Переменная NETBIRD_DOMAIN не может быть пустой." > /dev/stderr
    return 1
  fi
  if [[ "$domain" == "use-ip" ]]; then
    return 0
  fi
  if [[ "$domain" == "netbird.example.com" ]]; then
    echo "Вместо netbird.example.com укажите свой домен в NETBIRD_DOMAIN." > /dev/stderr
    return 1
  fi
  if [[ "$domain" =~ ^[0-9.]+$ ]]; then
    echo "'$domain' — это IP-адрес. Введите 'use-ip' для установки по IP этого сервера через HTTP или полное доменное имя для получения TLS-сертификата." > /dev/stderr
    return 1
  fi
  if [[ ! "$domain" =~ ^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)+$ ]]; then
    echo "'$domain' — некорректное доменное имя. В имени должна быть хотя бы одна точка, как в netbird.my-domain.com. Не добавляйте протокол, порт или точку в конце." > /dev/stderr
    return 1
  fi
  return 0
}

check_domain_resolves() {
  local domain="$1"
  if command -v getent &> /dev/null && getent hosts "$domain" &> /dev/null; then return 0; fi
  if command -v host &> /dev/null && host "$domain" &> /dev/null; then return 0; fi
  if command -v dig &> /dev/null && [[ -n "$(dig +short "$domain" 2>/dev/null)" ]]; then return 0; fi
  if command -v nslookup &> /dev/null && nslookup "$domain" &> /dev/null; then return 0; fi
  return 1
}

# Non-interactive configuration
# ------------------------------
# Every prompt below can be pre-answered with an environment variable, so the
# script runs unattended (cloud-init, CI, Terraform, curl | bash). resolve()
# is the single place that decides env var vs prompt vs default; the read_*
# helpers stay pure prompts.
#
# Supported env vars:
#   NETBIRD_DOMAIN                    domain/FQDN (required)
#   NETBIRD_LETSENCRYPT_EMAIL         ACME email (required for built-in Traefik)
#   NETBIRD_AGENT_NETWORK             true enables the agent-network preset
#   NETBIRD_REVERSE_PROXY_TYPE        0-5 (default 0 = built-in Traefik)
#   NETBIRD_ENABLE_PROXY              true/false (default false)
#   NETBIRD_ENABLE_CROWDSEC           true/false (default false)
#   NETBIRD_ENABLE_CROWDSEC_APPSEC    true/false (default false; requires NETBIRD_ENABLE_CROWDSEC=true,
#                                     which needs built-in Traefik (type 0) and NETBIRD_ENABLE_PROXY=true)
#   NETBIRD_TRAEFIK_EXTERNAL_NETWORK  external-Traefik network (type 1)
#   NETBIRD_TRAEFIK_ENTRYPOINT        external-Traefik entrypoint (type 1, default websecure)
#   NETBIRD_TRAEFIK_CERTRESOLVER      external-Traefik cert resolver (type 1)
#   NETBIRD_BIND_LOCALHOST_ONLY       true/false (default true, types 2-5)
#   NETBIRD_EXTERNAL_PROXY_NETWORK    docker network to join (types 2-4)
#   NETBIRD_TRUSTED_PEERS             reverse proxy address management sees (default: built-in Traefik's IP, empty for types 1-5)
#   NETBIRD_NON_INTERACTIVE           true forces unattended mode even with a TTY

# tty_available succeeds only when we may prompt: never when the operator has
# set NETBIRD_NON_INTERACTIVE=true, otherwise only when /dev/tty can actually
# be opened. A PTY can be attached in automation (CI runners, some
# provisioners), so the env override is the authoritative signal and the
# /dev/tty probe is the fallback. /dev/tty is a world-rw device node even with
# no terminal, so a permission test ([ -r ]) is not enough - we must open it.
tty_available() {
  [[ "${NETBIRD_NON_INTERACTIVE:-}" == "true" ]] && return 1
  { true < /dev/tty; } 2>/dev/null
}

# resolve ENV_VAR_NAME DEFAULT PROMPT_FN [prompt args...]
#   env var set and non-empty -> its value
#   interactive               -> PROMPT_FN "$@" (prompt behavior unchanged)
#   otherwise                 -> DEFAULT, or abort when DEFAULT is "required"
resolve() {
  local env_name="$1" default="$2" prompt_fn="$3"
  shift 3
  local env_value="${!env_name:-}"
  if [[ -n "$env_value" ]]; then
    echo "$env_value"
  elif tty_available; then
    "$prompt_fn" "$@"
  elif [[ "$default" == "required" ]]; then
    echo "Для установки без диалога задайте переменную $env_name." > /dev/stderr
    exit 1
  else
    echo "$default"
  fi
  return 0
}

validate_boolean_env() {
  local env_name="$1"
  case "${!env_name:-}" in
    "" | true | false) return 0 ;;
    *)
      echo "Допустимые значения $env_name — true или false." > /dev/stderr
      exit 1
      ;;
  esac
}

read_nb_domain() {
  READ_NETBIRD_DOMAIN=""
  echo -n "Введите домен для NetBird (например, netbird.my-domain.com): " > /dev/stderr
  read -r READ_NETBIRD_DOMAIN < /dev/tty
  if ! check_nb_domain "$READ_NETBIRD_DOMAIN"; then
    read_nb_domain
    return
  fi

  if [[ "$READ_NETBIRD_DOMAIN" != "use-ip" ]] && ! check_domain_resolves "$READ_NETBIRD_DOMAIN"; then
    local confirm=""
    echo "" > /dev/stderr
    echo "Внимание! На этом сервере не удалось получить IP-адрес домена '$READ_NETBIRD_DOMAIN' через DNS." > /dev/stderr
    echo "Пока DNS не заработает, получить TLS-сертификат и подключить клиентов не удастся." > /dev/stderr
    echo -n "Всё равно продолжить? [y/N]: " > /dev/stderr
    read -r confirm < /dev/tty
    if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
      read_nb_domain
      return
    fi
  fi

  echo "$READ_NETBIRD_DOMAIN"
  return 0
}

read_reverse_proxy_type() {
  echo "" > /dev/stderr
  echo "Какой обратный прокси вы будете использовать?" > /dev/stderr
  echo "  [0] Traefik (рекомендуется, в составе Docker Compose, автоматический TLS)" > /dev/stderr
  echo "  [1] Уже установленный Traefik (добавить метки для маршрутизации)" > /dev/stderr
  echo "  [2] Nginx (создать шаблон конфигурации)" > /dev/stderr
  echo "  [3] Nginx Proxy Manager (создать конфигурацию и показать инструкции)" > /dev/stderr
  echo "  [4] Внешний Caddy (создать фрагмент для Caddyfile)" > /dev/stderr
  echo "  [5] Другой прокси или ручная настройка (показать инструкцию)" > /dev/stderr
  echo "" > /dev/stderr
  echo -n "Выберите вариант [0-5] (по умолчанию 0): " > /dev/stderr
  read -r CHOICE < /dev/tty

  if [[ -z "$CHOICE" ]]; then
    CHOICE="0"
  fi

  if [[ ! "$CHOICE" =~ ^[0-5]$ ]]; then
    echo "Такого варианта нет. Введите число от 0 до 5." > /dev/stderr
    read_reverse_proxy_type
    return
  fi

  echo "$CHOICE"
  return 0
}

read_traefik_network() {
  echo "" > /dev/stderr
  echo "Если у вас уже работает Traefik, укажите имя его внешней сети." > /dev/stderr
  echo -n "Имя внешней сети (оставьте поле пустым, чтобы создать сеть 'netbird'): " > /dev/stderr
  read -r NETWORK < /dev/tty
  echo "$NETWORK"
  return 0
}

read_traefik_entrypoint() {
  echo "" > /dev/stderr
  echo "Укажите имя точки входа HTTPS в Traefik." > /dev/stderr
  echo -n "Имя точки входа HTTPS (по умолчанию websecure): " > /dev/stderr
  read -r ENTRYPOINT < /dev/tty
  if [[ -z "$ENTRYPOINT" ]]; then
    ENTRYPOINT="websecure"
  fi
  echo "$ENTRYPOINT"
  return 0
}

read_traefik_certresolver() {
  echo "" > /dev/stderr
  echo "Укажите имя службы получения сертификатов в Traefik (для автоматической настройки TLS)." > /dev/stderr
  echo "Оставьте поле пустым, если TLS обрабатывает другой сервис или у вас есть wildcard-сертификат." > /dev/stderr
  echo -n "Имя службы (например, letsencrypt): " > /dev/stderr
  read -r RESOLVER < /dev/tty
  echo "$RESOLVER"
  return 0
}

read_port_binding_preference() {
  echo "" > /dev/stderr
  echo "Ограничить доступ к портам контейнеров локальным адресом (127.0.0.1)?" > /dev/stderr
  echo "Если обратный прокси работает на этом же сервере, выберите 'y'. Так безопаснее." > /dev/stderr
  echo -n "Открыть порты только на localhost? [Y/n]: " > /dev/stderr
  read -r CHOICE < /dev/tty

  if [[ "$CHOICE" =~ ^[Nn]$ ]]; then
    echo "false"
  else
    echo "true"
  fi
  return 0
}

read_proxy_docker_network() {
  local proxy_name="$1"
  echo "" > /dev/stderr
  echo "${proxy_name} работает в Docker?" > /dev/stderr
  echo "Укажите сеть ${proxy_name}, чтобы NetBird подключился к ней." > /dev/stderr
  echo -n "Имя сети Docker (оставьте поле пустым, если прокси работает вне Docker): " > /dev/stderr
  read -r NETWORK < /dev/tty
  echo "$NETWORK"
  return 0
}

read_enable_proxy() {
  echo "" > /dev/stderr
  echo "Включить сервис NetBird Proxy?" > /dev/stderr
  echo "Он позволяет открывать доступ из интернета к отдельным ресурсам внутри сети NetBird." > /dev/stderr
  echo "Вы сами выбираете эти ресурсы в веб-панели." > /dev/stderr
  echo -n "Включить прокси? [y/N]: " > /dev/stderr
  read -r CHOICE < /dev/tty

  if [[ "$CHOICE" =~ ^[Yy]$ ]]; then
    echo "true"
  else
    echo "false"
  fi
  return 0
}

read_enable_crowdsec() {
  echo "" > /dev/stderr
  echo "Включить блокировку IP-адресов по репутации через CrowdSec?" > /dev/stderr
  echo "CrowdSec сверяет IP-адреса клиентов с базой угроз, которую ведёт сообщество," > /dev/stderr
  echo "и блокирует запросы с известных вредоносных адресов до того, как они дойдут до ваших сервисов." > /dev/stderr
  echo "На сервере появится локальный контейнер CrowdSec LAPI." > /dev/stderr
  echo -n "Включить CrowdSec? [y/N]: " > /dev/stderr
  read -r CHOICE < /dev/tty

  if [[ "$CHOICE" =~ ^[Yy]$ ]]; then
    echo "true"
  else
    echo "false"
  fi
  return 0
}

read_enable_crowdsec_appsec() {
  echo "" > /dev/stderr
  echo "Защитить веб-панель с помощью CrowdSec AppSec?" > /dev/stderr
  echo "AppSec проверяет запросы к веб-панели, /api и /oauth2 и блокирует" > /dev/stderr
  echo "типичные веб-атаки. Трафик Relay, gRPC и сервисов за прокси" > /dev/stderr
  echo "не проверяется." > /dev/stderr
  echo "" > /dev/stderr
  echo "Если CrowdSec недоступен, доступ к защищённым адресам блокируется." > /dev/stderr
  echo "Если за минуту для вашего IP-адреса сработают два разных правила," > /dev/stderr
  echo "вы можете потерять доступ к веб-панели на 4 часа. Восстановить его можно по SSH." > /dev/stderr
  echo -n "Включить AppSec? [y/N]: " > /dev/stderr
  read -r CHOICE < /dev/tty

  if [[ "$CHOICE" =~ ^[Yy]$ ]]; then
    echo "true"
  else
    echo "false"
  fi
  return 0
}

# AppSec is enforced by the built-in Traefik on the dashboard paths. It has no
# engine of its own, so it cannot be selected without CrowdSec.
ensure_crowdsec_appsec_allowed() {
  if [[ "${NETBIRD_ENABLE_CROWDSEC_APPSEC:-}" == "true" && "${ENABLE_CROWDSEC:-}" != "true" ]]; then
    echo "Для NETBIRD_ENABLE_CROWDSEC_APPSEC=true задайте NETBIRD_ENABLE_CROWDSEC=true и используйте встроенный обратный прокси Traefik вместе с NetBird Proxy." > /dev/stderr
    exit 1
  fi
  return 0
}

read_traefik_acme_email() {
  echo "" > /dev/stderr
  echo "Введите адрес электронной почты для уведомлений о сертификатах Let's Encrypt." > /dev/stderr
  echo -n "Электронная почта: " > /dev/stderr
  read -r EMAIL < /dev/tty
  if [[ -z "$EMAIL" ]]; then
    echo "Для Let's Encrypt нужен адрес электронной почты." > /dev/stderr
    read_traefik_acme_email
    return
  fi
  echo "$EMAIL"
  return 0
}

get_bind_address() {
  if [[ "$BIND_LOCALHOST_ONLY" == "true" ]]; then
    echo "127.0.0.1"
  else
    echo "0.0.0.0"
  fi
  return 0
}

get_upstream_host() {
  # Always return 127.0.0.1 for health checks and upstream targets
  # Cannot use 0.0.0.0 as a connection target
  echo "127.0.0.1"
  return 0
}

wait_management_proxy() {
  local proxy_container="${1:-traefik}"
  local use_docker_logs=false
  set +e

  if [[ "$proxy_container" == "detect-traefik" ]]; then
    proxy_container=$(docker ps --format "{{.ID}}\t{{.Image}}\t{{.Ports}}" \
    | awk -F'\t' '$2 ~ /traefik/ && $3 ~ /:(80|443)->/ {print $1; exit}')

    if [[ -z "$proxy_container" ]]; then
      echo "Внимание! Не удалось автоматически найти контейнер Traefik. Если запуск затянется, его журнал не отобразится." > /dev/stderr
    else
      use_docker_logs=true
    fi
  fi

  echo -n "Ожидание запуска сервера NetBird"
  counter=1
  while true; do
    # Check the embedded IdP endpoint through the reverse proxy
    if curl -sk -f -o /dev/null "$NETBIRD_HTTP_PROTOCOL://$NETBIRD_DOMAIN/oauth2/.well-known/openid-configuration" 2>/dev/null; then
      break
    fi
    if [[ $counter -eq 60 ]]; then
      echo ""
      echo "Запуск затянулся. Проверяем журналы..."
      if [[ -n "$proxy_container" ]]; then
        if [[ "$use_docker_logs" == "true" ]]; then
          docker logs --tail=20 "$proxy_container"
        else
          $DOCKER_COMPOSE_COMMAND logs --tail=20 "$proxy_container"
        fi
      fi
      $DOCKER_COMPOSE_COMMAND logs --tail=20 netbird-server
    fi
    echo -n " ."
    sleep 2
    counter=$((counter + 1))
  done
  echo " готово"
  set -e
  return 0
}

wait_management_direct() {
  set +e
  local upstream_host=$(get_upstream_host)
  echo -n "Ожидание запуска сервера NetBird"
  counter=1
  while true; do
    # Check the embedded IdP endpoint directly (no reverse proxy)
    if curl -sk -f -o /dev/null "http://${upstream_host}:${MANAGEMENT_HOST_PORT}/oauth2/.well-known/openid-configuration" 2>/dev/null; then
      break
    fi
    if [[ $counter -eq 60 ]]; then
      echo ""
      echo "Запуск затянулся. Проверяем журналы..."
      $DOCKER_COMPOSE_COMMAND logs --tail=20 netbird-server
    fi
    echo -n " ."
    sleep 2
    counter=$((counter + 1))
  done
  echo " готово"
  set -e
  return 0
}

############################################
# Initialization and Configuration
############################################

initialize_default_values() {
  NETBIRD_PORT=80
  NETBIRD_HTTP_PROTOCOL="http"
  NETBIRD_RELAY_PROTO="rel"
  NETBIRD_RELAY_AUTH_SECRET=$(openssl rand -base64 32 | sed "$SED_STRIP_PADDING")
  # Note: DataStoreEncryptionKey must keep base64 padding (=) for Go's base64.StdEncoding
  DATASTORE_ENCRYPTION_KEY=$(openssl rand -base64 32)
  SESSION_COOKIE_ENCRYPTION_KEY=$(openssl rand -base64 32)
  NETBIRD_STUN_PORT=3478

  # Docker images
  DASHBOARD_IMAGE=${DASHBOARD_IMAGE:-"$RU_IMAGE"}
  # Combined server replaces separate signal, relay, and management containers
  NETBIRD_SERVER_IMAGE=${NETBIRD_SERVER_IMAGE:-"netbirdio/netbird-server:latest"}
  NETBIRD_PROXY_IMAGE=${NETBIRD_PROXY_IMAGE:-"netbirdio/reverse-proxy:latest"}
  TRAEFIK_IMAGE=${TRAEFIK_IMAGE:-"traefik:v3.7.23"}
  CROWDSEC_IMAGE=${CROWDSEC_IMAGE:-"crowdsecurity/crowdsec:v1.8.1"}
  # Reverse proxy configuration
  REVERSE_PROXY_TYPE="0"
  TRAEFIK_EXTERNAL_NETWORK=""
  TRAEFIK_ENTRYPOINT="websecure"
  TRAEFIK_CERTRESOLVER=""
  TRAEFIK_ACME_EMAIL=""
  DASHBOARD_HOST_PORT="8080"
  MANAGEMENT_HOST_PORT="8081"  # Combined server port (management + signal + relay)
  BIND_LOCALHOST_ONLY="true"
  EXTERNAL_PROXY_NETWORK=""
  TRUSTED_PEERS=""             # Address the reverse proxy connects to management from


  # Traefik static IP within the internal bridge network
  TRAEFIK_IP="172.30.0.10"

  # NetBird Proxy configuration
  ENABLE_PROXY="false"
  PROXY_TOKEN=""

  # CrowdSec configuration
  ENABLE_CROWDSEC="false"
  ENABLE_CROWDSEC_APPSEC="false"
  CROWDSEC_BOUNCER_KEY=""
  return 0
}

configure_domain() {
  # Domain is validated (not a free-form value), so it keeps its own guard
  # rather than going through resolve(): a valid NETBIRD_DOMAIN is used as-is,
  # otherwise we prompt, or abort when there is no terminal to prompt on.
  local prompted="false"
  if [[ -z "$NETBIRD_DOMAIN" ]] || ! check_nb_domain "$NETBIRD_DOMAIN"; then
    if ! tty_available; then
      if [[ -n "$NETBIRD_DOMAIN" ]]; then
        echo "Значение NETBIRD_DOMAIN='$NETBIRD_DOMAIN' не подходит для установки без участия пользователя." > /dev/stderr
      else
        echo "Для установки без участия пользователя укажите NETBIRD_DOMAIN." > /dev/stderr
      fi
      exit 1
    fi
    NETBIRD_DOMAIN=$(read_nb_domain)
    prompted="true"
  fi

  if [[ "$prompted" == "false" && "$NETBIRD_DOMAIN" != "use-ip" ]] && ! check_domain_resolves "$NETBIRD_DOMAIN"; then
    echo "Внимание! На этом сервере не удалось получить IP-адрес домена '$NETBIRD_DOMAIN' через DNS." > /dev/stderr
    echo "Пока DNS не заработает, получить TLS-сертификат и подключить клиентов не удастся." > /dev/stderr
  fi

  if [[ "$NETBIRD_DOMAIN" == "use-ip" ]]; then
    NETBIRD_DOMAIN=$(get_main_ip_address)
    BASE_DOMAIN=$NETBIRD_DOMAIN
  else
    NETBIRD_PORT=443
    NETBIRD_HTTP_PROTOCOL="https"
    NETBIRD_RELAY_PROTO="rels"
    BASE_DOMAIN=$(echo $NETBIRD_DOMAIN | sed -E 's/^[^.]+\.//')
  fi
  return 0
}

apply_agent_network_preset() {
  # Agent-network turnkey install: built-in Traefik + NetBird Proxy with
  # NB_PROXY_PRIVATE=true, dashboard locked to agent-network-only mode.
  # Bypasses every reverse-proxy / proxy / CrowdSec prompt. The only
  # inputs we still need from the operator are the domain (handled by
  # configure_domain via NETBIRD_DOMAIN env var or interactive prompt)
  # and the ACME email — both honor env vars first and fall back to a
  # prompt only when unset. CrowdSec is intentionally off.
  REVERSE_PROXY_TYPE="0"
  ENABLE_PROXY="true"
  ENABLE_CROWDSEC="false"
  TRUSTED_PEERS="${NETBIRD_TRUSTED_PEERS:-$TRAEFIK_IP/32}"

  TRAEFIK_ACME_EMAIL=$(resolve NETBIRD_LETSENCRYPT_EMAIL required read_traefik_acme_email)

  echo "" > /dev/stderr
  echo "Включён режим сети агентов (NETBIRD_AGENT_NETWORK=true):" > /dev/stderr
  echo "  - обратный прокси: встроенный Traefik" > /dev/stderr
  echo "  - NetBird Proxy: включён с параметром NB_PROXY_PRIVATE=true" > /dev/stderr
  echo "  - образ сервера: ${NETBIRD_SERVER_IMAGE}" > /dev/stderr
  echo "  - образ прокси: ${NETBIRD_PROXY_IMAGE}" > /dev/stderr
  echo "  - веб-панель: NETBIRD_AGENT_NETWORK_ONLY=true" > /dev/stderr
  echo "  - CrowdSec: отключён" > /dev/stderr
  echo "  - электронная почта для Let's Encrypt: ${TRAEFIK_ACME_EMAIL}" > /dev/stderr
  echo "" > /dev/stderr
}

configure_reverse_proxy() {
  validate_boolean_env NETBIRD_ENABLE_CROWDSEC_APPSEC

  # Short-circuit: agent-network preset locks every reverse-proxy /
  # proxy / CrowdSec choice and bypasses the interactive prompts.
  if [[ "${NETBIRD_AGENT_NETWORK}" == "true" ]]; then
    apply_agent_network_preset
    ensure_crowdsec_appsec_allowed
    return 0
  fi

  # Reverse proxy type (env NETBIRD_REVERSE_PROXY_TYPE, else prompt, else 0)
  REVERSE_PROXY_TYPE=$(resolve NETBIRD_REVERSE_PROXY_TYPE 0 read_reverse_proxy_type)

  # Handle built-in Traefik prompts (option 0)
  if [[ "$REVERSE_PROXY_TYPE" == "0" ]]; then
    TRAEFIK_ACME_EMAIL=$(resolve NETBIRD_LETSENCRYPT_EMAIL required read_traefik_acme_email)
    ENABLE_PROXY=$(resolve NETBIRD_ENABLE_PROXY false read_enable_proxy)
    if [[ "$ENABLE_PROXY" == "true" ]]; then
      ENABLE_CROWDSEC=$(resolve NETBIRD_ENABLE_CROWDSEC false read_enable_crowdsec)
      if [[ "$ENABLE_CROWDSEC" == "true" ]]; then
        ENABLE_CROWDSEC_APPSEC=$(resolve NETBIRD_ENABLE_CROWDSEC_APPSEC false read_enable_crowdsec_appsec)
      fi
    fi
  fi

  # Handle external Traefik-specific prompts (option 1)
  if [[ "$REVERSE_PROXY_TYPE" == "1" ]]; then
    TRAEFIK_EXTERNAL_NETWORK=$(resolve NETBIRD_TRAEFIK_EXTERNAL_NETWORK "" read_traefik_network)
    TRAEFIK_ENTRYPOINT=$(resolve NETBIRD_TRAEFIK_ENTRYPOINT websecure read_traefik_entrypoint)
    TRAEFIK_CERTRESOLVER=$(resolve NETBIRD_TRAEFIK_CERTRESOLVER "" read_traefik_certresolver)
  fi

  # Handle port binding for external proxy options (2-5)
  if [[ "$REVERSE_PROXY_TYPE" -ge 2 ]]; then
    BIND_LOCALHOST_ONLY=$(resolve NETBIRD_BIND_LOCALHOST_ONLY true read_port_binding_preference)
  fi

  # Handle Docker network prompts for external proxies (options 2-4)
  case "$REVERSE_PROXY_TYPE" in
    2) EXTERNAL_PROXY_NETWORK=$(resolve NETBIRD_EXTERNAL_PROXY_NETWORK "" read_proxy_docker_network "Nginx") ;;
    3) EXTERNAL_PROXY_NETWORK=$(resolve NETBIRD_EXTERNAL_PROXY_NETWORK "" read_proxy_docker_network "Nginx Proxy Manager") ;;
    4) EXTERNAL_PROXY_NETWORK=$(resolve NETBIRD_EXTERNAL_PROXY_NETWORK "" read_proxy_docker_network "Caddy") ;;
    *) ;; # No network prompt for other options
  esac

  # Only the bundled Traefik has an address we know at render time. External proxies
  # must supply the address their proxy reaches management from.
  if [[ "$REVERSE_PROXY_TYPE" == "0" ]]; then
    TRUSTED_PEERS="${NETBIRD_TRUSTED_PEERS:-$TRAEFIK_IP/32}"
  else
    TRUSTED_PEERS="${NETBIRD_TRUSTED_PEERS:-}"
    if [[ -z "$TRUSTED_PEERS" ]]; then
      echo "" > /dev/stderr
      echo "Параметр reverseProxy.trustedPeers не задан. Сервер доверяет заголовкам" > /dev/stderr
      echo "с IP клиента от любых источников IPv4 и IPv6. Укажите IP прокси в переменной" > /dev/stderr
      echo "NETBIRD_TRUSTED_PEERS (например, 172.20.0.5/32) и повторите установку." > /dev/stderr
      echo "" > /dev/stderr
    fi
  fi
  ensure_crowdsec_appsec_allowed
  return 0
}

check_existing_installation() {
  if [[ -f config.yaml ]]; then
    echo "Файлы конфигурации уже существуют. Чтобы начать установку с нуля, сначала удалите их."
    echo "Для этого можно выполнить следующие команды:"
    echo "  $DOCKER_COMPOSE_COMMAND down --volumes # удалить все контейнеры и тома"
    echo "  if [ -f .env ]; then sed -i '/^CROWDSEC_DASHBOARD_BOUNCER_KEY=/d' .env; fi"
    echo "  rm -f docker-compose.yml dashboard.env config.yaml proxy.env traefik-dynamic.yaml nginx-netbird.conf caddyfile-netbird.txt npm-advanced-config.txt && rm -rf crowdsec/"
    echo "Внимание! Эти команды удалят все данные из базы. Веб-панель придётся настроить заново."
    exit 1
  fi
  return 0
}

generate_configuration_files() {
  echo "Создаём файлы конфигурации..."

  # Render docker-compose and proxy config based on selection
  case "$REVERSE_PROXY_TYPE" in
    0)
      check_traefik_image || return 1
      render_docker_compose_traefik_builtin > docker-compose.yml
      if [[ "$ENABLE_PROXY" == "true" ]]; then
        # Create placeholder proxy.env so docker-compose can validate
        # This will be overwritten with the actual token after netbird-server starts
        echo "# Placeholder - will be updated with token after netbird-server starts" > proxy.env
        echo "NB_PROXY_TOKEN=placeholder" >> proxy.env
        # TCP ServersTransport for PROXY protocol v2 to the proxy backend
        render_traefik_dynamic > traefik-dynamic.yaml
        if [[ "$ENABLE_CROWDSEC" == "true" ]]; then
          mkdir -p crowdsec
          if [[ "$ENABLE_CROWDSEC_APPSEC" == "true" ]]; then
            write_crowdsec_appsec_files
          fi
        fi
      fi
      ;;
    1)
      render_docker_compose_traefik > docker-compose.yml
      ;;
    2)
      render_docker_compose_exposed_ports > docker-compose.yml
      render_nginx_conf > nginx-netbird.conf
      ;;
    3)
      render_docker_compose_exposed_ports > docker-compose.yml
      render_npm_advanced_config > npm-advanced-config.txt
      ;;
    4)
      render_docker_compose_exposed_ports > docker-compose.yml
      render_external_caddyfile > caddyfile-netbird.txt
      ;;
    5)
      render_docker_compose_exposed_ports > docker-compose.yml
      ;;
    *)
      echo "Недопустимый тип обратного прокси: $REVERSE_PROXY_TYPE" > /dev/stderr
      exit 1
      ;;
  esac

  # Common files for all configurations
  render_dashboard_env > dashboard.env
  install -m 600 /dev/null config.yaml
  render_combined_yaml >> config.yaml
  return 0
}

start_services_and_show_instructions() {
  # For built-in Traefik, start containers immediately
  # For NPM, start containers first (NPM needs services running to create proxy)
  # For other external proxies, show instructions first and wait for user confirmation
  if [[ "$REVERSE_PROXY_TYPE" == "0" ]]; then
    # Built-in Traefik - two-phase startup if proxy is enabled
    echo -e "$MSG_STARTING_SERVICES"

    if [[ "$ENABLE_PROXY" == "true" ]]; then
      # Phase 1: Start core services (without proxy)
      local core_services="traefik dashboard netbird-server"
      if [[ "$ENABLE_CROWDSEC" == "true" ]]; then
        core_services="$core_services crowdsec"
      fi
      echo "Запускаем основные сервисы..."
      $DOCKER_COMPOSE_COMMAND up -d $core_services

      sleep 3
      wait_management_proxy traefik

      # Phase 2: Create proxy token and start proxy
      echo ""
      echo "Создаём токен доступа для прокси..."
      # Use docker exec with bash to run the token command directly
      PROXY_TOKEN=$($DOCKER_COMPOSE_COMMAND exec -T netbird-server \
        /go/bin/netbird-server admin token create --name "default-proxy" --config /etc/netbird/config.yaml 2>/dev/null | grep "^Token:" | awk '{print $2}')

      if [[ -z "$PROXY_TOKEN" ]]; then
        echo "Ошибка! Не удалось создать токен для прокси. Проверьте журналы netbird-server." > /dev/stderr
        $DOCKER_COMPOSE_COMMAND logs --tail=20 netbird-server
        exit 1
      fi

      echo "Токен для прокси создан."

      if [[ "$ENABLE_CROWDSEC" == "true" ]]; then
        echo "Регистрируем модуль блокировки CrowdSec (bouncer)..."
        local cs_retries=0
        while ! $DOCKER_COMPOSE_COMMAND exec -T crowdsec cscli lapi status >/dev/null 2>&1; do
          cs_retries=$((cs_retries + 1))
          if [[ $cs_retries -ge 30 ]]; then
            echo "Внимание! CrowdSec не успел запуститься. Пропускаем настройку CrowdSec." > /dev/stderr
            echo "Позже вы сможете зарегистрировать модуль блокировки вручную командой:" > /dev/stderr
            echo "  docker exec netbird-crowdsec cscli bouncers add netbird-proxy -o raw" > /dev/stderr
            ENABLE_CROWDSEC="false"
            break
          fi
          sleep 2
        done

        if [[ "$ENABLE_CROWDSEC" == "true" ]]; then
          CROWDSEC_BOUNCER_KEY=$($DOCKER_COMPOSE_COMMAND exec -T crowdsec \
            cscli bouncers add netbird-proxy -o raw 2>/dev/null)
          if [[ -z "$CROWDSEC_BOUNCER_KEY" ]]; then
            echo "Внимание! Не удалось создать ключ для модуля блокировки CrowdSec. Пропускаем настройку CrowdSec." > /dev/stderr
            ENABLE_CROWDSEC="false"
          else
            echo "Модуль блокировки CrowdSec зарегистрирован."
          fi
        fi
      fi

      render_proxy_env > proxy.env

      # Start proxy service
      echo "Запускаем прокси..."
      $DOCKER_COMPOSE_COMMAND up -d proxy
    else
      # No proxy - start all services at once
      $DOCKER_COMPOSE_COMMAND up -d

      sleep 3
      wait_management_proxy traefik
    fi

    echo -e "$MSG_DONE"
    print_post_setup_instructions
  elif [[ "$REVERSE_PROXY_TYPE" == "1" ]]; then
    # External Traefik - start containers, then show instructions
    # Traefik discovers services via Docker labels, so containers must be running
    echo -e "$MSG_STARTING_SERVICES"
    $DOCKER_COMPOSE_COMMAND up -d

    sleep 3
    wait_management_proxy detect-traefik

    echo -e "$MSG_DONE"
    print_post_setup_instructions
    echo ""
    echo "Контейнеры NetBird запущены. После подключения Traefik откройте веб-панель по адресу:"
    echo "  $NETBIRD_HTTP_PROTOCOL://$NETBIRD_DOMAIN"
  elif [[ "$REVERSE_PROXY_TYPE" == "3" ]]; then
    # NPM - start containers first, then show instructions
    # NPM requires backend services to be running before creating proxy hosts
    echo -e "$MSG_STARTING_SERVICES"
    $DOCKER_COMPOSE_COMMAND up -d

    sleep 3
    wait_management_direct

    echo -e "$MSG_DONE"
    print_post_setup_instructions
    echo ""
    echo "Контейнеры NetBird запущены. Настройте Nginx Proxy Manager по инструкции выше и откройте веб-панель по адресу:"
    echo "  $NETBIRD_HTTP_PROTOCOL://$NETBIRD_DOMAIN"
  else
    # External proxies (nginx, external Caddy, other) - need manual config first
    print_post_setup_instructions

    echo ""
    if tty_available; then
      echo -n "После настройки обратного прокси нажмите Enter. Для выхода нажмите Ctrl+C... "
      read -r < /dev/tty
    else
      echo "Установка без участия пользователя. Запускаем контейнеры NetBird."
      echo "Завершите настройку обратного прокси по инструкции выше, чтобы он мог подключиться к контейнерам."
    fi

    echo -e "$MSG_STARTING_SERVICES"
    $DOCKER_COMPOSE_COMMAND up -d

    sleep 3
    wait_management_direct

    echo -e "$MSG_DONE"
    echo "NetBird запущен. Откройте веб-панель по адресу:"
    echo "  $NETBIRD_HTTP_PROTOCOL://$NETBIRD_DOMAIN"
  fi
  return 0
}

init_environment() {
  # Check if docker compose is installed using check_docker_compose function
  DOCKER_COMPOSE_COMMAND=$(check_docker_compose)
  check_docker_sock_perms

  initialize_default_values
  configure_domain
  configure_reverse_proxy

  check_jq

  check_existing_installation
  if [[ "$DASHBOARD_IMAGE" == "$RU_IMAGE" ]]; then
    ru_check_containers
    ru_prepare_image
  fi
  generate_configuration_files
  if [[ "$DASHBOARD_IMAGE" == "$RU_IMAGE" && "$DOCKER_COMPOSE_COMMAND" == "docker compose" ]]; then
    sed -i '/^  dashboard:$/a\    pull_policy: never' docker-compose.yml
  fi
  start_services_and_show_instructions
  return 0
}

############################################
# Configuration File Renderers
############################################

# Port 7422 stays closed unless this file exists before the container is
# created. Traefik waits on a health check that opens that port.
write_crowdsec_appsec_files() {
  mkdir -p crowdsec/acquis.d
  cat > crowdsec/acquis.d/appsec.yaml <<'EOF'
appsec_configs:
  - crowdsecurity/appsec-default
labels:
  type: appsec
listen_addr: 0.0.0.0:7422
source: appsec
EOF
  if [[ -f .env ]] && grep -q '^CROWDSEC_DASHBOARD_BOUNCER_KEY=.' .env; then
    chmod 600 .env
    return 0
  fi
  local key
  key=$(openssl rand -hex 32) || {
    echo "Не удалось создать ключ для модуля блокировки CrowdSec в веб-панели." > /dev/stderr
    exit 1
  }
  if [[ -z "$key" ]]; then
    echo "Не удалось создать ключ для модуля блокировки CrowdSec в веб-панели." > /dev/stderr
    exit 1
  fi
  if [[ ! -f .env ]]; then
    install -m 600 /dev/null .env
  fi
  printf 'CROWDSEC_DASHBOARD_BOUNCER_KEY=%s\n' "$key" >> .env
  chmod 600 .env
  return 0
}

# The dashboard bouncer key stays in .env. Compose interpolates it.
render_crowdsec_appsec_service() {
  cat <<EOF
  crowdsec:
    image: $CROWDSEC_IMAGE
    container_name: netbird-crowdsec
    restart: unless-stopped
    networks: [netbird]
    environment:
      COLLECTIONS: "crowdsecurity/linux crowdsecurity/appsec-virtual-patching crowdsecurity/appsec-generic-rules"
      BOUNCER_KEY_netbird_dashboard: "\${CROWDSEC_DASHBOARD_BOUNCER_KEY}"
    volumes:
      - ./crowdsec:/etc/crowdsec
      - crowdsec_db:/var/lib/crowdsec/data
    healthcheck:
      test: ["CMD-SHELL", "cscli lapi status >/dev/null 2>&1 && bash -c '</dev/tcp/127.0.0.1/7422'"]
      interval: 10s
      timeout: 5s
      retries: 15
      start_period: 30s
    labels:
      - traefik.enable=false
    logging:
      driver: "json-file"
      options:
        max-size: "500m"
        max-file: "2"
EOF
}

render_docker_compose_traefik_builtin() {
  # Generate proxy service section and Traefik dynamic config if enabled
  local proxy_service=""
  local proxy_volumes=""
  local crowdsec_service=""
  local crowdsec_volumes=""
  local traefik_file_provider=""
  local traefik_dynamic_volume=""
  local traefik_depends=""
  local traefik_plugin=""
  local traefik_appsec_labels=""
  local dashboard_appsec_middleware=""
  local dashboard_api_router=""
  local backend_paths='PathPrefix(`/relay`) || PathPrefix(`/ws-proxy/`)'
  # API and OAuth2 must not fall back to an uninspected router when AppSec fails.
  if [[ "$ENABLE_CROWDSEC_APPSEC" != "true" ]]; then
    backend_paths+=' || PathPrefix(`/api`) || PathPrefix(`/oauth2`)'
  fi
  if [[ "$ENABLE_PROXY" == "true" ]]; then
    traefik_file_provider='      - "--providers.file.filename=/etc/traefik/dynamic.yaml"'
    traefik_dynamic_volume="      - ./traefik-dynamic.yaml:/etc/traefik/dynamic.yaml:ro"

    local proxy_depends="
      netbird-server:
        condition: service_started"
    if [[ "$ENABLE_CROWDSEC" == "true" ]]; then
      proxy_depends="
      netbird-server:
        condition: service_started
      crowdsec:
        condition: service_healthy"
    fi

    proxy_service="
  # NetBird Proxy - exposes internal resources to the internet
  proxy:
    image: $NETBIRD_PROXY_IMAGE
    container_name: netbird-proxy
    ports:
    - 51820:51820/udp
    restart: unless-stopped
    networks: [netbird]
    depends_on:${proxy_depends}
    env_file:
      - ./proxy.env
    volumes:
      - netbird_proxy_certs:/certs
    labels:
      # TCP passthrough for any unmatched domain (proxy handles its own TLS)
      - traefik.enable=true
      - traefik.tcp.routers.proxy-passthrough.entrypoints=websecure
      - traefik.tcp.routers.proxy-passthrough.rule=HostSNI(\`*\`)
      - traefik.tcp.routers.proxy-passthrough.tls.passthrough=true
      - traefik.tcp.routers.proxy-passthrough.service=proxy-tls
      - traefik.tcp.routers.proxy-passthrough.priority=1
      - traefik.tcp.services.proxy-tls.loadbalancer.server.port=8443
      - traefik.tcp.services.proxy-tls.loadbalancer.serverstransport=pp-v2@file
    logging:
      driver: \"json-file\"
      options:
        max-size: \"500m\"
        max-file: \"2\"
"
    proxy_volumes="
  netbird_proxy_certs:"

    if [[ "$ENABLE_CROWDSEC" == "true" ]]; then
      if [[ "$ENABLE_CROWDSEC_APPSEC" == "true" ]]; then
        crowdsec_service=$(render_crowdsec_appsec_service)
        crowdsec_service+=$'\n'
      else
        crowdsec_service="
  crowdsec:
    image: $CROWDSEC_IMAGE
    container_name: netbird-crowdsec
    restart: unless-stopped
    networks: [netbird]
    environment:
      COLLECTIONS: crowdsecurity/linux
    volumes:
      - ./crowdsec:/etc/crowdsec
      - crowdsec_db:/var/lib/crowdsec/data
    healthcheck:
      test: ["CMD", "cscli", "lapi", "status"]
      interval: 10s
      timeout: 5s
      retries: 15
    labels:
      - traefik.enable=false
    logging:
      driver: \"json-file\"
      options:
        max-size: \"500m\"
        max-file: \"2\"
"
      fi
      crowdsec_volumes="
  crowdsec_db:"
    fi
  fi

  # v1.7.1 is the bouncer plugin release validated with CrowdSec 1.8.1 and
  # Traefik 3.7.14. The middleware is declared on Traefik so a dashboard
  # restart does not drop it and fail open.
  if [[ "$ENABLE_CROWDSEC_APPSEC" == "true" ]]; then
    traefik_depends=$(cat <<'EOF'
    depends_on:
      crowdsec:
        condition: service_healthy
EOF
)
    traefik_depends+=$'\n'
    traefik_plugin=$(cat <<'EOF'
      - "--experimental.plugins.bouncer.modulename=github.com/maxlerebourg/crowdsec-bouncer-traefik-plugin"
      - "--experimental.plugins.bouncer.version=v1.7.1"
EOF
)
    traefik_plugin+=$'\n'
    traefik_appsec_labels=$(cat <<'EOF'
    labels:
      - traefik.enable=true
      - traefik.http.middlewares.netbird-dashboard-crowdsec.plugin.bouncer.enabled=true
      - traefik.http.middlewares.netbird-dashboard-crowdsec.plugin.bouncer.crowdsecMode=stream
      - traefik.http.middlewares.netbird-dashboard-crowdsec.plugin.bouncer.crowdsecLapiScheme=http
      - traefik.http.middlewares.netbird-dashboard-crowdsec.plugin.bouncer.crowdsecLapiHost=crowdsec:8080
      - traefik.http.middlewares.netbird-dashboard-crowdsec.plugin.bouncer.crowdsecLapiKey=${CROWDSEC_DASHBOARD_BOUNCER_KEY}
      - traefik.http.middlewares.netbird-dashboard-crowdsec.plugin.bouncer.crowdsecAppsecEnabled=true
      - traefik.http.middlewares.netbird-dashboard-crowdsec.plugin.bouncer.crowdsecAppsecHost=crowdsec:7422
      - traefik.http.middlewares.netbird-dashboard-crowdsec.plugin.bouncer.crowdsecAppsecFailureBlock=true
      - traefik.http.middlewares.netbird-dashboard-crowdsec.plugin.bouncer.crowdsecAppsecUnreachableBlock=true
EOF
)
    traefik_appsec_labels+=$'\n'
    dashboard_appsec_middleware=$(cat <<'EOF'
      - traefik.http.routers.netbird-dashboard.middlewares=netbird-dashboard-crowdsec@docker
EOF
)
    dashboard_appsec_middleware+=$'\n'
    dashboard_api_router=$(cat <<EOF
      - traefik.http.routers.netbird-dashboard-api.rule=Host(\`$NETBIRD_DOMAIN\`) && (PathPrefix(\`/api\`) || PathPrefix(\`/oauth2\`))
      - traefik.http.routers.netbird-dashboard-api.entrypoints=websecure
      - traefik.http.routers.netbird-dashboard-api.tls=true
      - traefik.http.routers.netbird-dashboard-api.tls.certresolver=letsencrypt
      - traefik.http.routers.netbird-dashboard-api.service=netbird-server
      - traefik.http.routers.netbird-dashboard-api.middlewares=netbird-dashboard-crowdsec@docker
      - traefik.http.routers.netbird-dashboard-api.priority=110
EOF
)
    dashboard_api_router+=$'\n'
  fi

  cat <<EOF
services:
  # Traefik reverse proxy (automatic TLS via Let's Encrypt)
  traefik:
    image: $TRAEFIK_IMAGE
    container_name: netbird-traefik
    restart: unless-stopped
    networks:
      netbird:
        ipv4_address: $TRAEFIK_IP
${traefik_depends}    command:
      # Logging
      - "--log.level=INFO"
      - "--accesslog=true"
      # Docker provider
      - "--providers.docker=true"
      - "--providers.docker.exposedbydefault=false"
      - "--providers.docker.network=\${COMPOSE_PROJECT_NAME:-}_netbird"
      # Entrypoints
      - "--entrypoints.web.address=:80"
      - "--entrypoints.websecure.address=:443"
      - "--entrypoints.websecure.allowACMEByPass=true"
      - "--entrypoints.web.http.aliasHeadersStrategy=delete"
      - "--entrypoints.websecure.http.aliasHeadersStrategy=delete"
${traefik_plugin}      # Disable timeouts for long-lived gRPC streams
      - "--entrypoints.websecure.transport.respondingTimeouts.readTimeout=0"
      - "--entrypoints.websecure.transport.respondingTimeouts.writeTimeout=0"
      - "--entrypoints.websecure.transport.respondingTimeouts.idleTimeout=0"
      # HTTP to HTTPS redirect
      - "--entrypoints.web.http.redirections.entrypoint.to=websecure"
      - "--entrypoints.web.http.redirections.entrypoint.scheme=https"
      # Let's Encrypt ACME
      - "--certificatesresolvers.letsencrypt.acme.email=$TRAEFIK_ACME_EMAIL"
      - "--certificatesresolvers.letsencrypt.acme.storage=/letsencrypt/acme.json"
      - "--certificatesresolvers.letsencrypt.acme.tlschallenge=true"
      # gRPC transport settings
      - "--serverstransport.forwardingtimeouts.responseheadertimeout=0s"
      - "--serverstransport.forwardingtimeouts.idleconntimeout=0s"
$traefik_file_provider
    ports:
      - '443:443'
      - '80:80'
    volumes:
      - /var/run/docker.sock:/var/run/docker.sock:ro
      - netbird_traefik_letsencrypt:/letsencrypt
$traefik_dynamic_volume
    logging:
      driver: "json-file"
      options:
        max-size: "500m"
        max-file: "2"
${traefik_appsec_labels}
  # UI dashboard
  dashboard:
    image: $DASHBOARD_IMAGE
    container_name: netbird-dashboard
    restart: unless-stopped
    networks: [netbird]
    env_file:
      - ./dashboard.env
    labels:
      - traefik.enable=true
      - traefik.http.routers.netbird-dashboard.rule=Host(\`$NETBIRD_DOMAIN\`)
      - traefik.http.routers.netbird-dashboard.entrypoints=websecure
      - traefik.http.routers.netbird-dashboard.tls=true
      - traefik.http.routers.netbird-dashboard.tls.certresolver=letsencrypt
      - traefik.http.routers.netbird-dashboard.service=dashboard
${dashboard_appsec_middleware}      - traefik.http.routers.netbird-dashboard.priority=1
      - traefik.http.services.dashboard.loadbalancer.server.port=80
    logging:
      driver: "json-file"
      options:
        max-size: "500m"
        max-file: "2"

  # Combined server (Management + Signal + Relay + STUN)
  netbird-server:
    image: $NETBIRD_SERVER_IMAGE
    container_name: netbird-server
    restart: unless-stopped
    networks: [netbird]
    ports:
      - '$NETBIRD_STUN_PORT:$NETBIRD_STUN_PORT/udp'
    volumes:
      - netbird_data:/var/lib/netbird
      - ./config.yaml:/etc/netbird/config.yaml
    command: ["--config", "/etc/netbird/config.yaml"]
    labels:
      - traefik.enable=true
      # gRPC router (needs h2c backend for HTTP/2 cleartext)
      - traefik.http.routers.netbird-grpc.rule=Host(\`$NETBIRD_DOMAIN\`) && (PathPrefix(\`/signalexchange.SignalExchange/\`) || PathPrefix(\`/management.ManagementService/\`) || PathPrefix(\`/management.ProxyService/\`))
      - traefik.http.routers.netbird-grpc.entrypoints=websecure
      - traefik.http.routers.netbird-grpc.tls=true
      - traefik.http.routers.netbird-grpc.tls.certresolver=letsencrypt
      - traefik.http.routers.netbird-grpc.service=netbird-server-h2c
      - traefik.http.routers.netbird-grpc.priority=100
      # HTTP backend router
      - traefik.http.routers.netbird-backend.rule=Host(\`$NETBIRD_DOMAIN\`) && ($backend_paths)
      - traefik.http.routers.netbird-backend.entrypoints=websecure
      - traefik.http.routers.netbird-backend.tls=true
      - traefik.http.routers.netbird-backend.tls.certresolver=letsencrypt
      - traefik.http.routers.netbird-backend.service=netbird-server
      - traefik.http.routers.netbird-backend.priority=100
${dashboard_api_router}      # Services
      - traefik.http.services.netbird-server.loadbalancer.server.port=80
      - traefik.http.services.netbird-server-h2c.loadbalancer.server.port=80
      - traefik.http.services.netbird-server-h2c.loadbalancer.server.scheme=h2c
    logging:
      driver: "json-file"
      options:
        max-size: "500m"
        max-file: "2"
${proxy_service}${crowdsec_service}
volumes:
  netbird_data:
  netbird_traefik_letsencrypt:${proxy_volumes}${crowdsec_volumes}

networks:
  netbird:
    driver: bridge
    ipam:
      config:
        - subnet: 172.30.0.0/24
          gateway: 172.30.0.1
EOF
  return 0
}

render_combined_yaml() {
  cat <<EOF
# Combined NetBird Server Configuration (Simplified)
# Generated by getting-started.sh

server:
  listenAddress: ":80"
  exposedAddress: "$NETBIRD_HTTP_PROTOCOL://$NETBIRD_DOMAIN:$NETBIRD_PORT"
  stunPorts:
    - $NETBIRD_STUN_PORT
  metricsPort: 9090
  healthcheckAddress: ":9000"
  logLevel: "info"
  logFile: "console"

  authSecret: "$NETBIRD_RELAY_AUTH_SECRET"
  dataDir: "/var/lib/netbird"

  auth:
    issuer: "$NETBIRD_HTTP_PROTOCOL://$NETBIRD_DOMAIN/oauth2"
    signKeyRefreshEnabled: true
    sessionCookieEncryptionKey: "$SESSION_COOKIE_ENCRYPTION_KEY"
    dashboardRedirectURIs:
      - "$NETBIRD_HTTP_PROTOCOL://$NETBIRD_DOMAIN/nb-auth"
      - "$NETBIRD_HTTP_PROTOCOL://$NETBIRD_DOMAIN/nb-silent-auth"
    cliRedirectURIs:
      - "http://localhost:53000/"

  reverseProxy:
    trustedHTTPProxies:
      - "$TRAEFIK_IP/32"
$(render_trusted_peers)

  store:
    engine: "sqlite"
    encryptionKey: "$DATASTORE_ENCRYPTION_KEY"
EOF
  return 0
}

render_trusted_peers() {
  if [[ -n "$TRUSTED_PEERS" ]]; then
    printf '    trustedPeers:\n      - "%s"' "$TRUSTED_PEERS"
  fi
}

render_dashboard_env() {
  cat <<EOF
# Endpoints
NETBIRD_MGMT_API_ENDPOINT=$NETBIRD_HTTP_PROTOCOL://$NETBIRD_DOMAIN
NETBIRD_MGMT_GRPC_API_ENDPOINT=$NETBIRD_HTTP_PROTOCOL://$NETBIRD_DOMAIN
# OIDC - using embedded IdP
AUTH_AUDIENCE=netbird-dashboard
AUTH_CLIENT_ID=netbird-dashboard
AUTH_CLIENT_SECRET=
AUTH_AUTHORITY=$NETBIRD_HTTP_PROTOCOL://$NETBIRD_DOMAIN/oauth2
USE_AUTH0=false
AUTH_SUPPORTED_SCOPES=openid profile email groups
AUTH_REDIRECT_URI=/nb-auth
AUTH_SILENT_REDIRECT_URI=/nb-silent-auth
# SSL
NGINX_SSL_PORT=443
# Letsencrypt
LETSENCRYPT_DOMAIN=none
EOF

  if [[ "${NETBIRD_AGENT_NETWORK}" == "true" ]]; then
    cat <<EOF
# Agent-network preset: dashboard hides the standard NetBird surfaces
# and exposes only the AI Observability + agent-network configuration
# pages. Paired with NB_PROXY_PRIVATE=true on the proxy side.
NETBIRD_AGENT_NETWORK_ONLY=true
EOF
  fi
  return 0
}

render_traefik_dynamic() {
  cat <<'EOF'
tcp:
  serversTransports:
    pp-v2:
      proxyProtocol:
        version: 2
EOF
  return 0
}

render_proxy_env() {
  cat <<EOF
# NetBird Proxy Configuration
NB_PROXY_DEBUG_LOGS=false
# Use internal Docker network to connect to management (avoids hairpin NAT issues)
NB_PROXY_MANAGEMENT_ADDRESS=http://netbird-server:80
# Allow insecure gRPC connection to management (required for internal Docker network)
NB_PROXY_ALLOW_INSECURE=true
# Public URL where this proxy is reachable (used for cluster registration)
NB_PROXY_DOMAIN=$NETBIRD_DOMAIN
NB_PROXY_ADDRESS=:8443
NB_PROXY_TOKEN=$PROXY_TOKEN
NB_PROXY_CERTIFICATE_DIRECTORY=/certs
NB_PROXY_ACME_CERTIFICATES=true
NB_PROXY_ACME_CHALLENGE_TYPE=tls-alpn-01
NB_PROXY_FORWARDED_PROTO=https
# Enable PROXY protocol to preserve client IPs through L4 proxies (Traefik TCP passthrough)
NB_PROXY_PROXY_PROTOCOL=true
# Trust Traefik's IP for PROXY protocol headers
NB_PROXY_TRUSTED_PROXIES=$TRAEFIK_IP
EOF

  if [[ "${NETBIRD_AGENT_NETWORK}" == "true" ]]; then
    cat <<EOF
# Agent-network preset: turn the proxy into the private reverse-proxy
# ingress for agent-network synth services. Disables the public-facing
# surface so the proxy serves only synth-generated routes (the
# llm_router-driven LLM endpoints) and the per-account inbound
# listeners on the embedded netstack.
NB_PROXY_PRIVATE=true
EOF
  fi

  if [[ "$ENABLE_CROWDSEC" == "true" && -n "$CROWDSEC_BOUNCER_KEY" ]]; then
    cat <<EOF
NB_PROXY_CROWDSEC_API_URL=http://crowdsec:8080
NB_PROXY_CROWDSEC_API_KEY=$CROWDSEC_BOUNCER_KEY
EOF
  fi

  return 0
}

render_docker_compose_traefik() {
  local network_name="${TRAEFIK_EXTERNAL_NETWORK:-netbird}"
  local network_config=""
  if [[ -n "$TRAEFIK_EXTERNAL_NETWORK" ]]; then
    network_config="    external: true"
  fi

  # Build TLS labels - certresolver is optional
  local tls_labels=""
  if [[ -n "$TRAEFIK_CERTRESOLVER" ]]; then
    tls_labels="tls.certresolver=${TRAEFIK_CERTRESOLVER}"
  fi

  cat <<EOF
services:
  # UI dashboard
  dashboard:
    image: $DASHBOARD_IMAGE
    container_name: netbird-dashboard
    restart: unless-stopped
    networks: [$network_name]
    env_file:
      - ./dashboard.env
    labels:
      - traefik.enable=true
      - traefik.http.routers.netbird-dashboard.rule=Host(\`$NETBIRD_DOMAIN\`)
      - traefik.http.routers.netbird-dashboard.entrypoints=$TRAEFIK_ENTRYPOINT
      - traefik.http.routers.netbird-dashboard.tls=true
$(if [[ -n "$tls_labels" ]]; then echo "      - traefik.http.routers.netbird-dashboard.${tls_labels}"; fi)
      - traefik.http.routers.netbird-dashboard.priority=1
      - traefik.http.services.netbird-dashboard.loadbalancer.server.port=80
    logging:
      driver: "json-file"
      options:
        max-size: "500m"
        max-file: "2"

  # Combined server (Management + Signal + Relay + STUN)
  netbird-server:
    image: $NETBIRD_SERVER_IMAGE
    container_name: netbird-server
    restart: unless-stopped
    networks: [$network_name]
    ports:
      - '$NETBIRD_STUN_PORT:$NETBIRD_STUN_PORT/udp'
    volumes:
      - netbird_data:/var/lib/netbird
      - ./config.yaml:/etc/netbird/config.yaml
    command: ["--config", "/etc/netbird/config.yaml"]
    labels:
      - traefik.enable=true
      # gRPC router (needs h2c backend for HTTP/2 cleartext)
      - traefik.http.routers.netbird-grpc.rule=Host(\`$NETBIRD_DOMAIN\`) && (PathPrefix(\`/signalexchange.SignalExchange/\`) || PathPrefix(\`/management.ManagementService/\`))
      - traefik.http.routers.netbird-grpc.entrypoints=$TRAEFIK_ENTRYPOINT
      - traefik.http.routers.netbird-grpc.tls=true
$(if [[ -n "$tls_labels" ]]; then echo "      - traefik.http.routers.netbird-grpc.${tls_labels}"; fi)
      - traefik.http.routers.netbird-grpc.service=netbird-server-h2c
      # Backend router (relay, WebSocket, API, OAuth2)
      - traefik.http.routers.netbird-backend.rule=Host(\`$NETBIRD_DOMAIN\`) && (PathPrefix(\`/relay\`) || PathPrefix(\`/ws-proxy/\`) || PathPrefix(\`/api\`) || PathPrefix(\`/oauth2\`))
      - traefik.http.routers.netbird-backend.entrypoints=$TRAEFIK_ENTRYPOINT
      - traefik.http.routers.netbird-backend.tls=true
$(if [[ -n "$tls_labels" ]]; then echo "      - traefik.http.routers.netbird-backend.${tls_labels}"; fi)
      - traefik.http.routers.netbird-backend.service=netbird-server
      # Services
      - traefik.http.services.netbird-server.loadbalancer.server.port=80
      - traefik.http.services.netbird-server-h2c.loadbalancer.server.port=80
      - traefik.http.services.netbird-server-h2c.loadbalancer.server.scheme=h2c
    logging:
      driver: "json-file"
      options:
        max-size: "500m"
        max-file: "2"

volumes:
  netbird_data:

networks:
  $network_name:
$network_config
EOF
  return 0
}

render_docker_compose_exposed_ports() {
  local bind_addr=$(get_bind_address)
  local networks="[netbird]"
  local networks_config="networks:
  netbird:"

  # If an external network is specified, add it and include in service networks
  if [[ -n "$EXTERNAL_PROXY_NETWORK" ]]; then
    networks="[netbird, $EXTERNAL_PROXY_NETWORK]"
    networks_config="networks:
  netbird:
  $EXTERNAL_PROXY_NETWORK:
    external: true"
  fi

  cat <<EOF
services:
  # UI dashboard
  dashboard:
    image: $DASHBOARD_IMAGE
    container_name: netbird-dashboard
    restart: unless-stopped
    networks: ${networks}
    ports:
      - '${bind_addr}:${DASHBOARD_HOST_PORT}:80'
    env_file:
      - ./dashboard.env
    logging:
      driver: "json-file"
      options:
        max-size: "500m"
        max-file: "2"

  # Combined server (Management + Signal + Relay + STUN)
  netbird-server:
    image: $NETBIRD_SERVER_IMAGE
    container_name: netbird-server
    restart: unless-stopped
    networks: ${networks}
    ports:
      - '${bind_addr}:${MANAGEMENT_HOST_PORT}:80'
      - '$NETBIRD_STUN_PORT:$NETBIRD_STUN_PORT/udp'
    volumes:
      - netbird_data:/var/lib/netbird
      - ./config.yaml:/etc/netbird/config.yaml
    command: ["--config", "/etc/netbird/config.yaml"]
    logging:
      driver: "json-file"
      options:
        max-size: "500m"
        max-file: "2"

volumes:
  netbird_data:

${networks_config}
EOF
  return 0
}

render_nginx_conf() {
  local upstream_host=$(get_upstream_host)
  local dashboard_addr="${upstream_host}:${DASHBOARD_HOST_PORT}"
  local server_addr="${upstream_host}:${MANAGEMENT_HOST_PORT}"
  local install_note="# 1. Update SSL certificate paths below
# 2. Copy to your nginx config directory:
#    Debian/Ubuntu: /etc/nginx/sites-available/netbird (then symlink to sites-enabled)
#    RHEL/CentOS:   /etc/nginx/conf.d/netbird.conf
# 3. Test and reload: nginx -t && systemctl reload nginx"

  # If running in Docker network, use container names
  if [[ -n "$EXTERNAL_PROXY_NETWORK" ]]; then
    dashboard_addr="netbird-dashboard:80"
    server_addr="netbird-server:80"
    install_note="# This config uses container names since Nginx is on the same Docker network.
# Add this to your nginx.conf or include it from a separate file."
  fi

  cat <<EOF
# NetBird Nginx Configuration
# Generated by getting-started.sh
#
${install_note}

upstream netbird_dashboard {
    server ${dashboard_addr};
    keepalive 10;
}
upstream netbird_server {
    server ${server_addr};
}

server {
    listen 80;
    server_name $NETBIRD_DOMAIN;

    location / {
        return 301 https://\$host\$request_uri;
    }
}

server {
    listen 443 ssl http2;
    server_name $NETBIRD_DOMAIN;

    # SSL/TLS Configuration
    # Update these paths based on your certificate source:
    #
    # Let's Encrypt (certbot):
    #   ssl_certificate /etc/letsencrypt/live/$NETBIRD_DOMAIN/fullchain.pem;
    #   ssl_certificate_key /etc/letsencrypt/live/$NETBIRD_DOMAIN/privkey.pem;
    #
    # Let's Encrypt (acme.sh):
    #   ssl_certificate /root/.acme.sh/$NETBIRD_DOMAIN/fullchain.cer;
    #   ssl_certificate_key /root/.acme.sh/$NETBIRD_DOMAIN/$NETBIRD_DOMAIN.key;
    #
    # Custom certificates:
    #   ssl_certificate /etc/ssl/certs/$NETBIRD_DOMAIN.crt;
    #   ssl_certificate_key /etc/ssl/private/$NETBIRD_DOMAIN.key;
    #
    ssl_certificate /path/to/your/fullchain.pem;
    ssl_certificate_key /path/to/your/privkey.pem;

    # Recommended SSL settings
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_prefer_server_ciphers off;
    ssl_ciphers ECDHE-ECDSA-AES128-GCM-SHA256:ECDHE-RSA-AES128-GCM-SHA256:ECDHE-ECDSA-AES256-GCM-SHA384:ECDHE-RSA-AES256-GCM-SHA384;

    # Required for long-lived gRPC connections
    client_header_timeout 1d;
    client_body_timeout 1d;

    # Common proxy headers
    proxy_set_header X-Real-IP \$remote_addr;
    proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
    proxy_set_header X-Scheme \$scheme;
    proxy_set_header X-Forwarded-Proto https;
    proxy_set_header X-Forwarded-Host \$host;
    grpc_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;

    # WebSocket connections (relay, signal, management)
    location ~ ^/(relay|ws-proxy/) {
        proxy_pass http://netbird_server;
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "Upgrade";
        proxy_set_header Host \$host;
        proxy_read_timeout 1d;
    }

    # Native gRPC (signal + management)
    location ~ ^/(signalexchange\.SignalExchange|management\.ManagementService)/ {
        grpc_pass grpc://netbird_server;
        grpc_read_timeout 1d;
        grpc_send_timeout 1d;
        grpc_socket_keepalive on;
    }

    # HTTP routes (API + OAuth2)
    location ~ ^/(api|oauth2)/ {
        proxy_pass http://netbird_server;
        proxy_set_header Host \$host;
    }

    # Dashboard (catch-all)
    location / {
        proxy_pass http://netbird_dashboard;
    }
}
EOF
  return 0
}

render_external_caddyfile() {
  local upstream_host=$(get_upstream_host)
  local dashboard_addr="${upstream_host}:${DASHBOARD_HOST_PORT}"
  local server_addr="${upstream_host}:${MANAGEMENT_HOST_PORT}"
  local install_note="# Add this block to your existing Caddyfile and reload Caddy"

  # If running in Docker network, use container names
  if [[ -n "$EXTERNAL_PROXY_NETWORK" ]]; then
    dashboard_addr="netbird-dashboard:80"
    server_addr="netbird-server:80"
    install_note="# This config uses container names since Caddy is on the same Docker network.
# Add this block to your Caddyfile and reload Caddy."
  fi

  cat <<EOF
# NetBird Caddyfile Snippet
# Generated by getting-started.sh
#
${install_note}

$NETBIRD_DOMAIN {
    # Native gRPC (needs HTTP/2 cleartext to backend)
    @grpc header Content-Type application/grpc*
    reverse_proxy @grpc h2c://${server_addr}

    # Combined server paths (relay, signal, management, OAuth2)
    @backend path /relay* /ws-proxy/* /api/* /oauth2/*
    reverse_proxy @backend ${server_addr}

    # Dashboard (everything else)
    reverse_proxy /* ${dashboard_addr}
}
EOF
  return 0
}

render_npm_advanced_config() {
  local upstream_host=$(get_upstream_host)
  local server_addr="${upstream_host}:${MANAGEMENT_HOST_PORT}"

  # If external network is specified, use container names instead of host addresses
  if [[ -n "$EXTERNAL_PROXY_NETWORK" ]]; then
    server_addr="netbird-server:80"
  fi

  cat <<EOF
# Advanced Configuration for Nginx Proxy Manager
# Paste this into the "Advanced" tab of your Proxy Host configuration
#
# IMPORTANT: Enable "HTTP/2 Support" in the SSL tab for gRPC to work!

# Required for long-lived connections (gRPC and WebSocket)
client_header_timeout 1d;
client_body_timeout 1d;

# WebSocket connections (relay, signal, management)
location ~ ^/(relay|ws-proxy/) {
    proxy_pass http://${server_addr};
    proxy_http_version 1.1;
    proxy_set_header Upgrade \$http_upgrade;
    proxy_set_header Connection "upgrade";
    proxy_set_header Host \$host;
    proxy_set_header X-Real-IP \$remote_addr;
    proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto \$scheme;
    proxy_read_timeout 1d;
}

# Native gRPC (signal + management)
location ~ ^/(signalexchange\.SignalExchange|management\.ManagementService)/ {
    grpc_pass grpc://${server_addr};
    # Overwrite rather than pass through: without this the client's own
    # x-forwarded-for metadata reaches NetBird as the connection IP.
    grpc_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
    grpc_read_timeout 1d;
    grpc_send_timeout 1d;
    grpc_socket_keepalive on;
}

# HTTP routes (API + OAuth2)
location ~ ^/(api|oauth2)/ {
    proxy_pass http://${server_addr};
    proxy_set_header Host \$host;
    proxy_set_header X-Real-IP \$remote_addr;
    proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto \$scheme;
}
EOF
  return 0
}

############################################
# Post-Setup Instructions per Proxy Type
############################################

print_builtin_traefik_instructions() {
  echo ""
  echo "$MSG_SEPARATOR"
  echo "  УСТАНОВКА NETBIRD ЗАВЕРШЕНА"
  echo "$MSG_SEPARATOR"
  echo ""
  echo "Откройте веб-панель NetBird по адресу"
  echo "  $NETBIRD_HTTP_PROTOCOL://$NETBIRD_DOMAIN"
  echo ""
  echo "Завершите первоначальную настройку по подсказкам в веб-панели."
  echo ""
  echo "Traefik автоматически получает TLS-сертификаты через Let's Encrypt."
  echo "Если браузер предупреждает о сертификате, немного подождите, пока завершится его выпуск."
  echo ""
  echo "Откройте порты"
  echo "  - 443/tcp   (HTTPS для всех сервисов NetBird)"
  echo "  - 80/tcp    (для перенаправления с HTTP на HTTPS)"
  echo "  - $NETBIRD_STUN_PORT/udp   (STUN для установления соединений через NAT)"
  if [[ "$ENABLE_PROXY" == "true" ]]; then
    echo "  - 51820/udp (WireGuard для прямых P2P-соединений с прокси, необязательно)"
  fi
  echo ""
  if [[ "${NETBIRD_AGENT_NETWORK}" == "true" ]]; then
    echo "Если вам нужны высокая доступность и расширенные интеграции, рассмотрите"
    echo "коммерческую лицензию для установки на своих серверах."
    echo ""
    echo "  Коммерческая лицензия: https://netbird.ai/pricing"
    echo "  Документация:          https://docs.netbird.io/agent-network"
  else
    echo "Такая конфигурация подходит для домашней лаборатории или небольшой организации."
    echo "Если вам нужны высокая доступность и расширенные интеграции, рассмотрите"
    echo "коммерческую лицензию для своих серверов или масштабируйте версию с открытым кодом."
    echo ""
    echo "  Коммерческая лицензия: https://netbird.io/pricing#on-prem"
    echo "  Масштабирование:       https://docs.netbird.io/scaling-your-self-hosted-deployment"
  fi
  echo ""
  if [[ "$ENABLE_PROXY" == "true" ]]; then
    echo "NetBird Proxy:"
    echo "  Сервис прокси включён и работает."
    echo "  Запросы ко всем доменам, кроме $NETBIRD_DOMAIN, будут передаваться прокси."
    echo "  Прокси сам получает TLS-сертификаты через ACME с проверкой TLS-ALPN-01."
    echo "  Направьте домен прокси на доменное имя этого сервера по примеру ниже."
    echo ""
    echo "  *.$NETBIRD_DOMAIN    CNAME    $NETBIRD_DOMAIN"
    echo ""
    if [[ "$ENABLE_CROWDSEC" == "true" ]]; then
      echo "Проверка репутации IP-адресов через CrowdSec"
      echo "  CrowdSec LAPI запущен и подключён к списку блокировок сообщества."
      echo "  Прокси будет автоматически проверять IP-адреса клиентов по базе известных угроз."
      echo "  В разделе «Управление доступом» веб-панели включите CrowdSec для нужных сервисов."
      echo ""
      echo "  Чтобы подключиться к CrowdSec Console (необязательно), выполните команду"
      echo "    docker exec netbird-crowdsec cscli console enroll <your-enrollment-key>"
      echo "  Ключ для доступа к панели и платным спискам блокировок доступен на https://app.crowdsec.net"
      echo ""
    fi
    if [[ "$ENABLE_CROWDSEC_APPSEC" == "true" ]]; then
      echo "CrowdSec AppSec:"
      echo "  CrowdSec проверяет запросы к веб-панели, /api и /oauth2."
      echo "  После запуска Traefik запрос к /.env должен возвращать код 403."
      echo "  При первом запуске Traefik скачает плагин CrowdSec bouncer."
      echo "  Если доступ к веб-панели заблокирован, восстановите его через SSH по инструкции"
      echo "    https://docs.netbird.io/selfhosted/maintenance/crowdsec-dashboard#recovering-from-a-dashboard-lockout"
      echo ""
    fi
  fi
  if [[ "${NETBIRD_AGENT_NETWORK}" == "true" ]]; then
    echo "Публичный домен нужен только для установления защищённых соединений."
    echo "Ваши API и сервисы агентов остаются закрытыми для доступа из интернета."
    echo ""
  fi
  return 0
}

print_traefik_instructions() {
  echo ""
  echo "$MSG_SEPARATOR"
  echo "  НАСТРОЙКА TRAEFIK"
  echo "$MSG_SEPARATOR"
  echo ""
  echo "Контейнерам NetBird назначены метки Traefik."
  echo ""
  echo "Параметры Traefik"
  echo "  Точка входа: $TRAEFIK_ENTRYPOINT"
  if [[ -n "$TRAEFIK_CERTRESOLVER" ]]; then
    echo "  Обработчик сертификатов: $TRAEFIK_CERTRESOLVER"
  fi
  if [[ -n "$TRAEFIK_EXTERNAL_NETWORK" ]]; then
    echo "  Сеть: $TRAEFIK_EXTERNAL_NETWORK (внешняя)"
  else
    echo "  Сеть: netbird"
  fi
  echo ""
  echo "$MSG_NEXT_STEPS"
  echo "  - Убедитесь, что Traefik настроен и запущен."
  if [[ -n "$TRAEFIK_EXTERNAL_NETWORK" ]]; then
    echo "  - Подключите Traefik к сети '$TRAEFIK_EXTERNAL_NETWORK'."
  fi
  echo "  - Задайте точку входа '$TRAEFIK_ENTRYPOINT'."
  if [[ -n "$TRAEFIK_CERTRESOLVER" ]]; then
    echo "  - Настройте обработчик сертификатов '$TRAEFIK_CERTRESOLVER'."
  fi
  echo "  - Для потоков gRPC отключите тайм-аут чтения в настройках точки входа."
  echo "    --entrypoints.$TRAEFIK_ENTRYPOINT.transport.respondingTimeouts.readTimeout=0"
  echo "  - Рекомендуем настроить перенаправление с HTTP на HTTPS."
  return 0
}

print_nginx_instructions() {
  local bind_addr=$(get_bind_address)
  echo ""
  echo "$MSG_SEPARATOR"
  echo "  НАСТРОЙКА NGINX"
  echo "$MSG_SEPARATOR"
  echo ""
  echo "Создан файл nginx-netbird.conf"
  echo ""
  echo "Внимание! В Nginx нужно настроить TLS-сертификаты вручную."
  echo "Получите SSL/TLS-сертификаты и укажите пути к ним в созданном файле конфигурации."
  echo "В файле есть примеры для популярных способов получения сертификатов."
  echo ""
  if [[ -n "$EXTERNAL_PROXY_NETWORK" ]]; then
    echo "Контейнеры NetBird подключены к сети Docker '$EXTERNAL_PROXY_NETWORK'."
    echo "В конфигурации для подключения к сервисам используются имена контейнеров."
    echo ""
    echo "$MSG_NEXT_STEPS"
    echo "  1. Убедитесь, что контейнер Nginx имеет доступ к SSL-сертификатам."
    echo "     При необходимости подключите каталог с сертификатами как том."
    echo "  2. Укажите пути к SSL-сертификатам в файле nginx-netbird.conf."
    echo "     В файле есть примеры для certbot, acme.sh и собственных сертификатов."
    echo "  3. Подключите этот файл к конфигурации Nginx в контейнере."
    echo "  4. Перезагрузите конфигурацию Nginx."
  else
    echo "$MSG_NEXT_STEPS"
    echo "  1. Получите SSL/TLS-сертификаты (рекомендуем Let's Encrypt)."
    echo "  2. Укажите пути к сертификатам в файле nginx-netbird.conf."
    echo "  3. Скопируйте файл в /etc/nginx/sites-available/ (Debian) или /etc/nginx/conf.d/ (RHEL)."
    echo "  4. Проверьте и примените конфигурацию командой nginx -t && systemctl reload nginx"
    echo ""
    echo "Подробная инструкция по настройке TLS"
    echo "https://docs.netbird.io/selfhosted/reverse-proxy#tls-certificate-setup-for-nginx"
    echo ""
    echo "Порты контейнеров на адресе ${bind_addr}"
    echo "  Веб-панель:     ${DASHBOARD_HOST_PORT}"
    echo "  Сервер NetBird: ${MANAGEMENT_HOST_PORT} (все сервисы)"
  fi
  return 0
}

print_npm_instructions() {
  local bind_addr=$(get_bind_address)
  local upstream_host=$(get_upstream_host)
  echo ""
  echo "$MSG_SEPARATOR"
  echo "  НАСТРОЙКА NGINX PROXY MANAGER"
  echo "$MSG_SEPARATOR"
  echo ""
  echo "Создан файл npm-advanced-config.txt"
  echo ""
  if [[ -n "$EXTERNAL_PROXY_NETWORK" ]]; then
    echo "Контейнеры NetBird подключены к сети Docker '$EXTERNAL_PROXY_NETWORK'."
    echo ""
    echo "В Nginx Proxy Manager создайте Proxy Host со следующими параметрами"
    echo "  Domain: $NETBIRD_DOMAIN"
    echo "  Forward Hostname: netbird-dashboard"
    echo "  Forward Port: 80"
    echo "  Block Common Exploits: включите"
    echo ""
    echo "  На вкладке SSL"
    echo "    - Запросите новый сертификат или выберите существующий."
    echo "    - Включите 'HTTP/2 Support' (обязательно для gRPC)."
    echo ""
    echo "  На вкладке Advanced"
    echo "    - Вставьте содержимое файла npm-advanced-config.txt."
  else
    echo "Порты контейнеров на адресе ${bind_addr}"
    echo "  Веб-панель:     ${DASHBOARD_HOST_PORT}"
    echo "  Сервер NetBird: ${MANAGEMENT_HOST_PORT} (все сервисы)"
    echo ""
    echo "В Nginx Proxy Manager создайте Proxy Host со следующими параметрами"
    echo "  Domain: $NETBIRD_DOMAIN"
    echo "  Forward Hostname/IP: ${upstream_host}"
    echo "  Forward Port: ${DASHBOARD_HOST_PORT}"
    echo "  Block Common Exploits: включите"
    echo ""
    echo "  На вкладке SSL"
    echo "    - Запросите новый сертификат или выберите существующий."
    echo "    - Включите 'HTTP/2 Support' (обязательно для gRPC)."
    echo ""
    echo "  На вкладке Advanced"
    echo "    - Вставьте содержимое файла npm-advanced-config.txt."
  fi
  return 0
}

print_external_caddy_instructions() {
  local bind_addr=$(get_bind_address)
  echo ""
  echo "$MSG_SEPARATOR"
  echo "  НАСТРОЙКА ВНЕШНЕГО CADDY"
  echo "$MSG_SEPARATOR"
  echo ""
  echo "Создан файл caddyfile-netbird.txt"
  echo ""
  if [[ -n "$EXTERNAL_PROXY_NETWORK" ]]; then
    echo "Контейнеры NetBird подключены к сети Docker '$EXTERNAL_PROXY_NETWORK'."
    echo "В конфигурации для подключения к сервисам используются имена контейнеров."
    echo ""
    echo "$MSG_NEXT_STEPS"
    echo "  1. Добавьте содержимое файла caddyfile-netbird.txt в свой Caddyfile."
    echo "  2. Перезагрузите конфигурацию Caddy."
  else
    echo "$MSG_NEXT_STEPS"
    echo "  1. Добавьте содержимое файла caddyfile-netbird.txt в свой Caddyfile."
    echo "  2. Примените конфигурацию Caddy командой caddy reload --config /path/to/Caddyfile"
    echo ""
    echo "Порты контейнеров на адресе ${bind_addr}"
    echo "  Веб-панель:     ${DASHBOARD_HOST_PORT}"
    echo "  Сервер NetBird: ${MANAGEMENT_HOST_PORT} (все сервисы)"
  fi
  return 0
}

print_manual_instructions() {
  local bind_addr=$(get_bind_address)
  local upstream_host=$(get_upstream_host)
  echo ""
  echo "$MSG_SEPARATOR"
  echo "  РУЧНАЯ НАСТРОЙКА ОБРАТНОГО ПРОКСИ"
  echo "$MSG_SEPARATOR"
  echo ""
  echo "Порты контейнеров на адресе ${bind_addr}"
  echo "  Веб-панель:     ${DASHBOARD_HOST_PORT}"
  echo "  Сервер NetBird: ${MANAGEMENT_HOST_PORT} (все сервисы, включая management, signal и relay)"
  echo ""
  echo "Настройте маршруты обратного прокси для сервисов на одном сервере."
  echo ""
  echo "  WebSocket (relay, signal и WS-прокси для management)"
  echo "    /relay*, /ws-proxy/*           -> ${upstream_host}:${MANAGEMENT_HOST_PORT}"
  echo "    (HTTP с переходом на WebSocket и увеличенным тайм-аутом)"
  echo ""
  echo "  gRPC (signal и management)"
  echo "    /signalexchange.SignalExchange/* -> ${upstream_host}:${MANAGEMENT_HOST_PORT}"
  echo "    /management.ManagementService/* -> ${upstream_host}:${MANAGEMENT_HOST_PORT}"
  echo "    (gRPC/h2c — HTTP/2 без шифрования)"
  echo ""
  echo "  HTTP (API и встроенный провайдер удостоверений IdP)"
  echo "    /api/*, /oauth2/*              -> ${upstream_host}:${MANAGEMENT_HOST_PORT}"
  echo ""
  echo "  Веб-панель (все остальные запросы)"
  echo "    /*                             -> ${upstream_host}:${DASHBOARD_HOST_PORT}"
  echo ""
  echo "Для маршрутов gRPC прокси должен поддерживать HTTP/2 (h2c) при подключении к серверу."
  echo "Увеличьте тайм-ауты соединений WebSocket и gRPC. Рекомендуемое значение — одни сутки."
  return 0
}

print_post_setup_instructions() {
  case "$REVERSE_PROXY_TYPE" in
    0)
      print_builtin_traefik_instructions
      ;;
    1)
      print_traefik_instructions
      ;;
    2)
      print_nginx_instructions
      ;;
    3)
      print_npm_instructions
      ;;
    4)
      print_external_caddy_instructions
      ;;
    5)
      print_manual_instructions
      ;;
    *)
      echo "Неизвестный тип обратного прокси: $REVERSE_PROXY_TYPE" > /dev/stderr
      ;;
  esac
  return 0
}

# Localized dashboard. Keep custom DASHBOARD_IMAGE overrides working as upstream does.
readonly RU_IMAGE=naitside/netbird-dashboard-ru:v2.104.0-ru.1
readonly RU_SHA256=4f83b9ca6117baf77e28cd03f43da2346eeea1a2c6111e8df4fdd2cb69273c81
readonly RU_URL=https://raw.githubusercontent.com/NaitSide/netbird-dashboard-ru/refs/heads/i18n/ru/installer/dashboard-ru.tar.gz

ru_prepare_image() (
  set -e
  # This subshell owns tmp. A function-local variable can expire before EXIT.
  local digest label
  label=$(docker image inspect --format '{{ index .Config.Labels "ru.naitlab.dashboard.sha256" }}' "$RU_IMAGE" 2>/dev/null || :)
  if [[ "$label" == "$RU_SHA256" ]]; then
    echo "Русская панель уже собрана."
    return
  fi

  tmp=$(mktemp -d)
  trap 'rm -f -- "$tmp/dashboard.tar.gz" "$tmp/Dockerfile"; rmdir -- "$tmp"' EXIT
  if [[ -n "${NETBIRD_RU_ARCHIVE:-}" ]]; then
    cp -- "$NETBIRD_RU_ARCHIVE" "$tmp/dashboard.tar.gz"
  else
    echo "Загружаем файлы русской панели…"
    curl -fsSL --retry 3 "$RU_URL" -o "$tmp/dashboard.tar.gz" || {
      echo "Не удалось скачать панель. Проверьте доступ к raw.githubusercontent.com." >&2
      exit 1
    }
  fi
  digest=$(sha256sum "$tmp/dashboard.tar.gz")
  if [[ "${digest%% *}" != "$RU_SHA256" ]]; then
    echo "Контрольная сумма панели не совпала. Установка остановлена. Скачайте установщик заново." >&2
    exit 1
  fi

  # Preserve the official nginx, entrypoint, environment templates and IronRDP runtime.
  # Move the old export outside the web root so stale JS chunks cannot be served.
  cat > "$tmp/Dockerfile" <<'DOCKERFILE'
FROM netbirdio/dashboard:v2.104.0@sha256:45b05550f40e9c77843fd5c9d17f33a64274f0e89072296a078b9ebb6655b26c
WORKDIR /usr/share/nginx/html
RUN mkdir ../original && mv ./* ../original/ && mv ../original/ironrdp-pkg ./
ADD dashboard.tar.gz /usr/share/nginx/html/
RUN grep -q '<html lang="ru"' index.html && test -s peers.html && test -s OidcTrustedDomains.js.tmpl && test -s ironrdp-pkg/ironrdp_web_bg.wasm
DOCKERFILE
  echo "Добавляем перевод в образ NetBird Dashboard…"
  docker build --network=none --label "ru.naitlab.dashboard.sha256=$RU_SHA256" -t "$RU_IMAGE" "$tmp"
  label=$(docker image inspect --format '{{ index .Config.Labels "ru.naitlab.dashboard.sha256" }}' "$RU_IMAGE")
  if [[ "$label" != "$RU_SHA256" ]]; then
    echo "Docker не сохранил нужный образ панели локально. Проверьте настройки сборщика." >&2
    exit 1
  fi
)

ru_check_containers() {
  local existing
  existing=$(docker ps -a --filter 'name=^/netbird-(dashboard|server)$' --format '{{.Names}}')
  if [[ -n "$existing" ]]; then
    echo "На этом сервере уже есть контейнеры NetBird. Для замены панели используйте --dashboard-only." >&2
    return 1
  fi
}

ru_check_directory() {
  local file
  for file in compose.{yaml,yml} docker-compose.{yaml,yml} {compose,docker-compose}.override.{yaml,yml} \
      config.yaml dashboard.env proxy.env .env traefik-dynamic.yaml nginx-netbird.conf \
      caddyfile-netbird.txt npm-advanced-config.txt crowdsec; do
    if [[ -e "$file" || -L "$file" ]]; then
      echo "В этой папке уже есть $file. Выберите пустую папку для новой установки." >&2
      echo "Если NetBird уже работает, используйте --dashboard-only в папке проекта." >&2
      return 1
    fi
  done
  if [[ -n "${COMPOSE_FILE:-}" ]]; then
    echo "Для новой установки откройте сеанс без переменной COMPOSE_FILE." >&2
    return 1
  fi
}

# Change only the image in the standard Compose project. Never edit the user's YAML.
ru_dashboard_only() (
  set -eo pipefail
  local base= file image container expected actual
  override=compose.override.yaml
  restart=0 created=0
  up=(docker compose up -d --no-deps --no-build --pull never --wait --wait-timeout 60 dashboard)
  docker compose version >/dev/null || { echo "Для замены панели нужен Docker Compose v2 или новее." >&2; exit 1; }
  if ! docker compose up --help | grep -F -- '--wait-timeout' >/dev/null; then
    echo "Установите Docker Compose с поддержкой --wait-timeout или замените панель вручную." >&2
    exit 1
  fi
  check_docker_sock_perms
  check_jq
  for file in compose.{yaml,yml} docker-compose.{yaml,yml}; do
    if [[ -f "$file" ]]; then
      if [[ -n "$base" || -L "$file" ]]; then
        echo "Ожидается один обычный Compose-файл. Используйте ручную замену из README." >&2
        exit 1
      fi
      base=$file
    fi
  done
  if [[ -z "$base" || -n "${COMPOSE_FILE:-}" ]]; then
    echo "Запустите команду в папке работающего NetBird с одним стандартным Compose-файлом." >&2
    exit 1
  fi
  for file in {compose,docker-compose}.override.{yaml,yml}; do
    if [[ -e "$file" || -L "$file" ]]; then
      echo "Файл $file уже существует. Ничего не меняем. См. ручную замену в README." >&2
      exit 1
    fi
  done

  image=$(docker compose config --format json | jq -er '.services.dashboard | select(.build == null) | .image // empty') || {
    echo "Не найден стандартный сервис dashboard с готовым образом." >&2
    exit 1
  }
  if [[ ! "$image" =~ ^(docker\.io/)?netbirdio/dashboard([:@].*)?$ || "$image" == *rootless* || "$image" == *ubi* ]]; then
    echo "Установлен другой образ панели ($image). Проверьте совместимость вручную." >&2
    exit 1
  fi
  container=$(docker compose ps -q dashboard)
  if [[ -z "$container" || "$container" == *$'\n'* ]] ||
      [[ "$(docker inspect --format '{{.Config.Image}}' "$container")" != "$image" ]] ||
      [[ "$(docker inspect --format '{{ index .Config.Labels "com.docker.compose.project.config_files" }}' "$container")" != "$(pwd -P)/$base" ]]; then
    echo "Не найден работающий dashboard из этого единственного Compose-файла. Проверьте папку и конфигурацию." >&2
    exit 1
  fi
  if [[ "$(docker inspect --format '{{.Image}}' "$container")" != "$(docker image inspect --format '{{.Id}}' "$image")" ]]; then
    echo "Тег прежней панели указывает на другой образ. Сначала сохраните работающую версию для отката." >&2
    exit 1
  fi

  echo "Заменяем только веб-панель ($image). Основной файл $base останется без изменений."
  ru_prepare_image
  # Compare fingerprints only. Never print or persist the resolved configuration and its secrets.
  expected=$(docker compose config --format json | jq -cS --arg img "$RU_IMAGE" \
    '.services.dashboard |= (.image = $img | .pull_policy = "never")' | sha256sum)

  rollback() {
    if (( created )); then
      echo "Не удалось применить перевод. Возвращаем прежнюю конфигурацию." >&2
      rm -f -- "$override" || return 1
      if (( restart )); then
        "${up[@]}" || echo "Автоматический откат не удался. Проверьте docker compose logs dashboard." >&2
      fi
    fi
  }
  trap rollback EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  ( set -C; : > "$override" )
  created=1
  printf '# NetBird Dashboard RU\nservices:\n  dashboard:\n    image: %s\n    pull_policy: never\n' "$RU_IMAGE" > "$override"
  actual=$(docker compose config --format json | jq -cS . | sha256sum)
  if [[ "$actual" != "$expected" ]]; then
    echo "Compose применяет файл $override не так, как ожидалось. Проверьте настройки проекта." >&2
    exit 1
  fi
  restart=1
  "${up[@]}"
  created=0
  echo "Готово! Откройте веб-панель по прежнему адресу. Настройки перевода — в $override."
)

ru_main() {
  if (( $# > 1 )); then
    echo "Укажите только один режим установки. Список режимов доступен с --help." >&2
    return 2
  fi
  case "${1:-}" in
    '') ru_check_directory; init_environment ;;
    --dashboard-only) ru_dashboard_only ;;
    --image-only) check_docker_sock_perms; ru_prepare_image; echo "Образ готов — $RU_IMAGE" ;;
    --help|-h)
      echo "Без параметров      Установить NetBird с русской панелью в пустой папке."
      echo "--dashboard-only    Заменить панель в работающем проекте Docker Compose."
      echo "--image-only        Только подготовить локальный образ русской панели."
      ;;
    *) echo "Неизвестный параметр. Выполните команду с --help." >&2; return 2 ;;
  esac
}

if [[ "${BASH_SOURCE[0]:-$0}" == "$0" ]]; then
  ru_main "$@"
fi
