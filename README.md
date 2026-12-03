# 3xui-fallback

[![nginx](https://img.shields.io/badge/nginx-reverse_proxy-009639?logo=nginx&logoColor=white)](https://nginx.org/)
[![docker compose](https://img.shields.io/badge/docker_compose-ready-2496ED?logo=docker&logoColor=white)](https://docs.docker.com/compose/)
[![error pages](https://img.shields.io/badge/error_pages-9_codes-0F172A)](#supported-errors)

Легковесный nginx-фронт для 3x-ui с кастомными fallback-страницами ошибок. Проект проксирует трафик на два backend-сервиса и подменяет стандартные nginx error pages на собственные HTML-шаблоны с общей анимацией и понятными сообщениями.

## Contents

- [Overview](#overview)
- [Preview](#preview)
- [Supported Errors](#supported-errors)
- [Request Flow](#request-flow)
- [Quick Start](#quick-start)
- [Host extensions](#host-extensions)
- [Mosquito Swatter](#mosquito-swatter)
- [Project Structure](#project-structure)

## Overview

Что есть в проекте:

- `docker-compose.yml` для запуска nginx в `host` network
- `nginx.conf` как шаблон с `envsubst`
- отдельные HTML-страницы для `400`, `401`, `403`, `404`, `405`, `500`, `502`, `503`, `504`
- общий `html/error-pages.css` с легкой фоновой анимацией
- примеры реальных экранов в `docs/screenshots/`

Проект рассчитан на два upstream backend:

- панель
- подписки

## Preview

<p>
  <img src="./docs/screenshots/401.png" alt="401 error page preview" width="49%" />
  <img src="./docs/screenshots/404.png" alt="404 error page preview" width="49%" />
</p>
<p>
  <img src="./docs/screenshots/502.png" alt="502 error page preview" width="49%" />
  <img src="./docs/screenshots/503.png" alt="503 error page preview" width="49%" />
</p>

## Supported Errors

| Code | Meaning | Template |
| --- | --- | --- |
| 400 | Bad Request | `html/400.html` |
| 401 | Unauthorized | `html/401.html` |
| 403 | Forbidden | `html/403.html` |
| 404 | Not Found | `html/404.html` |
| 405 | Method Not Allowed | `html/405.html` |
| 500 | Internal Server Error | `html/500.html` |
| 502 | Bad Gateway | `html/502.html` |
| 503 | Service Unavailable | `html/503.html` |
| 504 | Gateway Timeout | `html/504.html` |

## Request Flow

```mermaid
flowchart LR
    Client[Client] --> Nginx[Nginx frontend]
    Nginx -->|proxy / panel| Panel[Panel backend]
    Nginx -->|proxy / subs| Subs[Subscriptions backend]
    Panel -->|4xx / 5xx| Nginx
    Subs -->|4xx / 5xx| Nginx
    Nginx -->|error_page internal redirect| Html[Specific error HTML]
    Html --> Css[error-pages.css]
    Html --> Client
```

Ключевая механика:

```nginx
proxy_intercept_errors on;
error_page 401 /401.html;
error_page 404 /404.html;
error_page 502 /502.html;
error_page 503 /503.html;
```

HTML-файлы лежат в `/usr/share/nginx/html`. Сами страницы ошибок отдаются только через внутренний редирект nginx, а общий CSS доступен отдельно, чтобы браузер мог загрузить стили.

## Quick Start

1. Создайте `.env` на основе `.env.example`.
2. Заполните домен, HTTPS-порты, backend-адреса и пути к сертификатам.
3. Задайте `PANEL_ALLOWED_CIDR` для сети, из которой можно открывать панель.
4. Задайте path prefixes для панели и подписок.
5. Если backend-сервисы слушают только `127.0.0.1` на хосте, оставьте `PANEL_BACKEND_HOST=127.0.0.1` и `SUBS_BACKEND_HOST=127.0.0.1`.
6. Запустите контейнер:

```bash
docker compose up -d
```

Что происходит при старте:

- переменные окружения подставляются в `nginx.conf`
- итоговая конфигурация проверяется через `nginx -t`
- nginx запускается в foreground-режиме

## Environment Variables

Основные настройки берутся из `.env`:

- `SITE_DOMAIN`
- `PANEL_HTTPS_PORT`
- `SUBS_HTTPS_PORT`
- `PANEL_ALLOWED_CIDR`
- `PANEL_PATH_PREFIX`
- `SUBS_PATH_PREFIX`
- `SUBS_JSON_PATH_PREFIX` (необязательный)
- `PANEL_HIDE_SPONSORS` (необязательный)
- `PANEL_BACKEND_HOST`
- `PANEL_BACKEND_PORT`
- `PANEL_BACKEND_SCHEME`
- `PANEL_BACKEND_TLS_NAME`
- `PANEL_BACKEND_SSL_VERIFY`
- `SUBS_BACKEND_HOST`
- `SUBS_BACKEND_PORT`
- `SUBS_BACKEND_SCHEME`
- `SUBS_BACKEND_TLS_NAME`
- `SUBS_BACKEND_SSL_VERIFY`
- `SSL_CERT_FULLCHAIN_PATH`
- `SSL_CERT_PRIVKEY_PATH`

Для путей используйте формат:

- с ведущим `/`
- без завершающего `/`

Пример:

```env
PANEL_PATH_PREFIX=/super_duper_proxy_panel
SUBS_PATH_PREFIX=/comrades
PANEL_ALLOWED_CIDR=127.0.0.1/32
PANEL_BACKEND_HOST=127.0.0.1
SUBS_BACKEND_HOST=127.0.0.1
PANEL_BACKEND_SCHEME=http
SUBS_BACKEND_SCHEME=http
PANEL_BACKEND_TLS_NAME=127.0.0.1
SUBS_BACKEND_TLS_NAME=127.0.0.1
PANEL_BACKEND_SSL_VERIFY=on
SUBS_BACKEND_SSL_VERIFY=on
```

`PANEL_ALLOWED_CIDR` применяется только к panel proxy. Это список через пробел: каждое значение - IPv4/IPv6 адрес, CIDR или `all`, например `PANEL_ALLOWED_CIDR="203.0.113.0/24 198.51.100.7"`. Пустое значение или что-то другое (например, с `;`) - контейнер не запустится и напишет, какое значение плохое. Безопасный пример `127.0.0.1/32` оставляет панель доступной только локально. Для админской сети укажите ее CIDR, например `203.0.113.0/24`. Значение `all` открывает панель публично и должно использоваться только если внешний firewall, VPN или другой access gate уже enforced вне этого контейнера.

Клиенту вне `PANEL_ALLOWED_CIDR` панель отвечает обычной `404`, как любой несуществующий путь, а редирект `PANEL_PATH_PREFIX` → `PANEL_PATH_PREFIX/` выдается только разрешенным адресам. Так по ответам нельзя подобрать скрытый путь панели. Панель принимает тело запроса до 50 МБ, чтобы работал импорт `x-ui.db`.

`PANEL_HIDE_SPONSORS=1` отвечает на `PANEL_PATH_PREFIX/sponsors` пустым списком `{"success":true,"obj":{"sponsors":[]}}` из `html/sponsors-empty.json`, и 3x-ui не запрашивает список спонсоров с `raw.githubusercontent.com`. Ответ отдается после проверки `PANEL_ALLOWED_CIDR`: запрещенный адрес получает ту же `404`. Любое значение, кроме `1`, выключает опцию; по умолчанию она выключена.

Если panel backend на `127.0.0.1:19000` сам поднимает TLS и отвечает только по `https`, укажите:

```env
PANEL_BACKEND_SCHEME=https
```

Иначе nginx будет ходить к backend по `http`, а backend начнет отвечать `307 Temporary Redirect` на тот же внешний URL панели.

Для HTTPS upstream nginx по умолчанию проверяет сертификат backend через CA bundle контейнера (`*_BACKEND_SSL_VERIFY=on`; для `http` опция игнорируется) и использует `PANEL_BACKEND_TLS_NAME` / `SUBS_BACKEND_TLS_NAME` как TLS identity. Это позволяет подключаться к backend по `127.0.0.1`, но проверять сертификат по доменному имени из SAN. Например, если backend доступен на `127.0.0.1:19000`, а сертификат выпущен на `example.com`, задайте `PANEL_BACKEND_HOST=127.0.0.1`, `PANEL_BACKEND_TLS_NAME=example.com` и `PANEL_BACKEND_SSL_VERIFY=on`. Self-signed/private CA нужно доверить контейнеру или явно отключить проверку (`*_BACKEND_SSL_VERIFY=off`) для локального HTTPS backend; для локального backend без TLS оставляйте `PANEL_BACKEND_SCHEME=http` / `SUBS_BACKEND_SCHEME=http`.

Для страницы подписок location должен проксировать не только `/SUBS_PATH_PREFIX/<subid>`, но и вложенные пути вида `/SUBS_PATH_PREFIX/<subid>/...`, потому что `3x-ui` подгружает ассеты страницы относительно динамического `subid`. Поэтому в шаблоне nginx используется префиксный `location ${SUBS_PATH_PREFIX}/`.

Некорректные `subid`, на которые backend отвечает `400` или `404`, тоже подхватываются `error_page` и показывают кастомную страницу вместо сырого `Error!`.

Общие proxy-директивы подписок лежат в `subs-proxy.conf`, буферы заголовков ответа - 16k: 3x-ui отдает длинные заголовки вроде `Per-App-Proxy-List`, на которых стандартный буфер дает `502`. `SUBS_JSON_PATH_PREFIX` (например, `/json`) добавляет второй префикс подписок с тем же backend; пустое значение его выключает. В событиях Swatter пути под ним скрываются так же, как под `SUBS_PATH_PREFIX`.

## Host extensions

Локальные дополнения конфигурации без правки `nginx.conf`. nginx подключает файлы, если они есть:

- `/etc/nginx/sites/main/*.conf` - верхний контекст `main` (например, `load_module`), до `events`;
- `/etc/nginx/sites/http/*.conf` - контекст `http` (например, `map`, `more_clear_headers`), до первого `server`;
- `/etc/nginx/sites/subs/*.conf` - контекст `server` подписок (например, дополнительные `location`).

Для опционального модуля `headers-more` подключите `compose.headers-more.yml` (он монтирует только `.so`, не подменяя `nginx.conf`), загрузите модуль в `sites/main/headers-more.conf` (`load_module /etc/nginx/ngx_http_headers_more_filter_module.so;`) и разместите директивы `more_clear_headers` в `sites/http/`.

Без каталога `sites/` конфигурация такая же, как раньше. `sites/` и `docker-compose.override.yml` в `.gitignore`, монтирование делается только в override:

```yaml
# docker-compose.override.yml
services:
  nginx:
    volumes:
      - ./sites:/etc/nginx/sites:ro
```

Пример `sites/subs/hook.conf`:

```nginx
location = /hook {
    return 200 "ok";
}
```

`location` в `sites/subs/` может проксировать на backend подписок через общий файл: задайте `set $subs_forwarded_prefix /prefix;` и `include /etc/nginx/subs-proxy.conf;`.

Внимание: `location` с `=` или `^~` в `sites/subs/` обходит блокировку dotfile-путей (`.env`, `.git`), а `location`, который подключает `subs-proxy.conf`, обязан задать `set $subs_forwarded_prefix`, иначе `X-Forwarded-Prefix` уйдет пустым.

## Mosquito Swatter

Обычный Compose запускает fallback без событий Swatter. Чтобы включить их, добавьте override:

```sh
docker compose -f docker-compose.yml -f compose.swatter.yml up -d
```

Оба TLS-входа используют безопасный JSONL в постоянном bind mount, с redaction до SHA-256 и явным признаком отказа panel gate. Подробный контракт, опциональное изменение диагностики, ротация USR1, read-only source и проверки: [Swatter](docs/SWATTER.md).

Если Swatter уже собирал события через `docker logs`, перед обновлением выполните [миграцию сборщика](docs/SWATTER.md#migrating-an-existing-stdout-collector): новая версия пишет события в файл, и прежний bridge перестанет их получать.

## Project Structure

```text
.
├── .env.example
├── .gitignore
├── README.md
├── compose.headers-more.yml
├── compose.swatter.yml
├── docker-compose.yml
├── nginx.conf
├── render.sh
├── subs-proxy.conf
├── swatter.js
├── docs/
│   ├── SWATTER.md
│   ├── SWATTER-QUALIFICATION.md
│   └── screenshots/
│       ├── 401.png
│       ├── 404.png
│       ├── 502.png
│       └── 503.png
├── html/
│   ├── error-pages.css
│   ├── 400.html
│   ├── 401.html
│   ├── 403.html
│   ├── 404.html
│   ├── 405.html
│   ├── 500.html
│   ├── 502.html
│   ├── 503.html
│   ├── 504.html
│   └── sponsors-empty.json
└── tests/
    ├── lib.sh
    ├── edge-options.sh
    ├── report-findings.sh
    ├── sensitive-paths.sh
    ├── swatter.test.mjs
    ├── swatter-runtime.py
    └── fixtures/
        └── fallback-http.jsonl
```

## Dependency maintenance

The Compose image and regression test harnesses use the full nginx 1.30.7 Alpine image, pinned at digest `bef154735288bc38d99fac41ae63730684bcc661503673a04a0f9bc526ba8598`. This includes njs 1.0.2 and `ngx_http_js_module.so`; the slim image has no SHA-capable module. Update the Compose and test image pins together after reviewing nginx advisories and rerunning the tests, including actual module loading. For an existing installation, pull the new image before recreating the service: `docker compose pull && docker compose up -d`. If Swatter is enabled, first follow the [collector migration](docs/SWATTER.md#migrating-an-existing-stdout-collector) and keep `-f docker-compose.yml -f compose.swatter.yml` on both commands. Back up your configuration and retain the previous image for rollback.
