#!/bin/sh
# auto-reboot.sh — 每日空闲时段：先信道优化，再按 60 秒流量判定是否重启，并发送任务报告
# 用法: auto-reboot.sh [--dry]   禁用: touch $RO_STATE_DIR/auto-reboot.skip
. /usr/lib/routerops/routerops-lib.sh || exit 1
DRY=0; [ "$1" = "--dry" ] && DRY=1
HIST="$RO_STATE_DIR/reboot-history.log"
LOG="$RO_LOG_DIR/auto-reboot.log"
MAIL=/usr/lib/routerops/router-mail.sh
log() { MSG="[$(date '+%F %T')] $*"; echo "$MSG" >> "$LOG"; [ "$DRY" = "1" ] && echo "$MSG"; }

[ "$RO_REBOOT_ENABLE" = "1" ] || { log "RO_REBOOT_ENABLE=0，退出"; exit 0; }
if [ -f "$RO_STATE_DIR/auto-reboot.skip" ]; then log "存在 auto-reboot.skip，跳过"; exit 0; fi
H=$(date +%H)
H=$(printf '%s' "$H" | sed 's/^0*//'); [ -z "$H" ] && H=0
if [ "$H" -lt "$RO_REBOOT_WINDOW_START" ] || [ "$H" -ge "$RO_REBOOT_WINDOW_END" ]; then
  log "不在窗口内 (${H}点)，退出"; exit 0
fi

if [ "$DRY" = "1" ]; then /usr/lib/routerops/wifi-chanopt.sh --dry; else /usr/lib/routerops/wifi-chanopt.sh; fi
sleep 15
CHAN_SUM=$(awk '/开始信道扫描/{buf=""} {buf=buf $0 "\n"} END{printf "%s", buf}' "$RO_LOG_DIR/wifi-chanopt.log" 2>/dev/null | grep -E '开始信道扫描|当前=|计划|应用后|无需切换|已切换到新信道|回滚|校验失败' | tail -n 6)

STA=0
for d in "$RO_WIFI_24_DEV" "$RO_WIFI_5_DEV"; do
  C=$(iw dev "$d" station dump 2>/dev/null | grep -c '^Station'); STA=$((STA + C))
done
ARP=$(ip neigh show dev br-lan 2>/dev/null | grep -cE 'REACHABLE|DELAY|PROBE')
NOW=$(date +%s)
LEASE=$(awk -v now="$NOW" '$1 > now {c++} END{print c+0}' /etc/dnsmasq.leases 2>/dev/null)
[ -z "$LEASE" ] && LEASE=0
log "检测：无线=$STA 活跃ARP=$ARP 租约=$LEASE"

R1=$(cat /sys/class/net/br-lan/statistics/rx_bytes); T1=$(cat /sys/class/net/br-lan/statistics/tx_bytes)
sleep "$RO_REBOOT_IDLE_SEC"
R2=$(cat /sys/class/net/br-lan/statistics/rx_bytes); T2=$(cat /sys/class/net/br-lan/statistics/tx_bytes)
DELTA=$(( (R2 - R1) + (T2 - T1) ))
log "60 秒 br-lan 流量：$DELTA 字节"

if [ "$DELTA" -gt "$RO_REBOOT_TRAFFIC_THRESHOLD" ]; then
  log "流量高于阈值，跳过重启"
  if [ "$DRY" != "1" ]; then
    {
      echo "每日空闲检测任务"
      echo "无线关联: $STA 台 | 活跃 ARP: $ARP | DHCP 租约: $LEASE"
      echo "60 秒 br-lan 流量: $DELTA 字节（阈值 ${RO_REBOOT_TRAFFIC_THRESHOLD} 字节）"
      echo "判定: 流量高于阈值，跳过本次重启"
      echo; echo "信道优化记录:"; echo "$CHAN_SUM"
    } | $MAIL info '每日任务: 跳过重启（流量活跃）' >/dev/null 2>&1
  fi
  exit 0
fi

log "判定空闲，执行重启"
if [ "$DRY" = "1" ]; then log "DRY-RUN：此处本应 reboot"; exit 0; fi
{
  echo "每日空闲检测任务"
  echo "无线关联: $STA 台 | 活跃 ARP: $ARP | DHCP 租约: $LEASE"
  echo "60 秒 br-lan 流量: $DELTA 字节（阈值 ${RO_REBOOT_TRAFFIC_THRESHOLD} 字节）"
  echo "判定: 空闲，执行自动重启（路由器即将重启）"
  echo; echo "信道优化记录:"; echo "$CHAN_SUM"
} | $MAIL info '每日任务: 空闲重启已触发' >/dev/null 2>&1
log "已发送每日任务邮件"
echo "[$(date '+%F %T')] 空闲自动重启 关联=$STA arp=$ARP lan_traffic=${DELTA}B" >> "$HIST"
date +%s > "$RO_STATE_DIR/reboot-pending"
sync
reboot
