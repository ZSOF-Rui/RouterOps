#!/bin/sh
# install.sh — RouterOps 安装 / 生成 msmtp 配置 / 启用定时任务
# 用法: sh install.sh [--gen-msmtp] [--enable]
set -u
BASE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
DEST=/usr/lib/routerops
CONFDIR=/etc/routerops
CRON=/etc/crontabs/root

copy_scripts() {
  mkdir -p "$DEST" || exit 1
  cp "$BASE"/scripts/*.sh "$DEST"/ || exit 1
  chmod 755 "$DEST"/*.sh
  chmod 644 "$DEST/routerops-lib.sh"
  ( cd "$DEST" && sha256sum *.sh > sha256sums ) 2>/dev/null
  echo "已安装脚本到 $DEST"
}

init_conf() {
  mkdir -p "$CONFDIR" && chmod 700 "$CONFDIR"
  [ -f "$CONFDIR/routerops.conf" ] || { cp "$BASE/conf/routerops.conf.example" "$CONFDIR/routerops.conf"; chmod 600 "$CONFDIR/routerops.conf"; echo "已生成 $CONFDIR/routerops.conf（请编辑填入自己的配置）"; }
  [ -f "$CONFDIR/lan-devices.known" ] || cp "$BASE/conf/lan-devices.known.example" "$CONFDIR/lan-devices.known"
  [ -f "$CONFDIR/lan-watch.targets" ] || cp "$BASE/conf/lan-watch.targets.example" "$CONFDIR/lan-watch.targets"
  chmod 600 "$CONFDIR/lan-devices.known" "$CONFDIR/lan-watch.targets" 2>/dev/null
}

gen_msmtp() {
  . "$CONFDIR/routerops.conf"
  case "${RO_SMTP_HOST:-}|${RO_SMTP_USER:-}|${RO_SMTP_PASS:-}" in
    *example.com*|*"<"*) echo "配置仍为占位符，先编辑 $CONFDIR/routerops.conf" >&2; return 1 ;;
  esac
  [ -f /etc/msmtprc ] && cp -a /etc/msmtprc /etc/msmtprc.bak-routerops-$(date +%s)
  cat > /etc/msmtprc <<EOF
account default
host ${RO_SMTP_HOST}
port ${RO_SMTP_PORT:-465}
tls ${RO_SMTP_TLS:-on}
tls_starttls ${RO_SMTP_STARTTLS:-off}
tls_trust_file /etc/ssl/certs/ca-certificates.crt
auth on
user ${RO_SMTP_USER}
password ${RO_SMTP_PASS}
from ${RO_MAIL_FROM}
logfile /tmp/msmtp.log
EOF
  chmod 600 /etc/msmtprc
  echo "已生成 /etc/msmtprc (600)"
}

enable_cron() {
  if grep -q 'example.com' "$CONFDIR/routerops.conf" 2>/dev/null; then
    echo "配置仍是示例占位符，拒绝启用定时任务；请先编辑 $CONFDIR/routerops.conf" >&2; return 1
  fi
  [ -f "$CRON" ] || { mkdir -p /etc/crontabs; touch "$CRON"; }
  if grep -q '>>> routerops >>>' "$CRON" 2>/dev/null; then echo "crontab 已有 routerops 块"; return 0; fi
  cat >> "$CRON" <<'EOF'
# >>> routerops >>>
*/5 * * * * /usr/lib/routerops/mail-retry.sh >/dev/null 2>&1
*/5 * * * * /usr/lib/routerops/boot-notify.sh >/dev/null 2>&1
*/10 * * * * /usr/lib/routerops/lan-watch.sh >/dev/null 2>&1
*/10 * * * * /usr/lib/routerops/iot-watch.sh >/dev/null 2>&1
*/10 * * * * /usr/lib/routerops/net-watchdog.sh >/dev/null 2>&1
0 4 * * * /usr/lib/routerops/auto-reboot.sh >/dev/null 2>&1
11 * * * * /usr/lib/routerops/traffic-stat.sh >/dev/null 2>&1
0 8 * * 1 /usr/lib/routerops/weekly-report.sh >/dev/null 2>&1
0 3,8,14,20,23 * * * /usr/lib/routerops/net-quality.sh >/dev/null 2>&1
0 12 * * * /usr/lib/routerops/param-check.sh --quiet >/tmp/routerops-param.log 2>&1
30 4 * * * /usr/lib/routerops/log-cleanup.sh >/dev/null 2>&1
# <<< routerops <<<
EOF
  /etc/init.d/cron restart 2>/dev/null
  echo "已写入 crontab 并重载 cron"
}

copy_scripts
init_conf
for a in "$@"; do
  case "$a" in
    --gen-msmtp) gen_msmtp ;;
    --enable) enable_cron ;;
  esac
done
echo "下一步：编辑 $CONFDIR/routerops.conf（600），然后 sh $BASE/install.sh --gen-msmtp --enable"
