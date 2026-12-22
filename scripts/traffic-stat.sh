#!/bin/sh
# traffic-stat.sh — 每小时采样 WAN 收/发字节增量
. /usr/lib/routerops/routerops-lib.sh || exit 1
LOG="$RO_LOG_DIR/traffic-hourly.log"
STATE="$RO_STATE_DIR/traffic.state"
NOW=$(date +%s); TS=$(date '+%F %H:%M')
RX=$(cat /sys/class/net/wan/statistics/rx_bytes 2>/dev/null)
TX=$(cat /sys/class/net/wan/statistics/tx_bytes 2>/dev/null)
[ -z "$RX" ] && exit 0
if [ -f "$STATE" ]; then
  set -- $(cat "$STATE" 2>/dev/null)
  PRX=$1; PTX=$2; PT=$3
  if [ -n "$PRX" ] && [ "$RX" -ge "$PRX" ] && [ "$TX" -ge "$PTX" ] && [ $((NOW - PT)) -lt 7200 ]; then
    echo "$TS $((RX - PRX)) $((TX - PTX))" >> "$LOG"
  fi
fi
echo "$RX $TX $NOW" > "$STATE"
exit 0
