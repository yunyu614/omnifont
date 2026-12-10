/* Conservative, read-only ROM fingerprint rule evaluator.
 * Rules are evidence predicates, not compatibility or apply authorization.
 */
(function (root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  if (root) root.OmniFontRomProfileRules = api;
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';
  const SCHEMA = 'omnifont.rom-profile-rules.v1';
  const FAMILIES = new Set(['hyperos','miui','coloros','originos','oneui','emui','magicui','aosp-derived']);
  const VALIDATION = new Set(['unverified','lab-verified','device-verified']);
  function fail(code, message) { const e = new Error(message); e.code = code; throw e; }
  function list(value) { return Array.isArray(value) && value.every(x => typeof x === 'string' && x.length > 0); }
  function hasAll(haystack, needles) { return needles.every(x => haystack.includes(x)); }
  function evaluate(bundle, ruleSet) {
    if (!bundle || typeof bundle !== 'object') fail('ROM_RULE_INPUT', 'A profile bundle is required');
    if (!ruleSet || ruleSet.schema !== SCHEMA || !Array.isArray(ruleSet.rules)) {
      fail('ROM_RULE_SCHEMA', 'Unsupported ROM profile rule schema');
    }
    const profile = bundle.profile || {};
    const rom = profile.rom || {};
    const configs = Array.isArray(profile.font_configs) ? profile.font_configs : [];
    const reports = bundle.configuration_dump && Array.isArray(bundle.configuration_dump.sources)
      ? bundle.configuration_dump.sources.filter(x => x && x.status === 'included' && typeof x.xml === 'string') : [];
    const parsedSources = Array.isArray(bundle._parsedSources) ? bundle._parsedSources : [];
    const structuralReports = parsedSources.length ? parsedSources : [];
    const matched = [], rejected = [];
    ruleSet.rules.forEach((rule, index) => {
      const id = rule && typeof rule.id === 'string' ? rule.id : 'rule-' + index;
      if (!rule || !FAMILIES.has(rule.family) || !VALIDATION.has(rule.validationStatus) ||
          !rule.match || typeof rule.match !== 'object') {
        rejected.push({ id, reason: 'invalid-rule-shape' }); return;
      }
      const m = rule.match, reasons = [];
      if (m.romFamily && rom.family !== m.romFamily) reasons.push('rom-family-mismatch');
      if (m.versionPrefix && (typeof rom.version !== 'string' || !rom.version.startsWith(m.versionPrefix))) reasons.push('version-prefix-mismatch');
      if (m.fingerprintContains && (typeof rom.fingerprint !== 'string' || !rom.fingerprint.includes(m.fingerprintContains))) reasons.push('fingerprint-mismatch');
      if (m.configPathsAll) {
        if (!list(m.configPathsAll)) { rejected.push({ id, reason: 'invalid-configPathsAll' }); return; }
        const paths = configs.map(x => x && x.path).filter(x => typeof x === 'string');
        if (!hasAll(paths, m.configPathsAll)) reasons.push('config-path-mismatch');
      }
      if (m.configSha256All) {
        if (!Array.isArray(m.configSha256All) || !m.configSha256All.every(x => x && typeof x.path === 'string' && /^[a-f0-9]{64}$/i.test(x.sha256 || ''))) {
          rejected.push({ id, reason: 'invalid-configSha256All' }); return;
        }
        const hashes = new Map(configs.filter(x => x && typeof x.path === 'string').map(x => [x.path, x.sha256]));
        if (!m.configSha256All.every(x => hashes.get(x.path) === x.sha256)) reasons.push('config-hash-mismatch');
      }
      if (m.familyNamesAll) {
        if (!list(m.familyNamesAll)) { rejected.push({ id, reason: 'invalid-familyNamesAll' }); return; }
        const names = structuralReports.flatMap(x => (x.families || []).map(f => f.name).filter(Boolean));
        if (!hasAll(names, m.familyNamesAll)) reasons.push('xml-family-structure-mismatch');
      }
      if (m.aliasNamesAll) {
        if (!list(m.aliasNamesAll)) { rejected.push({ id, reason: 'invalid-aliasNamesAll' }); return; }
        const names = structuralReports.flatMap(x => (x.aliases || []).map(a => a.name).filter(Boolean));
        if (!hasAll(names, m.aliasNamesAll)) reasons.push('xml-alias-structure-mismatch');
      }
      if (Number.isInteger(m.minFamilyCount)) {
        const count = structuralReports.reduce((n, x) => n + (Number.isFinite(x.familyCount) ? x.familyCount : 0), 0);
        if (count < m.minFamilyCount) reasons.push('xml-family-count-below-minimum');
      }
      if (reasons.length) return;
      const confidence = rule.validationStatus === 'device-verified' ? (rule.confidence || 'high') :
        rule.validationStatus === 'lab-verified' ? (rule.confidence === 'high' ? 'medium' : (rule.confidence || 'medium')) : 'low';
      matched.push({
        id, family: rule.family, profile: rule.profile || null,
        confidence, validationStatus: rule.validationStatus,
        evidence: Array.isArray(rule.evidence) ? rule.evidence.slice() : [],
        provenance: rule.provenance || null
      });
    });
    const families = Array.from(new Set(matched.map(x => x.family)));
    const conflict = rom.conflict === true || rom.conflict === 'true' || rom.confidence === 'conflict';
    let status = 'unknown';
    if (conflict || families.length > 1) status = 'ambiguous';
    else if (matched.length) status = 'matched';
    return {
      schema: 'omnifont.rom-fingerprint-result.v1',
      status, family: status === 'matched' ? families[0] : (status === 'ambiguous' ? 'ambiguous' : 'unknown'),
      confidence: status === 'matched' ? matched.reduce((best, x) => x.confidence === 'high' ? 'high' : best === 'high' ? best : x.confidence === 'medium' ? 'medium' : best, 'low') : 'none',
      matchedRules: matched, rejectedRules: rejected,
      evidence: {
        detectedRomFamily: rom.family || 'unknown',
        detectedRomVersion: rom.version || 'unknown',
        fingerprintPresent: typeof rom.fingerprint === 'string' && rom.fingerprint.length > 0,
        includedConfigCount: configs.length,
        parsedXmlSourceCount: structuralReports.length
      },
      limitations: [
        'An empty or non-matching rule set returns unknown; no ROM is inferred from a single generic property.',
        'Rule matches identify a fingerprint profile only; they do not prove font application compatibility.',
        'Unverified rules are capped at low confidence; lab-verified rules cannot claim high confidence.',
        'XML structural predicates require parsed source reports supplied by the caller.',
        'This result never authorizes plan, apply, partition mounting or system modification.'
      ]
    };
  }
  return { evaluate, schema: SCHEMA, version: '0.1.0' };
});
