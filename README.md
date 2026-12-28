# NetBird Dashboard RU

Русская версия [веб-панели NetBird](https://github.com/netbirdio/dashboard) для тех, кто запускает NetBird на своём сервере (self-hosted). Это неофициальный форк с переводом интерфейса и сохранением оригинального оформления.

При первом открытии панель работает на русском. Чтобы переключиться на English, нажмите на глобус в верхней панели. Браузер запомнит выбор.

## Установка

- [Устанавливаю NetBird впервые](#first-install)
- [NetBird уже работает, хочу русскую панель](#dashboard-only)

<a id="first-install"></a>
### 1. Установить NetBird с нуля

На VPS установится официальный NetBird с русской веб-панелью. Мы перевели [пошаговый установщик NetBird v0.86.1](https://github.com/netbirdio/netbird/releases/download/v0.86.1/getting-started.sh) и сохранили порядок вопросов, варианты ответов и настройки по умолчанию.

**Перед запуском** направьте домен или поддомен на IP вашего VPS. Нужен Linux с Docker, Docker Compose v2 или новее, `curl`, `jq` и `openssl`. Проверьте, что `docker ps` работает без ошибок, а порты TCP 443 и UDP 3478 доступны извне. [Все требования NetBird](https://docs.netbird.io/selfhosted/selfhosted-quickstart).

Подключитесь к VPS по SSH и выполните в отдельной пустой папке

```bash
curl -fsSL https://raw.githubusercontent.com/NaitSide/netbird-dashboard-ru/refs/heads/i18n/ru/getting-started.sh | bash
```

1. Введите свой домен без `https://`, например `netbird.my-domain.com`.
2. Если порты 80 и 443 свободны, нажмите **Enter**. Встроенный Traefik настроит HTTPS. Если сайты уже обслуживает Caddy, выберите **4** и добавьте предложенный фрагмент в Caddyfile.
3. Следуйте подсказкам в терминале. В вопросах `[y/N]` нажмите **Enter** для ответа «нет» или введите латинскую `y` для ответа «да».
4. Откройте адрес из терминала и создайте первую учётную запись администратора. Русская панель уже подключена.

<a id="dashboard-only"></a>
### 2. Добавить русский язык в работающий NetBird

Этот вариант заменит панель на русскую версию на базе Dashboard **v2.104.0**. Проверьте совместимость со своей версией NetBird. При перезапуске применятся и ваши изменения в настройках панели, если вы вносили их после запуска.

Для стандартной установки через Docker Compose с сервисом `dashboard` выполните команду **в папке с действующим Compose-файлом**.

```bash
curl -fsSL https://raw.githubusercontent.com/NaitSide/netbird-dashboard-ru/refs/heads/i18n/ru/getting-started.sh | bash -s -- --dashboard-only
```

Установщик создаст `compose.override.yaml` и перезапустит только веб-панель. На время перезапуска она будет недоступна. Основной Compose-файл, сервер NetBird и его база останутся без изменений. Откройте панель по привычному адресу.

Если у вас уже есть файл переопределений, нестандартное имя сервиса или несколько Compose-файлов, воспользуйтесь [ручной заменой панели](docs/installation-ru.md#manual).

<details>
<summary>Как вернуть прежнюю панель</summary>

Если вы использовали команду из второго варианта, переименуйте созданный ею файл и перезапустите панель в той же папке.

```bash
mv compose.override.yaml "compose.override.yaml.ru-disabled.$(date +%s)" &&
  docker compose up -d --no-deps --pull never dashboard
```

</details>

## О проекте

В основе панели — [NetBird Dashboard v2.104.0](https://github.com/netbirdio/dashboard/releases/tag/v2.104.0). Установщик проверяет контрольную сумму перевода и собирает образ `naitside/netbird-dashboard-ru:v2.104.0-ru.1` на вашем сервере. Node.js для установки не нужен.

[Исходный код установщика](getting-started.sh) · [Сборка и проверка](docs/installation-ru.md) · [Русский словарь](src/i18n/messages/ru.json)

Оригинальная панель разработана [командой NetBird и участниками проекта](https://github.com/netbirdio/dashboard). Механизм локализации и английский каталог адаптированы из [PR № 900](https://github.com/netbirdio/dashboard/pull/900) участника sakuradairong.

Панель распространяется по [GNU AGPL v3](LICENSE), установщик — по [BSD 3-Clause](https://github.com/netbirdio/netbird/blob/v0.86.1/LICENSE).
