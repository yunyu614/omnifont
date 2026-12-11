/* Correlate parsed ROM family declarations with FontManagerService family entries.
 * This is configuration-level evidence only; it cannot observe an app Typeface.
 */
(function (root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  if (root) root.OmniFontRuntimeFamilyResolution = api;
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';
  function base(path) {
    if (typeof path !== 'string' || !path.length) return null;
    if (path.startsWith('/')) return path.slice(path.lastIndexOf('/') + 1);
    if (path === '.' || path === '..' || path.includes('/') || path.includes('\\')) return null;
    return path;
  }
  function normalizeLocale(value) {
    return typeof value === 'string' ? value.trim().replace(/_/g, '-').toLowerCase() : '';
  }
  function localeTags(value) {
    return [...new Set(normalizeLocale(value).split(',').map(tag => tag.trim())
      .filter(tag => /^[a-z]{2,8}(?:-[a-z0-9]{1,8})*$/.test(tag)))];
  }
  // Accept an exact token or a documented diagnostic hint: the runtime tag
  // adds only a region to an explicit language/script (zh-Hans -> zh-Hans-CN).
  // Never infer a script from bare languages, regions, variants or extensions.
  function localeCorrelation(configured, runtimeTags) {
    const tags = localeTags(configured);
    if (runtimeTags.some(tag => tags.includes(tag))) return 'exact-locale-tag';
    if (runtimeTags.some(tag => {
      const expanded = /^([a-z]{2,8}-[a-z]{4})-(?:[a-z]{2}|\d{3})$/.exec(tag);
      return expanded && tags.includes(expanded[1]);
    })) return 'runtime-region-added-to-configured-script';
    return null;
  }
  function analyze(reports, runtimeObservation) {
    const staticFamilies = [];
    (Array.isArray(reports) ? reports : []).forEach(report => {
      (report && Array.isArray(report.families) ? report.families : []).forEach(family => {
        staticFamilies.push({
          provenance: {
            source: report.source || 'unknown',
            sha256: report.sha256 || null,
            rootKind: report.rootKind || 'unknown',
            sourcePath: family.sourcePath || null,
            documentOrder: Number.isInteger(family.documentOrder) ? family.documentOrder : null,
            familyName: family.name || null,
            familyLocale: family.lang || null,
            variant: family.variant || null,
            customizationType: family.customizationType || null,
            operation: family.operation || null
          },
          fonts: (family.fonts || []).map(font => ({
            file: font.file,
            weight: Number.isFinite(font.weight) ? font.weight : null,
            style: font.style || null,
            ttcIndex: Number.isInteger(font.index) ? font.index : 0,
            postScriptName: font.postScriptName || null,
            fallbackFor: font.fallbackFor || null,
            axes: Array.isArray(font.axes) ? font.axes.map(axis => ({ ...axis })) : [],
            supportedAxes: font.supportedAxes || null
          }))
        });
      });
    });
    const runtimeEntries = runtimeObservation && Array.isArray(runtimeObservation.fontEntries)
      ? runtimeObservation.fontEntries : [];
    const runtimeGroups = new Map();
    runtimeEntries.forEach(entry => {
      const family = entry.family || { kind: 'unknown', name: null, locale: null };
      const key = family.kind === 'named' ? 'named:' + (family.name || '') :
        family.kind === 'fallback' ? 'fallback:' + localeTags(family.locale).sort().join(',') :
          'unknown:' + String(entry.path);
      if (!runtimeGroups.has(key)) runtimeGroups.set(key, { family, entries: [] });
      runtimeGroups.get(key).entries.push(entry);
    });
    const families = Array.from(runtimeGroups.values()).map(group => {
      const family = group.family || {};
      const isNamed = family.kind === 'named' && typeof family.name === 'string' && family.name.length > 0;
      const runtimeTags = localeTags(family.locale);
      const isFallback = family.kind === 'fallback' && runtimeTags.length > 0;
      const matchedDefinitions = staticFamilies.flatMap(definition => {
        const { familyName, familyLocale } = definition.provenance;
        const correlation = isNamed && familyName === family.name ? 'exact-family-name' :
          isFallback && !familyName ? localeCorrelation(familyLocale, runtimeTags) : null;
        return correlation ? [{ ...definition, provenance: { ...definition.provenance, correlation } }] : [];
      });
      const staticFonts = matchedDefinitions.flatMap(definition => definition.fonts.map(font =>
        ({ ...definition.provenance, ...font })));
      const fontsByBasename = new Map();
      staticFonts.forEach(font => {
        const name = base(font.file);
        if (!name) return;
        if (!fontsByBasename.has(name)) fontsByBasename.set(name, []);
        fontsByBasename.get(name).push(font);
      });
      const entries = group.entries.map(entry => {
        const names = new Set([base(entry.path), base(entry.originalFile)].filter(Boolean));
        const ttcIndex = Number.isInteger(entry.ttcIndex) ? entry.ttcIndex : 0;
        const matches = [...names].flatMap(name => (fontsByBasename.get(name) || [])
          .filter(font => font.ttcIndex === ttcIndex));
        return {
          path: entry.path,
          originalFile: entry.originalFile || null,
          updated: entry.updated === true,
          weight: Number.isFinite(entry.weight) ? entry.weight : null,
          slant: Number.isFinite(entry.slant) ? entry.slant : null,
          ttcIndex,
          axes: typeof entry.axes === 'string' ? entry.axes : null,
          fallback: entry.fallback || null,
          staticReferenceMatches: matches,
          matchStatus: matches.length ? 'runtime-font-basename-matches-static-family-reference' :
            matchedDefinitions.length ? 'runtime-font-not-matched-in-static-family' : 'no-matching-static-family-definition'
        };
      });
      let status;
      if (!isNamed && !isFallback) status = 'runtime-family-kind-unrecognized';
      else if (!matchedDefinitions.length) status = 'runtime-family-not-found-in-static-config';
      else if (matchedDefinitions.length > 1) status = 'ambiguous-static-family-definitions';
      else if (entries.some(entry => entry.staticReferenceMatches.length)) status = 'static-family-and-runtime-font-correlated';
      else status = 'static-family-observed-runtime-font-differs';
      return {
        kind: family.kind || 'unknown',
        name: family.name || null,
        locale: family.locale || null,
        staticDefinitionCount: matchedDefinitions.length,
        staticDefinitions: matchedDefinitions.map(definition => ({
          ...definition.provenance,
          fontFiles: definition.fonts.map(font => font.file)
        })),
        status,
        entries
      };
    });
    return {
      schema: 'omnifont.runtime-family-resolution.v1',
      readOnly: true,
      runtimeFamilyCount: families.length,
      staticFamilyDefinitionCount: staticFamilies.length,
      families,
      processTypefaceSelection: 'not-established',
      glyphRendering: 'not-established',
      interpretation: 'Diagnostic correlations between collected XML declarations and service-dump entries use family name or locale hints, font basename and TTC index. They do not establish file identity, resolved weight/axes, effective OEM merge or fallback order, an application Typeface, or glyph selection.'
    };
  }
  return { analyze, version: '0.1.0' };
});
