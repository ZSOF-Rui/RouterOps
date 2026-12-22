#!/bin/sh
# routerops-selfcheck.sh — 检查配置权限、依赖命令、脚本完整性
CONF=/etc/routerops/routerops.conf
DEST=/usr/lib/routerops
WARN=0
[ -f "$CONF" ] || { echo "FAIL: 缺少 $CONF"; WARN=1; }
M=$(stat -c '%a' "$CONF" 2>/dev/null)
case "$M" in 600|400) ;; *) echo "FAIL: $CONF 权限为 $M，应为 600"; WARN=1 ;; esac
for c in iw iwinfo uci nft crond ping wget msmtp base64; do
  command -v "$c" >/dev/null 2>&1 || { echo "WARN: 缺少命令 $c"; WARN=1; }
done
if [ -f "$DEST/sha256sums" ]; then
  ( cd "$DEST" && sha256sum -c sha256sums >/dev/null 2>&1 ) || { echo "FAIL: 脚本校验和不匹配（可能被改动）"; WARN=1; }
fi
[ "$WARN" = "0" ] && echo "RouterOps selfcheck OK" || echo "RouterOps selfcheck 发现问题（见上）"
exit "$WARN"
