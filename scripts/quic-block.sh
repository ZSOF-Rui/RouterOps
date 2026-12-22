#!/bin/sh
# quic-block.sh — 可选：屏蔽转发链 UDP/443（QUIC），强制应用回退 TCP
# 用法: quic-block.sh on|off|status
TMP=/tmp/routerops-quicblk.nft
case "$1" in
  on)
    nft delete table inet quicblk 2>/dev/null
    cat > "$TMP" <<'EOF'
table inet quicblk {
	chain quicfwd {
		type filter hook forward priority -10; policy accept;
		udp dport 443 counter reject
	}
}
EOF
    if nft -f "$TMP"; then echo "QUIC blocked (apps fallback to TCP)"; else echo "load failed"; fi ;;
  off) nft delete table inet quicblk 2>/dev/null && echo "QUIC restored" || echo "not blocked" ;;
  status) nft list table inet quicblk 2>/dev/null || echo "not blocked" ;;
  *) echo "usage: $0 on|off|status" ;;
esac
