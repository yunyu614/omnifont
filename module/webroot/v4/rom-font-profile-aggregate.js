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
  function resolveFontRoots(sourcePath, rootKind, options) {
    if (options && Array.isArray(options.fontRoots)) {
      const roots = options.fontRoots.filter(path => FONT_ROOTS.includes(path));
      return { roots, basis: 'caller-supplied', confidence: 'explicit' };
    }
    if (typeof sourcePath === 'string') {
      const canonical = {
        '/system/etc/fonts.xml': '/system/fonts',
        '/system/etc/system_fonts.xml': '/system/fonts',
        '/system/etc/fallback_fonts.xml': '/system/fonts',
        '/product/etc/fonts_customization.xml': '/product/fonts'
      };
      if (canonical[sourcePath]) {
        return { roots: [canonical[sourcePath]], basis: 'canonical-aosp-config-path', confidence: 'high' };
      }
      const match = /^\/(system|system_ext|product|vendor|odm)\/etc\//.exec(sourcePath);
      if (match) return {
        roots: ['/' + match[1] + '/fonts'],
        basis: rootKind === 'fonts-modification' ? 'partition-path-inference-for-customization' : 'partition-path-inference',
        confidence: 'medium'
      };
    }
    return { roots: FONT_ROOTS.slice(), basis: 'all-known-font-partitions-fallback', confidence: 'low' };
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
      if (name !== base || !allowed.includes(dir)) return;
      const isSymlink = item.isSymlink === true || item.is_symlink === true;
      const existenceKnown = typeof item.exists === 'boolean';
      const exists = existenceKnown ? item.exists : null;
      const size = Number.isFinite(item.size) ? item.size :
        Number.isFinite(item.size_bytes) ? item.size_bytes : null;
      let status = 'existence-unverified';
      if (exists === false) status = isSymlink ? 'dangling-symlink' : 'missing';
      else if (exists === true) status = isSymlink ? 'symlink-target-present' : 'present';
      candidates.push({
        path: item.path, exists, existenceKnown, symlink: isSymlink, size,
        sha256: typeof item.sha256 === 'string' ? item.sha256 : null,
        resolvedPath: typeof item.resolved_path === 'string' && item.resolved_path.startsWith('/') ? item.resolved_path : null,
        status
      });
    });
    if (!candidates.length) return { file, status: 'not-in-inventory', candidates: [] };
    const status = candidates.length > 1 ? 'multiple-candidates' : candidates[0].status;
    return { file, status, candidates };
  }
  function aggregate(sources, inventory, options) {
    if (!Array.isArray(sources) || !sources.length) fail('PROFILE_SOURCES', 'At least one configuration source is required');
    const parsed = sources.map(source => {
      if (!source || typeof source.path !== 'string' || typeof source.xml !== 'string') fail('PROFILE_SOURCE', 'Each source requires path and XML text');
      const result = parser.parse(source.xml, source.path);
      const report = result.report;
      report.sha256 = typeof source.sha256 === 'string' ? source.sha256 : null;
      const fontRootResolution = resolveFontRoots(source.path, report.rootKind, options);
      report.fontRootResolution = fontRootResolution;
      report.families.forEach(f => {
        f.fonts.forEach(font => { font.inventory = inspectFontFile(font.file, inventory, fontRootResolution.roots); });
      });
      if ((source.path.indexOf('customization') !== -1 || source.customizationType) && report.rootKind !== 'fonts-modification') {
        report.warnings.push('CUSTOMIZATION_SOURCE_ROOT_MISMATCH_OR_UNSUPPORTED');
      }
      return report;
    });
    const baseFamilies = parsed.filter(report => report.rootKind === 'familyset')
      .flatMap(report => report.families.filter(family => family.name).map(family => ({ source: report.source, family })));
    const customizationReports = parsed.filter(report => report.rootKind === 'fonts-modification');
    const oemNamedFamilies = customizationReports.flatMap(report =>
      report.families.filter(family => family.customizationType === 'new-named-family' && family.name)
        .map(family => ({ source: report.source, family })));
    const oemNames = new Set(oemNamedFamilies.map(entry => entry.family.name));
    const baseNames = new Set(baseFamilies.map(entry => entry.family.name));
    const customizationMergePlan = {
      status: 'candidate-only',
      baseFamilyDefinitions: baseFamilies.length,
      oemNamedFamilyDefinitions: oemNamedFamilies.length,
      baseFamiliesPotentiallyOverridden: baseFamilies.filter(entry => oemNames.has(entry.family.name)),
      oemNamedFamiliesPotentiallyAdded: oemNamedFamilies.filter(entry => !baseNames.has(entry.family.name)),
      oemAliases: customizationReports.flatMap(report => report.aliases.map(alias => ({ source: report.source, alias }))),
      localeFallbackOperations: customizationReports.flatMap(report =>
        report.customizationOperations.filter(entry => entry.customizationType === 'new-locale-family')
          .map(entry => ({ source: report.source, operation: entry }))),
      mergeApplied: false,
      runtimeTypefaceSelection: 'not-established'
    };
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
    const fontReferenceAudit = Object.keys(fileMap).map(file => {
      const references = fileMap[file];
      const sourceAudits = references.map(reference => ({
        source: reference.source,
        status: reference.inventory.status,
        candidates: reference.inventory.candidates || [],
        candidatePaths: (reference.inventory.candidates || []).map(candidate => candidate.path)
      }));
      const candidateMap = new Map();
      sourceAudits.forEach(sourceAudit => sourceAudit.candidates.forEach(candidate => {
        if (!candidateMap.has(candidate.path)) candidateMap.set(candidate.path, candidate);
      }));
      const candidates = Array.from(candidateMap.values());
      const statuses = sourceAudits.map(sourceAudit => sourceAudit.status);
      const ambiguousWithinSource = statuses.includes('multiple-candidates');
      const needsReview = ambiguousWithinSource || statuses.some(status =>
        !['present', 'symlink-target-present'].includes(status));
      let status;
      if (ambiguousWithinSource) status = 'multiple-candidates';
      else if (statuses.includes('dangling-symlink')) status = 'dangling-symlink';
      else if (statuses.includes('missing')) status = 'missing';
      else if (statuses.includes('existence-unverified')) status = 'existence-unverified';
      else if (statuses.includes('not-in-inventory')) status = 'not-in-inventory';
      else if (candidates.length > 1) status = 'present-in-multiple-source-roots';
      else if (candidates.length === 1) status = candidates[0].status;
      else status = 'not-in-inventory';
      return {
        file, referenceCount: references.length,
        sources: Array.from(new Set(references.map(reference => reference.source))),
        sourceAudits, status,
        candidatePaths: candidates.map(candidate => candidate.path),
        candidates, needsReview
      };
    });
    const fontCandidates = fontReferenceAudit.filter(x => x.needsReview);
    const fontStatusCounts = fontReferenceAudit.reduce((counts, x) => {
      counts[x.status] = (counts[x.status] || 0) + 1;
      return counts;
    }, Object.create(null));
    return {
      ok: true, format: 'android-font-profile-aggregate', readOnly: true,
      sourceCount: parsed.length, reports: parsed,
      conflicts: { duplicateFamilies, aliasConflicts, fontCandidates },
      fontReferenceAudit,
      customizationMergePlan,
      summary: {
        familyDefinitions: parsed.reduce((n, r) => n + r.familyCount, 0),
        aliasDefinitions: parsed.reduce((n, r) => n + r.aliasCount, 0),
        duplicateFamilyNames: duplicateFamilies.length,
        aliasConflictNames: aliasConflicts.length,
        fontFilesNeedingReview: fontCandidates.length,
        fontReferenceStatusCounts: fontStatusCounts
      },
      limitations: ['Inventory is caller-supplied and is not independently verified by this JavaScript module', 'Only basename font references are resolved; subdirectories and traversal paths are rejected', 'Multiple partition matches are reported without choosing a precedence', 'OEM merge behavior is reported as a candidate plan only; locale operations are not applied', 'No configuration or font file is modified']
    };
  }
  return { aggregate, inspectFontFile, safeBaseName, resolveFontRoots, version: '0.2.0' };
});
