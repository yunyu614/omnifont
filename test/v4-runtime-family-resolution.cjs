'use strict';
const assert = require('node:assert/strict');
const api = require('../module/webroot/v4/runtime-family-resolution.js');
const parser = require('../module/webroot/v4/rom-font-profile.js');
const reports = [
  { source: '/system/etc/fonts.xml', rootKind: 'familyset', families: [
    { name: 'sans-serif', lang: null, fonts: [
      { file: 'Roboto-Regular.ttf', weight: 400, style: 'normal', index: 0 },
      { file: 'Roboto-Bold.ttf', weight: 700, style: 'normal', index: 0 }
    ] },
    { name: null, lang: 'zh-Hans', fonts: [
      { file: 'NotoSansCJK-Regular.ttc', weight: 400, style: 'normal', index: 2 }
    ] }
  ] },
  { source: '/product/etc/fonts_customization.xml', rootKind: 'fonts-modification', families: [
    { name: 'vendor-sans', lang: null, customizationType: 'new-named-family', fonts: [
      { file: 'VendorSans.ttf', weight: 400, style: 'normal', index: 0 }
    ] }
  ] }
];
const runtime = {
  fontEntries: [
    { path: '/data/fonts/files/Roboto-Regular.ttf', originalFile: '/system/fonts/Roboto-Regular.ttf', updated: true, family: { kind: 'named', name: 'sans-serif' }, weight: 400, slant: 0, ttcIndex: 0 },
    { path: '/system/fonts/Roboto-Bold.ttf', family: { kind: 'named', name: 'sans-serif' }, weight: 700, slant: 0, ttcIndex: 0 },
    { path: '/system/fonts/NotoSansCJK-Regular.ttc', family: { kind: 'fallback', locale: 'zh-Hans' }, weight: 400, slant: 0, ttcIndex: 2 },
    { path: '/system/fonts/Unexpected.ttf', family: { kind: 'named', name: 'unknown-family' }, weight: 400, slant: 0, ttcIndex: 0 }
  ]
};
const result = api.analyze(reports, runtime);
assert.equal(result.schema, 'omnifont.runtime-family-resolution.v1');
assert.equal(result.runtimeFamilyCount, 3);
const named = result.families.find(x => x.name === 'sans-serif');
assert.equal(named.status, 'static-family-and-runtime-font-correlated');
assert.equal(named.entries[0].staticReferenceMatches[0].file, 'Roboto-Regular.ttf');
assert.equal(named.entries[0].weight, 400);
assert.equal(named.entries[0].staticReferenceMatches[0].ttcIndex, 0);
const fallback = result.families.find(x => x.locale === 'zh-Hans');
assert.equal(fallback.status, 'static-family-and-runtime-font-correlated');
assert.equal(fallback.entries[0].staticReferenceMatches[0].ttcIndex, 2);
const unknown = result.families.find(x => x.name === 'unknown-family');
assert.equal(unknown.status, 'runtime-family-not-found-in-static-config');
assert.equal(result.processTypefaceSelection, 'not-established');
assert.equal(result.glyphRendering, 'not-established');
const oemSource = '/product/etc/mi_fonts_customization.xml';
const oem = parser.parse(`<fonts-modification version="1">
  <family customizationType="new-locale-family" operation="prepend" lang="zh-Hans">
    <font weight="400" postScriptName="MiSansVF"><axis tag="wght" stylevalue="450"/>MiSansVF.ttf</font>
    <font weight="900" postScriptName="MiSansVF"><axis tag="wght" stylevalue="700"/>MiSansVF.ttf</font>
  </family>
  <family customizationType="new-locale-family" operation="append" lang="zh-Hant, zh-Bopo">
    <font index="3">NotoSansCJK-Regular.ttc</font>
  </family>
  <family customizationType="new-locale-family" operation="replace" lang="ja">
    <font index="0">NotoSansCJK-Regular.ttc</font>
  </family>
</fonts-modification>`, oemSource).report;
oem.sha256 = 'a'.repeat(64);
const baseReport = parser.parse(`<familyset>
  <family lang="zh"><font>MiSansL3.otf</font></family>
  <family name="sans-serif" lang="zh-Hans"><font>MiSansVF_Overlay.ttf</font></family>
  <family lang="zh-Hans">
    <font index="2">NotoSansCJK-Regular.ttc</font>
    <font>MiSansVF.ttf</font>
  </family>
</familyset>`, '/system/etc/fonts.xml').report;
function entry(locale, path, ttcIndex = 0) {
  return { path, family: { kind: 'fallback', locale }, weight: 400, slant: 0, ttcIndex };
}
const oemResult = api.analyze([baseReport, oem], { fontEntries: [
  { ...entry(' ZH_hans_cn ', '/data/fonts/files/updated.ttf'), originalFile: '/product/fonts/MiSansVF.ttf', updated: true, axes: 'wght 450' },
  { ...entry('zh-Hans-CN', '/system/fonts/NotoSansCJK-Regular.ttc', 2) },
  entry('zh-Hans-CN', '/system/fonts/NotoSansCJK-Regular.ttc', 3),
  entry('zh-Hans-CN', '/system/fonts/MiSansVF_Overlay.ttf'),
  entry('zh', '/product/fonts/MiSansL3.otf'),
  entry('zh-Bopo, zh-Hant-TW, zh-Bopo', '/system/fonts/NotoSansCJK-Regular.ttc', 3),
  entry('ja', '/system/fonts/NotoSansCJK-Regular.ttc')
] });
const [oemFamily, generic, traditional, japanese] = oemResult.families;
assert.equal(oemFamily.staticDefinitionCount, 2, 'keep base and OEM candidates distinct, not generic zh or the named overlay');
assert.equal(oemFamily.status, 'ambiguous-static-family-definitions');
const provenance = {
  source: oemSource, sha256: oem.sha256, rootKind: 'fonts-modification',
  sourcePath: '/fonts-modification/family[0]', documentOrder: 0,
  familyName: null, familyLocale: 'zh-Hans', variant: null,
  customizationType: 'new-locale-family', operation: 'prepend',
  correlation: 'runtime-region-added-to-configured-script'
};
assert.deepEqual(oemFamily.staticDefinitions[1], { ...provenance, fontFiles: ['MiSansVF.ttf', 'MiSansVF.ttf'] });
const [updated, faceTwo, wrongFace, overlay] = oemFamily.entries;
assert.equal(updated.matchStatus, 'runtime-font-basename-matches-static-family-reference');
assert.equal(updated.axes, 'wght 450');
assert.equal(updated.staticReferenceMatches.length, 3, 'same basename and face do not prove source or weight selection');
const oemMatches = updated.staticReferenceMatches.filter(match => match.source === oemSource);
assert.deepEqual(oemMatches[0], {
  ...provenance, file: 'MiSansVF.ttf', weight: 400, style: 'normal', ttcIndex: 0,
  postScriptName: 'MiSansVF', fallbackFor: null, supportedAxes: null, axes: [{ tag: 'wght', styleValue: 450 }]
});
assert.equal(oemMatches[1].weight, 900);
assert.equal(oemMatches[1].axes[0].styleValue, 700);
assert.equal(faceTwo.staticReferenceMatches[0].ttcIndex, 2);
assert.deepEqual(wrongFace.staticReferenceMatches, []);
assert.equal(wrongFace.matchStatus, 'runtime-font-not-matched-in-static-family');
assert.deepEqual(overlay.staticReferenceMatches, []);
assert.deepEqual(generic.staticDefinitions.map(x => x.fontFiles), [['MiSansL3.otf']]);
assert.equal(traditional.staticDefinitionCount, 1, 'one definition despite multiple matching locale tokens');
assert.equal(traditional.staticDefinitions[0].familyLocale, 'zh-Hant, zh-Bopo');
assert.equal(traditional.staticDefinitions[0].correlation, 'exact-locale-tag');
assert.equal(traditional.entries[0].staticReferenceMatches[0].operation, 'append');
assert.equal(japanese.entries[0].staticReferenceMatches[0].operation, 'replace');
assert.equal(oemResult.processTypefaceSelection, 'not-established');
assert.equal(oemResult.glyphRendering, 'not-established');
assert.match(oemResult.interpretation, /do not establish.*effective OEM merge or fallback order/);

for (const [configured, observed] of [
  ['zh', 'zh-Hans-CN'], ['zh-Hans', 'zh-Hant-TW'], ['zh-Hans', 'zh-CN'],
  ['zh-Hans-CN', 'zh-Hans'], ['zh-Hans-CN', 'zh-Hans-SG'],
  ['zh-Hans', 'zh-Hans-fonipa'], ['zh-Hans', 'zh-Hans-CN-u-nu-hanidec'],
  ['zh-Hans', 'zh-Hans-extra-invalid'], ['zh', 'zh-CN'], ['zh-Hans', 'zh-Hans-']
]) {
  const checked = api.analyze([{ families: [{ lang: configured, fonts: [{ file: 'Shared.ttf' }] }] }], {
    fontEntries: [entry(observed, '/system/fonts/Shared.ttf')]
  }).families[0];
  assert.equal(checked.staticDefinitionCount, 0, `${configured} must not correlate with ${observed}`);
  assert.deepEqual(checked.entries[0].staticReferenceMatches, []);
}
console.log('v4 runtime family resolution: PASS');
