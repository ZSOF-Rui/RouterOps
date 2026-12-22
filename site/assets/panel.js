(function () {
  'use strict';
  var KEY = 'routerops-demo-v1';
  var MODULES = [
    { id: 'wifi', name: 'Wi-Fi 信道自动优化', desc: '扫描评分 + 滞后防抖 + 回滚', def: true },
    { id: 'mail', name: '统一邮件告警', desc: 'HTML 卡片 + 失败重试队列', def: true },
    { id: 'devices', name: '内网设备守护', desc: '陌生设备 / IP 冲突 / 静态租约', def: true },
    { id: 'iot', name: '监控设备守护', desc: '离线 / 恢复 / 信号 / 传输异常', def: true },
    { id: 'reboot', name: '空闲自动重启', desc: '4:00 信道优化 + 流量判定', def: true },
    { id: 'watchdog', name: '外网看门狗', desc: '分级自愈 + 邮件', def: true },
    { id: 'quality', name: '网络质量采样', desc: '速率 / 重传率 + 日报', def: true },
    { id: 'weekly', name: '流量统计与周报', desc: '周一 08:00 五板块报告', def: true },
    { id: 'quic', name: 'QUIC 屏蔽（可选）', desc: 'UDP/443 reject，强制回退 TCP', def: false }
  ];
  var DEFAULT = { panelEnabled: true, mailTo: '', rebootMb: 1, modules: {} };
  MODULES.forEach(function (m) { DEFAULT.modules[m.id] = m.def; });

  var state = load();
  var $ = function (id) { return document.getElementById(id); };

  function load() {
    try {
      var raw = localStorage.getItem(KEY);
      if (!raw) return JSON.parse(JSON.stringify(DEFAULT));
      var s = JSON.parse(raw);
      var out = JSON.parse(JSON.stringify(DEFAULT));
      if (typeof s.panelEnabled === 'boolean') out.panelEnabled = s.panelEnabled;
      if (typeof s.mailTo === 'string') out.mailTo = s.mailTo;
      if (typeof s.rebootMb === 'number' || typeof s.rebootMb === 'string') out.rebootMb = s.rebootMb;
      if (s.modules) MODULES.forEach(function (m) { out.modules[m.id] = !!s.modules[m.id]; });
      return out;
    } catch (e) { return JSON.parse(JSON.stringify(DEFAULT)); }
  }
  function save() { try { localStorage.setItem(KEY, JSON.stringify(state)); } catch (e) {} }

  function buildModules() {
    var box = $('modules');
    box.innerHTML = '';
    MODULES.forEach(function (m) {
      var el = document.createElement('div');
      el.className = 'module';
      var txt = document.createElement('div');
      var h = document.createElement('h3'); h.textContent = m.name;
      var p = document.createElement('p'); p.textContent = m.desc;
      txt.appendChild(h); txt.appendChild(p);
      var lab = document.createElement('label'); lab.className = 'switch';
      var inp = document.createElement('input');
      inp.type = 'checkbox'; inp.checked = !!state.modules[m.id];
      inp.setAttribute('aria-label', m.name);
      inp.addEventListener('change', function () { state.modules[m.id] = inp.checked; save(); render(); });
      var sl = document.createElement('span'); sl.className = 'slider';
      lab.appendChild(inp); lab.appendChild(sl);
      el.appendChild(txt); el.appendChild(lab);
      box.appendChild(el);
    });
  }

  function render() {
    var on = state.panelEnabled;
    $('panelEnabled').checked = on;
    $('panelBody').style.display = on ? '' : 'none';
    $('closedBox').style.display = on ? 'none' : '';
    var b = $('statusBadge');
    b.textContent = on ? '演示模式 · 已启用' : '面板已关闭';
    b.className = 'badge' + (on ? '' : ' off');
  }

  function generate() {
    var s = state;
    var lines = [];
    lines.push('# RouterOps 配置片段（由 Demo 面板生成，占位符请替换）');
    lines.push('# 面板开关（纯静态演示项，路由器脚本可读取）');
    lines.push('RO_PANEL_ENABLED="' + (s.panelEnabled ? '1' : '0') + '"');
    lines.push('RO_MAIL_TO="' + (s.mailTo.replace(/["\\\n\r]/g, '') || 'you@example.com') + '"');
    lines.push('RO_REBOOT_ENABLE="' + (s.modules.reboot ? '1' : '0') + '"');
    var mb = Number(s.rebootMb);
    if (!isFinite(mb) || mb < 0) mb = 1;
    lines.push('RO_REBOOT_TRAFFIC_THRESHOLD="' + Math.round(mb * 1048576) + '"   # ' + mb + ' MB / 60 秒');
    lines.push('');
    lines.push('# 模块开关（说明：除 reboot 外，其余由 crontab 是否安装对应行控制）');
    MODULES.forEach(function (m) {
      lines.push('# ' + (s.modules[m.id] ? 'ON ' : 'OFF') + ' ' + m.name);
    });
    lines.push('');
    lines.push('# 示例：只启用 Wi-Fi + 邮件 + 看门狗时，crontab 只保留对应行即可');
    return lines.join('\n');
  }

  function toast(msg) {
    var t = $('toast'); t.textContent = msg; t.classList.add('show');
    clearTimeout(toast._t); toast._t = setTimeout(function () { t.classList.remove('show'); }, 1800);
  }

  $('panelEnabled').addEventListener('change', function () { state.panelEnabled = this.checked; save(); render(); });
  $('genBtn').addEventListener('click', function () { $('configPreview').textContent = generate(); toast('已生成配置片段'); });
  $('copyBtn').addEventListener('click', function () {
    var txt = $('configPreview').textContent;
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(txt).then(function () { toast('已复制'); }, function () { toast('复制失败，请手动选择'); });
    } else { toast('当前浏览器不支持自动复制'); }
  });
  $('resetBtn').addEventListener('click', function () {
    state = JSON.parse(JSON.stringify(DEFAULT)); save(); $('mailTo').value = ''; $('rebootMb').value = 1; buildModules(); render(); toast('已重置');
  });
  $('mailTo').value = state.mailTo || '';
  $('rebootMb').value = state.rebootMb || 1;
  $('mailTo').addEventListener('input', function () { state.mailTo = this.value; save(); });
  $('rebootMb').addEventListener('input', function () { state.rebootMb = this.value; save(); });
  buildModules(); render();
})();
