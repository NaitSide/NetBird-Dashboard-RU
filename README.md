# NetBird Dashboard RU

Русская версия [веб-панели NetBird](https://github.com/netbirdio/dashboard) для тех, кто запускает NetBird на своём сервере (self-hosted). Это неофициальный форк с переводом интерфейса и сохранением оригинального оформления.

При первом открытии панель работает на русском. Чтобы переключиться на English, нажмите на глобус в верхней панели. Браузер запомнит выбор.

[![Устройства в русской версии NetBird Dashboard](docs/demo/peers-ru-1680.png)](https://naitside.github.io/NetBird-Dashboard-RU/)

**[Посмотреть демонстрацию панели →](https://naitside.github.io/NetBird-Dashboard-RU/)**

<a id="install"></a>
## Установка

- [Устанавливаю NetBird впервые](#first-install)
- [NetBird уже работает, хочу русскую панель](#dashboard-only)

<a id="first-install"></a>
### 1. Установить NetBird с нуля

Русская версия официального установщика NetBird.

```bash
curl -fsSL https://raw.githubusercontent.com/NaitSide/NetBird-Dashboard-RU/main/getting-started.sh | bash
```

<a id="dashboard-only"></a>
### 2. Добавить русский язык в работающий NetBird

Установщик заменит только веб-панель. Сервер NetBird продолжит работать. Пользователи, устройства, сети и правила доступа сохранятся.

Выполните команду **в папке с действующим Compose-файлом**.

```bash
curl -fsSL https://raw.githubusercontent.com/NaitSide/NetBird-Dashboard-RU/main/getting-started.sh | bash -s -- --dashboard-only
```

Панель ненадолго станет недоступна. Установщик укажет новый образ в отдельном файле `compose.override.yaml`. Исходный Compose-файл останется без изменений.

Если у вас нестандартная установка или уже есть файл переопределений, воспользуйтесь [ручной заменой панели](docs/installation-ru.md#manual).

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
