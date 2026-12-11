#!/usr/bin/env node
// Offline candidate-screen, not a renderer or device acceptance.
// Compares table inventory, metrics and BMP CJK coverage with a baseline.
'use strict';
const fs = require('node:fs');
const { parse, glyphMappings } = require('../module/webroot/v4/font-parser.js');

const TAGS = ['head', 'hhea', 'maxp', 'OS/2', 'cmap', 'name', 'post', 'GSUB', 'GPOS', 'GDEF', 'vhea', 'vmtx', 'fvar', 'CFF ', 'glyf', 'loca'];
function read(file, max = 64 * 1024 * 1024) {
  const s = fs.statSync(file);
  if (!s.isFile() || s.size > max) throw new Error(`${file}: unsupported size`);
  return fs.readFileSync(file);
}
function tablesOf(buf) {
  if (buf.readUInt32BE(0) === 0x74746366) return new Set();
  const n = buf.readUInt16BE(4), set = new Set();
  for (let i = 0; i < n; i++) set.add(buf.toString('latin1', 12 + i * 16, 16 + i * 16));
  return set;
}
function hhea(buf) {
  const set = tablesOf(buf);
  let off = -1;
  const n = buf.readUInt16BE(4);
  for (let i = 0; i < n; i++) if (buf.toString('latin1', 12 + i * 16, 16 + i * 16) === 'hhea') off = buf.readUInt32BE(12 + i * 16 + 8);
  if (off < 0) return null;
  return { ascender: buf.readInt16BE(off + 4), descender: buf.readInt16BE(off + 6), lineGap: buf.readInt16BE(off + 8) };
}
function coverage(buf) {
  const out = { total: 0, missing: [], outOfRange: [], distinctGlyphs: 0 };
  const range = [];
  for (let cp = 0x4e00; cp <= 0x9fff; cp++) range.push(cp);
  const report = parse(buf), glyphCount = report.faces[0].glyphCount;
  const glyphs = new Set();
  for (let i = 0; i < range.length; i += 500) {
    const batch = range.slice(i, i + 500);
    let result;
    try { result = glyphMappings(buf, 0, batch); } catch (e) { throw new Error(`cmap ${e.code || e.message}`); }
    for (const m of result.mappings) {
      out.total++;
      if (m.status === 'missing' || m.status === 'unverified') { if (out.missing.length < 8) out.missing.push(m.codepoint); }
      else if (m.glyphId >= glyphCount) { if (out.outOfRange.length < 8) out.outOfRange.push(m.codepoint); }
      else glyphs.add(m.glyphId);
    }
  }
  out.distinctGlyphs = glyphs.size;
  return out;
}
function describe(file) {
  const buf = read(file), report = parse(buf), face = report.faces[0], set = tablesOf(buf);
  return {
    file, format: report.format, unitsPerEm: face.unitsPerEm, glyphCount: face.glyphCount,
    weight: face.weightClass, italic: face.italic, names: { family: face.family, postScriptName: face.postScriptName, subfamily: face.subfamily },
    hhea: hhea(buf), tables: TAGS.filter(t => set.has(t)), missingTables: ['head', 'hhea', 'maxp', 'cmap', 'name', 'OS/2'].filter(t => !set.has(t)),
    coverage: coverage(buf)
  };
}
if (require.main === module) {
  try {
    if (process.argv.length < 3) throw new Error('Usage: node tools/diagnose-candidate-font.cjs BASELINE CANDIDATE...');
    const [, , baseline, ...candidates] = process.argv;
    const base = describe(baseline);
    console.log(JSON.stringify({ baseline: base }, null, 2));
    for (const file of candidates) {
      const c = describe(file);
      c.deltaVsBaseline = {
        glyphCount: c.glyphCount - base.glyphCount,
        unitsPerEm: c.unitsPerEm - base.unitsPerEm,
        missingCjk: c.coverage.missing.length,
        outOfRangeGlyphs: c.coverage.outOfRange.length,
        missingTables: c.missingTables
      };
      console.log(JSON.stringify(c, null, 2));
    }
  } catch (e) { console.error(e.message); process.exitCode = 2; }
}
