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
  // Android runtime dumps may expand a configured language/script tag with a
  // region (for example zh-Hans -> zh-Hans-CN). This is a correlation hint,
  // not a reproduction of ICU/FontManager locale selection.
  function localeCompatible(configured, runtime) {
    const a = normalizeLocale(configured), b = normalizeLocale(runtime);
    return !!a && !!b && (a === b || b.startsWith(a + '-'));
  }
  function analyze(reports, runtimeObservation) {
    const staticFamilies = [];
    (Array.isArray(reports) ? reports : []).forEach(report => {
      (report && Array.isArray(report.families) ? report.families : []).forEach(family => {
        staticFamilies.push({
          source: report.source || 'unknown',
          rootKind: report.rootKind || 'unknown',
          name: family.name || null,
          locale: family.lang || null,
          customizationType: family.customizationType || null,
          operation: family.operation || null,
          fonts: (family.fonts || []).map(font => ({
            file: font.file,
            basename: base(font.file),
            weight: Number.isFinite(font.weight) ? font.weight : null,
            style: font.style || null,
            index: Number.isInteger(font.index) ? font.index : 0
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
        family.kind === 'fallback' ? 'fallback:' + normalizeLocale(family.locale) :
          'unknown:' + String(entry.path);
      if (!runtimeGroups.has(key)) runtimeGroups.set(key, { family, entries: [] });
      runtimeGroups.get(key).entries.push(entry);
    });
    const families = Array.from(runtimeGroups.values()).map(group => {
      const family = group.family || {};
      const isNamed = family.kind === 'named' && typeof family.name === 'string' && family.name.length > 0;
      const isFallback = family.kind === 'fallback' && normalizeLocale(family.locale).length > 0;
      const matchedDefinitions = staticFamilies.filter(candidate => isNamed
        ? candidate.name === family.name
        : isFallback ? localeCompatible(candidate.locale, family.locale) : false);
      const staticFonts = matchedDefinitions.flatMap(definition => definition.fonts.map(font =>
        Object.assign({ source: definition.source, familyName: definition.name, familyLocale: definition.locale,
          customizationType: definition.customizationType, operation: definition.operation }, font)));
      const entries = group.entries.map(entry => {
        const names = [base(entry.path), base(entry.originalFile)].filter(Boolean);
        const matches = staticFonts.filter(font => names.includes(font.basename));
        return {
          path: entry.path,
          originalFile: entry.originalFile || null,
          updated: entry.updated === true,
          weight: Number.isFinite(entry.weight) ? entry.weight : null,
          slant: Number.isFinite(entry.slant) ? entry.slant : null,
          ttcIndex: Number.isInteger(entry.ttcIndex) ? entry.ttcIndex : 0,
          staticReferenceMatches: matches.map(match => ({
            source: match.source,
            familyName: match.familyName,
            customizationType: match.customizationType,
            operation: match.operation,
            file: match.file,
            weight: match.weight,
            style: match.style,
            ttcIndex: match.index
          })),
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
          source: definition.source, rootKind: definition.rootKind,
          customizationType: definition.customizationType,
          operation: definition.operation,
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
      interpretation: 'Family and font basename correlations describe the service configuration only; they do not identify the Typeface selected by any application process.'
    };
  }
  return { analyze, version: '0.1.0' };
});
