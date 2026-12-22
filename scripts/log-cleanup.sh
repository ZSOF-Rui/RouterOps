#!/bin/sh
# log-cleanup.sh — 清理长期日志（行数上限可配）
. /usr/lib/routerops/routerops-lib.sh || exit 1
trim() { f="$1"; n="$2"; [ -f "$f" ] || return 0; c=$(wc -l < "$f" 2>/dev/null); [ -z "$c" ] && return 0; [ "$c" -gt "$n" ] && { tail -n "$n" "$f" > "$f.tmp" && mv "$f.tmp" "$f"; }; }
LOGD="$RO_LOG_DIR"
trim "$LOGD/router-mail.log" "$RO_LOG_KEEP_MAIL"
trim "$LOGD/wifi-chanopt.log" "$RO_LOG_KEEP_CHANOPT"
trim "$LOGD/net-quality.log" "$RO_LOG_KEEP_QUALITY"
trim "$LOGD/traffic-hourly.log" "$RO_LOG_KEEP_TRAFFIC"
trim "$LOGD/wan-ip-watch.log" "$RO_LOG_KEEP_WATCH"
trim "$LOGD/lan-watch.log" "$RO_LOG_KEEP_WATCH"
trim "$LOGD/iot-watch.log" "$RO_LOG_KEEP_WATCH"
trim "$LOGD/net-watchdog.log" "$RO_LOG_KEEP_WATCH"
trim "$RO_STATE_DIR/reboot-history.log" 80
if [ -f "$RO_STATE_DIR/lan-unknown.seen" ]; then
  NOW=$(date +%s)
  awk -v n="$NOW" '$2 > n-2592000' "$RO_STATE_DIR/lan-unknown.seen" 2>/dev/null | tail -n 100 > "$RO_STATE_DIR/lan-unknown.seen.tmp" && mv "$RO_STATE_DIR/lan-unknown.seen.tmp" "$RO_STATE_DIR/lan-unknown.seen"
fi
exit 0
