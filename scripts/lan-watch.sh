#!/bin/sh
# lan-watch.sh — 内网设备监控：陌生 MAC / IP 冲突 / 静态租约 IP 不符
. /usr/lib/routerops/routerops-lib.sh || exit 1
LOG="$RO_LOG_DIR/lan-watch.log"
KNOWN="$RO_LAN_WHITELIST_FILE"
SEEN="$RO_STATE_DIR/lan-unknown.seen"
MAIL=/usr/lib/routerops/router-mail.sh
NOW=$(ro_now); TS=$(date '+%F %T')
T=$(mktemp -d /tmp/routerops-lan.XXXXXX) || exit 0
trap 'rm -rf "$T"' EXIT
LEASE="$T/lease"; ARPF="$T/arp"; WIFI="$T/wifi"; ALL="$T/all"

awk -v now="$NOW" '$1+0 > now {print tolower($2), $3, $4}' /etc/dnsmasq.leases > "$LEASE" 2>/dev/null
ip neigh show dev br-lan 2>/dev/null | awk '$1 ~ /^192\./ && $2 == "lladdr" && $NF != "FAILED" {print tolower($3), $1}' > "$ARPF"
: > "$WIFI"
for p in "$RO_WIFI_24_DEV 2.4G" "$RO_WIFI_5_DEV 5G"; do
  set -- $p
  iw dev "$1" station dump 2>/dev/null | awk -v b="$2" '/^Station /{m=tolower($2); next} /signal:/{if(m!=""){printf "%s %s %s\n", m, b, $2; m=""}}' >> "$WIFI"
done
awk -v L1="$LEASE" -v L2="$ARPF" -v L3="$WIFI" '
FILENAME==L1 { ip[$1]=$2; host[$1]=$3; if(!($1 in has)){has[$1]=1; ord[++n]=$1}; next }
FILENAME==L2 { if(ip[$1]=="") ip[$1]=$2; if(!($1 in has)){has[$1]=1; ord[++n]=$1}; next }
FILENAME==L3 { band[$1]=$2; sig[$1]=$3; if(!($1 in has)){has[$1]=1; ord[++n]=$1}; next }
END { for(i=1;i<=n;i++){ m=ord[i]; printf "%s|%s|%s|%s|%s\n", m, ip[m], host[m], band[m], sig[m] } }
' "$LEASE" "$ARPF" "$WIFI" > "$ALL"

while IFS='|' read -r mac ip host band sig; do
  [ -z "$mac" ] && continue
  ro_valid_mac "$mac" || continue
  if ! grep -qi "^$mac|" "$KNOWN" 2>/dev/null; then
    if ! awk -v m="$mac" -v n="$NOW" -v cool="$RO_LAN_UNKNOWN_COOLDOWN" 'tolower($1)==m && (n-$2)<cool {f=1} END{exit !f}' "$SEEN" 2>/dev/null; then
      {
        echo "检测到未登记的设备接入内网："
        echo "MAC: $mac"
        echo "IP: ${ip:-未知}"
        echo "主机名: $(ro_clean "${host:-无}")"
        echo "接入方式: ${band:-网线/未知}${sig:+（信号 $sig dBm）}"
        echo "首次发现: $TS"
        echo
        echo "如确认是您的设备，请把它加入白名单文件：$KNOWN"
      } | $MAIL warn '发现陌生设备接入内网' >/dev/null 2>&1
      echo "$mac $NOW" >> "$SEEN"
      ro_log lan-watch.log "陌生设备接入: mac=$mac ip=$ip host=$host band=$band"
    fi
  fi
done < "$ALL"

DUPS=$(awk -F'|' '$2!=""{print $2}' "$ALL" | sort | uniq -d 2>/dev/null)
if [ -n "$DUPS" ]; then
  {
    echo "检测到多个 MAC 使用同一个 IP（IP 冲突或 ARP 异常）："
    echo
    for dip in $DUPS; do
      echo "IP $dip："
      awk -F'|' -v x="$dip" '$2==x{printf "  - MAC %s  主机=%s  接入=%s\n", $1, $3, $4}' "$ALL"
    done
    echo; echo "时间: $TS"
  } | $MAIL error '内网设备异常: IP 地址冲突' >/dev/null 2>&1
  ro_log lan-watch.log "IP 冲突: $DUPS"
fi

EXPECT=$(uci show dhcp 2>/dev/null | awk -F"'" '
  /\.mac=/{k=$1; sub(/\.mac=/,"",k); m[k]=tolower($2)}
  /\.ip=/{k=$1; sub(/\.ip=/,"",k); ip[k]=$2}
  END{for(k in m) if(ip[k]!="") print m[k], ip[k]}')
if [ -n "$EXPECT" ]; then
  printf '%s\n' "$EXPECT" > "$T/expect"
  MIS=$(awk 'NR==FNR{ex[$1]=$2; next} {split($0,a,"|"); if(a[2]!="" && (a[1] in ex) && a[2]!=ex[a[1]]) print a[1]" "a[2]" "ex[a[1]]}' "$T/expect" "$ALL")
  if [ -n "$MIS" ]; then
    {
      echo "已登记设备的当前 IP 与静态租约登记不一致："
      echo
      printf '%s\n' "$MIS" | awk '{printf "MAC %s  当前 IP %s  预期 %s\n", $1, $2, $3}'
      echo; echo "时间: $TS"
    } | $MAIL error '内网设备异常: 设备 IP 与登记不符' >/dev/null 2>&1
    ro_log lan-watch.log "IP 与登记不符: $MIS"
  fi
fi
exit 0
