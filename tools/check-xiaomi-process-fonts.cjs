#!/usr/bin/env node
// Check Android /proc/<pid>/root captures. Bytes observed through a process
// root are not proof of what its already mmap'ed renderer actually uses.
'use strict';
const fs = require('node:fs');
const REQUIRED = ['system_server', 'com.android.systemui', 'com.android.settings'];
const PATH = /^\/(system|system_ext|product)\/fonts\/[A-Za-z0-9][A-Za-z0-9_.+-]*\.(ttf|otf|ttc)$/;
const SHA = /^[0-9a-f]{64}$/;

function analyze(text, target, expectedSha) {
  if (!PATH.test(target) || !SHA.test(expectedSha)) throw new Error('Invalid font path or SHA-256');
  const rows = new Map();
  let current = null;
  let font = null;
  const issues = [];
  const lines = text.split(/\r?\n/).filter(Boolean);
  let bootId = null;
  if (lines[0]?.startsWith('BOOT ') || lines.at(-1)?.startsWith('END_BOOT ')) {
    const opening = /^BOOT ([0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12})$/.exec(lines.shift());
    if (!opening || lines.pop() !== `END_BOOT ${opening[1]}`) throw new Error('Incomplete or inconsistent boot framing');
    bootId = opening[1];
  }
  for (const line of lines) {
    const begin = /^BEGIN (\S+) ([1-9]\d*) (mnt:\[\d+\])$/.exec(line);
    if (begin) {
      if (current || rows.has(begin[1]) || !REQUIRED.includes(begin[1])) throw new Error('Invalid or duplicate process section');
      current = { name: begin[1], pid: begin[2], namespace: begin[3], fonts: new Map(), stable: false };
      rows.set(current.name, current);
      continue;
    }
    if (!current) throw new Error('Record outside process section');
    if (line === `STABLE ${current.name}`) {
      current.stable = true;
      current = null;
      font = null;
      continue;
    }
    if (line.startsWith('FONT ')) {
      const f = /^FONT (\S+) ([1-9]\d*) ([0-9a-f]{64})$/.exec(line);
      if (!f || !PATH.test(f[1]) || current.fonts.has(f[1])) throw new Error('Invalid or duplicate font row');
      font = { sha256: f[3], mountId: f[2], mountpoint: null, fsType: null, source: null };
      current.fonts.set(f[1], font);
      continue;
    }
    const mount = /^(\/\S*) (\S+) (\S+)$/.exec(line);
    if (!mount || !font || font.mountpoint) throw new Error('Invalid or duplicate descriptor mount row');
    [font.mountpoint, font.fsType, font.source] = mount.slice(1);
  }
  const result = { schema: 'omnifont.xiaomi-process-font-observation.v1', target, expectedSha, bootId, readOnly: true,
    certified: false, glyphSelectionVerified: false, observations: [], issues };
  for (const name of REQUIRED) {
    const process = rows.get(name);
    if (!process?.stable) { issues.push(`${name}:process-context-not-stable`); continue; }
    const row = process.fonts.get(target);
    const covers = row?.mountpoint && (row.mountpoint === '/' || row.mountpoint === target || target.startsWith(row.mountpoint + '/'));
    if (!covers) issues.push(`${name}:descriptor-mount-unresolved`);
    if (row?.sha256 !== expectedSha) issues.push(`${name}:expected-bytes-not-observed`);
    result.observations.push({ name, namespace: process.namespace, file: row || null, descriptorMountResolved: Boolean(covers) });
  }
  const shapes = new Set(result.observations.map(({ file, descriptorMountResolved }) => descriptorMountResolved
    ? JSON.stringify([file.mountpoint, file.fsType, file.source]) : null));
  result.mountLayerComparison = shapes.has(null) || result.observations.length !== REQUIRED.length ? 'unknown' : shapes.size === 1 ? 'same-mount-shape' : 'different-mount-shapes';
  result.status = issues.length ? 'incomplete-or-inconsistent' : 'expected-bytes-observed';
  return result;
}

if (require.main === module) {
  try {
    if (process.argv.length !== 5) throw new Error('Usage: node tools/check-xiaomi-process-fonts.cjs CAPTURE TARGET EXPECTED_SHA256');
    const [file, target, sha] = process.argv.slice(2);
    const s = fs.statSync(file);
    if (!s.isFile() || s.size > 128 * 1024) throw new Error('Invalid capture file');
    const result = analyze(fs.readFileSync(file, 'utf8'), target, sha);
    console.log(JSON.stringify(result, null, 2));
    process.exitCode = result.issues.length ? 1 : 0;
  } catch (error) { console.error(error.message); process.exitCode = 2; }
}
module.exports = { analyze };
