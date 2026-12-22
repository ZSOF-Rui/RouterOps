#!/bin/sh
# uninstall.sh — 卸载 RouterOps（保留配置与日志）
CRON=/etc/crontabs/root
DEST=/usr/lib/routerops
if [ -f "$CRON" ] && grep -q '>>> routerops >>>' "$CRON"; then
  awk '/# >>> routerops >>>/{skip=1} /# <<< routerops <<</{skip=0; next} !skip' "$CRON" > "$CRON.tmp" && mv "$CRON.tmp" "$CRON"
  /etc/init.d/cron restart 2>/dev/null
  echo "已移除 crontab 中 routerops 块"
fi
rm -rf "$DEST"
echo "已删除 $DEST（/etc/routerops 配置与日志保留）"
