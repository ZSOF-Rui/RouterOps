#!/bin/sh
# mail-retry.sh — 重发 mail-spool 中未发出的邮件（cron 每 5 分钟）
. /usr/lib/routerops/routerops-lib.sh || exit 1
SPOOL="$RO_STATE_DIR/mail-spool"
LOG="$RO_LOG_DIR/router-mail.log"
[ -d "$SPOOL" ] || exit 0
set -- "$SPOOL"/*.eml
[ -e "$1" ] || exit 0

# 网络健康检查：不通先不重试，避免空转
if ! ping -c 1 -W 2 "$RO_WD_PING_TARGET" >/dev/null 2>&1; then
  wget -q -O /dev/null --timeout=5 "$RO_WD_HTTP_URL" || exit 0
fi

for f in "$SPOOL"/*.eml; do
  [ -e "$f" ] || continue
  base=${f%.eml}
  SUBJ="?"
  [ -f "$base.subj" ] && SUBJ=$(cat "$base.subj" 2>/dev/null)
  if msmtp --timeout=25 -t < "$f" 2>/dev/null; then
    rm -f "$f" "$base.subj"
    echo "[$(date '+%F %T')] MAIL RETRY OK: $SUBJ" >> "$LOG"
  fi
done
exit 0
