/* Parse read-only output from AOSP FontManagerShellCommand's dump operation.
 * This is service configuration evidence, not proof of process Typeface selection.
 */
(function (root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  if (root) root.OmniFontRuntimeFontEvidence = api;
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';
  function analyze(snapshot, options) {
    const maxEntries = options && Number.isInteger(options.maxEntries) ? Math.max(1, Math.min(options.maxEntries, 50000)) : 20000;
    if (!snapshot || snapshot.status !== 'service-config-observed' || typeof snapshot.text !== 'string' || !snapshot.text.length) {
      return { schema: 'omnifont.runtime-font-evidence.v1', status: 'unavailable', reason: 'service-dump-not-captured', fontEntries: [], fontEntryCount: 0, truncated: false, serviceConfigObserved: false, processTypefaceSelection: 'not-established' };
    }
    const entries = [];
    let family = null, lastEntry = null, ignoredPathCount = 0;
    let truncated = snapshot.truncated === true || snapshot.text.includes('[OMNIFONT_RUNTIME_DUMP_TRUNCATED]');
    for (const line of snapshot.text.split(/\r?\n/)) {
      let match = line.match(/^\s*Named Family \((.*)\)\s*$/);
      if (match) { family = { kind: 'named', name: match[1], locale: null }; lastEntry = null; continue; }
      match = line.match(/^\s*Fallback Family \[\d+\]:\s*lang="([^"]*)"(?:,.*)?$/);
      if (match) { family = { kind: 'fallback', name: null, locale: match[1] }; lastEntry = null; continue; }
      match = line.match(/^\s*Font is updated from (.+?)\s*$/);
      if (match && lastEntry) { lastEntry.originalFile = match[1]; lastEntry.updated = true; continue; }
      match = line.match(/\bpath = ([^,\r\n]+)/);
      if (!match) continue;
      const path = match[1].trim();
      if (!path.startsWith('/')) { ignoredPathCount++; lastEntry = null; continue; }
      if (entries.length >= maxEntries) { truncated = true; break; }
      const style = line.match(/^\s*style = ([^,]+)/);
      const weight = line.match(/weight\s*=\s*(\d+)/);
      const slant = line.match(/slant\s*=\s*(-?\d+)/);
      const index = line.match(/, index = (\d+)/);
      const axes = line.match(/, axes = (?:"([^"]*)"|([^,]+))/);
      const fallback = line.match(/, fallback = (.+)$/);
      lastEntry = { path, family: family ? Object.assign({}, family) : null, style: style ? style[1].trim() : null, weight: weight ? Number(weight[1]) : null, slant: slant ? Number(slant[1]) : null, ttcIndex: index ? Number(index[1]) : 0, axes: axes ? (axes[1] || axes[2]).trim() : null, fallback: fallback ? fallback[1].trim() : null, updated: false, originalFile: null };
      entries.push(lastEntry);
    }
    return { schema: 'omnifont.runtime-font-evidence.v1', status: truncated ? 'service-config-observed-truncated' : 'service-config-observed', serviceConfigObserved: entries.length > 0, fontEntryCount: entries.length, fontEntries: entries, ignoredNonFilePathCount: ignoredPathCount, source: 'FontManagerService-current-system-font-config', processTypefaceSelection: 'not-established', limitations: ['The dump represents the service font configuration, not the Typeface selected by any specific process or text run.', 'OEM services may use a different command or output format; unavailable or unrecognized output is not proof that runtime font management is absent.'] };
  }
  return { analyze, version: '0.1.0' };
});