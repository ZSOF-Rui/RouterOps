#!/bin/sh
# wifi-chanopt.sh — Wi-Fi 信道自动优化（扫描评分 / 滞后防抖 / 应用校验 / 回滚）
# 用法: wifi-chanopt.sh [--dry] [--force]
. /usr/lib/routerops/routerops-lib.sh || exit 1
DRY=0; FORCE=0
for a in "$@"; do
  [ "$a" = "--dry" ] && DRY=1
  [ "$a" = "--force" ] && FORCE=1
done
LOG="$RO_LOG_DIR/wifi-chanopt.log"
T=$(mktemp -d /tmp/routerops-chanopt.XXXXXX) || exit 1
trap 'rm -rf "$T"' EXIT
SCAN24="$T/s24"; SCAN5="$T/s5"

score_scan() {   # $1=scanfile $2="c:w,c:w,..." ; output "center width score"
  awk -v C="$2" -v SKIP="${RO_SKIP_ESSID:-}" '
    function flush() {
      if (cell == 0 || rssi == "") return
      w = 20; c = ch
      if (vhtw >= 80 && cf1 > 0) { w = vhtw; c = cf1 }
      else if (htw >= 40) { w = 40; c = (off == "above") ? prim + 2 : ((off == "below") ? prim - 2 : prim) }
      else if (prim > 0) c = prim
      if (SKIP != "" && index(ess, SKIP) == 1) return
      p = exp(rssi * log(10) / 10)
      blo = c - w / 10; bhi = c + w / 10
      for (i = 1; i <= n; i++) {
        lo = cc[i] - cw[i] / 10; hi = cc[i] + cw[i] / 10
        ov = (hi < bhi ? hi : bhi) - (lo > blo ? lo : blo)
        if (ov > 0) sc[i] += p * ov / (w / 10)
      }
    }
    BEGIN {
      n = split(C, arr, ",")
      for (i = 1; i <= n; i++) { split(arr[i], a, ":"); cc[i] = a[1] + 0; cw[i] = a[2] + 0; sc[i] = 0 }
      inht = 0; invht = 0
    }
    /^Cell / { flush(); cell++; rssi=""; ch=0; prim=0; off=""; htw=0; vhtw=0; cf1=0; ess=""; inht=0; invht=0; next }
    /ESSID:/ { s=$0; sub(/^.*ESSID:[ \t]*/, "", s); gsub(/"/, "", s); ess=s; next }
    /Signal:/ { for (i=1;i<=NF;i++) if ($i == "Signal:") rssi = $(i+1); next }
    /Primary Channel:/ { prim = $NF + 0; next }
    /Secondary Channel Offset:/ { off = $NF; next }
    /HT Operation:/ { inht = 1; invht = 0; next }
    /VHT Operation:/ { invht = 1; inht = 0; next }
    /Channel Width:/ { if (inht) htw = $3 + 0; if (invht) vhtw = $3 + 0; next }
    /Center Frequency 1:/ { cf1 = $NF + 0; next }
    /Channel:/ && !/Primary Channel:/ { for (i=1;i<=NF;i++) if ($i == "Channel:") ch = $(i+1) + 0 }
    END { flush(); for (i = 1; i <= n; i++) printf "%d %d %.8g\n", cc[i], cw[i], sc[i] }
  ' "$1"
}

R0_CH=$(uci -q get wireless.radio0.channel)
R0_MODE=$(uci -q get wireless.radio0.htmode)
R1_CH=$(uci -q get wireless.radio1.channel)
R1_MODE=$(uci -q get wireless.radio1.htmode)
ro_log wifi-chanopt.log "==== 开始信道扫描 ===="
iwinfo "$RO_WIFI_24_DEV" scan > "$SCAN24" 2>/dev/null
iwinfo "$RO_WIFI_5_DEV" scan > "$SCAN5" 2>/dev/null

# ---- 2.4G ----
NEW24="$R0_CH"; NEW24_MODE="$RO_WIFI_24_HTMODE"
if [ -s "$SCAN24" ]; then
  C24=""; for c in $RO_WIFI_24_CHANNELS; do C24="${C24:+$C24,}$c:$RO_WIFI_24_WIDTH"; done
  ALL24=$(score_scan "$SCAN24" "$C24")
  BEST=$(printf '%s\n' "$ALL24" | awk 'NR==1||$3+0<min+0{min=$3+0;line=$0} END{print line}')
  set -- $BEST; B24=$1; S24=$3
  CURSCORE=$(printf '%s\n' "$ALL24" | awk -v c="$R0_CH" '$1==c{print $3}')
  ro_log wifi-chanopt.log "2.4G 当前=${R0_CH}/${R0_MODE} 得分=${CURSCORE:-N/A} 最优=${B24} 得分=${S24}"
  switch=1
  if [ "$R0_MODE" = "$RO_WIFI_24_HTMODE" ] && [ -n "$CURSCORE" ] && [ "$FORCE" != "1" ]; then
    switch=$(awk -v cur="$CURSCORE" -v best="$S24" -v h="$RO_WIFI_HYSTERESIS" 'BEGIN{ print (best < cur*h) ? 1 : 0 }')
  fi
  [ "$switch" = "1" ] && NEW24=$B24
else
  ro_log wifi-chanopt.log "2.4G 扫描失败，保持原配置"; NEW24_MODE=$R0_MODE
fi

# ---- 5G ----
NEW5="$R1_CH"; CURC=""
case "$R1_CH" in
  36|40|44|48) CURC=42 ;;
  52|56|60|64) CURC=58 ;;
  149|153|157|161) CURC=155 ;;
esac
if [ -s "$SCAN5" ]; then
  C5=""; for b in $RO_WIFI_5_BLOCKS; do C5="${C5:+$C5,}$b:$RO_WIFI_5_WIDTH"; done
  ALL5=$(score_scan "$SCAN5" "$C5")
  BEST=$(printf '%s\n' "$ALL5" | awk 'NR==1||$3+0<min+0{min=$3+0;line=$0} END{print line}')
  set -- $BEST; B5C=$1; S5=$3
  CUR5SCORE=""; [ -n "$CURC" ] && CUR5SCORE=$(printf '%s\n' "$ALL5" | awk -v c="$CURC" '$1==c{print $3}')
  ro_log wifi-chanopt.log "5G 当前=${R1_CH}/${R1_MODE} (块中心${CURC:-?}) 得分=${CUR5SCORE:-N/A} 最优块中心=${B5C} 得分=${S5}"
  switch=1
  if [ "$R1_MODE" = "$RO_WIFI_5_HTMODE" ] && [ -n "$CUR5SCORE" ] && [ "$FORCE" != "1" ]; then
    switch=$(awk -v cur="$CUR5SCORE" -v best="$S5" -v h="$RO_WIFI_HYSTERESIS" 'BEGIN{ print (best < cur*h) ? 1 : 0 }')
  fi
  if [ "$switch" = "1" ] && [ "$CURC" != "$B5C" ]; then
    for p in $RO_WIFI_5_MAP; do
      case "$p" in "$B5C":*) NEW5="${p#*:}"; break ;; esac
    done
  fi
else
  ro_log wifi-chanopt.log "5G 扫描失败，保持原配置"
fi

CHANGED=0
if [ "$NEW24" != "$R0_CH" ] || [ "$R0_MODE" != "$NEW24_MODE" ]; then
  ro_log wifi-chanopt.log "计划 2.4G: ${R0_CH}/${R0_MODE} -> ${NEW24}/${NEW24_MODE}"; CHANGED=1
fi
if [ "$NEW5" != "$R1_CH" ]; then
  ro_log wifi-chanopt.log "计划 5G: ${R1_CH}/${R1_MODE} -> ${NEW5}/${RO_WIFI_5_HTMODE}"; CHANGED=1
fi
[ "$CHANGED" != "1" ] && { ro_log wifi-chanopt.log "无需切换"; exit 0; }
if [ "$DRY" = "1" ]; then ro_log wifi-chanopt.log "(dry-run) 不修改配置"; exit 0; fi

uci set wireless.radio0.channel="$NEW24"
uci set wireless.radio0.htmode="$NEW24_MODE"
uci set wireless.radio1.channel="$NEW5"
uci commit wireless
wifi reload
sleep 8
I24=$(iwinfo "$RO_WIFI_24_DEV" info 2>/dev/null | grep -o 'Channel: [0-9]*' | head -1)
I5=$(iwinfo "$RO_WIFI_5_DEV" info 2>/dev/null | grep -o 'Channel: [0-9]*' | head -1)
ro_log wifi-chanopt.log "应用后: 2.4G [$I24] 5G [$I5]"
if [ "$I24" != "Channel: $NEW24" ] || [ "$I5" != "Channel: $NEW5" ]; then
  ro_log wifi-chanopt.log "校验失败，回滚原配置"
  uci set wireless.radio0.channel="$R0_CH"; uci set wireless.radio0.htmode="$R0_MODE"
  uci set wireless.radio1.channel="$R1_CH"; uci set wireless.radio1.htmode="$R1_MODE"
  uci commit wireless; wifi reload
else
  ro_log wifi-chanopt.log "已切换到新信道"
fi
exit 0
