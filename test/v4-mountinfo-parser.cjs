'use strict';
const assert = require('node:assert/strict');
const parser = require('../module/webroot/v4/mountinfo-parser.js');
const fixture = [
  '1 0 8:1 / / rw,relatime - ext4 /dev/root rw',
  '20 1 0:42 / /system rw,relatime shared:1 - overlay overlay rw,lowerdir=/system',
  '21 20 8:3 /fonts /system/fonts rw,relatime - ext4 /dev/block/dm-3 rw',
  '22 20 8:4 /path\\040with\\040space /product/fonts rw,relatime master:1 - ext4 /dev/block/dm-4 rw',
  '23 20 0:55 / /vendor rw,relatime - overlay overlay rw',
  '24 20 8:5 / /data/system/theme/fonts rw,nosuid - ext4 /dev/block/dm-5 rw',
  '25 20 8:6 /alternate /system/fonts rw - ext4 /dev/block/dm-6 rw',
  'malformed line'
].join('\n');
const result = parser.parse(fixture);
assert.equal(result.schema, 'omnifont.mountinfo-observation.v1');
assert.equal(result.readOnly, true);
assert.equal(result.namespaceScope, 'current-process-mount-namespace');
const namespaced = parser.parse(fixture, { namespaceId: 'mnt:[12345]' });
assert.equal(namespaced.mountNamespace, 'mnt:[12345]');
assert.equal(result.snapshotScope, 'filtered-target-relevant-mountpoints');
assert.equal(result.mountCount, 7);
const systemFonts = result.targetObservations.find(x => x.target === '/system/fonts');
assert.equal(systemFonts.status, 'exact-mountpoint-observed');
assert.equal(systemFonts.coveringMountpoint, '/system/fonts');
assert.deepEqual(systemFonts.candidateMountIds, [21, 25]);
assert.equal(systemFonts.stackedOrAmbiguous, true);
assert.equal(systemFonts.selection, 'ambiguous-stacked-mounts');
const productFonts = result.targetObservations.find(x => x.target === '/product/fonts');
assert.equal(productFonts.status, 'exact-mountpoint-observed');
assert.equal(productFonts.candidateMountIds[0], 22);
const odmFonts = result.targetObservations.find(x => x.target === '/odm/fonts');
assert.equal(odmFonts.status, 'covered-by-ancestor-mount');
assert.equal(odmFonts.coveringMountpoint, '/');
const system = result.mounts.find(x => x.mountId === 20);
assert.equal(system.filesystemClass, 'overlay-filesystem');
assert.equal(system.targets.find(x => x.target === '/system/fonts').relation, 'ancestor');
const product = result.mounts.find(x => x.mountId === 22);
assert.equal(product.root, '/path with space');
assert.equal(product.mountpoint, '/product/fonts');
assert.equal(product.filesystemClass, 'bind-or-subtree-candidate');
assert.equal(result.interpretation.providerIdentity, 'unknown');
assert.equal(result.interpretation.mountSuccess, 'not-established');
assert.equal(result.malformedRecordCount, 1);
assert.throws(() => parser.parse('x'.repeat(2 * 1024 * 1024 + 1)), e => e.code === 'MOUNTINFO_TOO_LARGE');
assert.throws(() => parser.parse(null), e => e.code === 'MOUNTINFO_INPUT');
const truncated = parser.parse('OMNIFONT_MOUNTINFO_CAPTURE_TRUNCATED');
assert.equal(truncated.complete, false);
assert.equal(truncated.errors[0].code, 'CAPTURE_TRUNCATED');
console.log('v4 mountinfo parser tests: PASS');
