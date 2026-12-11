/* Read-only correlation of Xiaomi runtime evidence. Never produces an apply plan. */
(function (root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  if (root) root.OmniFontXiaomiTargetPreview = api;
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';
  const pathPattern = /^\/(?:system|system_ext|product|vendor|odm|mi_ext)\/fonts\/[\w.+-]+\.(?:ttf|otf|ttc|otc)$/i;
  const digest = s => typeof s === 'string' && /^[a-f0-9]{64}$/.test(s);
  function entries(text, namedChain) {
    const result = [];
    if (typeof text !== 'string' || text.length > 1048576) return null;
    let family = null, ordinal = -1;
    for (const raw of text.split(/\r?\n/)) {
      const line = raw.trim();
      if (!line) continue;
      if (namedChain && /^Family:(?: |$)/.test(line)) {
        const info = /^Family:(?: langTag = (\S*))?(?: variant = \S+)?$/.exec(line);
        if (!info) return null;
        family = { ordinal: ++ordinal, locale: info[1] || null };
        continue;
      }
      if (!namedChain) {
        const named = /^Named Family \(([^)]+)\)$/.exec(line);
        const fallback = /^Fallback Family \[\d+\]: lang="([^"]*)"(?:,.*)?$/.exec(line);
        if (named || fallback) {
          family = { ordinal: ++ordinal, ...(named ? { name: named[1] } : { locale: fallback[1] }) };
          continue;
        }
        if (/^(?:Named Family List|Dump (?:Fallback Families|Family Aliases))$/.test(line)) { family = null; continue; }
      }
      // Field delimiters use explicit keys: variation axes may contain commas.
      const row = /^(?:style = )?FontStyle\s*\{\s*weight\s*=\s*(\d+)\s*,\s*slant\s*=\s*([01])\s*\}, path = ([^,]+)(?:, index = (\d+))?(?:, axes = (.*?))?(?:, fallback = ([^,]+))?(?:, rev=.*)?$/.exec(line);
      if (!row) {
        if (namedChain || /path\s*=/.test(line)) return null;
        continue;
      }
      if (!family || result.length >= 10000) return null;
      const weight = Number(row[1]), face = Number(row[4] || 0);
      if (weight < 1 || weight > 1000 || !Number.isSafeInteger(face) || face > 65535) return null;
      result.push({ path: row[3].trim(), face, weight, slant: Number(row[2]), axes: row[5] || null, fallbackFor: row[6] || null, family });
    }
    return result.length ? result : null;
  }
  function analyze(snapshot, visibility) {
    const out = { schema: 'omnifont.xiaomi-target-preview.v1', readOnly: true, writable: false, candidates: [], blockers: ['target-build-and-provider-not-certified', 'application-glyph-selection-not-verified', 'candidate-font-compatibility-not-verified'] };
    const text = label => {
      const matches = snapshot && Array.isArray(snapshot.probes) ? snapshot.probes.filter(p => p && p.probe === label) : [];
      return matches.length === 1 && matches[0].status === 'observed' ? matches[0].text : null;
    };
    const chain = entries(text('named-fallback-chain'), true), config = entries(text('service-config'), false);
    if (!chain) out.blockers.push('named-fallback-chain-unavailable-or-unrecognized');
    if (!config) out.blockers.push('service-config-unavailable-or-unrecognized');
    const files = visibility && [visibility.font_files, visibility.partition_font_files].flatMap(xs => Array.isArray(xs) ? xs : []);
    const byPath = new Map();
    for (const file of files || []) {
      if (!file || !pathPattern.test(file.device_path || '')) continue;
      if (!byPath.has(file.device_path)) byPath.set(file.device_path, []);
      byPath.get(file.device_path).push(file);
    }
    const context = snapshot && snapshot.observation_context;
    const sameContext = typeof context === 'string' && /^[a-f0-9-]{36}:\d+:\d+:\d+$/.test(context) &&
      visibility && visibility.observation_context === context;
    if (!sameContext) out.blockers.push('boot-or-system-server-context-not-matched');
    const selected = (chain || []).filter(font => (font.family.locale || '').toLowerCase().split(',').some(tag => /^zh-hans(?:-(?:[a-z]{2}|\d{3}))?$/.test(tag.trim())));
    if (!selected.length) out.blockers.push('no-explicit-zh-hans-in-named-chain');
    for (const target of selected) {
      const rows = byPath.get(target.path) || [];
      const evidence = sameContext && rows.length === 1 && rows[0].server_visible === true && digest(rows[0].server_sha256) ? rows[0] : null;
      const references = (config || []).filter(row => row.path === target.path);
      const blockers = [];
      if (!pathPattern.test(target.path)) blockers.push('not-a-candidate-partition-font-path');
      if (!evidence) blockers.push('no-unique-readable-exact-path');
      else if (evidence.symlink_target || evidence.canonical_device_path !== target.path) blockers.push('canonical-alias-ownership-not-established');
      if (!references.some(row => row.face === target.face)) blockers.push('exact-path-and-face-not-in-service-config');
      if (new Set(references.map(row => row.face)).size > 1) blockers.push('shared-multi-face-file');
      out.candidates.push({ ...target, serverSha256: evidence ? evidence.server_sha256 : null, serviceReferences: references, blockers });
    }
    return out;
  }
  return { analyze };
});
