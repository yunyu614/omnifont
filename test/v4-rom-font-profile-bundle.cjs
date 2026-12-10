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
    schema: 'omnifont.profile-dump.v1',
    sources: [
      { path: '/system/etc/fonts.xml', status: 'included', size_bytes: Buffer.byteLength(xml), sha256: 'a'.repeat(64), xml },
      { path: '/vendor/etc/fonts_customization.xml', status: 'too-large', size_bytes: 5000000, sha256: 'b'.repeat(64), xml: null }
    ]
  }
};
const result = bundleApi.analyzeBundle(bundle);
assert.equal(result.ok, true);
assert.equal(result.device.device, 'fixture');
assert.equal(result.sourceStatus.length, 2);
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
const audit = Object.fromEntries(result.analysis.fontReferenceAudit.map(x => [x.file, x]));
assert.equal(audit['Roboto-Regular.ttf'].status, 'multiple-candidates');
assert.equal(audit['Broken.ttf'].status, 'dangling-symlink');
const productCandidate = audit['Roboto-Regular.ttf'].candidates.find(x => x.path === '/product/fonts/Roboto-Regular.ttf');
assert.equal(productCandidate.mountEvidence.inventoryPath.status, 'no-visible-covering-mount');
assert.equal(productCandidate.mountEvidence.resolvedTarget.status, 'candidate-only');
assert.equal(productCandidate.mountEvidence.resolvedTarget.candidates[0].mountId, 41);
assert.equal(productCandidate.mountEvidence.fontSelection, 'not-established');
assert.equal(result.analysis.mountEvidenceSummary.providerIdentity, 'unknown');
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
console.log('v4 profile bundle adapter tests: PASS');
