#!/bin/sh
# iot-watch.sh — 关注设备（监控/IoT）掉线、恢复、信号异常、传输失败率异常
. /usr/lib/routerops/routerops-lib.sh || exit 1
LOG="$RO_LOG_DIR/iot-watch.log"
MAIL=/usr/lib/routerops/router-mail.sh
TARGETS="$RO_IOT_TARGETS_FILE"
STATEDIR="$RO_STATE_DIR/iot-state"
NOW=$(ro_now); TS=$(date '+%F %T')
[ -f "$TARGETS" ] || exit 0
mkdir -p "$STATEDIR" && chmod 700 "$STATEDIR"
T=$(mktemp -d /tmp/routerops-iot.XXXXXX) || exit 0
trap 'rm -rf "$T"' EXIT

ip neigh show dev br-lan 2>/dev/null | awk '$1 ~ /^192\./ && $2=="lladdr" && $NF != "FAILED" {print tolower($3), $1, $NF}' > "$T/arp"

while IFS='|' read -r MAC NAME; do
  [ -z "$MAC" ] && continue
  MAC=$(printf '%s' "$MAC" | tr 'A-Z' 'a-z')
  ro_valid_mac "$MAC" || continue
  NAME=$(ro_clean "${NAME:-$MAC}")
  S="$STATEDIR/$MAC"

  FOUND=0; SIG=""; TXP=0; TXF=0
  for d in "$RO_WIFI_24_DEV" "$RO_WIFI_5_DEV"; do
    R=$(iw dev "$d" station dump 2>/dev/null | awk -v m="$MAC" '
      /^Station / { inb=(tolower($2)==m); if(inb) found=1; next }
      inb && $1 == "signal:" { sig=$2 }
      inb && $1 == "tx" && $2 == "packets:" { txp=$3 }
      inb && $1 == "tx" && $2 == "failed:" { txf=$3 }
      END { if(found) printf "Y %s %s %s", sig, txp, txf }')
    if [ -n "$R" ]; then set -- $R; FOUND=1; SIG=${2:-}; TXP=${3:-0}; TXF=${4:-0}; break; fi
  done
  ONLINE=$FOUND
  if [ "$FOUND" = "0" ] && grep -qi "^$MAC " "$T/arp"; then ONLINE=1; fi

  if [ "$ONLINE" = "1" ]; then
    if [ -f "$S.offline_notified" ]; then
      SINCE=$(cat "$S.missing_since" 2>/dev/null || echo 0)
      DUR=$((NOW - SINCE)); [ "$SINCE" = "0" ] && DUR=0
      {
        echo "监控设备已恢复上线："
        echo "设备: $NAME"
        echo "MAC: $MAC"
        echo "恢复时间: $TS"
        [ "$DUR" -gt 0 ] && echo "累计离线时长: 约 $((DUR / 60)) 分钟"
      } | $MAIL ok "监控设备恢复上线: $NAME" >/dev/null 2>&1
      ro_log iot-watch.log "恢复上线: $MAC 离线约 $((DUR / 60)) 分钟"
    fi
    rm -f "$S.offline_notified" "$S.missing_since"
    echo "$NOW" > "$S.last_seen"

    if [ "$FOUND" = "1" ] && [ -n "$SIG" ]; then
      SIGVAL=$(printf '%s' "$SIG" | tr -d ' -')
      case "$SIG" in -*) SUBNEG=1 ;; *) SUBNEG=0 ;; esac
      BAD=0
      if [ "$SUBNEG" = "1" ] && [ "$SIGVAL" -gt "${RO_IOT_SIG_MIN#-}" ]; then BAD=1; fi
      if [ "$SUBNEG" = "1" ] && [ "$SIGVAL" -lt "${RO_IOT_SIG_MAX#-}" ]; then BAD=1; fi
      if [ "$BAD" = "1" ]; then
        ALLOW=1
        [ -f "$S.sig_alert" ] && [ $((NOW - $(cat "$S.sig_alert" 2>/dev/null || echo 0))) -lt $RO_IOT_ALERT_COOLDOWN ] && ALLOW=0
        if [ "$ALLOW" = "1" ]; then
          {
            echo "监控设备 WiFi 信号异常："
            echo "设备: $NAME"
            echo "MAC: $MAC"
            echo "当前信号: ${SIG} dBm（正常范围 ${RO_IOT_SIG_MIN} ~ ${RO_IOT_SIG_MAX} dBm）"
            echo "时间: $TS"
          } | $MAIL warn "监控设备异常: WiFi 信号异常（${SIG} dBm）" >/dev/null 2>&1
          echo "$NOW" > "$S.sig_alert"
          ro_log iot-watch.log "信号异常: $MAC ${SIG}dBm"
        fi
      fi
    fi

    if [ "$FOUND" = "1" ] && [ "$TXP" -ge 500 ] 2>/dev/null; then
      if awk -v f="$TXF" -v p="$TXP" -v th="$RO_IOT_TXFAIL_PCT" 'BEGIN{exit !(p>0 && f/p*100 >= th)}'; then
        ALLOW=1
        [ -f "$S.fail_alert" ] && [ $((NOW - $(cat "$S.fail_alert" 2>/dev/null || echo 0))) -lt $RO_IOT_ALERT_COOLDOWN ] && ALLOW=0
        if [ "$ALLOW" = "1" ]; then
          PCT=$(awk -v f="$TXF" -v p="$TXP" 'BEGIN{printf "%.1f", f/p*100}')
          {
            echo "监控设备 WiFi 传输失败率偏高："
            echo "设备: $NAME"
            echo "MAC: $MAC"
            echo "tx 失败: $TXF / $TXP 包（${PCT}%，阈值 ${RO_IOT_TXFAIL_PCT}%）"
            echo "当前信号: ${SIG} dBm"
            echo "时间: $TS"
          } | $MAIL warn "监控设备异常: WiFi 传输失败率偏高（${PCT}%）" >/dev/null 2>&1
          echo "$NOW" > "$S.fail_alert"
          ro_log iot-watch.log "传输失败率高: $MAC $TXF/$TXP (${PCT}%)"
        fi
      fi
    fi
  else
    [ -f "$S.missing_since" ] || echo "$NOW" > "$S.missing_since"
    SINCE=$(cat "$S.missing_since" 2>/dev/null || echo "$NOW")
    DUR=$((NOW - SINCE))
    if [ "$DUR" -ge "$RO_IOT_OFFLINE_SEC" ] && [ ! -f "$S.offline_notified" ]; then
      LAST=$(cat "$S.last_seen" 2>/dev/null || echo 0)
      LASTSTR="未知"; [ "$LAST" -gt 0 ] && LASTSTR=$(date -d "@$LAST" '+%F %T' 2>/dev/null || echo "epoch $LAST")
      {
        echo "监控设备已离线："
        echo "设备: $NAME"
        echo "MAC: $MAC"
        echo "最近在线: $LASTSTR"
        echo "已连续不在线: 约 $((DUR / 60)) 分钟"
        echo "检测时间: $TS"
        echo
        echo "恢复上线后会自动再发一封恢复通知。"
      } | $MAIL error "监控设备离线: $NAME" >/dev/null 2>&1
      touch "$S.offline_notified"
      ro_log iot-watch.log "离线告警: $MAC 已 $((DUR / 60)) 分钟不在线"
    fi
  fi
done < "$TARGETS"
exit 0
