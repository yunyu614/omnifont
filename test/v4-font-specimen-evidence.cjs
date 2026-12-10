const assert = require('node:assert/strict');
const api = require('../module/webroot/v4/font-specimen-evidence.js');
assert.equal(api.schema, 'omnifont.font-specimen-evidence.v1');
const report = api.buildReport({
  capturedAt: '2026-12-10T00:00:00.000Z', userAgent: 'Android WebView test',
  language: 'zh-CN', devicePixelRatio: 3, viewport: { width: 432, height: 900 },
  fontChecks: { 400: true, 700: false }
}, { family: 'sans-serif', weights: [400, 700, 1234] });
assert.equal(report.testSurface, 'browser-or-webview-css-font-rendering');
assert.deepEqual(report.testedWeights, [400, 700]);
assert.equal(report.fontChecks[400], true);
assert.equal(report.interpretation.nativeTypefaceSelection, 'not-established');
assert.equal(report.interpretation.glyphRendering, 'visual-inspection-required');
assert.equal(report.interpretation.thirdPartyApplicationFontUsage, 'not-observed');
assert.equal(report.sampleText.chinese, api.samples.chinese);
assert.equal(api.buildReport({}, { family: 'not-a-family' }).selectedFamily, 'sans-serif');
console.log('v4 font specimen evidence: OK');
