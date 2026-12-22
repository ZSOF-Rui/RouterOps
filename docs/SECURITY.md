# RouterOps 安全设计与部署要点

RouterOps 是给「自己拥有或获授权管理」的路由器用的运维脚本集。它不是安全设备，也不会替代固件本身的安全配置；下面是它刻意做的差异化加固与你要自己做的部分。

## 1. 设计上的加固（为什么不容易被利用）

### 1.1 没有常驻网络服务
- 没有 Web 面板、没有 HTTP API、没有监听端口、没有 daemon。
- 所有工作由本机 crond 调度，只读本地配置、调用本机工具（iw / uci / nft / msmtp）。
- 攻击者无法通过「给管理接口发请求」来改配置或触发动作。

### 1.2 配置与凭据分离，且强制权限
- 仓库不含任何真实 IP、域名、MAC、邮箱、token、密码、私钥、日志。
- 真实配置只在 `/etc/routerops/routerops.conf`（安装时 600）；公共库 `routerops-lib.sh` 在加载前检查
  `stat -c %a` 必须是 `600/400`，否则直接拒绝运行（防同机低权限用户读凭据）。
- 占位符检查：`RO_MAIL_TO` 等仍为 `example.com` / `<...>` 时拒绝发信、拒绝启用 cron。
- msmtp 配置 `/etc/msmtprc` 安装后 chmod 600。

### 1.3 输入校验与注入防护
- 白名单 / 目标文件的 MAC 必须匹配 `^([0-9a-f]{2}:){5}[0-9a-f]{2}$` 才会使用。
- 设备名等来自外部（DHCP/ARP/文件名）的字符串进入邮件前：去 `\r\n`（`ro_clean`）；文本模式走 HTML 转义；主题由脚本内部生成并 RFC2047 base64 编码，避免邮件头注入。
- 所有临时文件用 `mktemp -d` 创建、`trap` 清理，运行在 root 私有目录；避免固定文件名被预置符号链接。
- 对来自 `uci show`、`ip neigh`、`iw` 的输出按字段白名单解析；不对不可信内容 `eval`。

### 1.4 操作可回滚、可演练
- `wifi-chanopt.sh` 应用后回读 `iwinfo` 校验信道，不符自动把 uci 回滚到原值并 `wifi reload`。
- 切换有 20%（可配）滞后阈值，避免在信道间来回抖动。
- `--dry` 只扫描评分不改配置；`auto-reboot.sh --dry` 不写历史不重启。
- `quic-block.sh` 只创建独立 nft 表 `inet quicblk`，`off` 即可干净撤销。

### 1.5 防告警风暴 / 防丢邮件
- 陌生设备同一 MAC 7 天内只告警一次；信号/传输异常 6 小时冷却；看门狗按次数分级动作。
- 邮件发送失败时保存到 `stdout mail-spool`（`$RO_STATE_DIR/mail-spool/*.eml`），`mail-retry.sh` 每 5 分钟在网络健康时补发；发送失败不会级联刷屏。

### 1.6 最小依赖
- 仅需 OpenWrt 自带 busybox/uCI/nft/iw/iwinfo 等，外加 `msmtp`（TLS 用 libgnutls）与 `coreutils-base64`；
  不引入 Python/Node/大型包，减少供应链面。

### 1.7 完整性校验
- 安装时生成 `/usr/lib/routerops/sha256sums`；`routerops-selfcheck.sh` 可随时 `sha256sum -c` 验证脚本未被篡改（也检查配置 600、依赖命令）。
- 可选：把 selfcheck 加进 cron（例如每天 12:05）或与 param-check 一起跑，不一致时发邮件告警。

## 2. 仍需用户自行负责的部分

- **路由器本身**：改掉默认密码、禁用 WAN 管理、SSH 只允许可信 LAN、固件保持更新。
- **凭据管理**：不要把 `/etc/routerops/routerops.conf`、`/etc/msmtprc`、`lan-devices.known`、`lan-watch.targets` 或任何日志 / `.eml` 放进仓库或聊天记录。
  若已泄露：改 SMTP 授权码（QQ 邮箱里生成新授权码并作废旧的）、改路由器密码、重新生成 SSH 密钥。
- **公开仓库前**：`git grep -iE 'token|passw|secret|@qq|@gmail|example' `、`gitleaks`、`trufflehog` 扫描；检查第一个 commit 就是脱敏版本。
- **邮箱安全**：SMTP 用授权码而不是登录密码；收件人使用你自己的安全邮箱；不要把验证码/私钥写进任何日志。
- **功能会改系统状态**：`auto-reboot.sh` 会真的重启、`wifi-chanopt.sh` 会 `wifi reload`、`net-watchdog.sh` 会重启认证/重连网络——先在非高峰时间用 `--dry` 验证，并保持有串口/网线可救砖。
- **不提供任何担保**：见 LICENSE（MIT，AS IS）。

## 3. 威胁模型小结（它能防什么 / 不能防什么）

| 威胁 | 处理 |
|---|---|
| 误把真实凭据/拓扑推到公开仓库 | 仓库清空 + 示例占位符 + 配置外置，默认不可发信/不可启用 |
| 本机低权限用户读走邮箱授权码 | routerops.conf / msmtprc 600，库脚本强制校验配置权限 |
| 恶意 DHCP 主机名等注入邮件 HTML/头 | 去控制字符 + HTML 转义 + 按 RFC2047 编码主题 |
| 恶意/陌生设备接入 | 白名单告警 + 可选防火墙 MAC 隔离（需自行配置）；只为自有设备管理 |
| 告警风暴 / SMTP 抖动丢消息 | 去重冷却 + 持久化队列重试 |
| 改动配置后把网络搞挂 | uci 写前记录原值，应用后核对，不符自动回滚；支持 --dry |
| 固件被入侵后改脚本 | sha256 清单 + selfcheck；但 root 级攻击者可同时改清单——根因要靠固件安全 |
| 依赖漏洞（如 msmtp/libgnutls） | 只装必需包、及时 `apk upgrade` |

## 4. 开源前的最小脱敏 checklist

- [ ] IP / 域名 / 端口：VPS、frp 节点、自己的域名、校内 WAN IP、LAN IP、网关/DNS
- [ ] MAC / 设备名 / 主机名 / SSID / 手机型号
- [ ] 所有凭据：token、authorization、密码、邮箱、授权码、SSH key、证书路径
- [ ] 所有日志 / 历史 / 队列 / .eml / .bak / state 文件（含 `/root/*.log`、`/tmp/*.log`、`/root/routerops/*`）
- [ ] 文档中粘贴的日志原文、截图、`D:\FRP` 等本机路径、账号名
- [ ] 二进制（frpc/frps）不提交
- [ ] `gitleaks detect --source .` 0 命中；`git log -p` 复核首个 commit
