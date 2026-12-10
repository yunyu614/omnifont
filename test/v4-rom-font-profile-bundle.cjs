'use strict';
const assert = require('node:assert/strict');
const bundleApi = require('../module/webroot/v4/rom-font-profile-bundle.js');
const xml = '<familyset><family name="sans-serif"><font>Roboto-Regular.ttf</font><font>Broken.ttf</font></family></familyset>';
const bundle = {
  schema: 'omnifont.profile-bundle.v1', read_only: true,
  profile: {
    schema: 'omnifont.profile-report.v1',
    device: { manufacturer: 'Xiaomi', device: 'fixture' },
    manager: { name: 'kernelsu' }, rom: { family: 'hyperos', confidence: 'low' },
    mountinfo_status: 'filtered-target-relevant',
    mount_namespace: 'mnt:[12345]',
    collector_pid: 4242,
    mountinfo: '40 1 0:50 / /system rw - overlay overlay rw\n41 40 8:1 /fonts /system/fonts rw - ext4 /dev/block/dm-1 rw',
    font_inventory: [
      { path: '/system/fonts/Roboto-Regular.ttf', exists: true, is_symlink: false, size_bytes: 100 },
      { path: '/product/fonts/Roboto-Regular.ttf', resolved_path: '/system/fonts/Roboto-Regular.ttf', exists: true, is_symlink: true, size_bytes: 100 },
      { path: '/system/fonts/Broken.ttf', exists: false, is_symlink: true, size_bytes: 0 }
    ]
  },
  configuration_dump: {
    runtime_font_config: {
      status: 'service-config-observed', truncated: false,
      text: 'Named Family (sans-serif)\n  Family\n    style = FontStyle {weight=400, slant=0}, path = /data/fonts/files/Roboto-Regular.ttf\n      Font is updated from /system/fonts/Roboto-Regular.ttf\nDump Fallback Families\n  Fallback Family [0]: lang="zh-Hans"\n    style = FontStyle {weight=400, slant=0}, path = /system/fonts/NotoSansCJK-Regular.ttc, index = 2'
    },
    schema: 'omnifont.profile-dump.v1',
    sources: [
      { path: '/system/etc/fonts.xml', status: 'included', size_bytes: Buffer.byteLength(xml), sha256: 'a'.repeat(64), xml },
      { path: '/vendor/etc/fonts_customization.xml', status: 'too-large', size_bytes: 5000000, sha256: 'b'.repeat(64), xml: null },
      { path: '/product/etc/fonts_customization.xml', status: 'included', size_bytes: 160, sha256: 'c'.repeat(64), xml: '<fonts-modification version="1"><family customizationType="new-named-family" name="vendor"><font>Roboto-Regular.ttf</font></family></fonts-modification>' }
    ]
  }
};
const result = bundleApi.analyzeBundle(bundle);
assert.equal(result.ok, true);
assert.equal(result.device.device, 'fixture');
assert.equal(result.sourceStatus.length, 3);
assert.equal(result.runtimeFontObservation.status, 'service-config-observed');
assert.equal(result.runtimeFontObservation.fontEntryCount, 2);
assert.equal(result.runtimeFontObservation.fontEntries[0].family.name, 'sans-serif');
assert.equal(result.runtimeFontObservation.fontEntries[0].updated, true);
assert.equal(result.runtimeFontObservation.fontEntries[0].originalFile, '/system/fonts/Roboto-Regular.ttf');
assert.equal(result.runtimeFontObservation.fontEntries[0].inventoryEvidence.status, 'not-in-inventory');
assert.equal(result.runtimeFontObservation.fontEntries[1].ttcIndex, 2);
assert.equal(result.runtimeFontObservation.fontEntries[1].family.locale, 'zh-Hans');
assert.equal(result.runtimeFontObservation.processTypefaceSelection, 'not-established');
assert.equal(result.runtimeFamilyAssessment.schema, 'omnifont.runtime-family-resolution.v1');
assert.equal(result.runtimeFamilyAssessment.processTypefaceSelection, 'not-established');
assert.ok(result.runtimeFamilyAssessment.families.some(x => x.name === 'sans-serif' && x.status === 'static-family-and-runtime-font-correlated'));
assert.equal(result.fontLoadingSummary.schema, 'omnifont.font-loading-assessment.v1');
assert.equal(result.fontLoadingSummary.stages.configurationParsing, 'parsed-references-observed');
assert.equal(result.fontLoadingSummary.stages.appTypefaceSelection, 'not-established');
assert.equal(result.fontLoadingSummary.stages.glyphRendering, 'not-established');
const loadingByFile = Object.fromEntries(result.fontLoadingAssessment.map(x => [x.file, x]));
assert.equal(loadingByFile['Roboto-Regular.ttf'].configStatus, 'referenced-by-parsed-config');
assert.equal(loadingByFile['Roboto-Regular.ttf'].inventoryStatus, 'multiple-present-candidates');
assert.equal(loadingByFile['Roboto-Regular.ttf'].runtimeStatus, 'runtime-basename-observed');
assert.equal(loadingByFile['Roboto-Regular.ttf'].runtimeMatches[0].originalFile, '/system/fonts/Roboto-Regular.ttf');
assert.equal(loadingByFile['Broken.ttf'].inventoryStatus, 'dangling-symlink');
assert.equal(loadingByFile['Broken.ttf'].runtimeStatus, 'not-observed-in-runtime-config');

assert.equal(result.runtimeFontObservation.fontEntries[0].mountEvidence.path.status, 'no-visible-covering-mount');
assert.equal(result.runtimeFontObservation.fontEntries[1].mountEvidence.path.status, 'candidate-only');
assert.equal(result.runtimeFontObservation.fontEntries[1].mountEvidence.path.coveringMountpoint, '/system/fonts');
assert.equal(result.runtimeFontObservation.fontEntries[1].mountEvidence.mountNamespace, 'mnt:[12345]');
assert.equal(result.sourceStatus[1].status, 'too-large');
assert.equal(result.mountObservation.schema, 'omnifont.mountinfo-observation.v1');
assert.equal(result.mountObservation.mountCount, 2);
assert.equal(result.mountObservation.mountNamespace, 'mnt:[12345]');
assert.equal(result.mountObservation.targetObservations.find(x => x.target === '/system/fonts').status, 'exact-mountpoint-observed');
assert.equal(result.mountObservation.interpretation.mountSuccess, 'not-established');
const oversized = structuredClone(bundle);
oversized.profile.mountinfo = 'x'.repeat(2 * 1024 * 1024 + 1);
const rejectedMountinfo = bundleApi.analyzeBundle(oversized);
assert.equal(rejectedMountinfo.mountObservation.status, 'rejected');
assert.equal(rejectedMountinfo.mountObservation.errorCode, 'MOUNTINFO_TOO_LARGE');
const unavailableRuntime = structuredClone(bundle);
unavailableRuntime.configuration_dump.runtime_font_config = { status: 'permission-denied', text: null, truncated: false };
const unavailableResult = bundleApi.analyzeBundle(unavailableRuntime);
assert.equal(unavailableResult.fontLoadingSummary.stages.runtimeFontManager, 'unavailable');
assert.equal(unavailableResult.fontLoadingAssessment[0].runtimeStatus, 'runtime-evidence-unavailable');
const truncatedRuntime = structuredClone(bundle);
truncatedRuntime.configuration_dump.runtime_font_config.truncated = true;
truncatedRuntime.configuration_dump.runtime_font_config.text = 'Named Family (other)\\n  Font\\n    style = FontStyle {weight=400, slant=0}, path = /system/fonts/Other.ttf';
const truncatedResult = bundleApi.analyzeBundle(truncatedRuntime);
assert.equal(truncatedResult.fontLoadingAssessment.find(x => x.file === 'Broken.ttf').runtimeStatus, 'runtime-not-found-in-truncated-dump');

const audit = Object.fromEntries(result.analysis.fontReferenceAudit.map(x => [x.file, x]));
assert.equal(audit['Roboto-Regular.ttf'].status, 'present-in-multiple-source-roots');
assert.equal(audit['Broken.ttf'].status, 'dangling-symlink');
const productCandidate = audit['Roboto-Regular.ttf'].candidates.find(x => x.path === '/product/fonts/Roboto-Regular.ttf');
assert.equal(productCandidate.mountEvidence.inventoryPath.status, 'no-visible-covering-mount');
assert.equal(productCandidate.mountEvidence.resolvedTarget.status, 'candidate-only');
assert.equal(productCandidate.mountEvidence.resolvedTarget.candidates[0].mountId, 41);
assert.equal(productCandidate.mountEvidence.fontSelection, 'not-established');
assert.equal(result.analysis.mountEvidenceSummary.providerIdentity, 'unknown');
assert.ok(result.analysis.reports[0].warnings.includes('OEM_CUSTOMIZATION_SEMANTICS_UNRESOLVED') === false);
assert.throws(() => bundleApi.analyzeBundle({}), e => e.code === 'PROFILE_BUNDLE_SCHEMA');
const noXml = structuredClone(bundle);
noXml.configuration_dump.sources = [{path:'/system/etc/fonts.xml',status:'too-large',xml:null}];
assert.throws(() => bundleApi.analyzeBundle(noXml), e => e.code === 'PROFILE_BUNDLE_NO_XML');
const customBundle = structuredClone(bundle);
const customXml = '<fonts-modification version="1"><family customizationType="new-named-family" name="vendor-sans"><font>VendorSans.ttf</font></family><alias name="vendor" to="vendor-sans"/></fonts-modification>';
customBundle.configuration_dump.sources.push({
  path: '/product/etc/fonts_customization.xml', status: 'included',
  size_bytes: Buffer.byteLength(customXml), sha256: 'c'.repeat(64), xml: customXml
});
customBundle.profile.font_inventory.push({
  path: '/product/fonts/VendorSans.ttf', exists: true, is_symlink: false, size_bytes: 64
});
const customResult = bundleApi.analyzeBundle(customBundle);
const customReport = customResult.analysis.reports.find(x => x.rootKind === 'fonts-modification' && x.families.some(family => family.name === 'vendor-sans'));
assert.ok(customReport);
assert.equal(customReport.families[0].customizationType, 'new-named-family');
assert.equal(customReport.families[0].fonts[0].inventory.status, 'present');
assert.equal(customReport.warnings.includes('CUSTOMIZATION_SOURCE_ROOT_MISMATCH_OR_UNSUPPORTED'), false);
console.log('v4 profile bundle adapter tests: PASS');
