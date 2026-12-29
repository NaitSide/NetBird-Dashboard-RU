# Установка и проверка NetBird Dashboard RU

[Две основные команды установки](../README.md#установка)

## Перед установкой с нуля

Направьте домен на публичный IP сервера. Подготовьте Linux с Docker, Docker Compose v2 или новее, `curl`, `jq` и `openssl`. Проверьте доступ к Docker командой `docker ps`. Для NetBird нужны TCP 443 и UDP 3478. [Требования NetBird](https://docs.netbird.io/selfhosted/selfhosted-quickstart).

Запустите первую команду из README в отдельной пустой папке. Введите домен без `https://`. Если порты 80 и 443 свободны, нажмите Enter для встроенного Traefik. Для уже работающего Caddy выберите 4 и добавьте предложенный фрагмент в Caddyfile.

<a id="manual"></a>
## Ручная замена панели

Автоматическая замена рассчитана на работающий сервис `dashboard` из одного стандартного Compose-файла, обычный образ `netbirdio/dashboard` и современный Docker Compose с поддержкой `--wait-timeout`. Режим `--dashboard-only` проверяет, что после подключения `compose.override.yaml` изменились только образ и правило его загрузки. При ошибке перезапуска он пытается вернуть прежний контейнер панели.

Если вы управляете проектом через `docker compose -f …`, используйте свои параметры `-f` во всех командах. Проверьте порт панели и совместимость версии. В этом образе nginx слушает порт 80 внутри контейнера. Для rootless с портом 8080 и UBI понадобится отдельная сборка.

1. В папке проекта проверьте имя сервиса панели и сохраните резервную копию действующего Compose-файла. Запишите прежние значения `image` и `pull_policy`.

   ```bash
   docker compose config --services
   docker compose config --images
   ```

2. На хосте Docker подготовьте только образ панели. Команда не перезапускает контейнеры.

   ```bash
   curl -fsSL https://raw.githubusercontent.com/NaitSide/NetBird-Dashboard-RU/main/getting-started.sh | bash -s -- --image-only
   ```

3. Укажите в настройках сервиса панели локальный образ. Оставьте существующие переменные окружения, порты, сети, тома и настройки прокси.

   ```yaml
   image: naitside/netbird-dashboard-ru:v2.104.0-ru.1
   pull_policy: never
   ```

4. Подставьте имя своего сервиса вместо `dashboard` и перезапустите его. Проверьте вход в панель, список устройств и переключение языка.

   ```bash
   docker compose config --quiet
   docker compose up -d --no-deps --pull never dashboard
   docker compose logs --tail 50 dashboard
   ```

Для отката верните прежние значения `image` и `pull_policy` и выполните `docker compose up -d --no-deps dashboard`.

## Запуск из локальной копии

Можно перенести на сервер файлы [getting-started.sh](../getting-started.sh) и [dashboard-ru.tar.gz](../installer/dashboard-ru.tar.gz). Docker понадобится доступ к реестру официальных образов. Укажите путь к архиву и запустите скрипт из пустой папки либо добавьте `--dashboard-only` и запустите из папки действующего проекта.

```bash
NETBIRD_RU_ARCHIVE=/path/to/dashboard-ru.tar.gz bash /path/to/getting-started.sh
```

## Что изменено в установщике

За основу взят [getting-started.sh из NetBird v0.86.1](https://github.com/netbirdio/netbird/releases/download/v0.86.1/getting-started.sh). Оригинальные образы сервера и NetBird Proxy по умолчанию имеют тег `latest`, как в этом скрипте. Версия установщика фиксирована отдельно от версии серверных контейнеров. Текст от Docker, системных программ и сторонних интерфейсов может остаться на английском.

Для новой установки сохранены вопросы, порядок настройки, генераторы конфигурации и поддержка переменных окружения. Если задать собственный `DASHBOARD_IMAGE`, скрипт использует его и пропускает сборку перевода. Перед записью файлов скрипт проверяет, что в папке нет другой конфигурации. При стандартной установке добавляет `pull_policy: never` для локального образа панели.

Архив содержит готовые статические файлы панели. Скрипт проверяет SHA-256 и добавляет их в официальный образ Dashboard v2.104.0, закреплённый по контрольной сумме. В образе остаются оригинальные nginx, сценарии запуска и IronRDP. Сборка не отправляет содержимое папки NetBird в Docker. После удаления локального образа его можно восстановить с помощью `--image-only`.

## Подготовка архива из исходников

Нужны Node.js 24, npm и Python 3.9+. Из чистой рабочей копии выполните

```bash
npm ci
NEXT_PUBLIC_DASHBOARD_VERSION=v2.104.0-ru.1 npm run build
python3 scripts/pack-dashboard.py
```

Скрипт упакует `out/` в `installer/dashboard-ru.tar.gz` и напечатает `RU_SHA256`. Укажите эту сумму в `getting-started.sh`. Проверьте оба файла перед публикацией. Для сборки отдельного Docker-образа из `out/` также доступен исходный [build.sh](../build.sh).

Словари [RU](../src/i18n/messages/ru.json) и [EN](../src/i18n/messages/en.json) используют одинаковые ключи. Для отсутствующего перевода панель показывает английский текст. Подробнее в [руководстве по локализации](internationalization.md).

## Проверка установщика

Для сравнения с оригиналом и проверки сценариев без запуска контейнеров нужны Linux, Bash, `jq`, Docker Compose v2 или новее и стандартные утилиты GNU. Выполните в корне репозитория

```bash
curl -fsSL https://github.com/netbirdio/netbird/releases/download/v0.86.1/getting-started.sh -o upstream.sh
echo '4adf89892b2806521f36ea20cf985d04695314d6a5a7b2112253db90dee28b11  upstream.sh' | sha256sum -c - &&
  bash scripts/test-parity.sh upstream.sh getting-started.sh
bash scripts/test-install.sh
```

Первый тест сравнивает созданные файлы и команды для 13 вариантов с одинаковым `DASHBOARD_IMAGE`. Второй проверяет конфигурацию через `docker compose config`, проверку архива, защиту существующих файлов и откат при сбое. Операции сборки, запуска контейнеров и сетевые запросы в тестах имитируются. Для полной проверки нужна пробная установка на отдельном VPS.
