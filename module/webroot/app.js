/* OmniFont WebUI */
(() => {
  'use strict';

  const MOD = '/data/adb/modules/omnifont';
  const $ = (s) => document.querySelector(s);

  let state = { fonts: [], current: '', mounted: false };
  let selected = '';

  /* ---------- KernelSU 执行层 ---------- */
  function hasKsu() {
    return typeof window.ksu !== 'undefined' && typeof window.ksu.exec === 'function';
  }

  async function sh(cmd) {
    if (!hasKsu()) throw new Error('NO_KSU');
    const r = await window.ksu.exec(cmd);
    if (typeof r === 'string') return r;
    if (r && typeof r === 'object') {
      if (r.errno !== undefined && r.errno !== 0) {
        throw new Error((r.stderr || r.stdout || '执行失败').trim());
      }
      return r.stdout ?? '';
    }
    return '';
  }

  /* ---------- 工具 ---------- */
  function fmtSize(b) {
    if (!b || b < 1024) return (b || 0) + ' B';
    const u = ['KB', 'MB', 'GB'];
    let i = -1, n = b;
    do { n /= 1024; i++; } while (n >= 1024 && i < u.length - 1);
    return n.toFixed(n >= 10 ? 0 : 1) + ' ' + u[i];
  }

  let toastTimer;
  function toast(msg, isErr) {
    const t = $('#toast');
    t.textContent = msg;
    t.className = 'toast show' + (isErr ? ' err' : '');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => (t.className = 'toast'), 2600);
  }

  function confirmBox(title, text) {
    return new Promise((resolve) => {
      $('#mTitle').textContent = title;
      $('#mText').textContent = text;
      const m = $('#confirm');
      m.hidden = false;
      const done = (v) => {
        m.hidden = true;
        $('#mOk').onclick = null;
        $('#mCancel').onclick = null;
        resolve(v);
      };
      $('#mOk').onclick = () => done(true);
      $('#mCancel').onclick = () => done(false);
    });
  }

  /* ---------- 渲染 ---------- */
  function render() {
    const list = $('#fontList');
    const fonts = state.fonts || [];

    $('#count').textContent = fonts.length;
    $('#curFont').textContent = state.current || '未设置';
    $('#mountState').textContent = state.mounted
      ? '已挂载 · ' + (state.slots || 0) + ' 槽位'
      : '未挂载';

    const dot = $('#dot');
    dot.className = 'dot ' + (state.mounted ? 'on' : (state.current ? 'off' : ''));
    $('#statusText').textContent = state.mounted
      ? '字体已生效 · ' + (state.slots || 0) + ' 个槽位'
      : (state.autoDisabled
          ? '已因开机失败自动撤回'
          : (state.current ? '已选择，待重启生效' : '使用系统默认字体'));

    $('#empty').hidden = fonts.length > 0;
    list.innerHTML = '';

    if (!fonts.length) {
      $('#applyBtn').disabled = true;
      return;
    }

    fonts.forEach((f) => {
      const li = document.createElement('li');
      li.className = 'item' + (f.name === selected ? ' active' : '');
      li.dataset.name = f.name;
      li.innerHTML =
        '<div class="radio"></div>' +
        '<div class="item-body">' +
          '<div class="item-name"></div>' +
          '<div class="item-meta">' + fmtSize(f.size) + (f.active ? '<span class="badge">生效中</span>' : '') + '</div>' +
        '</div>';
      li.querySelector('.item-name').textContent = f.name;
      li.onclick = () => {
        selected = f.name;
        render();
      };
      list.appendChild(li);
    });

    $('#applyBtn').disabled = !selected || selected === state.current;
  }

  function skeleton() {
    $('#fontList').innerHTML = '<div class="skeleton"></div><div class="skeleton"></div><div class="skeleton"></div>';
  }

  /* ---------- 数据 ---------- */
  async function refresh() {
    if (!hasKsu()) {
      $('#statusText').textContent = '请在 KernelSU 管理器中打开本面板';
      $('#dot').className = 'dot off';
      $('#fontList').innerHTML = '';
      $('#empty').hidden = false;
      return;
    }
    skeleton();
    try {
      const out = await sh(`sh ${MOD}/bin/status.sh`);
      const data = JSON.parse(out.trim());
      if (!data.ok) throw new Error('状态读取失败');
      state = data;
      if (!selected || !data.fonts.some((f) => f.name === selected)) {
        selected = data.current || (data.fonts[0] && data.fonts[0].name) || '';
      }
      render();
    } catch (e) {
      toast(String(e.message || e), true);
      $('#statusText').textContent = '读取失败';
      $('#dot').className = 'dot off';
    }
  }

  /* ---------- 动作 ---------- */
  async function apply() {
    if (!selected) return;
    const ok = await confirmBox(
      '应用字体',
      `将「${selected}」设为全局字体，需要重启手机后完全生效。\n\n继续？`
    );
    if (!ok) return;

    const btn = $('#applyBtn');
    btn.disabled = true;
    btn.textContent = '应用中…';
    try {
      const out = await sh(`sh ${MOD}/bin/apply.sh '${selected.replace(/'/g, "'\\''")}'`);
      const r = JSON.parse(out.trim());
      if (!r.ok) throw new Error(r.error || '应用失败');
      state.current = selected;
      state.mounted = true;
      render();
      toast('已应用，重启后生效');
      $('#logLine').textContent = 'applied: ' + selected;
    } catch (e) {
      toast(String(e.message || e), true);
    } finally {
      btn.textContent = '应用并重启';
    }
  }

  async function restore() {
    const ok = await confirmBox(
      '还原系统字体',
      '将解除字体挂载并恢复系统默认字体，需要重启手机。\n\n继续？'
    );
    if (!ok) return;

    try {
      await sh(`sh ${MOD}/bin/restore.sh`);
      state.current = '';
      state.mounted = false;
      selected = (state.fonts[0] && state.fonts[0].name) || '';
      render();
      toast('已还原，重启后生效');
    } catch (e) {
      toast(String(e.message || e), true);
    }
  }

  /* ---------- 启动 ---------- */
  $('#refresh').onclick = refresh;
  $('#applyBtn').onclick = apply;
  $('#restoreBtn').onclick = restore;
  document.addEventListener('DOMContentLoaded', () => {
    refresh();
  });
  if (document.readyState !== 'loading') refresh();
})();
