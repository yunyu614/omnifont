#!/usr/bin/env node
// Host-side only; this read-only diagnostic is not shipped in the module ZIP.
const fs = require('node:fs');
const { createHash } = require('node:crypto');
const { compare } = require('../module/webroot/v4/xiaomi-font-compatibility.js');
function readBounded(path, max) {
  const fd = fs.openSync(path, fs.constants.O_RDONLY | fs.constants.O_NONBLOCK);
  try {
    const stat = fs.fstatSync(fd);
    if (!stat.isFile() || !stat.size || stat.size > max) throw new Error('Unsupported or oversized input');
    const bytes = Buffer.alloc(stat.size);
    let at = 0;
    while (at < bytes.length) {
      const n = fs.readSync(fd, bytes, at, bytes.length - at, null);
      if (!n) throw new Error('Input changed during read');
      at += n;
    }
    if (fs.readSync(fd, Buffer.alloc(1), 0, 1, null)) throw new Error('Input grew during read');
    return bytes;
  } finally { fs.closeSync(fd); }
}
try {
  if (process.argv.length !== 4) throw new Error('Usage: node tools/check-xiaomi-font.cjs FONT REQUIREMENTS.json');
  const requirements = JSON.parse(readBounded(process.argv[3], 32768).toString('utf8'));
  if (!requirements || typeof requirements !== 'object' || Array.isArray(requirements)) throw new Error('Expected requirements object');
  const input = readBounded(process.argv[2], 64 * 1024 * 1024);
  const report = compare(input, requirements);
  console.log(JSON.stringify({ sourceSha256: createHash('sha256').update(input).digest('hex'), ...report }, null, 2));
  process.exitCode = report.status === 'blocked' ? 1 : 0;
} catch (error) {
  console.error(error.message);
  process.exitCode = 2;
}
