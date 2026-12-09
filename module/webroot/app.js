/* OmniFont WebUI — APK 与 KernelSU 共用 */
(() => {
  'use strict';

  const $ = (s, r) => (r || document).querySelector(s);
  const MOD = '/data/adb/modules/omnifont';
  const OMNI = `${MOD}/bin/omni.sh`;

  /* ================= 桥接层 ================= */

  const isKsu = () => typeof window.ksu !== 'undefined' && typeof window.ksu.exec === 'function';

  async function sh(cmd) {
    if (isKsu()) {
      const r = await window.ksu.exec(cmd);
      if (typeof r === 'string') return r;
      if (r && typeof r === 'object') {
        if (r.errno !== undefined && r.errno !== 0) {
          throw new Error((r.stderr || r.stdout || '执行失败').trim());
        }
        return r.stdout || '';
      }
      return '';
    }
    throw new Error('NO_BRIDGE');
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

    if (!st.ok) {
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

    const rows = fonts.map((f) => `
      <li class="item${f.name === S.selected ? ' active' : ''}" data-font="${esc(f.name)}">
        <div class="radio"></div>
        <div class="item-body">
          <div class="item-name">${esc(f.name)}</div>
          <div class="item-preview" style="font-family:'${esc(cssFamily(f.name))}'">永 Aa 字体预览 Abc 123</div>
          <div class="item-meta">
            <span>${fmtSize(f.size)}</span>
            ${f.active ? '<span class="pill ok">生效中</span>' : ''}
          </div>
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
          <div class="metric"><span>挂载方式</span><b>${st.metamodule ? esc(st.metamoduleName || '元模块') : '原生'}</b></div>
        </div>
      </div>

      <div class="card">
        <div class="card-head">
          <div>
            <div class="card-title">字体列表</div>
            <div class="card-sub">点选后按「应用」，重启生效</div>
          </div>
          <span class="pill">${fonts.length}</span>
        </div>
        ${fonts.length ? `<ul class="list">${rows}</ul>` : `
          <div class="empty">
            <div class="ico">🔤</div>
            <p>字体目录为空</p>
            <p class="hint">点下方「导入字体」添加<br>.ttf / .otf / .ttc</p>
          </div>`}
      </div>

      <div class="actions">
        <button class="btn ghost" id="btnImport">导入字体</button>
        <button class="btn primary" id="btnApply" ${!S.selected || S.selected === st.current ? 'disabled' : ''}>应用并重启</button>
      </div>
      <div class="actions">
        <button class="btn danger" id="btnRestore">还原系统字体</button>
      </div>
    </div>`;
  }

  /* 模块内字体文件无法在 WebView 里安全引用，预览统一用系统字体 */
  function cssFamily() {
    return 'inherit';
  }

  /* ================= 页面：工具 ================= */

  function pageTools() {
    const st = S.status || {};
    return `
    <div class="page">

      <div class="card">
        <div class="card-head">
          <div>
            <div class="card-title">槽位扫描</div>
            <div class="card-sub">${esc(S.rom || '')}</div>
          </div>
          <span class="pill">${S.slots.length}</span>
        </div>
        <div id="slotList">
          ${S.slots.length ? S.slots.map((s) => `
            <div class="item" style="cursor:default">
              <div class="item-body">
                <div class="item-name">${esc(s.name)}</div>
                <div class="item-meta">
                  <span class="pill ${s.level === 'core' ? 'ok' : ''}">${s.level}</span>
                  ${s.symlink ? '<span class="pill">软链</span>' : ''}
                </div>
              </div>
            </div>`).join('') : '<div class="card-sub">点下方按钮扫描</div>'}
          ${S.skipped ? `<div class="card-sub" style="margin-top:10px">已跳过 ${S.skipped} 个 emoji / 小语种 / 装饰字体</div>` : ''}
        </div>
        <div class="actions">
          <button class="btn ghost sm" id="btnSlots">重新扫描</button>
        </div>
      </div>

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
        <div id="inspectOut"></div>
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
            <div class="card-title">FontBridge</div>
            <div class="card-sub">LSPosed 应用内字体注入</div>
          </div>
          <span class="pill ${st.hook ? 'ok' : ''}">${st.hook ? '已安装' : '未安装'}</span>
        </div>
        <div class="rows" style="margin:0 -16px">
          <div class="row" id="rowHook">
            <div class="row-ico">🪝</div>
            <div class="row-body">
              <div class="row-title">Hook 状态</div>
              <div class="row-desc">检测 LSPosed 是否加载了 OmniFont Hook</div>
            </div>
            <span class="row-arrow">›</span>
          </div>
        </div>
        <div id="hookOut"></div>
      </div>

      <div class="card">
        <div class="card-head">
          <div>
            <div class="card-title">运行环境</div>
            <div class="card-sub">自动识别，无需配置</div>
          </div>
        </div>
        <div class="result" style="font-family:inherit">
          <b>ROM</b> ${esc(st.rom || '—')}<br>
          <b>管理器</b> ${esc(st.manager || '—')}<br>
          <b>挂载方式</b> ${st.metamodule ? esc(st.metamoduleName || '元模块接管') : '管理器原生 magic mount'}<br>
          <b>SDK</b> ${esc(String(st.sdk || '—'))}
        </div>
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

  const PAGES = { fonts: pageFonts, tools: pageTools, settings: pageSettings };

  function render() {
    const view = $('#view');
    const scrollTop = view.scrollTop;
    view.innerHTML = (PAGES[S.tab] || pageFonts)();
    view.scrollTop = scrollTop;
    bind();

  }


  /* ================= 事件绑定 ================= */

  function bind() {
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

    // 导入
    const bi = $('#btnImport');
    if (bi) bi.onclick = () => {
      ask('导入字体',
        '把字体文件放进下面这个目录即可：\n\n/data/adb/modules/omnifont/fonts/\n\n' +
        '· 用 MT 管理器 / 文件管理器复制\n' +
        '· 命令行 cp 进去\n' +
        '· adb push 进去\n\n' +
        '放好后点右上角刷新。支持 .ttf / .otf / .ttc。',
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
        toast('已应用，重启后生效');
        await refreshFonts();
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

    // 槽位扫描
    const bs = $('#btnSlots');
    if (bs) bs.onclick = async () => {
      busy(true, '扫描中…');
      try {
        const r = await omni('slots');
        S.slots = r.slots || [];
        S.rom = r.rom || '';
        S.skipped = r.skipped || 0;
        render();
        toast(`扫描到 ${S.slots.length} 个槽位`);
      } catch (e) { toast(String(e.message || e), true); }
      finally { busy(false); }
    };

    // 体检
    const ri = $('#rowInspect');
    if (ri) ri.onclick = async () => {
      const name = S.selected || (S.status && S.status.current);
      if (!name) { toast('先选一个字体', true); return; }
      busy(true, '解析字体表…');
      try {
        const r = await omni('inspect', name);
        $('#inspectOut').innerHTML = r.ok ? inspectHtml(r) : `<div class="result k-bad">${esc(r.error)}</div>`;
      } catch (e) { toast(String(e.message || e), true); }
      finally { busy(false); }
    };

    // 体积
    const rs = $('#rowSize');
    if (rs) rs.onclick = async () => {
      busy(true, '统计中…');
      try {
        const r = await omni('size');
        $('#inspectOut').innerHTML = `<div class="result">${esc(r.text || r.error || '')}</div>`;
      } catch (e) { toast(String(e.message || e), true); }
      finally { busy(false); }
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
        $('#ttcOut').innerHTML = `<div class="result">${esc(r.text || r.error || '')}</div>`;
        await refreshFonts();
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
        $('#ttcOut').innerHTML = `<div class="result">${esc(r.text || r.error || '')}</div>`;
        await refreshFonts();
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

    // Hook 状态
    const rh = $('#rowHook');
    if (rh) rh.onclick = async () => {
      busy(true, '检测中…');
      try {
        const r = await omni('hook-status');
        $('#hookOut').innerHTML = `<div class="result">${esc(r.text || r.error || '')}</div>`;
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

  function inspectHtml(r) {
    const rows = [
      ['家族名', r.family], ['完整名', r.fullName], ['子家族', r.subFamily],
      ['版本', r.version], ['字重', r.weight], ['是否可变', r.variable ? '是' : '否'],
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
      S.status = { ok: false };
      S.fonts = [];
      render();
      return;
    }
    try {
      const st = await omni('status');
      S.status = st;
      S.fonts = st.fonts || [];
      const sl = await omni('slots');
      S.slots = sl.slots || [];
      S.rom = sl.rom || st.rom || '';
      S.skipped = sl.skipped || 0;
      if (!S.selected || !S.fonts.some((f) => f.name === S.selected)) {
        S.selected = st.current || (S.fonts[0] && S.fonts[0].name) || '';
      }
    } catch (e) {
      S.status = { ok: false, error: String(e.message || e) };
    }
    render();
  }

  /* ================= 启动 ================= */

  function switchTab(tab) {
    S.tab = tab;
    document.querySelectorAll('.tab').forEach((t) => t.classList.toggle('active', t.dataset.tab === tab));
    $('#view').scrollTop = 0;
    render();
  }

  document.querySelectorAll('.tab').forEach((t) => {
    t.onclick = () => switchTab(t.dataset.tab);
  });
  $('#btnRefresh').onclick = () => { refreshAll(); toast('已刷新'); };

  // APK 导入完成回调
  window.onFontImported = () => { refreshAll(); };

  document.addEventListener('DOMContentLoaded', () => { if (!S.status) refreshAll(); });
  if (document.readyState !== 'loading') { if (!S.status) refreshAll(); }
})();
