'use strict';
const assert = require('node:assert/strict');
const agg = require('../module/webroot/v4/rom-font-profile-aggregate.js');
const xmlA = '<familyset><family name="sans-serif"><font>Roboto-Regular.ttf</font></family><alias name="sans" to="sans-serif"/></familyset>';
const xmlB = '<familyset><family name="sans-serif"><font>Roboto-Regular.ttf</font></family><alias name="sans" to="other"/></familyset>';
const inventory = [
 {path:'/system/fonts/Roboto-Regular.ttf',exists:true,size:123,sha256:'a'.repeat(64)},
 {path:'/product/fonts/Roboto-Regular.ttf',exists:true,size:456,sha256:'b'.repeat(64),isSymlink:true}
];
const result = agg.aggregate([
 {path:'/system/etc/fonts.xml',sha256:'1'.repeat(64),xml:xmlA},
 {path:'/product/etc/fonts_customization.xml',sha256:'2'.repeat(64),xml:xmlB}
], inventory);
assert.equal(result.ok,true);
assert.equal(result.sourceCount,2);
assert.equal(result.conflicts.duplicateFamilies.length,1);
assert.equal(result.conflicts.aliasConflicts.length,1);
assert.equal(result.conflicts.fontCandidates.length,0);
assert.equal(result.reports[0].families[0].fonts[0].inventory.status,'present');
assert.equal(result.reports[1].families[0].fonts[0].inventory.status,'symlink-target-present');
assert.deepEqual(result.reports[0].fontRootResolution.roots, ['/system/fonts']);
assert.deepEqual(result.reports[1].fontRootResolution.roots, ['/product/fonts']);
assert.ok(result.reports[1].warnings.includes('CUSTOMIZATION_SOURCE_ROOT_MISMATCH_OR_UNSUPPORTED'));
assert.equal(agg.inspectFontFile('../Roboto.ttf',inventory).status,'rejected-unsafe-path');
assert.equal(agg.inspectFontFile('/system/fonts/Roboto.ttf',inventory).status,'rejected-unsafe-path');
assert.equal(agg.inspectFontFile('missing.ttf',inventory).status,'not-in-inventory');
assert.deepEqual(agg.resolveFontRoots('/system_ext/etc/fonts.xml', 'familyset').roots, ['/system_ext/fonts']);
assert.equal(agg.resolveFontRoots('/unknown/fonts.xml', 'familyset').confidence, 'low');
assert.deepEqual(agg.resolveFontRoots('/unknown/fonts.xml', 'familyset', { fontRoots: ['/product/fonts'] }).roots, ['/product/fonts']);
const reportStyleInventory = [
 {path:'/system/fonts/Report.ttf',basename:'Report.ttf',exists:true,is_symlink:true,size_bytes:789}
];
const reportStyle = agg.inspectFontFile('Report.ttf',reportStyleInventory);
assert.equal(reportStyle.status,'symlink-target-present');
assert.equal(reportStyle.candidates[0].size,789);
assert.equal(reportStyle.candidates[0].symlink,true);
const customizationResult = agg.aggregate([
  { path: '/product/etc/fonts_customization.xml', xml: '<fonts-modification version="1"><family customizationType="new-named-family" name="vendor-sans"><font>VendorSans.ttf</font></family><alias name="vendor" to="vendor-sans"/></fonts-modification>' }
], [{ path: '/product/fonts/VendorSans.ttf', exists: true, is_symlink: false }]);
assert.equal(customizationResult.reports[0].rootKind, 'fonts-modification');
assert.equal(customizationResult.reports[0].families[0].customizationType, 'new-named-family');
assert.equal(customizationResult.reports[0].families[0].fonts[0].inventory.status, 'present');
assert.equal(customizationResult.reports[0].warnings.includes('CUSTOMIZATION_SOURCE_ROOT_MISMATCH_OR_UNSUPPORTED'), false);
const mergeCandidate = agg.aggregate([
  { path: '/system/etc/fonts.xml', xml: '<familyset><family name="sans-serif"><font>BaseSans.ttf</font></family><family name="serif"><font>BaseSerif.ttf</font></family></familyset>' },
  { path: '/product/etc/fonts_customization.xml', xml: '<fonts-modification version="1"><family customizationType="new-named-family" name="sans-serif"><font>OEMSans.ttf</font></family><family customizationType="new-named-family" name="custom-family"><font>Custom.ttf</font></family><family customizationType="new-locale-family" lang="ja" operation="prepend"><font fallbackFor="sans-serif">Japanese.ttf</font></family><alias name="oem-sans" to="sans-serif"/></fonts-modification>' }
], []);
assert.equal(mergeCandidate.customizationMergePlan.status, 'candidate-only');
assert.deepEqual(mergeCandidate.customizationMergePlan.baseFamiliesPotentiallyOverridden.map(x => x.family.name), ['sans-serif']);
assert.deepEqual(mergeCandidate.customizationMergePlan.oemNamedFamiliesPotentiallyAdded.map(x => x.family.name), ['custom-family']);
assert.equal(mergeCandidate.customizationMergePlan.localeFallbackOperations.length, 1);
assert.equal(mergeCandidate.customizationMergePlan.oemAliases.length, 1);
assert.equal(mergeCandidate.customizationMergePlan.mergeApplied, false);

const missing = agg.inspectFontFile('Gone.ttf', [
 {path:'/system/fonts/Gone.ttf',exists:false,is_symlink:false}
]);
assert.equal(missing.status,'missing');
assert.equal(missing.candidates[0].exists,false);
const dangling = agg.inspectFontFile('Broken.ttf', [
 {path:'/product/fonts/Broken.ttf',exists:false,is_symlink:true,size_bytes:0}
]);
assert.equal(dangling.status,'dangling-symlink');
assert.equal(dangling.candidates[0].symlink,true);
const unverified = agg.inspectFontFile('Unknown.ttf', [
 {path:'/system/fonts/Unknown.ttf',is_symlink:false}
]);
assert.equal(unverified.status,'existence-unverified');
assert.equal(unverified.candidates[0].existenceKnown,false);
const audit = agg.aggregate([
 {path:'/system/etc/fonts.xml',xml:'<familyset><family name="one"><font>Roboto-Regular.ttf</font><font>Gone.ttf</font><font>Broken.ttf</font><font>Unseen.ttf</font></family></familyset>'},
 {path:'/product/etc/fonts.xml',xml:'<familyset><family name="two"><font>Roboto-Regular.ttf</font></family></familyset>'}
], [
 {path:'/system/fonts/Roboto-Regular.ttf',exists:true,is_symlink:false,size_bytes:10},
 {path:'/product/fonts/Roboto-Regular.ttf',exists:true,is_symlink:true,size_bytes:10},
 {path:'/system/fonts/Gone.ttf',exists:false,is_symlink:false,size_bytes:0},
 {path:'/product/fonts/Broken.ttf',exists:false,is_symlink:true,size_bytes:0}
]);
const byName = Object.fromEntries(audit.fontReferenceAudit.map(x=>[x.file,x]));
assert.equal(byName['Roboto-Regular.ttf'].status,'present-in-multiple-source-roots');
assert.equal(byName['Roboto-Regular.ttf'].needsReview,false);
assert.equal(byName['Roboto-Regular.ttf'].candidatePaths.length,2);
assert.equal(byName['Roboto-Regular.ttf'].referenceCount,2);
assert.equal(byName['Gone.ttf'].status,'missing');
assert.equal(byName['Broken.ttf'].status,'dangling-symlink');
assert.equal(byName['Unseen.ttf'].status,'not-in-inventory');
assert.equal(audit.summary.fontReferenceStatusCounts['present-in-multiple-source-roots'],1);
assert.equal(audit.summary.fontReferenceStatusCounts.missing,1);
assert.equal(audit.summary.fontReferenceStatusCounts['dangling-symlink'],1);
const ambiguousSameSource = agg.aggregate([
  { path: '/unknown/fonts.xml', xml: '<familyset><family name="x"><font>Roboto-Regular.ttf</font></family></familyset>' }
], inventory);
assert.equal(ambiguousSameSource.fontReferenceAudit[0].status, 'multiple-candidates');
assert.equal(ambiguousSameSource.fontReferenceAudit[0].needsReview, true);
assert.equal(audit.summary.fontReferenceStatusCounts['not-in-inventory'],1);

assert.throws(()=>agg.aggregate([]),e=>e.code==='PROFILE_SOURCES');
console.log('v4 ROM font profile aggregation tests: PASS');
