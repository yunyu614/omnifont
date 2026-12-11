#!/usr/bin/env node
// Host-side validation. A well-formed capture is still not provider certification.
const fs = require('node:fs');
const mountinfo = require('../module/webroot/v4/mountinfo-parser.js');
const preview = require('../module/webroot/v4/xiaomi-target-preview.js');

function analyze(text) {
  const lines = text.split(/\r?\n/);
  if (lines.at(-1) === '') lines.pop();
  const begin = /^BEGIN (boot=[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12} server=[1-9]\d* \d+ mnt:\[\d+\])$/.exec(lines[1] || '');
  if (lines[0] !== 'OMNIFONT_XIAOMI_BASELINE_V1' || !begin || lines.at(-1) !== 'END ' + begin[1]) throw new Error('incomplete or inconsistent capture context');
  const sections = new Map(), props = new Map(), hashes = new Map(), fileMountIds = new Map();
  const names = new Set(['font-status', 'service-font-config', 'sans-serif-chain', 'server-mountinfo']);
  let section = null;
  for (const line of lines.slice(2, -1)) {
    if (section !== null) {
      if (line === 'END ' + section) { section = null; continue; }
      if (/^(?:BEGIN|END|INVALID) /.test(line)) throw new Error('unexpected section marker');
      sections.get(section).push(line);
      continue;
    }
    if (line.startsWith('BEGIN ')) {
      section = line.slice(6);
      if (!names.has(section) || sections.has(section)) throw new Error('unexpected or duplicate section');
      sections.set(section, []);
    } else if (line.startsWith('PROP ')) {
      const p = /^PROP ([a-z0-9._]+)=(.*)$/.exec(line);
      if (!p || props.has(p[1])) throw new Error('invalid or duplicate property');
      props.set(p[1], p[2]);
    } else if (line.startsWith('SHA256 ')) {
      const p = /^SHA256 ([0-9a-f]{64}) (\/\S+)$/.exec(line);
      if (!p || hashes.has(p[2])) throw new Error('invalid or duplicate digest');
      hashes.set(p[2], p[1]);
    } else if (line.startsWith('FD_MOUNT ')) {
      const p = /^FD_MOUNT ([1-9]\d*) (\/\S+)$/.exec(line);
      if (!p || !hashes.has(p[2]) || fileMountIds.has(p[2]) || !Number.isSafeInteger(Number(p[1]))) throw new Error('invalid, unpaired or duplicate file mount ID');
      fileMountIds.set(p[2], Number(p[1]));
    } else if (!/^(?:METAMODULE|MODULE|SKIP_LINK|UNAVAILABLE) /.test(line)) {
      throw new Error('unknown capture record');
    }
  }
  if (section !== null || sections.size !== names.size) throw new Error('missing section');
  const issues = [];
  const probes = [];
  let mounts;
  for (const name of names) {
    const data = sections.get(name).filter(Boolean);
    if (name === 'server-mountinfo') {
      mounts = mountinfo.parse(data.join('\n'));
      if (!mounts.complete) issues.push('mountinfo-malformed-or-truncated');
      if (!mounts.mounts.some(row => row.mountpoint === '/')) issues.push('namespace-root-mount-missing');
      continue;
    }
    const footer = 'CMD_SUCCESS ' + name;
    const complete = data.length >= 2 && data.at(-1) === footer && data.filter(line => line === footer).length === 1;
    if (!complete) issues.push('command-incomplete:' + name);
    if (name !== 'font-status') probes.push({
      probe: name === 'service-font-config' ? 'service-config' : 'named-fallback-chain',
      status: complete ? 'observed' : 'unavailable', text: complete ? data.slice(0, -1).join('\n') : null
    });
  }
  for (const key of ['ro.build.fingerprint', 'ro.product.device', 'ro.build.version.sdk']) if (!props.get(key)) issues.push('empty-property:' + key);
  if (!hashes.size) issues.push('no-readable-file-digests');
  const observation_context = begin[1].replace(/^boot=([^ ]+) server=(\d+) (\d+) mnt:\[(\d+)\]$/, '$1:$2:$3:$4');
  const targetPreview = preview.analyze({ observation_context, probes }, {
    observation_context,
    // Collector deliberately skips link components. A readable direct-path
    // hash gives bytes only; it does not identify a live mount descriptor.
    font_files: [...hashes].map(([device_path, server_sha256]) => ({ device_path, server_sha256,
      canonical_device_path: device_path, server_visible: true }))
  });
  for (const blocker of ['named-fallback-chain-unavailable-or-unrecognized', 'service-config-unavailable-or-unrecognized', 'no-explicit-zh-hans-in-named-chain']) {
    if (targetPreview.blockers.includes(blocker)) issues.push(blocker);
  }
  const mountById = new Map();
  for (const mount of mounts.mounts) {
    mountById.set(mount.mountId, mountById.has(mount.mountId) ? null : mount);
  }
  // Descriptor identity wins over mountpoint order. If the corresponding
  // mountinfo line is absent or incompatible, keep the observation unknown.
  const descriptorMounts = Object.fromEntries([...fileMountIds].map(([path, mountId]) => {
    const mount = mounts.complete ? mountById.get(mountId) : null;
    const covers = mount && (mount.mountpoint === '/' || mount.mountpoint === path || path.startsWith(mount.mountpoint + '/'));
    return [path, { mountId, mountpoint: covers ? mount.mountpoint : null, fsType: covers ? mount.fsType : null,
      root: covers ? mount.root : null, source: covers ? mount.source : null,
      status: covers ? 'descriptor-mount-observed' : 'descriptor-mount-unresolved', providerIdentity: 'unknown' }];
  }));
  return { schema: 'omnifont.xiaomi-baseline-summary.v1', readOnly: true, certified: false, context: begin[1],
    device: props.get('ro.product.device') || null, fingerprint: props.get('ro.build.fingerprint') || null,
    readableFiles: Object.fromEntries(hashes), targetPreview, descriptorMounts, mountCandidates: mounts.targetObservations, issues };
}

if (require.main === module) {
  try {
    if (process.argv.length !== 3) throw new Error('Usage: node tools/check-xiaomi-baseline.cjs CAPTURE.txt');
    const file = process.argv[2];
    if (fs.statSync(file).size > 8 * 1024 * 1024) throw new Error('capture too large');
    const result = analyze(fs.readFileSync(file, 'utf8'));
    console.log(JSON.stringify(result, null, 2));
    process.exitCode = result.issues.length ? 1 : 0;
  } catch (e) { console.error(e.message); process.exitCode = 2; }
}
module.exports = { analyze };
