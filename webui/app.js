/* OmniFont WebUI — APK 与 KernelSU 共用 */
(() => {
  'use strict';

  const $ = (s, r) => (r || document).querySelector(s);
  const MOD = '/data/adb/modules/omnifont';
  const FONT_DIR = '/data/adb/modules/omnifont/fonts';
  const OMNI = `${MOD}/bin/omni.sh`;

  /* ================= 桥接层 ================= */

  /* 桥接：按优先级尝试多种 root 执行通道
     1. window.ksu.exec          KernelSU 标准
     2. window.kernelsu.exec     KernelSU Next / SukiSU 变体
     3. window.ascend.exec       Ascend 本地通道
     4. window.ksuApi.exec       其他封装
     5. fetch 本地回环           模块自带服务（可选） */
  const BRIDGES = [
    'ksu', 'kernelsu', 'ascend', 'ksuApi',
  ];

  function findBridge() {
    for (const name of BRIDGES) {
      const b = window[name];
      if (b && typeof b.exec === 'function') return b;
    }
    return null;
  }

  const isKsu = () => !!findBridge();

  async function sh(cmd) {
    const b = findBridge();
    if (!b) throw new Error('NO_BRIDGE');
    const r = await b.exec(cmd);
    if (typeof r === 'string') return r;
    if (r && typeof r === 'object') {
      if (r.errno !== undefined && r.errno !== 0) {
        throw new Error((r.stderr || r.stdout || '执行失败').trim());
      }
      return r.stdout || '';
    }
    return '';
  }

  /** 调 omni.sh 子命令，返回解析后的 JSON */
  async function omni(...args) {
    const cmd = `sh ${OMNI} ${args.map((a) => `'${String(a).replace(/'/g, "'\\''")}'`).join(' ')}`;
    const out = (await sh(cmd)).trim();
    if (!out) return { ok: false, error: '无输出' };
    const line = out.split('\n').filter((l) => l.trim().startsWith('{')).pop() || out;
    try {
      return JSON.parse(line);
    } catch (e) {
      return { ok: false, error: out.slice(0, 300) };
    }
  }

  /* ================= 基础工具 ================= */

  function esc(s) {
    return String(s == null ? '' : s)
      .replace(/&/g, '&amp;').replace(/</g, '&lt;')
      .replace(/>/g, '&gt;').replace(/"/g, '&quot;');
  }

  function fmtSize(b) {
    b = Number(b) || 0;
    if (b < 1024) return b + ' B';
    const u = ['KB', 'MB', 'GB'];
    let n = b, i = -1;
    do { n /= 1024; i++; } while (n >= 1024 && i < u.length - 1);
    return (n >= 10 ? Math.round(n) : n.toFixed(1)) + ' ' + u[i];
  }

  let toastTimer;
  function toast(msg, isErr) {
    const t = $('#toast');
    t.textContent = msg;
    t.className = 'toast show' + (isErr ? ' err' : '');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => (t.className = 'toast'), 2600);
  }

  function busy(on, text) {
    const b = $('#busy');
    b.hidden = !on;
    if (text) $('#busyText').textContent = text;
  }

  /** 底部弹层，返回 Promise<boolean|string> */
  function ask(title, text, opts) {
    opts = opts || {};
    return new Promise((resolve) => {
      const sheet = $('#sheet');
      $('#sheetTitle').textContent = title;
      $('#sheetText').textContent = text || '';
      const body = $('#sheetBody');
      body.innerHTML = opts.html || '';
      $('#sheetOk').textContent = opts.ok || '确定';
      $('#sheetOk').className = 'btn ' + (opts.danger ? 'danger' : 'primary');
      sheet.hidden = false;

      const done = (v) => {
        sheet.hidden = true;
        $('#sheetOk').onclick = null;
        $('#sheetCancel').onclick = null;
        $('.sheet-mask').onclick = null;
        resolve(v);
      };
      $('#sheetOk').onclick = () => done(opts.collect ? opts.collect(body) : true);
      $('#sheetCancel').onclick = () => done(false);
      $('.sheet-mask').onclick = () => done(false);
    });
  }

  /* ================= 状态 ================= */

  const S = {
    tab: 'fonts',
    status: null,
    fonts: [],
    selected: '',
    slots: [],
    slotsLoaded: false,
    slotsLoading: false,
    slotError: '',
    inspectResult: '',
    activeTask: '',
    query: '',
    update: null,
    logText: '',
  };

  /* ================= 页面：字体 ================= */

  function pageFonts() {
    const st = S.status || {};
    const fonts = S.fonts || [];
    const mounted = !!st.mounted;
    const slots = st.slots || 0;

    let dotCls = '', statusText = '读取中…', pill = '';

    if (!st.ok && st.noBridge) {
      dotCls = 'warn'; statusText = '管理模式受限：无 Root 桥接';
    } else if (!st.ok) {
      dotCls = 'bad'; statusText = '无法连接模块';
    } else if (st.autoDisabled) {
      dotCls = 'warn'; statusText = '上次开机失败，已自动撤回';
      pill = '<span class="pill warn">保护已触发</span>';
    } else if (mounted) {
      dotCls = 'on'; statusText = '字体已生效';
      pill = `<span class="pill ok">${slots} 槽位</span>`;
    } else if (st.current) {
      dotCls = 'warn'; statusText = '已选择，待重启生效';
    } else {
      statusText = '使用系统默认字体';
    }

    const rows = visibleFonts().map((f) => `
      <li class="item${f.name === S.selected ? ' active' : ''}" data-font="${esc(f.name)}">
        <div class="radio"></div>
        <div class="item-body">
          <div class="item-name">
            <span class="nm">${esc(f.name)}</span>
            <span class="nm-meta">${fmtSize(f.size)}${f.active ? ' · 生效中' : (recentRank(f.name) > 0 ? ' · 最近' + (recentRank(f.name) + 1) : '')}</span>
          </div>
          <div class="item-preview" style="font-family:'${esc(cssFamily(f))}'">永 Aa 字体预览 Abc 123</div>
        </div>
        <button class="item-act" data-del="${esc(f.name)}" title="删除">✕</button>
      </li>`).join('');

    return `
    <div class="page">
      <div class="card">
        <div class="status-line">
          <span class="dot ${dotCls}"></span>
          <span>${esc(statusText)}</span>
          ${pill}
        </div>
        <div class="metrics">
          <div class="metric"><span>当前字体</span><b>${esc(st.current || '未设置')}</b></div>
          <div class="metric"><span>挂载状态</span><b>${mounted ? '已挂载 · ' + slots + ' 槽位' : '未挂载'}</b></div>
        </div>
        <div class="metrics" style="margin-top:9px">
          <div class="metric"><span>管理器</span><b>${esc(st.manager || '—')}</b></div>
          <div class="metric"><span>系统</span><b>${esc(st.rom || '—')}</b></div>
        </div>
        <div class="metrics" style="margin-top:9px">
          <div class="metric"><span>挂载策略</span><b>${st.strategy || '—'}</b></div>
          <div class="metric"><span>槽位</span><b>${st.slotTotal || 0}${st.slotProtected ? ' · 保护 ' + st.slotProtected : ''}</b></div>
        </div>
        ${(st.cjk || st.latin) ? `
        <div class="metrics" style="margin-top:9px">
          <div class="metric"><span>中文</span><b>${esc(st.cjk || '—')}</b></div>
          <div class="metric"><span>英文</span><b>${esc(st.latin || '—')}</b></div>
        </div>` : ''}
      </div>

      ${st.conflicts ? `<div class="card" style="border-color:rgba(251,191,36,.35)">
        <div class="status-line" style="font-size:13px">
          <span class="dot warn"></span>
          <span>检测到其他字体模块，可能互相覆盖</span>
        </div>
        <div class="card-sub" style="margin-top:8px">${esc(st.conflicts)}</div>
      </div>` : ''}

      <div class="card">
        <div class="card-head">
          <div>
            <div class="card-title">字体列表</div>
            <div class="card-sub">点选后按「应用全局」，或分别设中文 / 英文</div>
          </div>
          <span class="pill">${visibleFonts().length}/${fonts.length}</span>
        </div>
        ${fonts.length > 4 ? `<input class="input" id="searchBox" placeholder="搜索字体…" value="${esc(S.query)}" style="margin-bottom:10px">` : ''}
        ${visibleFonts().length ? `<ul class="list">${rows}</ul>` : (fonts.length ? `
          <div class="empty"><p>没有匹配「${esc(S.query)}」的字体</p></div>` : `
          <div class="empty">
            <div class="ico">🔤</div>
            <p>字体目录为空</p>
            <p class="hint">点下方「导入字体」添加<br>.ttf / .otf / .ttc</p>
          </div>`)}
      </div>

      <div class="actions">
        <button class="btn ghost" id="btnPath">字体放哪</button>
        <button class="btn primary" id="btnApply" ${!S.selected || (!st.split && S.selected === st.current) ? 'disabled' : ''}>应用全局</button>
      </div>
      <div class="actions">
        <button class="btn ghost" id="btnSetCjk" ${!S.selected ? 'disabled' : ''}>设为中文</button>
        <button class="btn ghost" id="btnSetLatin" ${!S.selected ? 'disabled' : ''}>设为英文</button>
      </div>
      ${st.previous ? `<div class="actions">
        <button class="btn ghost" id="btnRollback">回退到 ${esc(st.previous)}</button>
      </div>` : ''}
      <div class="actions">
        <button class="btn danger" id="btnRestore">还原系统字体</button>
      </div>
    </div>`;
  }

  /* ---------- 主题 ---------- */
  function currentTheme() {
    try { return localStorage.getItem('omni_theme') || 'light'; } catch (e) { return 'light'; }
  }

  function setTheme(t) {
    try { localStorage.setItem('omni_theme', t); } catch (e) {}
    document.documentElement.dataset.theme = t;
    const m = document.querySelector('meta[name=theme-color]');
    if (m) m.setAttribute('content', t === 'dark' ? '#0b0d12' : '#f2f4f8');
    render();
  }

  /* 按搜索词过滤字体 */
  function visibleFonts() {
    const q = (S.query || '').trim().toLowerCase();
    const all = S.fonts || [];
    if (!q) return all;
    return all.filter((f) => String(f.name).toLowerCase().includes(q));
  }

  /* 最近使用排行（0 = 最近用过的） */
  function recentRank(name) {
    const h = (S.status && S.status.history) || '';
    const list = h ? h.split('|') : [];
    return list.indexOf(name);
  }

  /* 真实字体预览：模块内 webroot/preview/ 软链 + @font-face */
  function familyOf(f) {
    if (!f || !f.pv) return '';
    return 'pv_' + String(f.pv).replace(/[^A-Za-z0-9]/g, '_');
  }

  function cssFamily(f) {
    const fam = familyOf(f);
    return fam || 'inherit';
  }

  function injectPreviewFaces() {
    const css = (S.fonts || [])
      .filter((f) => f && f.pv)
      .map((f) => `@font-face{font-family:'${familyOf(f)}';src:url('preview/${f.pv}');font-display:swap;}`)
      .join('');
    let el = document.getElementById('pvFaces');
    if (!el) {
      el = document.createElement('style');
      el.id = 'pvFaces';
      document.head.appendChild(el);
    }
    el.textContent = css;
  }

  /* ================= 页面：槽位 ================= */

  const ROLE_CN = {
    'core-main': '系统主字体', 'core-cjk': '中文主字体', 'core-latin': '拉丁主字体',
    'emoji': 'Emoji', 'mono': '等宽', 'serif': '衬线', 'symbol': '符号',
    'icon': '图标', 'clock': '时钟', 'fallback': '备用', 'unknown': '未分类',
  };
  const STATE_CN = { active: '已验证挂载', pending: '待重启', broken: '链接异常', untouched: '未纳入替换', unknown: '状态未知' };

  function pageSlots() {
    const list = S.slots || [];
    const f = S.slotFilter || {};
    const shown = list.filter((x) =>
      (!f.part || x.partition === f.part) &&
      (!f.role || x.role === f.role) &&
      (!f.state || x.state === f.state));

    const parts = [...new Set(list.map((x) => x.partition))].filter(Boolean);
    const roles = [...new Set(list.map((x) => x.role))].filter(Boolean);
    const states = ['active', 'pending', 'broken', 'untouched', 'unknown'];

    const chip = (k, v, label, cur) =>
      `<button class="chip${cur === v ? ' on' : ''}" data-fk="${k}" data-fv="${v}">${esc(label)}</button>`;

    const rows = shown.slice(0, 400).map((x) => `
      <li class="item" style="align-items:flex-start">
        <div class="item-body" style="min-width:0">
          <div class="item-name">
            <span class="nm" style="font-size:13px;word-break:break-all">${esc(x.name)}</span>
            <span class="nm-meta">${esc(x.partition || '')} · ${esc(ROLE_CN[x.role] || x.role || '-')} · ${fmtSize(x.size)}</span>
          </div>
          <div class="item-name" style="margin-top:2px">
            <span class="nm-meta">${x.replace ? '→ ' + esc(x.replace) : '—'}</span>
            <span class="pill ${x.state === 'active' ? 'ok' : x.state === 'broken' ? 'bad' : x.state === 'pending' ? 'warn' : ''}"
                  style="font-size:11px;padding:1px 6px">${STATE_CN[x.state] || x.state}</span>
          </div>
        </div>
      </li>`).join('');

    return `
    <div class="page">
      <div class="card">
        <div class="card-head">
          <div>
            <div class="card-title">字体槽位</div>
            <div class="card-sub">${S.slotsLoading ? '正在后台分析槽位，请稍候…' : (S.slotError ? esc(S.slotError) : '共 ' + list.length + ' 个，显示 ' + shown.length + (shown.length > 400 ? '（前 400）' : ''))}</div>
          </div>
          ${S.slotError ? '<button class="btn ghost sm" id="btnSlotRetry">重试扫描</button>' : ''}
        </div>
        ${S.slotsLoading ? '<div class="progress-line">正在读取系统字体目录、分类槽位并核验挂载状态…</div>' : ''}

        <div style="display:flex;flex-wrap:wrap;gap:6px;margin-bottom:8px">
          ${chip('part', '', '全部分区', f.part || '')}
          ${parts.map((p) => chip('part', p, p, f.part || '')).join('')}
        </div>
        <div style="display:flex;flex-wrap:wrap;gap:6px;margin-bottom:8px">
          ${chip('role', '', '全部用途', f.role || '')}
          ${roles.map((r) => chip('role', r, ROLE_CN[r] || r, f.role || '')).join('')}
        </div>
        <div style="display:flex;flex-wrap:wrap;gap:6px">
          ${chip('state', '', '全部状态', f.state || '')}
          ${states.map((x) => chip('state', x, STATE_CN[x], f.state || '')).join('')}
        </div>
      </div>
      <div class="card">
        ${shown.length ? `<ul class="list">${rows}</ul>` : '<div class="empty"><p>没有匹配的槽位</p></div>'}
      </div>
    </div>`;
  }

  /* ================= 页面：工具 ================= */

  function pageTools() {
    const st = S.status || {};
    return `
    <div class="page">

      <div class="card">
        <div class="card-head">
          <div>
            <div class="card-title">字体体检</div>
            <div class="card-sub">读取 name / OS/2 / fvar 表，看字体真实信息</div>
          </div>
        </div>
        <div class="rows" style="margin:0 -16px">
          <div class="row" id="rowInspect">
            <div class="row-ico">🩺</div>
            <div class="row-body">
              <div class="row-title">体检当前字体</div>
              <div class="row-desc">家族名、字重、字形数、是否可变</div>
            </div>
            <span class="row-arrow">›</span>
          </div>
          <div class="row" id="rowSize">
            <div class="row-ico">📦</div>
            <div class="row-body">
              <div class="row-title">体积分析</div>
              <div class="row-desc">字体库占用、重复检测</div>
            </div>
            <span class="row-arrow">›</span>
          </div>
        </div>
        <div id="inspectOut">${S.inspectResult || ''}</div>
      </div>

      <div class="card">
        <div class="card-head">
          <div>
            <div class="card-title">TTC 工具</div>
            <div class="card-sub">字体集合拆包与打包</div>
          </div>
        </div>
        <div class="rows" style="margin:0 -16px">
          <div class="row" id="rowTtcSplit">
            <div class="row-ico">✂️</div>
            <div class="row-body">
              <div class="row-title">TTC 拆包</div>
              <div class="row-desc">把一个 .ttc 拆成多个独立 .ttf</div>
            </div>
            <span class="row-arrow">›</span>
          </div>
          <div class="row" id="rowTtcPack">
            <div class="row-ico">🧩</div>
            <div class="row-body">
              <div class="row-title">TTC 打包</div>
              <div class="row-desc">把多个 .ttf 合成一个 .ttc</div>
            </div>
            <span class="row-arrow">›</span>
          </div>
        </div>
        <div id="ttcOut"></div>
      </div>

      <div class="card">
        <div class="card-head">
          <div>
            <div class="card-title">字体瘦身</div>
            <div class="card-sub">表级精简，真实的体积压缩需要子集化</div>
          </div>
        </div>
        <div class="rows" style="margin:0 -16px">
          <div class="row" id="rowSlim">
            <div class="row-ico">🪶</div>
            <div class="row-body">
              <div class="row-title">字体瘦身</div>
              <div class="row-desc">移除冗余表，实测收益有限，见说明</div>
            </div>
            <span class="row-arrow">›</span>
          </div>
        </div>
        <div id="slimOut"></div>
      </div>

      <div class="card">
        <div class="card-head">
          <div>
            <div class="card-title">字重调整</div>
            <div class="card-sub">改 OS/2 表里的 usWeightClass，让字重对得上</div>
          </div>
        </div>
        <div class="actions">
          <button class="btn ghost sm" id="btnWeight">选择字体调整</button>
        </div>
        <div id="weightOut"></div>
      </div>

    </div>`;
  }

  /* ================= 页面：设置 ================= */

  function pageSettings() {
    const st = S.status || {};
    const u = S.update || {};
    return `
    <div class="page">

      <div class="card">
        <div class="card-head">
          <div>
            <div class="card-title">在线更新</div>
            <div class="card-sub">GitHub Release + 镜像双源</div>
          </div>
          ${u.ok ? `<span class="pill ${u.hasUpdate ? 'warn' : 'ok'}">${u.hasUpdate ? '有新版本' : '已最新'}</span>` : ''}
        </div>
        <div class="metrics">
          <div class="metric"><span>当前版本</span><b>${esc(st.module || '—')}</b></div>
          <div class="metric"><span>最新版本</span><b>${esc(u.latest || '—')}</b></div>
        </div>
        <div class="actions">
          <button class="btn ghost sm" id="btnCheckUpdate">检查更新</button>
          <button class="btn primary sm" id="btnDoUpdate" ${u.hasUpdate ? '' : 'disabled'}>下载并安装</button>
        </div>
        <div id="updateOut"></div>
      </div>

      <div class="card">
        <div class="card-head">
          <div>
            <div class="card-title">外观</div>
            <div class="card-sub">默认亮色，可切深色</div>
          </div>
        </div>
        <div class="row" style="margin:0 -16px;padding-left:16px;padding-right:16px" id="rowTheme">
          <div class="row-ico">${currentTheme() === 'dark' ? '🌙' : '☀️'}</div>
          <div class="row-body">
            <div class="row-title">深色模式</div>
            <div class="row-desc">${currentTheme() === 'dark' ? '当前：深色' : '当前：亮色（默认）'}</div>
          </div>
          <div class="switch ${currentTheme() === 'dark' ? 'on' : ''}" id="themeSwitch"></div>
        </div>
      </div>

      <div class="card">
        <div class="card-head">
          <div>
            <div class="card-title">替换范围</div>
            <div class="card-sub">决定换掉系统里几处字体</div>
          </div>
          <span class="pill accent">${st.level || 'core'}</span>
        </div>
        <div class="rows" style="margin:0 -16px">
          ${[
            ['safe', '安全', '只换正文主字体，锁屏/窄体保持原样'],
            ['core', '标准', '正文 + 数字 + 可变字体（推荐）'],
            ['all', '全部', '连衬线、等宽一起换'],
          ].map(([k, t, d]) => `
            <div class="row" data-level="${k}">
              <div class="row-body">
                <div class="row-title">${t}${(st.level || 'core') === k ? ' · 当前' : ''}</div>
                <div class="row-desc">${d}</div>
              </div>
              <span class="row-arrow">${(st.level || 'core') === k ? '✓' : '›'}</span>
            </div>`).join('')}
        </div>
        <div class="note" style="margin-top:10px">
          楷体、手写体这类字宽和系统不同的字体，选「安全」可避免锁屏、通知里的窄体文字挤在一起。
        </div>
      </div>

      <div class="card">
        <div class="card-head">
          <div>
            <div class="card-title">字体覆盖范围</div>
            <div class="card-sub">换完后哪些应用会变</div>
          </div>
        </div>
        <div class="note">
          <b>大多数应用跟随系统字体：</b>系统 UI、微信、淘宝、抖音、浏览器、输入法等，
          它们的文字最终都渲染成 sans-serif，也就是已替换的那个文件。
          <br><br>
          <b>少数不跟随：</b>部分游戏、定制阅读器、把字体打包进 APK 的工具类应用。
          这类应用自绘文字，不读系统字体配置。
        </div>
        <div class="rows" style="margin:8px -16px 0">
          <div class="row" id="rowCoverage">
            <div class="row-ico">📋</div>
            <div class="row-body">
              <div class="row-title">查看完整说明</div>
              <div class="row-desc">跟随 / 不跟随的具体清单与原理</div>
            </div>
            <span class="row-arrow">›</span>
          </div>
        </div>
        <div id="coverageOut"></div>
      </div>

      <div class="card">
        <div class="card-head">
          <div>
            <div class="card-title">运行环境</div>
            <div class="card-sub">自动识别，无需配置</div>
          </div>
        </div>
        <div class="metrics">
          <div class="metric"><span>ROM</span><b>${esc(st.rom || '—')}</b></div>
          <div class="metric"><span>SDK</span><b>${esc(String(st.sdk || '—'))}</b></div>
        </div>
        <div class="metrics" style="margin-top:9px">
          <div class="metric"><span>管理器</span><b>${esc(st.manager || '—')}</b></div>
          <div class="metric"><span>挂载方式</span><b>${st.metamodule ? esc(st.metamoduleName || '元模块') : '原生'}</b></div>
        </div>
      </div>

      <div class="card">
        <div class="card-head">
          <div>
            <div class="card-title">一键诊断</div>
            <div class="card-sub">环境、配置、槽位、挂载、日志一次看全</div>
          </div>
        </div>
        <div class="actions">
          <button class="btn ghost sm" id="btnDiag">生成诊断报告</button>
        </div>
        <div id="diagOut"></div>
      </div>

      <div class="card">
        <div class="card-head">
          <div>
            <div class="card-title">诊断日志</div>
            <div class="card-sub">最近 60 行挂载与操作记录</div>
          </div>
        </div>
        <div class="actions">
          <button class="btn ghost sm" id="btnLog">查看日志</button>
          <button class="btn ghost sm" id="btnClearLog">清空</button>
        </div>
        <div id="logOut"></div>
      </div>

      <div class="card">
        <div class="card-head">
          <div>
            <div class="card-title">关于</div>
          </div>
        </div>
        <div class="result" style="font-family:inherit">
          <b>OmniFont</b> ${esc(st.module || '')}<br>
          全局字体管家 · KernelSU 模块<br>
          <span style="color:var(--dim-2)">基于 HyperOS 官方 overlay 挂载点</span><br>
          <span style="color:var(--dim-2)">github.com/yunyu614/omnifont</span>
        </div>
      </div>

    </div>`;
  }

  /* ================= 渲染 ================= */

  /* 首屏骨架：数据到达前先给结构，避免白屏等待 */
  function renderSkeleton() {
    $('#view').innerHTML = `
      <div class="page">
        <div class="card">
          <div class="skel" style="height:22px;width:52%;margin-bottom:14px"></div>
          <div class="metrics" style="margin-top:0">
            <div class="skel" style="height:52px;margin:0"></div>
            <div class="skel" style="height:52px;margin:0"></div>
          </div>
        </div>
        <div class="card">
          <div class="skel" style="height:18px;width:34%;margin-bottom:14px"></div>
          <div class="skel"></div><div class="skel"></div><div class="skel"></div>
        </div>
      </div>`;
  }

  const PAGES = { fonts: pageFonts, slots: pageSlots, tools: pageTools, settings: pageSettings };

  function render() {
    const view = $('#view');
    const scrollTop = view.scrollTop;
    view.innerHTML = (PAGES[S.tab] || pageFonts)();
    view.scrollTop = scrollTop;
    bind();

    // 真实字体预览
    injectPreviewFaces();

  }


  /* ================= 事件绑定 ================= */

  function bind() {
    const slotRetry = $('#btnSlotRetry');
    if (slotRetry) slotRetry.onclick = () => {
      S.slotsLoaded = false;
      S.slotError = '';
      ensureSlotsLoaded(true);
    };
    // 字体选择
    document.querySelectorAll('[data-font]').forEach((el) => {
      el.onclick = (ev) => {
        if (ev.target.closest('[data-del]')) return;
        S.selected = el.dataset.font;
        render();
      };
    });
    // 删除字体
    document.querySelectorAll('[data-del]').forEach((el) => {
      el.onclick = async (ev) => {
        ev.stopPropagation();
        const name = el.dataset.del;
        const ok = await ask('删除字体', `确定从字体库移除「${name}」？\n不会影响已应用的设置。`, { danger: true, ok: '删除' });
        if (!ok) return;
        busy(true, '删除中…');
        try {
          const r = await omni('font-del', name);
          if (!r.ok) throw new Error(r.error || '删除失败');
          toast('已删除');
          await refreshFonts();
        } catch (e) { toast(String(e.message || e), true); }
        finally { busy(false); }
      };
    });

    // 搜索
    const sb = $('#searchBox');
    if (sb) {
      sb.oninput = () => {
        S.query = sb.value;
        const caret = sb.selectionStart;
        render();
        const nb = $('#searchBox');
        if (nb) { nb.focus(); try { nb.setSelectionRange(caret, caret); } catch (e) {} }
      };
    }

    // 字体路径提示（手动放入，最可靠）
    const bp = $('#btnPath');
    if (bp) bp.onclick = async () => {
      await ask('字体放这里',
        '把 .ttf / .otf / .ttc 放进：\n\n' +
        FONT_DIR + '\n\n' +
        '放好后点右上角刷新按钮，列表里就会出现。\n\n' +
        '为什么要手动放：\n' +
        '· 这个目录由 magic mount 接管，系统能正确读取\n' +
        '· 放别的目录（比如 /sdcard）会因权限与 SELinux 上下文问题读不到\n' +
        '· 也不会有文件名被改乱的风险',
        { ok: '知道了' });
    };

    // 应用
    const ba = $('#btnApply');
    if (ba) ba.onclick = async () => {
      if (!S.selected) return;
      const ok = await ask('应用字体', `将「${S.selected}」设为全局字体。\n\n需要重启手机后完全生效，继续？`, { ok: '应用' });
      if (!ok) return;
      busy(true, '应用中…');
      try {
        const r = await omni('apply', S.selected);
        if (!r.ok) throw new Error(r.error || '应用失败');
        if (r.broken > 0) {
          const go = await ask('需要重启',
            `有 ${r.broken} 个字体槽位的挂载链失效。\n\n` +
            '重启后会自动重建，不重启这些槽位读不到字体，可能出现文字显示异常。',
            { ok: '现在重启' });
          if (go) sh('svc power reboot').catch(() => {});
        } else {
          toast('已应用，重启后生效');
          askReboot();
        }
        await refreshFonts();
      } catch (e) { toast(String(e.message || e), true); }
      finally { busy(false); }
    };

    // 设为中文 / 英文
    const bSplitCjk = $('#btnSetCjk');
    if (bSplitCjk) bSplitCjk.onclick = () => applyAs('cjk', '设为中文');
    const bSplitLat = $('#btnSetLatin');
    if (bSplitLat) bSplitLat.onclick = () => applyAs('latin', '设为英文');

    // 回退到上一个字体
    const broll = $('#btnRollback');
    if (broll) broll.onclick = async () => {
      const ok = await ask('回退字体', `恢复到上一个字体「${S.status.previous}」。\n\n重启后完全生效，继续？`, { ok: '回退' });
      if (!ok) return;
      busy(true, '回退中…');
      try {
        const r = await omni('rollback');
        if (!r.ok) throw new Error(r.error || '回退失败');
        toast('已回退');
        await refreshAll();
        askReboot();
      } catch (e) { toast(String(e.message || e), true); }
      finally { busy(false); }
    };

    // 还原
    const br = $('#btnRestore');
    if (br) br.onclick = async () => {
      const ok = await ask('还原系统字体', '将卸载所有字体槽位并恢复系统默认字体。\n\n需要重启手机。', { danger: true, ok: '还原' });
      if (!ok) return;
      busy(true, '还原中…');
      try {
        const r = await omni('restore');
        if (!r.ok) throw new Error(r.error || '还原失败');
        toast('已还原，重启后生效');
        await refreshFonts();
        askReboot();
      } catch (e) { toast(String(e.message || e), true); }
      finally { busy(false); }
    };


    // 字体体检：后台运行，检查实际配置的全局/中文/英文字体，并逐面读取 TTC。
    const ri = $('#rowInspect');
    if (ri) ri.onclick = async () => {
      const st = S.status || {};
      const targets = [];
      if (st.current) targets.push({ name: st.current, label: '全局字体' });
      if (st.cjk) targets.push({ name: st.cjk, label: '中文字体' });
      if (st.latin) targets.push({ name: st.latin, label: '英文/拉丁字体' });
      if (!targets.length && S.selected) targets.push({ name: S.selected, label: '当前所选字体（尚未应用）' });
      if (!targets.length) { toast('没有可检查的字体', true); return; }
      S.inspectResult = '<div class="result">正在检查字体…</div>';
      if ($('#inspectOut')) $('#inspectOut').innerHTML = S.inspectResult;
      const reports = [];
      try {
        for (const target of targets) {
          const first = await runBackgroundTask('inspect', target.name, '0');
          if (!first || !first.ok) throw new Error((first && first.error) || '字体解析失败');
          const faces = Math.max(1, Math.min(Number(first.fontsInTtc) || 1, 64));
          for (let face = 0; face < faces; face++) {
            const data = face === 0 ? first : await runBackgroundTask('inspect', target.name, String(face));
            if (!data || !data.ok) throw new Error((data && data.error) || (target.name + ' 第 ' + (face + 1) + ' 面解析失败'));
            reports.push('<div class="result"><b>' + esc(target.label + ' · ' + target.name + (faces > 1 ? ' · TTC 第 ' + (face + 1) + ' 面' : '')) + '</b><br>' + inspectHtml(data) + '</div>');
          }
        }
        S.inspectResult = reports.join('');
      } catch (e) {
        S.inspectResult = '<div class="result k-bad">' + esc(String(e.message || e)) + '</div>';
      }
      if ($('#inspectOut')) $('#inspectOut').innerHTML = S.inspectResult;
    };

    // 体积分析：后台任务，避免同步扫描阻塞界面。
    const rs = $('#rowSize');
    if (rs) rs.onclick = async () => {
      S.inspectResult = '<div class="result">正在统计字体库…</div>';
      if ($('#inspectOut')) $('#inspectOut').innerHTML = S.inspectResult;
      try {
        const r = await runBackgroundTask('size', '', '');
        S.inspectResult = r && r.ok
          ? '<div class="result">' + esc(r.text || '') + '</div>'
          : '<div class="result k-bad">' + esc((r && r.error) || '分析失败') + '</div>';
      } catch (e) {
        S.inspectResult = '<div class="result k-bad">' + esc(String(e.message || e)) + '</div>';
      }
      if ($('#inspectOut')) $('#inspectOut').innerHTML = S.inspectResult;
    };

    // TTC 拆包
    const rt = $('#rowTtcSplit');
    if (rt) rt.onclick = async () => {
      const name = S.selected || (S.status && S.status.current);
      if (!name) { toast('先选一个字体', true); return; }
      if (!/\.ttc$/i.test(name)) { toast('请选择 .ttc 文件', true); return; }
      busy(true, '拆包中…');
      try {
        const r = await omni('ttc-split', name);
        const files = (r.items || []).map((i) => i.file);
        $('#ttcOut').innerHTML = outHtml(r, files);
        bindImportButtons();
      } catch (e) { toast(String(e.message || e), true); }
      finally { busy(false); }
    };

    // TTC 打包
    const rp = $('#rowTtcPack');
    if (rp) rp.onclick = async () => {
      const ok = await ask('TTC 打包', '选择要合并的字体（至少 2 个）', {
        html: S.fonts.length < 2
          ? '<div class="card-sub">字体库不足 2 个</div>'
          : S.fonts.map((f, i) => `
              <label class="item" style="cursor:pointer">
                <input type="checkbox" value="${esc(f.name)}" style="width:18px;height:18px">
                <div class="item-body"><div class="item-name">${esc(f.name)}</div></div>
              </label>`).join(''),
        ok: '打包',
        collect: (body) => {
          const picked = [...body.querySelectorAll('input:checked')].map((i) => i.value);
          return picked.length >= 2 ? picked.join(',') : false;
        },
      });
      if (!ok) { if (ok === false) return; }
      busy(true, '打包中…');
      try {
        const r = await omni('ttc-pack', ok);
        $('#ttcOut').innerHTML = outHtml(r, r.file ? [r.file] : []);
        bindImportButtons();
      } catch (e) { toast(String(e.message || e), true); }
      finally { busy(false); }
    };

    // 字体瘦身
    const rslim = $('#rowSlim');
    if (rslim) rslim.onclick = async () => {
      const name = S.selected || (S.status && S.status.current);
      if (!name) { toast('先选一个字体', true); return; }
      const mode = await ask('字体瘦身', [
        '表级精简：移除对渲染无用的表（DSIG / hdmx / gasp / meta 等）。',
        '',
        '实测收益：普通字体约 0–1%，CJK 字体略高。',
        '真实的体积压缩需要按字符集删除字形（子集化），那需要 fonttools。',
        '',
        '选一个模式：',
      ].join('\n'), {
        html: '<div class="field"><label>模式</label>' +
              '<select class="input" id="slimMode">' +
              '<option value="safe">安全（只删无渲染影响的表）</option>' +
              '<option value="aggressive">激进（连 hinting 一起删，文字略粗糙）</option>' +
              '</select></div>',
        ok: '开始',
        collect: (body) => body.querySelector('#slimMode').value,
      });
      if (!mode) return;
      busy(true, '处理中…');
      try {
        const r = await omni('slim', name, mode);
        $('#slimOut').innerHTML = outHtml(r, r.file ? [r.file] : []);
        bindImportButtons();
      } catch (e) { toast(String(e.message || e), true); }
      finally { busy(false); }
    };

    // 字重调整
    const bw = $('#btnWeight');
    if (bw) bw.onclick = async () => {
      const name = S.selected || (S.status && S.status.current);
      if (!name) { toast('先选一个字体', true); return; }
      const w = await ask('调整字重', `为「${name}」设置 usWeightClass 默认值`, {
        html: `<div class="field"><label>字重（100–900）</label>
               <input class="input" id="wInput" type="number" min="100" max="900" step="50" value="400"></div>`,
        ok: '写入',
        collect: (body) => {
          const v = parseInt(body.querySelector('#wInput').value, 10);
          return v >= 100 && v <= 900 ? v : false;
        },
      });
      if (!w) return;
      busy(true, '写入中…');
      try {
        const r = await omni('set-weight', name, String(w));
        $('#weightOut').innerHTML = `<div class="result">${esc(r.text || r.error || '')}</div>`;
      } catch (e) { toast(String(e.message || e), true); }
      finally { busy(false); }
    };

    // 检查更新
    const bc = $('#btnCheckUpdate');
    if (bc) bc.onclick = async () => {
      busy(true, '检查更新…');
      try {
        const r = await omni('update-check');
        S.update = r;
        render();
        if (r.ok) toast(r.hasUpdate ? `发现 ${r.latest}` : '已是最新版本');
        else toast(r.error || '检查失败', true);
      } catch (e) { toast(String(e.message || e), true); }
      finally { busy(false); }
    };

    // 执行更新
    const bd = $('#btnDoUpdate');
    if (bd) bd.onclick = async () => {
      const ok = await ask('安装更新', `将下载 ${S.update && S.update.latest} 并覆盖模块文件。\n\n完成后重启生效。`, { ok: '下载安装' });
      if (!ok) return;
      busy(true, '下载中…');
      try {
        const r = await omni('update-install');
        toast(r.ok ? '更新完成，重启后生效' : (r.error || '更新失败'), !r.ok);
        $('#updateOut').innerHTML = `<div class="result">${esc(r.text || r.error || '')}</div>`;
      } catch (e) { toast(String(e.message || e), true); }
      finally { busy(false); }
    };

    // 替换范围切换
    document.querySelectorAll('[data-level]').forEach((el) => {
      el.onclick = async () => {
        const lv = el.dataset.level;
        if (lv === (S.status && S.status.level)) return;
        busy(true, '切换中…');
        try {
          const r = await omni('set-level', lv);
          if (!r.ok) throw new Error(r.error || '切换失败');
          toast('已切到 ' + lv);
          await refreshAll();
        } catch (e) { toast(String(e.message || e), true); }
        finally { busy(false); }
      };
    });

    // 覆盖范围说明
    const rc = $('#rowCoverage');
    if (rc) rc.onclick = async () => {
      try {
        const r = await omni('coverage');
        $('#coverageOut').innerHTML = `<div class="result" style="margin-top:12px">${esc(r.text || r.error || '')}</div>`;
      } catch (e) { toast(String(e.message || e), true); }
    };

    // 主题切换
    const thRow = $('#rowTheme');
    const thSw = $('#themeSwitch');
    const doToggle = () => setTheme(currentTheme() === 'dark' ? 'light' : 'dark');
    if (thRow) thRow.onclick = doToggle;
    if (thSw) thSw.onclick = (e) => { e.stopPropagation(); doToggle(); };

    // 一键诊断
    const bd2 = $('#btnDiag');
    if (bd2) bd2.onclick = async () => {
      busy(true, '收集中…');
      try {
        const r = await omni('diag');
        $('#diagOut').innerHTML = `<div class="result">${esc(r.text || r.error || '')}</div>`;
      } catch (e) { toast(String(e.message || e), true); }
      finally { busy(false); }
    };

    // 日志
    const bl = $('#btnLog');
    if (bl) bl.onclick = async () => {
      try {
        const r = await omni('log');
        $('#logOut').innerHTML = `<div class="result">${esc(r.text || '（空）')}</div>`;
      } catch (e) { toast(String(e.message || e), true); }
    };
    const bcl = $('#btnClearLog');
    if (bcl) bcl.onclick = async () => {
      try { await omni('log-clear'); $('#logOut').innerHTML = '<div class="result">已清空</div>'; }
      catch (e) { toast(String(e.message || e), true); }
    };
  }

  async function applyAs(mode, label) {
    if (!S.selected) return;
    const ok = await ask(label,
      `将「${S.selected}」用于${mode === 'cjk' ? '中文' : '英文'}槽位。\n\n` +
      '另一侧保持当前设置不变，重启后完全生效，继续？', { ok: '确定' });
    if (!ok) return;
    busy(true, '应用中…');
    try {
      const r = await omni('apply', S.selected, mode);
      if (!r.ok) throw new Error(r.error || '失败');
      if (r.broken > 0) {
        const go = await ask('需要重启',
          `有 ${r.broken} 个槽位需要重启后重建，否则可能显示异常。`, { ok: '现在重启' });
        if (go) sh('svc power reboot').catch(() => {});
      } else {
        toast(`${label}完成`);
        askReboot();
      }
      await refreshAll();
    } catch (e) { toast(String(e.message || e), true); }
    finally { busy(false); }
  }

  /* 产物输出 + 一键导入字体库 */
  function outHtml(r, names) {
    const box = r.ok ? (r.text || '') : (r.error || '失败');
    let imp = '';
    if (r.ok && names && names.length) {
      imp = '<div class="actions" style="margin-top:10px;flex-wrap:wrap">' +
        names.map((n) => `<button class="btn ghost sm" data-imp="${esc(n)}">导入 ${esc(n)}</button>`).join('') +
        '</div>';
    }
    return `<div class="result">${esc(box)}</div>${imp}`;
  }

  function bindImportButtons() {
    document.querySelectorAll('[data-imp]').forEach((el) => {
      el.onclick = async () => {
        busy(true, '导入中…');
        try {
          const r = await omni('import-out', el.dataset.imp);
          if (!r.ok) throw new Error(r.error || '导入失败');
          toast('已加入字体库');
          await refreshAll();
        } catch (e) { toast(String(e.message || e), true); }
        finally { busy(false); }
      };
    });
  }

  function inspectHtml(r) {
    const rows = [
      ['家族名', r.family], ['完整名', r.fullName], ['子家族', r.subFamily],
      ['版本', r.version], ['字重', r.weight],
      ['可变字体', r.variable ? '是' : '否'],
      ['字重能力', r.weightCap === 'variable' ? '多字重（可变轴）'
        : (r.weightCap === 'variable-no-wght' ? '可变（无 wght 轴）' : '单一字重（粗体由系统合成）')],
      ['变体轴', r.axes || '—'],
      ['字形数', r.glyphs], ['表', (r.tables || []).join(', ')],
      ['大小', fmtSize(r.size)],
    ].filter((x) => x[1] != null && x[1] !== '');
    return `<div class="result">${rows.map((x) => `<b>${esc(x[0])}</b>  ${esc(x[1])}`).join('<br>')}</div>`;
  }

  function askReboot() {
    ask('需要重启', '字体变更需要重启手机才能完全生效。\n\n现在重启？', { ok: '重启' })
      .then((v) => { if (v) sh('svc power reboot').catch(() => {}); });
  }

  /* ================= 数据加载 ================= */

  async function refreshFonts() {
    try {
      const r = await omni('status');
      S.status = r;
      S.fonts = r.fonts || (await omni('fonts')).list || [];
      if (!S.fonts.length) {
        const f = await omni('fonts');
        if (f.ok) S.fonts = f.list || [];
      }
      if (!S.selected || !S.fonts.some((f) => f.name === S.selected)) {
        S.selected = r.current || (S.fonts[0] && S.fonts[0].name) || '';
      }
    } catch (e) {
      S.status = { ok: false };
    }
    render();
  }

  async function refreshAll() {
    if (!isKsu()) {
      S.status = { ok: false, noBridge: true, error: '当前环境没有可用的 Root 执行桥接' };
      S.fonts = [];
      render();
      return;
    }
    if (!S.status) renderSkeleton();
    try {
      // 首页只读取轻量状态；槽位分析只在进入槽位页时启动。
      const st = await omni('status');
      if (!st || !st.ok) throw new Error((st && st.error) || '状态读取失败');
      S.status = st;
      S.fonts = st.fonts || [];
      if (!S.selected || !S.fonts.some((f) => f.name === S.selected)) {
        S.selected = st.current || st.cjk || st.latin || (S.fonts[0] && S.fonts[0].name) || '';
      }
      S.slotsLoaded = false;
      S.slotError = '';
    } catch (e) {
      S.status = { ok: false, error: String(e.message || e) };
    }
    render();
    if (S.tab === 'slots') ensureSlotsLoaded();
  }

  async function ensureSlotsLoaded(force) {
    if (S.slotsLoading || (S.slotsLoaded && !force)) return;
    S.slotsLoading = true;
    S.slotError = '';
    if (S.tab === 'slots') render();
    try {
      let r = await omni('slots-detail', force ? 'force' : '');
      for (let i = 0; r && r.loading && i < 240; i++) {
        await new Promise((resolve) => setTimeout(resolve, 700));
        r = await omni('slots-detail');
      }
      if (!r || r.loading) throw new Error('槽位分析超时，可稍后重新进入本页');
      if (!r.ok) throw new Error(r.error || '槽位分析失败');
      S.slots = r.slots || [];
      S.rom = r.rom || (S.status && S.status.rom) || '';
      S.skipped = r.skipped || 0;
      S.slotsLoaded = true;
    } catch (e) {
      S.slotError = String(e.message || e);
      S.slotsLoaded = false;
    } finally {
      S.slotsLoading = false;
      if (S.tab === 'slots') render();
    }
  }

  async function runBackgroundTask(command, argument, extra) {
    if (S.activeTask) throw new Error('已有字体分析任务正在运行');
    S.activeTask = 'starting';
    let started;
    try { started = await omni('task-start', command, argument || '', extra || ''); }
    catch (e) { S.activeTask = ''; throw e; }
    if (!started || !started.ok || !started.task) { S.activeTask = ''; throw new Error((started && started.error) || '后台任务启动失败'); }
    const id = started.task;
    S.activeTask = id;
    for (let i = 0; i < 180; i++) {
      await new Promise((resolve) => setTimeout(resolve, 700));
      const state = await omni('task-status', id);
      if (!state || !state.ok) throw new Error((state && state.error) || '读取任务状态失败');
      if (state.state === 'completed') { S.activeTask = ''; return state.result; }
      if (state.state === 'failed') { S.activeTask = ''; return state.result || { ok: false, error: '后台任务执行失败' }; }
      if (state.state === 'cancelled') { S.activeTask = ''; throw new Error('任务已取消'); }
      if ($('#inspectOut')) {
        $('#inspectOut').innerHTML = '<div class="result">后台处理中… <button class="btn ghost sm" id="btnCancelTask">取消任务</button></div>';
        const cancel = $('#btnCancelTask');
        if (cancel) cancel.onclick = async () => { await omni('task-cancel', id); toast('已发送取消请求'); };
      }
    }
    await omni('task-cancel', id);
    S.activeTask = '';
    throw new Error('后台任务超时，已请求停止');
  }

  /* ================= 启动 ================= */

  document.addEventListener('click', (e) => {
    const c = e.target.closest && e.target.closest('.chip[data-fk]');
    if (!c) return;
    const k = c.dataset.fk, v = c.dataset.fv || '';
    S.slotFilter = S.slotFilter || {};
    S.slotFilter[k] = (S.slotFilter[k] === v) ? '' : v;
    render();
  });

  function switchTab(tab) {
    S.tab = tab;
    document.querySelectorAll('.tab').forEach((t) => t.classList.toggle('active', t.dataset.tab === tab));
    $('#view').scrollTop = 0;
    render();
    if (tab === 'slots') ensureSlotsLoaded();
  }

  document.querySelectorAll('.tab').forEach((t) => {
    t.onclick = () => switchTab(t.dataset.tab);
  });
  $('#btnRefresh').onclick = () => { if (S.tab === 'slots') { S.slotsLoaded = false; ensureSlotsLoaded(true); } else refreshAll(); toast('已刷新'); };

  // APK 导入完成回调
  window.onFontImported = () => { refreshAll(); };

  document.addEventListener('DOMContentLoaded', () => { if (!S.status) refreshAll(); });
  if (document.readyState !== 'loading') { if (!S.status) refreshAll(); }
})();
