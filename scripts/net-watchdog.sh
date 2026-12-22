#!/bin/sh
# net-watchdog.sh — 外网看门狗（分级自愈 + 邮件）
. /usr/lib/routerops/routerops-lib.sh || exit 1
LOG="$RO_LOG_DIR/net-watchdog.log"
STATE="$RO_STATE_DIR/net-watchdog.fail"
MAIL=/usr/lib/routerops/router-mail.sh
log() { echo "[$(date '+%F %T')] $*" >> "$LOG"; }
healthy() {
  ping -c 2 -W 3 "$RO_WD_PING_TARGET" >/dev/null 2>&1 && return 0
  wget -q -O /dev/null --timeout=6 "$RO_WD_HTTP_URL" && return 0
  return 1
}
if healthy; then
  if [ -f "$STATE" ]; then
    N=$(cat "$STATE" 2>/dev/null || echo 0)
    rm -f "$STATE"
    log "外网恢复（此前连续失败 $N 次）"
    {
      echo "外网连通性已恢复正常。"
      echo "此前连续失败次数: $N"
      echo "恢复时间: $(date '+%F %T')"
    } | $MAIL ok '外网已恢复' >/dev/null 2>&1
  fi
  exit 0
fi
N=$(cat "$STATE" 2>/dev/null || echo 0)
N=$((N + 1)); echo "$N" > "$STATE"
log "外网不通（连续第 $N 次）"
case "$N" in
  1) { echo "外网连通性检测失败。"; echo "连续失败: 1 次"; echo "时间: $(date '+%F %T')"; } | $MAIL warn '外网连接异常' >/dev/null 2>&1 ;;
  2) log "重启 minieap"; /etc/init.d/minieap restart
     { echo "连续 2 次外网不通，已重启认证进程 minieap。"; echo "时间: $(date '+%F %T')"; } | $MAIL warn '看门狗已执行: 重启认证 minieap' >/dev/null 2>&1 ;;
  4) log "重连 WAN"; ifup wan
     { echo "连续 4 次外网不通，已重连 WAN。"; echo "时间: $(date '+%F %T')"; } | $MAIL warn '看门狗已执行: 重连 WAN' >/dev/null 2>&1 ;;
  6) log "重启网络"; /etc/init.d/network reload
     { echo "连续 6 次外网不通，已重启网络。"; echo "时间: $(date '+%F %T')"; } | $MAIL error '看门狗已执行: 重启网络' >/dev/null 2>&1 ;;
  8) log "多次失败，重置计数"; rm -f "$STATE"
     { echo "连续 8 次检测仍不通，已重置失败计数。"; echo "时间: $(date '+%F %T')"; } | $MAIL error '外网持续不通（看门狗已重置计数）' >/dev/null 2>&1 ;;
esac
exit 0
