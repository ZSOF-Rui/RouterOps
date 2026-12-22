#!/bin/sh
# param-check.sh — 关键参数自检（异常时发邮件）
# 用法: param-check.sh [--quiet]
. /usr/lib/routerops/routerops-lib.sh || exit 1
QUIET=0; [ "$1" = "--quiet" ] && QUIET=1
FAIL=0; FAILMSG=""
ok()  { [ "$QUIET" = "1" ] || printf "  [OK]   %-24s %s\n" "$1" "$2"; }
bad() { printf "  [FAIL] %-24s %s\n" "$1" "$2"; FAIL=$((FAIL+1)); FAILMSG="${FAILMSG}  [FAIL] $1: $2
"; }
[ "$QUIET" = "1" ] || { echo "===== RouterOps 关键参数自检 ====="; echo "时间: $(date '+%F %T')"; }

M=$(cat /sys/class/net/wan/mtu 2>/dev/null)
[ -n "$M" ] && ok "WAN MTU" "$M" || bad "WAN MTU" "读取失败"
C=$(nft list ruleset 2>/dev/null | grep -c 'maxseg size set rt mtu')
[ "$C" -ge 1 ] && ok "MSS 钳制" "$C 条规则" || bad "MSS 钳制" "缺失"
D=$(grep -l '26,' /var/etc/dnsmasq.conf.* 2>/dev/null | wc -l)
[ "$D" -ge 1 ] && ok "DHCP 下发 MTU" "存在" || bad "DHCP 下发 MTU" "缺失"
CNT=$(cat /proc/sys/net/netfilter/nf_conntrack_count 2>/dev/null)
MAX=$(cat /proc/sys/net/netfilter/nf_conntrack_max 2>/dev/null)
if [ -n "$CNT" ] && [ -n "$MAX" ]; then
  PCT=$(( CNT * 100 / MAX ))
  [ "$PCT" -ge 70 ] && bad "连接跟踪表" "$CNT/$MAX (${PCT}%)" || ok "连接跟踪表" "$CNT/$MAX (${PCT}%)"
fi
if ifstatus wan 2>/dev/null | grep -q '"up": true'; then ok "WAN 状态" "up"; else bad "WAN 状态" "down"; fi
if ping -c 2 -W 3 "$RO_WD_PING_TARGET" >/dev/null 2>&1; then ok "外网连通" "$RO_WD_PING_TARGET"; else bad "外网连通" "不通"; fi
if nslookup www.baidu.com >/dev/null 2>&1; then ok "DNS 解析" "正常"; else bad "DNS 解析" "失败"; fi

[ "$QUIET" = "1" ] || { echo; [ "$FAIL" -eq 0 ] && echo "结论：全部通过" || echo "结论：$FAIL 项异常"; }
if [ "$FAIL" -gt 0 ] && [ "$QUIET" = "1" ]; then
  {
    echo "RouterOps 关键参数自检发现 ${FAIL} 项异常："
    echo
    printf '%s' "$FAILMSG"
    echo
    echo "自检时间: $(date '+%F %T')"
  } | /usr/lib/routerops/router-mail.sh warn "路由器参数自检异常（${FAIL} 项）" >/dev/null 2>&1
fi
exit "$FAIL"
