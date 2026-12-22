#!/bin/sh
# routerops-lib.sh — 公共函数与配置加载（只可 root 读取）
RO_CONF=${RO_CONF:-/etc/routerops/routerops.conf}
[ -f "$RO_CONF" ] || { echo "routerops: missing config $RO_CONF" >&2; exit 1; }
case "$(stat -c '%a' "$RO_CONF" 2>/dev/null)" in
  600|400) ;;
  *) echo "routerops: $RO_CONF mode must be 600 or 400 (got $(stat -c '%a' "$RO_CONF" 2>/dev/null)). run: chmod 600 $RO_CONF" >&2; exit 1 ;;
esac
. "$RO_CONF"

: "${RO_ROUTER_NAME:=router}"
: "${RO_STATE_DIR:=/root/routerops}"
: "${RO_LOG_DIR:=$RO_STATE_DIR}"
: "${RO_FROM_NAME:=RouterOps}"
: "${RO_WIFI_24_DEV:=phy0-ap0}"
: "${RO_WIFI_5_DEV:=phy1-ap0}"
: "${RO_WIFI_24_CHANNELS:=1 6 11}"
: "${RO_WIFI_24_WIDTH:=20}"
: "${RO_WIFI_24_HTMODE:=HE20}"
: "${RO_WIFI_5_BLOCKS:=42 58 155}"
: "${RO_WIFI_5_WIDTH:=80}"
: "${RO_WIFI_5_HTMODE:=HE80}"
: "${RO_WIFI_5_MAP:=42:36 58:52 155:149}"
: "${RO_WIFI_HYSTERESIS:=0.8}"
: "${RO_SKIP_ESSID:=}"
: "${RO_PANEL_ENABLED:=0}"
: "${RO_REBOOT_ENABLE:=1}"
: "${RO_REBOOT_WINDOW_START:=3}"
: "${RO_REBOOT_WINDOW_END:=5}"
: "${RO_REBOOT_IDLE_SEC:=60}"
: "${RO_REBOOT_TRAFFIC_THRESHOLD:=1048576}"
: "${RO_LAN_WHITELIST_FILE:=/etc/routerops/lan-devices.known}"
: "${RO_LAN_UNKNOWN_COOLDOWN:=604800}"
: "${RO_IOT_TARGETS_FILE:=/etc/routerops/lan-watch.targets}"
: "${RO_IOT_OFFLINE_SEC:=1800}"
: "${RO_IOT_ALERT_COOLDOWN:=21600}"
: "${RO_IOT_SIG_MIN:=-72}"
: "${RO_IOT_SIG_MAX:=-25}"
: "${RO_IOT_TXFAIL_PCT:=15}"
: "${RO_WD_PING_TARGET:=223.5.5.5}"
: "${RO_WD_HTTP_URL:=http://www.baidu.com}"
: "${RO_QUALITY_URL:=https://mirrors.tuna.tsinghua.edu.cn/ubuntu-releases/26.10/ubuntu-26.10-beta-desktop-amd64.iso}"
: "${RO_QUALITY_SECONDS:=15}"
: "${RO_QUALITY_MIN_MBPS:=10}"
: "${RO_QUALITY_MAX_RETRANS:=5}"
: "${RO_LOG_KEEP_MAIL:=300}"
: "${RO_LOG_KEEP_CHANOPT:=400}"
: "${RO_LOG_KEEP_QUALITY:=250}"
: "${RO_LOG_KEEP_TRAFFIC:=2160}"
: "${RO_LOG_KEEP_WATCH:=300}"

mkdir -p "$RO_STATE_DIR" "$RO_LOG_DIR" 2>/dev/null
chmod 700 "$RO_STATE_DIR" 2>/dev/null

ro_log() {   # ro_log <logfile> <msg...>
  _f="$1"; shift
  echo "[$(date '+%F %T')] $*" >> "$RO_LOG_DIR/$_f"
}
ro_now() { date +%s; }
ro_clean() { printf '%s' "$1" | tr -d '\r\n'; }         # 去控制字符
ro_valid_mac() { printf '%s' "$1" | grep -qiE '^([0-9a-f]{2}:){5}[0-9a-f]{2}$'; }
