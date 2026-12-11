/* Browser/WebView font specimen evidence. Never represents native Android Typeface selection. */
(function (root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  if (root) root.OmniFontFontSpecimenEvidence = api;
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';
  const schema = 'omnifont.font-specimen-evidence.v1';
  const samples = {
    chinese: '字体测试：中文简体，天地玄黄，永字八法。',
    english: 'Typography specimen: The quick brown fox jumps over the lazy dog.',
    numbers: '0123456789 ０１２３４５６７８９',
    symbols: '!?@#$%^&*()_+-=[]{};:,.<>/\\|~「」『』【】'
  };
  const families = ['sans-serif', 'serif', 'monospace', 'sans-serif-condensed', 'sans-serif-light', 'sans-serif-medium'];
  const weights = [300, 400, 500, 700, 900];
  function buildReport(environment, options) {
    const env = environment || {};
    const opts = options || {};
    const family = families.includes(opts.family) ? opts.family : 'sans-serif';
    const selectedWeights = Array.isArray(opts.weights)
      ? opts.weights.filter(weight => weights.includes(weight))
      : weights.slice();
    return {
      schema, readOnly: true, capturedAt: typeof env.capturedAt === 'string' ? env.capturedAt : null,
      testSurface: 'browser-or-webview-css-font-rendering',
      userAgent: typeof env.userAgent === 'string' ? env.userAgent : null,
      language: typeof env.language === 'string' ? env.language : null,
      devicePixelRatio: Number.isFinite(env.devicePixelRatio) ? env.devicePixelRatio : null,
      viewport: env.viewport && Number.isFinite(env.viewport.width) && Number.isFinite(env.viewport.height)
        ? { width: env.viewport.width, height: env.viewport.height } : null,
      selectedFamily: family, testedWeights: selectedWeights,
      fontChecks: env.fontChecks && typeof env.fontChecks === 'object' ? env.fontChecks : {},
      sampleText: Object.assign({}, samples),
      interpretation: {
        cssFontAvailability: 'document-fonts-check-only',
        glyphRendering: 'visual-inspection-required',
        nativeTypefaceSelection: 'not-established',
        thirdPartyApplicationFontUsage: 'not-observed'
      },
      limitations: [
        'This page runs in a browser or Android WebView and observes CSS font behavior only.',
        'CSS generic family resolution can differ from Android framework Typeface resolution.',
        'A successful FontFaceSet check does not prove every glyph was rendered from the intended font.',
        'This report cannot inspect another application process, its bundled fonts, or dynamically loaded Typeface objects.'
      ]
    };
  }
  return { schema, samples, families, weights, buildReport, version: '1.0.0' };
});
