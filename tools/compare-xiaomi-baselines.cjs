#!/usr/bin/env node
// Offline comparison only. Inputs are observations, not write permits.
const fs = require('node:fs');
const { analyze } = require('./check-xiaomi-baseline.cjs');
const digest = value => typeof value === 'string' && /^[a-f0-9]{64}$/.test(value);
const boot = context => /^boot=(\S+) server=/.exec(context || '')?.[1];

function compare(captures, target, expectedOverlay) {
  if (!Array.isArray(captures) || captures.length !== 3) throw new Error('Expected stock, overlay and restored captures');
  if (!/^\/(system|system_ext|product)\/fonts\/[A-Za-z0-9][A-Za-z0-9_.+-]*\.(ttf|otf)$/.test(target) || !digest(expectedOverlay)) throw new Error('Invalid target or overlay SHA-256');
  const out = { schema: 'omnifont.xiaomi-baseline-comparison.v1', readOnly: true, certified: false, target, issues: [], phases: {} };
  const names = ['stock', 'overlay', 'restored'];
  const first = captures[0];
  const boots = captures.map(c => boot(c.context));
  if (boots.some(b => !b) || new Set(boots).size !== 3) out.issues.push('distinct-boots-not-established');
  for (let i = 0; i < captures.length; i++) {
    const c = captures[i], phase = names[i];
    if (c.issues.length) out.issues.push(`${phase}:capture-incomplete`);
    if (!first.device || !first.fingerprint || c.device !== first.device || c.fingerprint !== first.fingerprint) out.issues.push(`${phase}:device-build-mismatch`);
    const sha = c.readableFiles[target], mount = c.descriptorMounts[target];
    const references = c.targetPreview.candidates.filter(row => row.path === target && row.face === 0 &&
      row.serviceReferences.some(ref => ref.face === 0));
    if (!references.length) out.issues.push(`${phase}:target-face-not-observed`);
    if (!digest(sha)) out.issues.push(`${phase}:target-hash-missing`);
    if (mount?.status !== 'descriptor-mount-observed') out.issues.push(`${phase}:descriptor-mount-unresolved`);
    out.phases[phase] = { sha256: sha || null, mount: mount || null };
  }
  const { stock, overlay, restored } = out.phases;
  if (overlay.sha256 !== expectedOverlay || stock.sha256 === expectedOverlay) out.issues.push('overlay-bytes-not-established');
  if (stock.sha256 !== restored.sha256) out.issues.push('restored-bytes-differ');
  // Mount IDs are local to one boot; do not compare their numeric IDs across boots.
  const mountShape = m => m && JSON.stringify([m.mountpoint, m.fsType, m.root, m.source]);
  if (mountShape(stock.mount) !== mountShape(restored.mount)) out.issues.push('restored-mount-shape-differs');
  if (mountShape(stock.mount) === mountShape(overlay.mount)) out.issues.push('overlay-layer-not-distinguished');
  out.status = out.issues.length ? 'incomplete-or-inconsistent' : 'byte-and-mount-observations-consistent';
  out.unverified = ['same-physical-device', 'provider-ownership-and-timing', 'native-rendering', 'recovery-from-failed-boot'];
  return out;
}

if (require.main === module) {
  try {
    if (process.argv.length !== 7) throw new Error('Usage: node tools/compare-xiaomi-baselines.cjs STOCK OVERLAY RESTORED TARGET OVERLAY_SHA256');
    const [, , ...args] = process.argv;
    const captures = args.slice(0, 3).map(file => {
      const info = fs.statSync(file);
      if (!info.isFile() || info.size > 8 * 1024 * 1024) throw new Error('invalid capture file');
      return analyze(fs.readFileSync(file, 'utf8'));
    });
    const result = compare(captures, args[3], args[4]);
    console.log(JSON.stringify(result, null, 2));
    process.exitCode = result.issues.length ? 1 : 0;
  } catch (error) { console.error(error.message); process.exitCode = 2; }
}
module.exports = { compare };
