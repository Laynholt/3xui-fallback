#!/bin/sh
# Renders /etc/nginx/nginx.conf from the template and starts nginx.
# Shared by docker-compose.yml and tests/lib.sh. RENDER_ONLY=1 stops after `nginx -t`.
set -e

# envsubst only these, so nginx runtime variables such as $host survive.
RENDER_VARS='$SITE_DOMAIN
$MOSQUITO_SWATTER_EVENTS
$PANEL_HTTPS_PORT $SUBS_HTTPS_PORT $PANEL_HIDE_SPONSORS
$PANEL_PATH_PREFIX $SUBS_PATH_PREFIX $SUBS_JSON_PATH_PREFIX
$PANEL_BACKEND_SCHEME
$PANEL_BACKEND_HOST $PANEL_BACKEND_PORT $PANEL_BACKEND_TLS_NAME $PANEL_BACKEND_SSL_VERIFY
$SUBS_BACKEND_SCHEME
$SUBS_BACKEND_HOST $SUBS_BACKEND_PORT $SUBS_BACKEND_TLS_NAME $SUBS_BACKEND_SSL_VERIFY'

umask 027

bad_var() {
  echo "render.sh: bad $1: $2" >&2
  exit 1
}

# tr: a newline would let grep match one line and pass the rest into the config.
match_re() {
  printf '%s' "$1" | tr '\n' ' ' | grep -Eqx "$2"
}

check_port() {
  match_re "$2" '[1-9][0-9]{0,4}' && [ "$2" -le 65535 ] || bad_var "$1" "$2"
}

check_scheme() {
  case "$2" in
    http|https) ;;
    *) bad_var "$1" "$2" ;;
  esac
}

check_verify() {
  case "$2" in
    on|off) ;;
    *) bad_var "$1" "$2" ;;
  esac
}

check_host() {
  match_re "$2" '[A-Za-z0-9._-]+|\[[0-9A-Fa-f:.]+\]' || bad_var "$1" "$2"
}

check_prefix() {
  match_re "$2" '/[A-Za-z0-9._~-]+(/[A-Za-z0-9._~-]+)*/?' || bad_var "$1" "$2"
}

# Nginx lowercases $host before `if ($host != ...)`; reject uppercase or malformed domains.
match_re "${SITE_DOMAIN:-}" '[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?(\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)*' \
  && [ "${#SITE_DOMAIN}" -le 253 ] || bad_var SITE_DOMAIN "${SITE_DOMAIN:-}"

check_port PANEL_HTTPS_PORT "${PANEL_HTTPS_PORT:-}"
check_port SUBS_HTTPS_PORT "${SUBS_HTTPS_PORT:-}"
check_port PANEL_BACKEND_PORT "${PANEL_BACKEND_PORT:-}"
check_port SUBS_BACKEND_PORT "${SUBS_BACKEND_PORT:-}"

check_prefix PANEL_PATH_PREFIX "${PANEL_PATH_PREFIX:-}"
check_prefix SUBS_PATH_PREFIX "${SUBS_PATH_PREFIX:-}"
# Normalize a single trailing slash so location /prefix/ and /prefix/sponsors stay valid.
export PANEL_PATH_PREFIX="${PANEL_PATH_PREFIX%/}"
export SUBS_PATH_PREFIX="${SUBS_PATH_PREFIX%/}"

check_scheme PANEL_BACKEND_SCHEME "${PANEL_BACKEND_SCHEME:-}"
check_scheme SUBS_BACKEND_SCHEME "${SUBS_BACKEND_SCHEME:-}"
check_host PANEL_BACKEND_HOST "${PANEL_BACKEND_HOST:-}"
check_host SUBS_BACKEND_HOST "${SUBS_BACKEND_HOST:-}"

export PANEL_BACKEND_TLS_NAME="${PANEL_BACKEND_TLS_NAME:-$PANEL_BACKEND_HOST}"
export SUBS_BACKEND_TLS_NAME="${SUBS_BACKEND_TLS_NAME:-$SUBS_BACKEND_HOST}"
match_re "$PANEL_BACKEND_TLS_NAME" '[A-Za-z0-9._:-]+|\[[0-9A-Fa-f:.]+\]' || bad_var PANEL_BACKEND_TLS_NAME "$PANEL_BACKEND_TLS_NAME"
match_re "$SUBS_BACKEND_TLS_NAME" '[A-Za-z0-9._:-]+|\[[0-9A-Fa-f:.]+\]' || bad_var SUBS_BACKEND_TLS_NAME "$SUBS_BACKEND_TLS_NAME"

check_verify PANEL_BACKEND_SSL_VERIFY "${PANEL_BACKEND_SSL_VERIFY:-}"
check_verify SUBS_BACKEND_SSL_VERIFY "${SUBS_BACKEND_SSL_VERIFY:-}"

# PANEL_ALLOWED_CIDR is a space-separated list; each token becomes one allow line.
# Validate every token so a value like "1.2.3.4; allow all" cannot inject directives.
set -f
panel_allow=
for token in $PANEL_ALLOWED_CIDR; do
  if [ "$token" != all ] && ! printf '%s\n' "$token" | grep -Eqx '[0-9A-Fa-f:.]+(/[0-9]{1,3})?'; then
    echo "render.sh: bad PANEL_ALLOWED_CIDR token: $token" >&2
    exit 1
  fi
  panel_allow="${panel_allow}allow $token;
"
done
set +f
if [ -z "$panel_allow" ]; then
  echo "render.sh: bad PANEL_ALLOWED_CIDR token: " >&2
  exit 1
fi
printf '%s' "$panel_allow" > /etc/nginx/panel-allow.conf

# Optional second subscription prefix (e.g. for JSON subscriptions); empty means off.
if [ -n "${SUBS_JSON_PATH_PREFIX:-}" ]; then
  if ! match_re "$SUBS_JSON_PATH_PREFIX" '/[A-Za-z0-9._~-]+(/[A-Za-z0-9._~-]+)*' \
    || [ "$SUBS_JSON_PATH_PREFIX" = "$SUBS_PATH_PREFIX" ] || [ "$SUBS_JSON_PATH_PREFIX/" = "$SUBS_PATH_PREFIX" ]; then
    bad_var SUBS_JSON_PATH_PREFIX "$SUBS_JSON_PATH_PREFIX"
  fi
  printf 'location %s/ {\n    set $subs_forwarded_prefix %s;\n    include /etc/nginx/subs-proxy.conf;\n}\n' \
    "$SUBS_JSON_PATH_PREFIX" "$SUBS_JSON_PATH_PREFIX" > /etc/nginx/subs-json.conf
else
  : > /etc/nginx/subs-json.conf
fi

cat > /etc/nginx/error-pages.conf <<'EOF'
error_page 400 /400.html;
error_page 401 /401.html;
error_page 404 /404.html;
error_page 405 /405.html;
error_page 500 /500.html;
error_page 502 /502.html;
error_page 503 /503.html;
error_page 504 /504.html;
EOF

mkdir -p /var/log/swatter
if [ "${MOSQUITO_SWATTER_EVENTS:-0}" = 1 ]; then
  ln -sf /dev/null /var/log/nginx/panel_error.log
  ln -sf /dev/null /var/log/nginx/subs_error.log
else
  ln -sf /dev/stdout /var/log/nginx/panel_access.log
  ln -sf /dev/stdout /var/log/nginx/subs_access.log
  ln -sf /dev/stderr /var/log/nginx/panel_error.log
  ln -sf /dev/stderr /var/log/nginx/subs_error.log
fi

# Anything but 1 is off; the value goes into a quoted map key.
[ "${PANEL_HIDE_SPONSORS:-}" = 1 ] || PANEL_HIDE_SPONSORS=0
export PANEL_HIDE_SPONSORS
if [ "${MOSQUITO_SWATTER_EVENTS:-0}" = 1 ]; then
  export MOSQUITO_SWATTER_EVENTS=1
else
  export MOSQUITO_SWATTER_EVENTS=0
fi

envsubst "$RENDER_VARS" < /etc/nginx/templates/nginx.conf.template > /etc/nginx/nginx.conf
envsubst "$RENDER_VARS" < /etc/nginx/templates/subs-proxy.conf.template > /etc/nginx/subs-proxy.conf
nginx -t -q
[ "${RENDER_ONLY:-0}" = 1 ] && exit 0
exec nginx -g 'daemon off;'
