# RouterOps

轻量级 OpenWrt 运维守护套件（纯 shell，零新增依赖）。面向家用 / 宿舍 OpenWrt 路由：
Wi-Fi 信道自动优化、统一邮件告警、局域网设备守护、空闲重启、看门狗自愈、流量与质量周报。

## 亮点（与常见脚本的差异）

- **零常驻进程、零监听端口**：全部通过 crond 调度；没有 Web 面板、没有 API、没有 daemon，攻击面最小。
- **配置与代码彻底分离**：所有参数与凭据都在 `/etc/routerops/routerops.conf`；脚本强制要求该文件权限为 `600/400`，过宽直接拒绝运行。
- **无默认凭据**：仓库里只有占位符（`you@example.com`、`<SMTP_AUTH_CODE>` 等），不填不会发信；不存在默认口令。
- **防告警风暴**：同一事件去重（陌生设备 7 天、信号/传输异常 6 小时冷却）；邮件发送失败进入持久化队列，网络恢复后每 5 分钟自动补发。
- **操作可回滚**：信道切换后回读 iwinfo 校验，不符自动回滚原配置；所有脚本支持 `--dry` 演练。
- **邮件头注入防护**：标题全部由脚本内部生成并做 RFC2047 编码；来自设备名等的字符串只进正文且先做 HTML 转义、去控制字符。
- **可校验完整性**：安装时生成 sha256 清单，`routerops-selfcheck.sh` 可校验脚本未被篡改、配置权限是否正确。
- **最小依赖**：只用 OpenWrt 自带工具（sh、iw、iwinfo、uci、nft、crond、ping、wget/curl）外加 `msmtp` 与 `coreutils-base64`。
- **静态官网 + 在线 Demo 面板**：`site/` 是纯静态站点（无后端、无网络请求），包含官网首页与可交互的「外部面板」Demo（可开关面板、切换模块、生成配置片段并复制），已配 GitHub Actions 自动部署 GitHub Pages。

## 模块

| 脚本 | 频率 | 作用 |
|---|---|---|
| `wifi-chanopt.sh` | 每天 4:00（由 auto-reboot 调用） | 扫描周围 AP，按 功率×重叠比例 评分选最优信道；滞后阈值防抖；应用后校验并回滚 |
| `router-mail.sh` | 被调用 | 统一 HTML 卡片邮件模板（info/ok/warn/error 配色）；失败入队 |
| `mail-retry.sh` | 每 5 分钟 | 重发 `mail-spool/` 中未发出的邮件（先做网络健康检查） |
| `lan-watch.sh` | 每 10 分钟 | 陌生设备告警（白名单）、IP 冲突、静态租约 IP 不符 |
| `iot-watch.sh` | 每 10 分钟 | 关注设备掉线≥阈值告警、恢复通知、Wi-Fi 信号过弱/过强、tx failed 过高（带冷却） |
| `net-watchdog.sh` | 每 10 分钟 | 外网不通分级自愈（重启认证→重连 WAN→重启网络）+ 每步/恢复发邮件 |
| `auto-reboot.sh` | 每天 4:00 | 先信道优化，再 60 秒流量采样判定空闲→重启；发每日任务报告 |
| `boot-notify.sh` | 每 5 分钟 | 重启标记存在时补发「已重启上线」并删标记 |
| `traffic-stat.sh` | 每小时 | WAN 收发字节增量 → `/root/routerops/traffic-hourly.log` |
| `weekly-report.sh` | 周一 08:00 | 概览 / 事件统计 / 流量 / 网络质量 / 设备 五板块周报 |
| `net-quality.sh` | 每天 3/8/14/20/23 点 | 15 秒下载测速率 + TCP 重传率；异常告警；23 点日报 |
| `param-check.sh` | 每天 12:00 | 关键参数自检（MTU/MSS/TTL/IPv6/DNS 等），异常发邮件 |
| `log-cleanup.sh` | 每天 4:30 | 各日志只保留最近 N 行 / 天数 |
| `quic-block.sh` | 手动/自启 | 可选：屏蔽转发链 UDP 443（QUIC），强制 HTTP/3 回退 TCP |

## 依赖

- OpenWrt（含 busybox sh、crond、uci、nft、iw、iwinfo、ping、wget 或 curl）
- `msmtp`（OpenWrt 包，TLS 依赖 libgnutls）+ `coreutils-base64`（中文主题编码）
- 一个 SMTP 发信账号（如 QQ 邮箱的「授权码」）

## 安装

1. 把本目录上传到路由器（例如 `/tmp/routerops`）。
2. 执行：`sh /tmp/routerops/install.sh`（拷脚本到 `/usr/lib/routerops/`，示例配置到 `/etc/routerops/`，写入 crontab 块并重载 cron）。
3. 编辑 `/etc/routerops/routerops.conf`，填入自己的 SMTP 信息、收件人、白名单设备等；确认 `chmod 600 /etc/routerops/routerops.conf`。
   按配置生成 msmtp 配置：`sh /usr/lib/routerops/install.sh --gen-msmtp`。
4. 自检：`sh /usr/lib/routerops/routerops-selfcheck.sh`；试运行：`/usr/lib/routerops/wifi-chanopt.sh --dry`、`echo test | /usr/lib/routerops/router-mail.sh info "RouterOps 测试"`。
5. 卸载：`sh /tmp/routerops/uninstall.sh`（删除 cron 块与脚本；不删你的配置与日志）。

## 配置要点

仓库自带 `conf/routerops.conf.example`，所有可调项都有默认值（在 `routerops-lib.sh` 中）：

- `RO_MAIL_TO / RO_MAIL_FROM / RO_FROM_NAME`：收件人、发件人、显示名
- `RO_SMTP_HOST / RO_SMTP_PORT / RO_SMTP_USER / RO_SMTP_PASS`：SMTP（用于生成 `/etc/msmtprc`）
- `RO_WIFI_24_CHANNELS`、`RO_WIFI_24_WIDTH`、`RO_WIFI_24_HTMODE`；`RO_WIFI_5_BLOCKS`、`RO_WIFI_5_WIDTH`、`RO_WIFI_5_MAP`、`RO_WIFI_HYSTERESIS`
- `RO_REBOOT_WINDOW_START/END`、`RO_REBOOT_IDLE_SEC`、`RO_REBOOT_TRAFFIC_THRESHOLD`
- `RO_LAN_WHITELIST_FILE`、`RO_IOT_TARGETS_FILE`、`RO_IOT_OFFLINE_SEC`、`RO_IOT_ALERT_COOLDOWN` 等
- `RO_QUALITY_MIN_MBPS`、`RO_QUALITY_MAX_RETRANS`

示例：
```
RO_MAIL_TO="you@example.com"
RO_MAIL_FROM="sender@example.com"
RO_FROM_NAME="RouterOps"
RO_SMTP_HOST="smtp.example.com"
RO_SMTP_PORT="465"
RO_SMTP_USER="sender@example.com"
RO_SMTP_PASS="<SMTP_AUTH_CODE>"
```

白名单文件格式：每行 `mac|备注`；关注设备文件：每行 `mac|名称`。

## 安全说明

详见 `docs/SECURITY.md`。要点：

- 不要把 `routerops.conf`、`lan-devices.known`、`lan-watch.targets`、`*.log`、`mail-spool/*.eml` 提交到仓库。
- 脚本只读取本地配置，不对外监听；部署前请确认路由器本身的管理密码与 SSH 安全。
- 仅用于你自己拥有或获授权管理的网络设备。

## 许可

MIT License

## 前端 / GitHub Pages

- `site/index.html`：官网首页（功能介绍、演示、安装步骤、安全说明、同类项目致谢）
- `site/panel.html` + `site/assets/panel.js`：在线 Demo「外部面板」——纯前端，无后端、无网络请求；
  面板总开关（`RO_PANEL_ENABLED`）、模块开关、收件邮箱占位输入、重启阈值，一键生成 `routerops.conf` 配置片段并复制。
  状态只存在浏览器 `localStorage`；不收集任何数据。
- `.github/workflows/pages.yml`：push 到 `main` 或手动触发 → 上传 `site/` → 部署 GitHub Pages。
  仓库 Settings → Pages → Build and deployment 选 **GitHub Actions** 即可。
- `.github/workflows/ci.yml`：`sh -n` 语法检查、ShellCheck（仅 error 级别）、`node --check` JS 语法、静态站点文件检查。

本地预览：直接双击 `site/index.html`，或 `python -m http.server -d site 8080` 后访问 `http://localhost:8080/`。

## 同类开源项目与致谢

调研时参考的社区项目（RouterOps 的差异点：纯 shell 一体化、零常驻、无监听、邮件失败重试队列、信道切换校验回滚、配置权限强制校验）：

- [Oaklight/openwrt-dfs-checker](https://github.com/Oaklight/openwrt-dfs-checker) — OpenWrt 5GHz DFS 雷达事件自动切换回退
- [aguowork/luci-app-wechatpush](https://github.com/aguowork/luci-app-wechatpush) — OpenWrt 微信 / Telegram / 邮件通知插件（LuCI）
- [den4ik86/TriTon](https://github.com/den4ik86/TriTon) — 用三值神经网络为 OpenWrt 选择 Wi-Fi 信道
- [Chanmgr / luci-app-chanmgr](https://forum.openwrt.org/t/chanmgr-luci-app-chanmgr-automatic-wi-fi-channel-width-planning-for-multiple-aps-mesh-safe/254932) — 多 AP 自动信道/频宽规划

未直接复制上述项目代码（均为独立实现）；后续可整合的方向：
1. **DFS 回退**：参考 openwrt-dfs-checker，在 5GHz 选到 DFS 信道时监听 radar 事件并回退（RouterOps 当前刻意只选非 DFS 块 42/58/155）。
2. **LuCI 集成**：参考 luci-app-wechatpush 的 ubus/rpcd 方式把邮件模板做成 LuCI 页面（需评估攻击面，当前保持静态前端）。
3. **多 AP 规划**：参考 Chanmgr 的思路，多台路由器共享扫描结果做联合信道分配。
