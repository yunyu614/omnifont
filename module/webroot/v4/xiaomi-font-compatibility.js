/* Advisory candidate screening: no Android shaping, identity or apply authority. */
(function (root, factory) {
  const api = factory(typeof module === 'object' && module.exports ? require('./font-parser.js') : root.OmniFontFontParser);
  if (typeof module === 'object' && module.exports) module.exports = api;
  if (root) root.OmniFontXiaomiFontCompatibility = api;
})(typeof globalThis !== 'undefined' ? globalThis : this, function (parser) {
  'use strict';
  const sample = '中文简体测试重庆字体标点，。！？、；：“”‘’《》（）【】—…·';
  function compare(input, requirements = {}) {
    const out = { schema: 'omnifont.xiaomi-font-compatibility.v1', readOnly: true, writable: false, sample,
      status: 'blocked', blockers: [], glyphs: [], axes: [], unverified: ['full-cmap-parity', 'unicode-variation-sequences', 'native-shaping-and-rendering', 'device-target-identity'] };
    try {
      const report = parser.parse(input), face = report.faces[requirements.faceIndex];
      if (!Number.isInteger(requirements.faceIndex) || requirements.faceIndex < 0 || !face) { out.blockers.push('candidate-face-unavailable'); return out; }
      if (report.format !== 'SFNT') out.blockers.push('collection-replacement-not-supported');
      const codepoints = Array.from(sample, char => char.codePointAt(0));
      const extra = requirements.extraCodepoints === undefined ? [] : requirements.extraCodepoints;
      if (!Array.isArray(extra) || extra.length > 448) { out.blockers.push('invalid-required-codepoints'); return out; }
      out.glyphs = parser.glyphMappings(input, requirements.faceIndex, [...codepoints, ...extra]).mappings;
      if (out.glyphs.some(g => g.status !== 'mapped')) out.blockers.push('required-glyph-missing-or-ambiguous');
      const requiredAxes = requirements.axes;
      if (!Array.isArray(requiredAxes) || requiredAxes.length > 64 || requiredAxes.some(a =>
        !a || typeof a.tag !== 'string' || !/^[A-Za-z0-9]{4}$/.test(a.tag) || !Array.isArray(a.values) ||
        !a.values.length || a.values.length > 128 || a.values.some(v => !Number.isFinite(v)))) {
        out.blockers.push('required-axis-coordinates-unknown');
      } else {
        const axes = face.fvar?.axes || [];
        out.axes = requiredAxes.map(({ tag, values }) => {
          const actual = axes.find(a => a.tag === tag);
          const rejected = values.filter(v => !actual || v < actual.min || v > actual.max);
          return { tag, actual: actual ? { min: actual.min, max: actual.max } : null, rejected };
        });
        if (out.axes.some(a => a.rejected.length)) out.blockers.push('required-axis-coordinate-not-supported');
        if (axes.length && !requiredAxes.length) out.blockers.push('variable-candidate-axis-requirements-not-established');
      }
      if (requirements.slant !== 0 && requirements.slant !== 1) out.blockers.push('required-slant-unknown');
      else if (face.italic !== (requirements.slant === 1)) out.blockers.push('candidate-slant-not-established-or-incompatible');
      if (!out.blockers.length) out.status = 'sample-and-declared-axes-compatible';
    } catch (e) {
      out.blockers.push(e.code || 'font-parser-failed');
    }
    return out;
  }
  return { compare };
});
