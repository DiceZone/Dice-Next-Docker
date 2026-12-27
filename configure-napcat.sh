#!/usr/bin/env sh
set -eu

APP_DIR="${APP_DIR:-/app}"
CONFIG_DIR="$APP_DIR/config"
DATABASE_FILE="$APP_DIR/data/dice.db"
NAPCAT_DIR="$APP_DIR/napcat/config"
SECTIONS='server dice events webui i18n backup hot_reload'

log_info() {
    printf '%s\n' "[dice-next] $*"
}

if [ "${MODE:-}" != "napcat" ]; then
    exit 0
fi

log_info 'MODE=napcat: configuring the QQ OneBot adapter for reverse WebSocket port 3002.'

mkdir -p "$CONFIG_DIR"

# 随机 access_token：首次生成后保存在 config 目录并复用，Dice!Next 与 NapCat 使用同一令牌。
TOKEN_FILE="$CONFIG_DIR/napcat_access_token"
if [ ! -s "$TOKEN_FILE" ]; then
    head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n' > "$TOKEN_FILE"
    chmod 600 "$TOKEN_FILE"
fi
NAPCAT_TOKEN="$(tr -d '[:space:]' < "$TOKEN_FILE")"

# 旧版脚本写的 default_config.json 已不再被核心读取；目录里只有它时，核心会拒绝启动。
rm -f "$CONFIG_DIR/default_config.json"

# 核心把每个功能的配置存成单独的文件，缺任何一个都会改用默认配置，连同 adapters.json 一起重写。
# 所以全新安装要先补齐其余文件，内容留空即为默认值。
has_config() {
    [ -f "$CONFIG_DIR/adapters.json" ] && return 0
    for section in $SECTIONS; do
        [ -f "$CONFIG_DIR/$section.json" ] && return 0
    done
    return 1
}
# 数据库里有配置快照或旧适配器时，由核心自行恢复配置。
has_saved_state() {
    [ -s "$DATABASE_FILE" ] || return 1
    for query in \
        "SELECT COUNT(*) FROM dice_config WHERE key = 'system_config_snapshot';" \
        "SELECT COUNT(*) FROM adapters;"; do
        count="$(sqlite3 -readonly "$DATABASE_FILE" "$query" 2>/dev/null || printf '0')"
        [ "${count:-0}" != "0" ] && return 0
    done
    return 1
}

if ! has_config && ! has_saved_state; then
    for section in $SECTIONS; do
        printf '{}\n' > "$CONFIG_DIR/$section.json"
    done
    printf '[]\n' > "$CONFIG_DIR/adapters.json"
fi

# 3002 端口只能由一个 OneBot 适配器监听，因此只保留第一个并设为反向 WebSocket。其他平台的适配器不变。
ADAPTERS_FILE="$CONFIG_DIR/adapters.json"
if [ -f "$ADAPTERS_FILE" ]; then
    ADAPTERS_TMP="$ADAPTERS_FILE.tmp"
    jq --arg token "$NAPCAT_TOKEN" '
      (map(select(.type == "onebot_v11"))[0] // {}) as $previous
      | map(select(.type != "onebot_v11")) + [
          $previous + {
            "name": ($previous.name // "NapCat"),
            "type": "onebot_v11",
            "connection_mode": "reverse_ws",
            "endpoint": "3002",
            "access_token": (if ($previous.access_token // "") == "" then $token else $previous.access_token end),
            "enabled": true
          }
        ]
    ' "$ADAPTERS_FILE" > "$ADAPTERS_TMP"
    # 只有内容真的不同才改写，键的顺序和缩进不算。
    if [ "$(jq -cS . "$ADAPTERS_FILE")" = "$(jq -cS . "$ADAPTERS_TMP")" ]; then
        rm -f "$ADAPTERS_TMP"
    else
        [ -f "$ADAPTERS_FILE.pre-napcat" ] || cp "$ADAPTERS_FILE" "$ADAPTERS_FILE.pre-napcat"
        mv "$ADAPTERS_TMP" "$ADAPTERS_FILE"
        log_info "Updated $ADAPTERS_FILE."
    fi
else
    log_info 'adapters.json is missing; Dice!Next restores it from the database. Restart the container once to apply the NapCat adapter.'
fi

# NapCat 登录账号时，以 onebot11.json 为模板生成该账号的 OneBot 配置。
if [ -d "$NAPCAT_DIR" ]; then
    NAPCAT_CONFIG="$NAPCAT_DIR/onebot11.json"
    if [ ! -f "$NAPCAT_CONFIG" ]; then
        jq -n --arg token "$NAPCAT_TOKEN" '{
          "network": {
            "httpServers": [], "httpClients": [], "websocketServers": [],
            "websocketClients": [{
              "name": "dice-next", "enable": true, "url": "ws://dice-next:3002",
              "messagePostFormat": "array", "reportSelfMessage": false,
              "reconnectInterval": 5000, "token": $token, "debug": false, "heartInterval": 30000
            }]
          },
          "musicSignUrl": "", "enableLocalFile2Url": false, "parseMultMsg": false
        }' > "$NAPCAT_CONFIG"
        log_info "Created $NAPCAT_CONFIG."
    else
        NAPCAT_TMP="$NAPCAT_CONFIG.tmp"
        jq --arg token "$NAPCAT_TOKEN" '
          if (.network.websocketClients | type) == "array"
          then .network.websocketClients |= map(if .name == "dice-next" then .token = $token else . end)
          else . end' "$NAPCAT_CONFIG" > "$NAPCAT_TMP"
        if [ "$(jq -cS . "$NAPCAT_CONFIG")" = "$(jq -cS . "$NAPCAT_TMP")" ]; then
            rm -f "$NAPCAT_TMP"
        else
            mv "$NAPCAT_TMP" "$NAPCAT_CONFIG"
            log_info 'NapCat access_token synced.'
        fi
    fi
fi

log_info 'NapCat reverse WebSocket configuration is ready.'
