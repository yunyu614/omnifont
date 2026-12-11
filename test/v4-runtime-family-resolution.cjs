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
const oem = parser.parse('<fonts-modification version="1"><family customizationType="new-locale-family" operation="prepend" lang="zh-Hans"><font weight="400">MiSansVF.ttf</font></family></fonts-modification>', '/product/etc/mi_fonts_customization.xml').report;
const oemResult = api.analyze([oem], {
  fontEntries: [{
    path: '/system/fonts/MiSansVF.ttf',
    family: { kind: 'fallback', locale: 'zh-Hans-CN' },
    weight: 400, slant: 0, ttcIndex: 0
  }]
});
const oemFamily = oemResult.families[0];
assert.equal(oemFamily.staticDefinitionCount, 1, 'zh-Hans config must correlate with runtime zh-Hans-CN');
assert.equal(oemFamily.staticDefinitions[0].customizationType, 'new-locale-family');
assert.equal(oemFamily.staticDefinitions[0].operation, 'prepend');
assert.equal(oemFamily.entries[0].staticReferenceMatches[0].operation, 'prepend');
assert.equal(oemFamily.entries[0].matchStatus, 'runtime-font-basename-matches-static-family-reference');
console.log('v4 runtime family resolution: PASS');
