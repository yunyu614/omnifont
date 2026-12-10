/* OmniFont v4 read-only multi-source ROM font profile aggregator. */
(function (root, factory) {
  const api = factory(typeof require === 'function' ? require('./rom-font-profile.js') : root.OmniFontRomFontProfile);
  if (typeof module === 'object' && module.exports) module.exports = api;
  if (root) root.OmniFontRomProfileAggregator = api;
})(typeof globalThis !== 'undefined' ? globalThis : this, function (parser) {
  'use strict';
  const FONT_ROOTS = ['/system/fonts','/system_ext/fonts','/product/fonts','/vendor/fonts','/odm/fonts'];
  function fail(code, message) { const e = new Error(message); e.code = code; throw e; }
  function safeBaseName(name) {
    if (typeof name !== 'string' || !name || name.indexOf('\0') !== -1 ||
        name === '.' || name === '..' || name[0] === '/' ||
        name.indexOf('/') !== -1 || name.indexOf('\\') !== -1 ||
        name.split(/[\\/]/).some(x => x === '..')) return null;
    return name;
  }
  function inspectFontFile(file, inventory, roots) {
    const base = safeBaseName(file);
    if (!base) return { file, status: 'rejected-unsafe-path', candidates: [] };
    const allowed = (roots || FONT_ROOTS).filter(x => FONT_ROOTS.includes(x));
    const candidates = [];
    (inventory || []).forEach(item => {
      if (!item || typeof item.path !== 'string') return;
      const slash = item.path.lastIndexOf('/');
      const dir = item.path.slice(0, slash), name = item.path.slice(slash + 1);
      if (name === base && allowed.includes(dir)) {
        const isSymlink = item.isSymlink === true || item.is_symlink === true;
        const size = Number.isFinite(item.size) ? item.size :
          Number.isFinite(item.size_bytes) ? item.size_bytes : null;
        candidates.push({
        path: item.path, exists: item.exists !== false, symlink: isSymlink,
        size,
        sha256: typeof item.sha256 === 'string' ? item.sha256 : null,
        status: item.exists === false ? 'missing' : isSymlink ? 'symlink' : 'present'
      });
      }
    });
    if (!candidates.length) return { file, status: 'not-in-inventory', candidates: [] };
    return { file, status: candidates.length > 1 ? 'multiple-candidates' : candidates[0].status, candidates };
  }
  function aggregate(sources, inventory, options) {
    if (!Array.isArray(sources) || !sources.length) fail('PROFILE_SOURCES', 'At least one configuration source is required');
    const parsed = sources.map(source => {
      if (!source || typeof source.path !== 'string' || typeof source.xml !== 'string') fail('PROFILE_SOURCE', 'Each source requires path and XML text');
      const result = parser.parse(source.xml, source.path);
      const report = result.report;
      report.sha256 = typeof source.sha256 === 'string' ? source.sha256 : null;
      report.families.forEach(f => {
        f.customizationType = source.customizationType || null;
        f.fonts.forEach(font => { font.inventory = inspectFontFile(font.file, inventory, options && options.fontRoots); });
      });
      if (source.path.indexOf('customization') !== -1 || source.customizationType) {
        report.warnings.push('OEM_CUSTOMIZATION_SEMANTICS_UNRESOLVED');
      }
      return report;
    });
    const familyMap = Object.create(null), aliasMap = Object.create(null), fileMap = Object.create(null);
    parsed.forEach(report => {
      report.families.forEach(f => {
        if (!f.name) return;
        (familyMap[f.name] || (familyMap[f.name] = [])).push({ source: report.source, sha256: report.sha256, family: f });
        f.fonts.forEach(font => {
          const key = font.file;
          (fileMap[key] || (fileMap[key] = [])).push({ source: report.source, inventory: font.inventory });
        });
      });
      report.aliases.forEach(a => {
        if (!a.name) return;
        (aliasMap[a.name] || (aliasMap[a.name] = [])).push({ source: report.source, sha256: report.sha256, alias: a });
      });
    });
    const duplicateFamilies = Object.keys(familyMap).filter(k => familyMap[k].length > 1).map(name => ({ name, definitions: familyMap[name] }));
    const aliasConflicts = Object.keys(aliasMap).filter(k => new Set(aliasMap[k].map(x => x.alias.to + ':' + x.alias.weight)).size > 1).map(name => ({ name, definitions: aliasMap[name] }));
    const fontCandidates = Object.keys(fileMap).map(file => ({ file, references: fileMap[file] })).filter(x => {
      const all = x.references.flatMap(r => r.inventory.candidates || []);
      return all.length > 1 || x.references.some(r => r.inventory.status !== 'present');
    });
    return {
      ok: true, format: 'android-font-profile-aggregate', readOnly: true,
      sourceCount: parsed.length, reports: parsed,
      conflicts: { duplicateFamilies, aliasConflicts, fontCandidates },
      summary: {
        familyDefinitions: parsed.reduce((n, r) => n + r.familyCount, 0),
        aliasDefinitions: parsed.reduce((n, r) => n + r.aliasCount, 0),
        duplicateFamilyNames: duplicateFamilies.length,
        aliasConflictNames: aliasConflicts.length,
        fontFilesNeedingReview: fontCandidates.length
      },
      limitations: ['Inventory is caller-supplied and is not independently verified by this JavaScript module', 'Only basename font references are resolved; subdirectories and traversal paths are rejected', 'Multiple partition matches are reported without choosing a precedence', 'OEM customization and Android inheritance semantics are not interpreted', 'No configuration or font file is modified']
    };
  }
  return { aggregate, inspectFontFile, safeBaseName, version: '0.1.0' };
});
