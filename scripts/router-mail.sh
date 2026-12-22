#!/bin/sh
# router-mail.sh — RouterOps 统一邮件发送器（HTML 卡片，msmtp 发送，失败入队）
# 用法: router-mail.sh <info|ok|warn|error> <主题> [--text|--html] < 内容
. /usr/lib/routerops/routerops-lib.sh || exit 1

LOG="$RO_LOG_DIR/router-mail.log"
MAILTO="${RO_MAIL_TO:-}"; FROM="${RO_MAIL_FROM:-}"
FROM_NAME="$RO_FROM_NAME"; SRC="${RM_SRC:-$RO_ROUTER_NAME}"
LEVEL="$1"; SUBJ="$2"; MODE="$3"
[ -z "$MAILTO" ] || [ -z "$FROM" ] && { echo "router-mail: RO_MAIL_TO/RO_MAIL_FROM not set" >&2; exit 2; }
case "$MAILTO" in *example.com*|*"<"*|"") echo "router-mail: placeholder mail config (edit rotoops.conf)" >&2; exit 2;; esac
case "$FROM" in *example.com*|*"<"*) echo "router-mail: placeholder RO_MAIL_FROM (edit routerops.conf)" >&2; exit 2;; esac
[ -z "$LEVEL" ] || [ -z "$SUBJ" ] && { echo "usage: router-mail.sh <level> <subject> [--text|--html]" >&2; exit 2; }
[ -z "$MODE" ] && MODE='--text'
SUBJ=$(ro_clean "$SUBJ")
case "$LEVEL" in
  ok)    C1='#059669'; C2='#047857'; LTEXT='SUCCESS · RouterOps' ;;
  warn)  C1='#d97706'; C2='#b45309'; LTEXT='WARNING · RouterOps' ;;
  error) C1='#dc2626'; C2='#b91c1c'; LTEXT='ERROR · RouterOps' ;;
  *)     C1='#2563eb'; C2='#1e40af'; LTEXT='NOTICE · RouterOps' ;;
esac

T=$(mktemp -d /tmp/routerops-mail.XXXXXX) || exit 1
trap 'rm -rf "$T"' EXIT
IN="$T/in"; BODY="$T/body"; HTML="$T/html"; MAIL="$T/eml"
cat > "$IN"
if [ "$MODE" = '--html' ]; then
  cp "$IN" "$BODY"
else
  sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' "$IN" \
    | awk '{printf "<p style=\"margin:0 0 8px;font-size:14px;color:#334155;line-height:1.8;\">%s</p>\n", $0}' > "$BODY"
fi
NOW=$(date '+%Y-%m-%d %H:%M:%S %Z')
{
cat <<EOF
<!DOCTYPE html>
<html><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1"></head>
<body style="margin:0;padding:0;background:#f4f6fb;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI','PingFang SC','Microsoft YaHei',sans-serif;">
<table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="background:#f4f6fb;padding:28px 12px;">
<tr><td align="center">
<table role="presentation" width="560" cellspacing="0" cellpadding="0" style="max-width:560px;width:100%;background:#ffffff;border-radius:16px;overflow:hidden;border:1px solid #e3e8f0;">
<tr><td style="background:linear-gradient(135deg,${C1},${C2});padding:24px 28px;">
<div style="font-size:13px;letter-spacing:1px;color:#ffffffcc;">${LTEXT}</div>
<div style="font-size:22px;font-weight:700;color:#ffffff;margin-top:6px;">${SUBJ}</div>
</td></tr>
<tr><td style="padding:24px 28px 28px;">
EOF
cat "$BODY"
cat <<EOF
</td></tr>
<tr><td style="padding:16px 28px 24px;border-top:1px solid #eef2f7;font-size:12px;color:#94a3b8;line-height:1.7;">
本邮件由 ${SRC} 自动发送<br>发送时间：${NOW}
</td></tr>
</table>
</td></tr></table>
</body></html>
EOF
} > "$HTML"

SB=$(printf '%s' "$SUBJ" | base64 -w 0)
NB=$(printf '%s' "$FROM_NAME" | base64 -w 0)
DT=$(date -R 2>/dev/null || date '+%a, %d %b %Y %H:%M:%S %z')
{
  echo "From: =?UTF-8?B?$NB?= <$FROM>"
  echo "To: $MAILTO"
  echo "Subject: =?UTF-8?B?$SB?="
  echo "Date: $DT"
  echo "MIME-Version: 1.0"
  echo "Content-Type: text/html; charset=UTF-8"
  echo "Content-Transfer-Encoding: base64"
  echo ""
  base64 -w 76 < "$HTML"
} > "$MAIL"

if msmtp --timeout=25 -t < "$MAIL" 2>>"$LOG"; then
  echo "[$(date '+%F %T')] MAIL OK: $SUBJ" >> "$LOG"
  exit 0
fi

SPOOL="$RO_STATE_DIR/mail-spool"
mkdir -p "$SPOOL" && chmod 700 "$SPOOL"
K="$(date '+%Y%m%d%H%M%S')-$$"
if cp "$MAIL" "$SPOOL/$K.eml" 2>/dev/null; then
  printf '%s' "$SUBJ" > "$SPOOL/$K.subj"
  echo "[$(date '+%F %T')] MAIL QUEUED: $SUBJ" >> "$LOG"
  exit 0
fi
echo "[$(date '+%F %T')] MAIL FAIL (queue failed): $SUBJ" >> "$LOG"
exit 1
