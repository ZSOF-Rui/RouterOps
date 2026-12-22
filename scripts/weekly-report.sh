#!/bin/sh
# weekly-report.sh — 每周网络周报：概览 / 事件统计 / 流量 / 网络质量 / 设备情况
. /usr/lib/routerops/routerops-lib.sh || exit 1
MAIL=/usr/lib/routerops/router-mail.sh
NOW=$(date +%s); DAY=$(date '+%F')
CUT=$(date -d "@$((NOW - 6*86400))" '+%Y-%m-%d')
T=$(mktemp -d /tmp/routerops-weekly.XXXXXX) || exit 1
trap 'rm -rf "$T"' EXIT
OUT="$T/report.html"; D="$RO_LOG_DIR"
row() { printf '<tr><td style="padding:6px 0;color:#64748b;width:42%%;vertical-align:top;">%s</td><td style="padding:6px 0;color:#0f172a;font-weight:600;">%s</td></tr>\n' "$1" "$2"; }
H2() { printf '<h2 style="font-size:15px;color:#0f172a;margin:22px 0 8px;padding-left:10px;border-left:4px solid #2563eb;font-weight:700;">%s</h2>\n' "$1"; }
TB() { printf '<table role="presentation" width="100%%" cellspacing="0" cellpadding="0" style="font-size:14px;border-collapse:collapse;">\n'; }
TE() { printf '</table>\n'; }
FMTB() { awk -v b="$1" 'BEGIN{ if(b>=1073741824) printf "%.2f GB", b/1073741824; else if(b>=1048576) printf "%.1f MB", b/1048576; else printf "%.0f KB", b/1024 }'; }
cnt() { grep -c "$1" "$T/mails" 2>/dev/null || true; }

WANIP=$(ip -4 addr show dev wan 2>/dev/null | sed -n 's/.*inet \([0-9.]*\).*/\1/p' | head -1)
UP=$(cut -d. -f1 /proc/uptime 2>/dev/null); UPH=$((UP / 3600)); UPD=$((UPH / 24))
CH24=$(iw dev "$RO_WIFI_24_DEV" info 2>/dev/null | sed -n 's/.*channel \([0-9]*\).*/\1/p' | head -1)
CH5=$(iw dev "$RO_WIFI_5_DEV" info 2>/dev/null | sed -n 's/.*channel \([0-9]*\).*/\1/p' | head -1)
STA=$(for d in "$RO_WIFI_24_DEV" "$RO_WIFI_5_DEV"; do iw dev $d station dump 2>/dev/null | grep -c '^Station'; done | awk '{s+=$1} END{print s+0}')
LEASE=$(awk -v n="$NOW" '$1+0>n{c++} END{print c+0}' /etc/dnsmasq.leases 2>/dev/null)
KNOWN_N=$(grep -c . "$RO_LAN_WHITELIST_FILE" 2>/dev/null || echo 0)
TRX=$(awk -v c="$CUT" '$1>=c{rx+=$3} END{print rx+0}' "$D/traffic-hourly.log" 2>/dev/null)
TTX=$(awk -v c="$CUT" '$1>=c{tx+=$4} END{print tx+0}' "$D/traffic-hourly.log" 2>/dev/null)
TDAYS=$(awk -v c="$CUT" '$1>=c{print $1}' "$D/traffic-hourly.log" 2>/dev/null | sort -u | wc -l)
[ "${TDAYS:-0}" -lt 1 ] && TDAYS=1
Q=$(awk -v c="$CUT" '$1>=c { r=$4+0; p=$7; gsub(/%/,"",p); p+=0; n++; sr+=r; sp+=p; if(mx==""||r>mx)mx=r; if(mn==""||r<mn)mn=r } END{ if(n) printf "%.1f|%.1f|%.1f|%.1f|%d", sr/n, mn, mx, sp/n, n; else printf "NA|0|0|0|0" }' "$D/net-quality.log" 2>/dev/null)
IFS='|' read -r QAVG QMIN QMAX QRETR QN <<EOF
$Q
EOF
awk -v c="$CUT" '{d=$1; gsub(/^\[/,"",d); if(d>=c) print}' "$D/router-mail.log" 2>/dev/null > "$T/mails"
MAILTOT=$(wc -l < "$T/mails" | tr -d ' ')
REBOOTS=$(awk -v c="$CUT" '{d=$1; gsub(/^\[/,"",d); if(d>=c) n++} END{print n+0}' "$RO_STATE_DIR/reboot-history.log" 2>/dev/null)
WSW=$(awk -v c="$CUT" '/已切换到新信道/{d=$1; gsub(/^\[/,"",d); if(d>=c) n++} END{print n+0}' "$D/wifi-chanopt.log" 2>/dev/null)
UNKNOW=$(awk -v n="$NOW" '$2>n-604800{c++} END{print c+0}' "$RO_STATE_DIR/lan-unknown.seen" 2>/dev/null); [ -z "$UNKNOW" ] && UNKNOW=0

: > "$OUT"
H2 "一、本周概览" >> "$OUT"; TB >> "$OUT"
row "报告周期" "$CUT ~ $DAY（近 7 天）" >> "$OUT"
row "WAN IP" "$WANIP" >> "$OUT"
row "路由器运行时长" "$UPD 天 $((UPH % 24)) 小时" >> "$OUT"
row "当前在线" "无线 $STA 台 / DHCP 活跃租约 $LEASE 条 / 白名单设备 $KNOWN_N 台" >> "$OUT"
row "当前无线信道" "2.4G: 信道 $CH24 / 5G: 信道 $CH5" >> "$OUT"
TE >> "$OUT"
H2 "二、事件与任务统计" >> "$OUT"; TB >> "$OUT"
row "邮件通知总数" "$MAILTOT 封" >> "$OUT"
row "每日任务（4:00 空闲判定/信道）" "$(cnt '每日任务') 封" >> "$OUT"
row "自动重启完成" "$REBOOTS 次（上线通知 $(cnt '路由器已重启上线') 封）" >> "$OUT"
row "WAN IP 变更" "$(cnt '校园网出口 IP 变更通知') 次" >> "$OUT"
row "外网异常/恢复 通知" "$(cnt '外网') 封" >> "$OUT"
row "看门狗执行恢复动作" "$(cnt '看门狗已执行') 次" >> "$OUT"
row "参数自检异常" "$(cnt '参数自检') 次" >> "$OUT"
row "网络质量相关" "$(cnt '网络质量') 封" >> "$OUT"
row "陌生设备接入告警" "$(cnt '陌生设备') 次（去重后设备 $UNKNOW 台）" >> "$OUT"
row "内网设备异常" "$(cnt '内网设备异常') 次" >> "$OUT"
row "监控设备告警" "$(cnt '监控设备') 次" >> "$OUT"
row "WiFi 信道自动切换" "$WSW 次" >> "$OUT"
TE >> "$OUT"
H2 "三、流量统计（WAN 接口，按小时采样汇总）" >> "$OUT"; TB >> "$OUT"
row "下行（接收）合计" "$(FMTB "$TRX")　日均 $(FMTB $((TRX / TDAYS)))" >> "$OUT"
row "上行（发送）合计" "$(FMTB "$TTX")　日均 $(FMTB $((TTX / TDAYS)))" >> "$OUT"
row "采样有数据的天数" "$TDAYS 天" >> "$OUT"
TE >> "$OUT"
if [ -s "$D/traffic-hourly.log" ]; then
  printf '<table role="presentation" width="100%%" cellspacing="0" cellpadding="0" style="font-size:13px;border-collapse:collapse;margin-top:10px;">\n' >> "$OUT"
  printf '<tr style="color:#64748b;"><td style="padding:4px 0;">日期</td><td style="padding:4px 0;">↓ 下行</td><td style="padding:4px 0;">↑ 上行</td></tr>\n' >> "$OUT"
  awk -v c="$CUT" '$1>=c{d[$1]+=$3; u[$1]+=$4} END{for(k in d) printf "%s %d %d\n", k, d[k], u[k]}' "$D/traffic-hourly.log" 2>/dev/null | sort | while read -r d rxv txv; do
    printf '<tr><td style="padding:4px 0;color:#334155;">%s</td><td style="padding:4px 0;color:#0f172a;">%s</td><td style="padding:4px 0;color:#0f172a;">%s</td></tr>\n' "$d" "$(FMTB "$rxv")" "$(FMTB "$txv")" >> "$OUT"
  done
  TE >> "$OUT"
fi
H2 "四、网络质量" >> "$OUT"; TB >> "$OUT"
if [ "${QN:-0}" -gt 0 ]; then
  row "采样次数" "$QN 次" >> "$OUT"
  row "速率 平均/最低/最高" "$QAVG / $QMIN / $QMAX Mbps" >> "$OUT"
  row "平均重传率" "$QRETR%" >> "$OUT"
else
  row "采样数据" "本周暂无数据" >> "$OUT"
fi
TE >> "$OUT"
H2 "五、设备情况" >> "$OUT"; TB >> "$OUT"
row "当前已知/白名单设备" "$KNOWN_N 台" >> "$OUT"
row "本周新增陌生设备" "$UNKNOW 台" >> "$OUT"
if [ -s "$RO_STATE_DIR/lan-unknown.seen" ]; then
  NEWMAC=$(awk -v n="$NOW" '$2>n-604800{printf "%s ", $1}' "$RO_STATE_DIR/lan-unknown.seen" 2>/dev/null)
  [ -n "$NEWMAC" ] && row "陌生设备 MAC" "$NEWMAC" >> "$OUT"
fi
TE >> "$OUT"
$MAIL info "每周网络报告（$CUT ~ $DAY）" --html < "$OUT" >/dev/null 2>&1
exit 0
