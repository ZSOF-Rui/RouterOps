#!/bin/sh
# boot-notify.sh — 检测重启标记 → 发送「已重启上线」邮件 → 删除标记
. /usr/lib/routerops/routerops-lib.sh || exit 1
FLAG="$RO_STATE_DIR/reboot-pending"
[ -f "$FLAG" ] || exit 0
MAIL=/usr/lib/routerops/router-mail.sh
UP=$(cut -d. -f1 /proc/uptime 2>/dev/null)
{
  echo "路由器已完成空闲重启并重新上线。"
  echo "当前时间: $(date '+%F %T')"
  echo "已运行: ${UP:-?} 秒"
  echo "WAN IP: $(ip -4 addr show dev wan 2>/dev/null | sed -n 's/.*inet \([0-9.]*\).*/\1/p' | head -1)"
} | $MAIL ok '路由器已重启上线' >/dev/null 2>&1
[ $? -eq 0 ] && rm -f "$FLAG"
exit 0
