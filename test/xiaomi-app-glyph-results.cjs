const assert = require('node:assert/strict');
const { analyze } = require('../tools/font-probe-app/check-results.cjs');

const samples = ['zh-Hans-CN', 'zh-Hant-TW', 'ja-JP'].flatMap(locale => [400, 700].flatMap(weight =>
  ['U+4E2D', 'U+9AA8', 'U+9AD4', 'U+FF0C', 'U+3002', 'U+0041'].map(cp =>
    [locale, weight, cp, 1, '/system/fonts/NotoSansCJK-Regular.ttc', 2, '[]'].join('\t'))));
function output(rows) {
  return [
    'INSTRUMENTATION_RESULT: font-map=zygote-app-inherited',
    'INSTRUMENTATION_RESULT: glyphs-base64=' + Buffer.from(rows.join('\n')).toString('base64'),
    'INSTRUMENTATION_CODE: -1', ''
  ].join('\n');
}
const complete = analyze(output(samples));
assert.equal(complete.sampleCount, 36);
assert.deepEqual(complete.missingSamples, []);
assert.deepEqual(complete.unresolvedSamples, []);
assert.deepEqual(analyze(output(samples.slice(1))).missingSamples, ['zh-Hans-CN\t400\tU+4E2D']);
const unresolved = [...samples];
unresolved[0] = unresolved[0].replace('\t1\t', '\t0\t');
assert.deepEqual(analyze(output(unresolved)).unresolvedSamples, ['zh-Hans-CN\t400\tU+4E2D']);
assert.throws(() => analyze(output(samples).replace('CODE: -1', 'CODE: 0')), /complete successfully/);
assert.throws(() => analyze(output(samples).replace('glyphs-base64=', 'glyphs-base64=!')), /encoding/);
const launcher = `OMNIFONT_APP_REPORT_V1\nfont-map=zygote-app-inherited\nglyphs-base64=${Buffer.from(samples.join('\n')).toString('base64')}\nEND_OMNIFONT_APP_REPORT\n`;
assert.deepEqual(analyze(launcher), complete);
assert.throws(() => analyze(launcher.replace('END_OMNIFONT_APP_REPORT', '')), /Incomplete launcher report/);
console.log('Xiaomi app glyph result validation: PASS');
