const assert = require('node:assert/strict');
const { analyze } = require('../module/webroot/v4/xiaomi-target-preview.js');
const vf = '/product/fonts/MiSansVF.ttf', ttc = '/system/fonts/NotoSansCJK-Regular.ttc';
const latin = '/system/fonts/Roboto-Regular.ttf';
const f = (path, fields = '') => `FontStyle { weight=400, slant=0 }, path = ${path}${fields}`;
const config = [
  'Named Family List', '  Named Family (sans-serif)', '    Family', `      style = ${f(latin)}`,
  'Dump Fallback Families', '  Fallback Family [0]: lang="zh-Hans"',
  `     style = ${f(vf, ", axes = 'wght' 330, 'wdth' 90, rev=1.000")}`,
  `     style = ${f(ttc, ', index = 2')}`,
  '  Fallback Family [1]: lang="zh-Hant,zh-Bopo"', `     style = ${f(ttc, ', index = 3')}`,
  'Dump Family Aliases'
].join('\n');
const chain = [
  'Family:', `  ${f(latin)}`, 'Family: langTag = zh-Hans-CN',
  `  ${f(vf, ', axes = "\'wght\' 330, \'wdth\' 90"')}`, `  ${f(ttc, ', index = 2')}`,
  'Family: langTag = zh-Hant,zh-Bopo', `  ${f(ttc, ', index = 3')}`,
  'Family: langTag = zh', `  ${f('/product/fonts/MiSansL3.otf')}`
].join('\n');
const probe = (name, text) => ({probe:name, text, status:'observed'});
const observation_context='12345678-1234-1234-1234-123456789abc:1234:77:2';
const snap = {observation_context,probes:[probe('service-config',config),probe('named-fallback-chain',chain)]};
const row = (device_path, extra = {}) => ({ device_path, canonical_device_path: device_path, server_visible: true, server_sha256: 'a'.repeat(64), ...extra });
const visibility = {observation_context,font_files:[row(ttc),row('/system/fonts/MiSansVF.ttf')],partition_font_files:[row(vf)]};
const report = analyze(snap,visibility);
assert.equal(report.writable,false);
assert.deepEqual(report.candidates.map(c => c.path), [vf,ttc]);
assert.match(report.candidates[0].axes, /'wght' 330, 'wdth' 90/);
assert.equal(report.candidates[0].serviceReferences[0].axes, "'wght' 330, 'wdth' 90");
assert.deepEqual(report.candidates[1].serviceReferences.map(r=>r.face),[2,3]);
assert(report.candidates[1].blockers.includes('shared-multi-face-file'));
assert.equal(report.candidates[0].serverSha256,'a'.repeat(64));
assert.equal(analyze(snap,{font_files:visibility.font_files}).candidates[0].serverSha256,null);
assert.equal(analyze(snap,{observation_context,partition_font_files:[row(vf),row(vf)]}).candidates[0].serverSha256,null);
assert(analyze(snap,{observation_context,partition_font_files:[row(vf,{symlink_target:'/other'})]}).candidates[0].blockers.includes('canonical-alias-ownership-not-established'));
assert.equal(analyze(snap,{observation_context,partition_font_files:[row(vf,{server_sha256:''})]}).candidates[0].serverSha256,null);
const stale = analyze(snap,{...visibility, observation_context:observation_context.replace(':77:',':78:')});
assert(stale.blockers.includes('boot-or-system-server-context-not-matched'));
assert.equal(stale.candidates[0].serverSha256,null);
const broken = analyze({probes:[snap.probes[0],probe('named-fallback-chain',chain+'\nnoise')]},visibility);
assert.deepEqual(broken.candidates,[]);
assert(broken.blockers.includes('named-fallback-chain-unavailable-or-unrecognized'));
const wrongFace = analyze({probes:[probe('service-config',config.replace('index = 2','index = 4')),snap.probes[1]]},visibility);
assert(wrongFace.candidates[1].blockers.includes('exact-path-and-face-not-in-service-config'));
console.log('v4 Xiaomi target preview: PASS');
