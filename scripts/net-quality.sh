#!/bin/sh
# net-quality.sh — 网络质量采样（下载速率 + TCP 重传率），异常告警 + 23 点日报
. /usr/lib/routerops/routerops-lib.sh || exit 1
LOG="$RO_LOG_DIR/net-quality.log"
MAIL=/usr/lib/routerops/router-mail.sh
get() { awk '/^Tcp:/{o=$12; r=$13} END{print o" "r}' /proc/net/snmp; }
set -- $(get); O1=$1; R1=$2
B1=$(cat /sys/class/net/wan/statistics/rx_bytes)
wget -q -O /dev/null -T "$((RO_QUALITY_SECONDS + 5))" "$RO_QUALITY_URL" 2>/dev/null &
P=$!
sleep "$RO_QUALITY_SECONDS"
kill $P 2>/dev/null
sleep 1
set -- $(get); O2=$1; R2=$2
B2=$(cat /sys/class/net/wan/statistics/rx_bytes)
D=$((O2 - O1)); RL=$((R2 - R1)); BYTES=$((B2 - B1))
RATE=$(awk -v b="$BYTES" -v s="$RO_QUALITY_SECONDS" 'BEGIN{printf "%.1f", b*8/s/1000000}')
RETR=$(awk -v d="$D" -v r="$RL" 'BEGIN{printf "%.1f", (d>0 ? r/d*100 : 0)}')
NOW=$(date '+%F %T')
LINE=$(awk -v t="$NOW" -v r="$RATE" -v p="$RETR" -v d="$D" 'BEGIN{printf "%s  速率 %6.1f Mbps  重传 %5.1f%%  发段 %d", t, r, p, d}')
echo "$LINE" >> "$LOG"
tail -n 300 "$LOG" > "$LOG.tmp" && mv "$LOG.tmp" "$LOG"
if awk -v v="$RATE" -v t="$RETR" -v mn="$RO_QUALITY_MIN_MBPS" -v mt="$RO_QUALITY_MAX_RETRANS" 'BEGIN{exit (v<mn || t>mt) ? 0 : 1}'; then
  {
    echo "网络质量采样结果异常："
    echo "时间: $NOW"
    echo "下载速率: $RATE Mbps（告警阈值 < ${RO_QUALITY_MIN_MBPS} Mbps）"
    echo "TCP 重传率: $RETR%（告警阈值 > ${RO_QUALITY_MAX_RETRANS}%）"
    echo "原始记录: $LINE"
  } | $MAIL warn "网络质量异常：${RATE} Mbps / 重传 ${RETR}%" >/dev/null 2>&1
fi
if [ "$(date +%H)" = "23" ]; then
  DAY=$(date +%F); CNT=$(grep -c "^$DAY" "$LOG" 2>/dev/null)
  {
    echo "今日（$DAY）网络质量采样汇总："
    echo
    grep "^$DAY" "$LOG"
    echo
    echo "今日共 $CNT 次采样。"
  } | $MAIL info "每日网络质量报告（$DAY）" >/dev/null 2>&1
fi
exit 0
