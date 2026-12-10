'use strict';
const assert = require('node:assert/strict');
const agg = require('../module/webroot/v4/rom-font-profile-aggregate.js');
const xmlA = '<familyset><family name="sans-serif"><font>Roboto-Regular.ttf</font></family><alias name="sans" to="sans-serif"/></familyset>';
const xmlB = '<familyset><family name="sans-serif"><font>Roboto-Regular.ttf</font></family><alias name="sans" to="other"/></familyset>';
const inventory = [
 {path:'/system/fonts/Roboto-Regular.ttf',size:123,sha256:'a'.repeat(64)},
 {path:'/product/fonts/Roboto-Regular.ttf',size:456,sha256:'b'.repeat(64),isSymlink:true}
];
const result = agg.aggregate([
 {path:'/system/etc/fonts.xml',sha256:'1'.repeat(64),xml:xmlA},
 {path:'/product/etc/fonts_customization.xml',sha256:'2'.repeat(64),xml:xmlB}
], inventory);
assert.equal(result.ok,true);
assert.equal(result.sourceCount,2);
assert.equal(result.conflicts.duplicateFamilies.length,1);
assert.equal(result.conflicts.aliasConflicts.length,1);
assert.equal(result.conflicts.fontCandidates.length,1);
assert.equal(result.reports[0].families[0].fonts[0].inventory.status,'multiple-candidates');
assert.ok(result.reports[1].warnings.includes('OEM_CUSTOMIZATION_SEMANTICS_UNRESOLVED'));
assert.equal(agg.inspectFontFile('../Roboto.ttf',inventory).status,'rejected-unsafe-path');
assert.equal(agg.inspectFontFile('/system/fonts/Roboto.ttf',inventory).status,'rejected-unsafe-path');
assert.equal(agg.inspectFontFile('missing.ttf',inventory).status,'not-in-inventory');
const reportStyleInventory = [
 {path:'/system/fonts/Report.ttf',basename:'Report.ttf',exists:true,is_symlink:true,size_bytes:789}
];
const reportStyle = agg.inspectFontFile('Report.ttf',reportStyleInventory);
assert.equal(reportStyle.status,'symlink');
assert.equal(reportStyle.candidates[0].size,789);
assert.equal(reportStyle.candidates[0].symlink,true);
assert.throws(()=>agg.aggregate([]),e=>e.code==='PROFILE_SOURCES');
console.log('v4 ROM font profile aggregation tests: PASS');
