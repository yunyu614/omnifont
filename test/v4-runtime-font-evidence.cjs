'use strict';
const assert = require('node:assert/strict');
const api = require('../module/webroot/v4/runtime-font-evidence.js');
const parsed = api.analyze({
  status: 'service-config-observed', truncated: false,
  text: [
    'Named Family (sans-serif)',
    '  Family',
    '    style = FontStyle {weight=400, slant=0}, path = /data/fonts/files/Roboto-Regular.ttf',
    '      Font is updated from /system/fonts/Roboto-Regular.ttf',
    'Dump Fallback Families',
    '  Fallback Family [0]: lang="zh-Hans", variant=Elegant',
    '    style = FontStyle {weight=400, slant=0}, path = /system/fonts/NotoSansCJK-Regular.ttc, index = 2, axes = "wght=400"',
    'Dump Family Aliases',
    '  alias = sans, reference = sans-serif, width = 400'
  ].join('\n')
});
assert.equal(parsed.status, 'service-config-observed');
assert.equal(parsed.fontEntryCount, 2);
assert.equal(parsed.fontEntries[0].family.name, 'sans-serif');
assert.equal(parsed.fontEntries[0].updated, true);
assert.equal(parsed.fontEntries[0].originalFile, '/system/fonts/Roboto-Regular.ttf');
assert.equal(parsed.fontEntries[0].weight, 400);
assert.equal(parsed.fontEntries[0].slant, 0);
assert.equal(parsed.fontEntries[1].family.locale, 'zh-Hans');
assert.equal(parsed.fontEntries[1].ttcIndex, 2);
assert.equal(parsed.fontEntries[1].axes, 'wght=400');
assert.equal(parsed.processTypefaceSelection, 'not-established');
// Fixture shaped from a real Android 17 FontManagerService dump:
// named Latin family plus a language fallback and an indexed CJK TTC face.
const deviceLike = api.analyze({
  status: 'service-config-observed', truncated: false,
  text: [
    'Named Family (sans-serif)',
    '  Family',
    "    style = FontStyle { weight=400, slant=0}, path = /system/fonts/Roboto-Regular.ttf, axes = 'wdth' 100.0, rev=3.015",
    'Dump Fallback Families',
    '  Fallback Family [0]: lang=""',
    "    style = FontStyle { weight=400, slant=0}, path = /system/fonts/Roboto-Regular.ttf, axes = 'wdth' 100.0, rev=3.015",
    '  Fallback Family [1]: lang="zh"',
    '    style = FontStyle { weight=400, slant=0}, path = /system/fonts/MiSansL3.otf, rev=1.000',
    '  Fallback Family [2]: lang="zh-Hans"',
    '    style = FontStyle { weight=400, slant=0}, path = /system/fonts/NotoSansCJK-Regular.ttc, index = 2, rev=2.004',
    '  Fallback Family [3]: lang="ja"',
    '    style = FontStyle { weight=400, slant=0}, path = /system/fonts/NotoSansCJK-Regular.ttc, index = 0, rev=2.004'
  ].join('\\n')
});
assert.equal(deviceLike.status, 'service-config-observed');
assert.equal(deviceLike.fontEntryCount, 4);
assert.equal(deviceLike.fontEntries[0].family.name, 'sans-serif');
assert.equal(deviceLike.fontEntries[0].axes, "'wdth' 100.0");
assert.equal(deviceLike.fontEntries[2].family.locale, 'zh');
assert.equal(deviceLike.fontEntries[2].path, '/system/fonts/MiSansL3.otf');
assert.equal(deviceLike.fontEntries[3].family.locale, 'zh-Hans');
assert.equal(deviceLike.fontEntries[3].ttcIndex, 2);
assert.equal(deviceLike.fontEntries[4].ttcIndex, 0);
assert.equal(deviceLike.processTypefaceSelection, 'not-established');
assert.equal(api.analyze({status:'unavailable',text:null}).status, 'unavailable');
const capped = api.analyze({status:'service-config-observed',text:'Named Family (x)\nstyle = x, path = /a.ttf\nstyle = x, path = /b.ttf'}, {maxEntries:1});
assert.equal(capped.fontEntryCount, 1);
assert.equal(capped.status, 'service-config-observed-truncated');
console.log('v4 runtime font evidence parser: PASS');