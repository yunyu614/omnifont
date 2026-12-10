/* OmniFont v4 SFNT/TTC parser.
 * Pure JavaScript: no Node APIs, network, or third-party dependencies.
 * Safe for browser File/ArrayBuffer input and Node unit tests.
 */
(function (root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  if (root) root.OmniFontFontParser = api;
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';

  const MAX_FACES = 64;
  const MAX_TABLES = 256;
  const MAX_CMAP_RANGES = 200000;

  function fail(code, message) {
    const e = new Error(message);
    e.code = code;
    throw e;
  }

  function viewOf(input) {
    if (input instanceof ArrayBuffer) return new DataView(input);
    if (ArrayBuffer.isView(input)) return new DataView(input.buffer, input.byteOffset, input.byteLength);
    fail('INVALID_INPUT', 'Expected ArrayBuffer or typed array');
  }

  function tag(v, o) {
    return String.fromCharCode(v.getUint8(o), v.getUint8(o + 1), v.getUint8(o + 2), v.getUint8(o + 3));
  }

  function u16(v, o) { if (o < 0 || o + 2 > v.byteLength) fail('TRUNCATED', 'Unexpected end of font'); return v.getUint16(o, false); }
  function i16(v, o) { if (o < 0 || o + 2 > v.byteLength) fail('TRUNCATED', 'Unexpected end of font'); return v.getInt16(o, false); }
  function u32(v, o) { if (o < 0 || o + 4 > v.byteLength) fail('TRUNCATED', 'Unexpected end of font'); return v.getUint32(o, false); }

  function decodeName(bytes, platform, encoding) {
    if (platform === 0 || platform === 3) {
      let s = '';
      for (let i = 0; i + 1 < bytes.length; i += 2) s += String.fromCharCode((bytes[i] << 8) | bytes[i + 1]);
      return s.replace(/\u0000/g, '').trim();
    }
    if (typeof TextDecoder !== 'undefined') {
      try { return new TextDecoder('windows-1252').decode(new Uint8Array(bytes)).replace(/\u0000/g, '').trim(); } catch (_) {}
    }
    return String.fromCharCode.apply(null, bytes).replace(/\u0000/g, '').trim();
  }

  function parseName(v, base, tables) {
    const t = tables.name;
    if (!t || t.length < 6) return {};
    const n = u16(v, t.offset + 2);
    const strings = t.offset + u16(v, t.offset + 4);
    const result = {};
    const priority = {};
    const keys = { 1: 'family', 2: 'subfamily', 4: 'fullName', 6: 'postScriptName', 16: 'typographicFamily', 17: 'typographicSubfamily' };
    for (let i = 0; i < Math.min(n, 512); i++) {
      const p = t.offset + 6 + i * 12;
      if (p + 12 > t.offset + t.length) break;
      const platform = u16(v, p), encoding = u16(v, p + 2), language = u16(v, p + 4);
      const id = u16(v, p + 6), len = u16(v, p + 8), off = u16(v, p + 10);
      const key = keys[id];
      if (!key || strings + off + len > t.offset + t.length) continue;
      const rank = (platform === 3 ? 20 : platform === 0 ? 15 : 0) + (language === 0x409 || language === 0 ? 5 : 0);
      if (priority[key] !== undefined && priority[key] >= rank) continue;
      const bytes = [];
      for (let j = 0; j < len; j++) bytes.push(v.getUint8(strings + off + j));
      const value = decodeName(bytes, platform, encoding);
      if (value) { result[key] = value; priority[key] = rank; }
    }
    return result;
  }

  function cmapCoverage(v, table) {
    if (!table || table.length < 4) return { formats: [], codepoints: null, ranges: 0, warnings: ['CMAP_MISSING'] };
    const base = table.offset, limit = base + table.length, count = u16(v, base + 2), formats = [];
    if (4 + count * 8 > table.length) fail('INVALID_CMAP', 'Truncated cmap encoding records');
    let best = null, bestScore = -1;
    for (let i = 0; i < Math.min(count, 128); i++) {
      const p = base + 4 + i * 8, platform = u16(v, p), encoding = u16(v, p + 2), off = u32(v, p + 4);
      const sub = base + off;
      if (off < 4 + count * 8 || sub + 2 > limit) continue;
      const format = u16(v, sub);
      if (!formats.includes(format)) formats.push(format);
      const score = (format === 12 ? 100 : format === 4 ? 80 : 0) + (platform === 3 ? 5 : 0) + (encoding === 10 ? 3 : 0);
      if (score > bestScore && (format === 4 || format === 12)) best = { sub, format }, bestScore = score;
    }
    if (!best) return { formats, codepoints: null, ranges: 0, warnings: ['CMAP_UNSUPPORTED'] };
    let total = 0, ranges = 0, warnings = [];
    if (best.format === 12) {
      const length = u32(v, best.sub + 4), n = u32(v, best.sub + 12);
      if (length < 16 || best.sub + length > limit || n > MAX_CMAP_RANGES || 16 + n * 12 > length) fail('INVALID_CMAP', 'Invalid cmap format 12 bounds');
      let previousEnd = -1;
      for (let i = 0; i < n; i++) {
        const p = best.sub + 16 + i * 12, first = u32(v, p), last = u32(v, p + 4), glyph = u32(v, p + 8);
        if (last < first || last > 0x10ffff || first <= previousEnd || glyph + (last - first) > 0xffffffff) fail('INVALID_CMAP', 'Invalid or overlapping cmap format 12 group');
        previousEnd = last;
        if (glyph === 0) warnings.push('CMAP_GROUP_STARTS_WITH_NOTDEF');
        total += last - first + 1; ranges++;
      }
    } else {
      const length = u16(v, best.sub + 2), segCountX2 = u16(v, best.sub + 6), segCount = segCountX2 / 2;
      if (!Number.isInteger(segCount) || segCount < 1 || segCount > 8192 || length < 16 + segCount * 8 || best.sub + length > limit) fail('INVALID_CMAP', 'Invalid cmap format 4 bounds');
      const endBase = best.sub + 14, reserved = endBase + segCount * 2;
      const startBase = reserved + 2, deltaBase = startBase + segCount * 2, rangeBase = deltaBase + segCount * 2;
      if (rangeBase + segCount * 2 > best.sub + length || u16(v, reserved) !== 0) fail('INVALID_CMAP', 'Invalid cmap format 4 arrays');
      let previousEnd = -1;
      for (let i = 0; i < segCount; i++) {
        const end = u16(v, endBase + i * 2), start = u16(v, startBase + i * 2);
        const delta = i16(v, deltaBase + i * 2), rangeOffset = u16(v, rangeBase + i * 2);
        if (end < start || start <= previousEnd) fail('INVALID_CMAP', 'Unsorted or overlapping cmap format 4 segments');
        previousEnd = end;
        if (rangeOffset) {
          const word = rangeBase + i * 2, firstGlyph = word + rangeOffset;
          const lastGlyph = firstGlyph + (end - start) * 2;
          if (firstGlyph < rangeBase + segCount * 2 || lastGlyph + 2 > best.sub + length) fail('INVALID_CMAP', 'cmap format 4 glyph array outside subtable');
        }
        if (end !== 0xffff) { total += end - start + 1; ranges++; }
        if (delta === 0 && rangeOffset === 0) warnings.push('CMAP_ZERO_DELTA_SEGMENT');
      }
      if (u16(v, endBase + (segCount - 1) * 2) !== 0xffff) warnings.push('CMAP_SENTINEL_MISSING');
    }
    return { formats, codepoints: Math.min(total, 0x110000), ranges, warnings };
  }

  function fixed16(v, o) { return i16(v, o) + u16(v, o + 2) / 65536; }

  function parseFvar(v, t) {
    if (!t) return null;
    if (t.length < 16) fail('INVALID_FVAR', 'Truncated fvar header');
    const base = t.offset, major = u16(v, base), minor = u16(v, base + 2);
    const axesOffset = u16(v, base + 4), axisCount = u16(v, base + 8), axisSize = u16(v, base + 10);
    const instanceCount = u16(v, base + 12), instanceSize = u16(v, base + 14);
    if (major !== 1 || axesOffset < 16 || axisCount > 64 || axisSize < 20 || instanceCount > 4096 || instanceSize < 4 + axisCount * 4) fail('INVALID_FVAR', 'Invalid fvar dimensions');
    if (axesOffset + axisCount * axisSize > t.length || axesOffset + axisCount * axisSize + instanceCount * instanceSize > t.length) fail('INVALID_FVAR', 'fvar records outside table');
    const axes = [], tags = new Set();
    for (let i = 0; i < axisCount; i++) {
      const p = base + axesOffset + i * axisSize, axisTag = tag(v, p);
      const min = fixed16(v, p + 4), def = fixed16(v, p + 8), max = fixed16(v, p + 12);
      if (tags.has(axisTag) || !(min <= def && def <= max)) fail('INVALID_FVAR', 'Duplicate axis or invalid axis range');
      tags.add(axisTag);
      axes.push({ tag: axisTag, min, default: def, max, flags: u16(v, p + 16), nameId: u16(v, p + 18) });
    }
    const instances = [];
    for (let i = 0; i < instanceCount; i++) {
      const p = base + axesOffset + axisCount * axisSize + i * instanceSize, nameId = u16(v, p), flags = u16(v, p + 2), coordinates = {};
      for (let j = 0; j < axes.length; j++) {
        const value = fixed16(v, p + 4 + j * 4), axis = axes[j];
        if (value < axis.min || value > axis.max) fail('INVALID_FVAR', 'Instance coordinate outside axis range');
        coordinates[axis.tag] = value;
      }
      instances.push({ nameId, flags, coordinates });
    }
    return { version: major + '.' + minor, axes, instances };
  }

  function parseAvar(v, t, axes) {
    if (!t) return null;
    if (t.length < 8) fail('INVALID_AVAR', 'Truncated avar header');
    const base = t.offset, major = u16(v, base), axisCount = u16(v, base + 6);
    if (major !== 1 || axisCount !== axes.length) fail('INVALID_AVAR', 'avar axis count does not match fvar');
    let p = base + 8;
    const mappings = [];
    for (let i = 0; i < axisCount; i++) {
      if (p + 2 > base + t.length) fail('INVALID_AVAR', 'Truncated avar segment map');
      const n = u16(v, p); p += 2;
      if (n < 3 || n > 4096 || p + n * 4 > base + t.length) fail('INVALID_AVAR', 'Invalid avar segment map size');
      const points = []; let prev = -Infinity, prevTo = -Infinity;
      for (let j = 0; j < n; j++, p += 4) {
        const from = fixed16(v, p), to = fixed16(v, p + 2);
        if (from < -1 || from > 1 || to < -1 || to > 1 || from <= prev || to < prevTo) fail('INVALID_AVAR', 'Invalid avar mapping order');
        prev = from; prevTo = to; points.push({ from, to });
      }
      mappings.push({ axis: axes[i].tag, points });
    }
    return mappings;
  }

  function parseStat(v, t) {
    if (!t) return null;
    if (t.length < 18) fail('INVALID_STAT', 'Truncated STAT header');
    const base = t.offset, major = u16(v, base), minor = u16(v, base + 2);
    const axisSize = u16(v, base + 4), axisCount = u16(v, base + 6), axisOffset = u32(v, base + 8);
    const valueCount = u16(v, base + 12), valueOffset = u32(v, base + 14);
    if (major !== 1 || axisCount > 64 || axisSize < 8 || axisOffset + axisCount * axisSize > t.length || valueCount > 4096 || (valueCount && (valueOffset + valueCount * 2 > t.length))) fail('INVALID_STAT', 'Invalid STAT dimensions');
    const axes = [];
    for (let i = 0; i < axisCount; i++) {
      const p = base + axisOffset + i * axisSize;
      axes.push({ tag: tag(v, p), nameId: u16(v, p + 4), ordering: u16(v, p + 6) });
    }
    const axisValueOffsets = [];
    for (let i = 0; i < valueCount; i++) {
      const relative = u16(v, base + valueOffset + i * 2);
      if (relative + 8 > t.length) fail('INVALID_STAT', 'STAT axis value outside table');
      axisValueOffsets.push(relative);
    }
    return { version: major + '.' + minor, axes, axisValueCount: valueCount, axisValueOffsets };
  }

  function qualityReport(face) {
    const warnings = [];
    if (!face.family || face.family === 'Unknown family') warnings.push('FONT_FAMILY_MISSING');
    if (!face.subfamily || face.subfamily === 'Unknown style') warnings.push('FONT_SUBFAMILY_MISSING');
    if (face.weightClass !== null && (face.weightClass < 1 || face.weightClass > 1000)) warnings.push('FONT_WEIGHT_OUT_OF_RANGE');
    if (face.widthClass !== null && (face.widthClass < 1 || face.widthClass > 9)) warnings.push('FONT_WIDTH_OUT_OF_RANGE');
    if (face.unitsPerEm !== null && (face.unitsPerEm < 16 || face.unitsPerEm > 16384)) warnings.push('FONT_UNITS_PER_EM_SUSPICIOUS');
    if (face.glyphCount !== null && face.glyphCount < 2) warnings.push('FONT_GLYPH_COUNT_LOW');
    if (face.estimatedCodepointCoverage === null) warnings.push('FONT_CMAP_UNAVAILABLE');
    else if (face.estimatedCodepointCoverage < 128) warnings.push('FONT_COVERAGE_VERY_LOW');
    return { status: warnings.length ? 'warning' : 'no-obvious-issues', warnings, blocking: [] };
  }

  function parseFace(v, offset, faceIndex, ttc) {
    const sig = tag(v, offset);
    if (!['\u0000\u0001\u0000\u0000', 'OTTO', 'true', 'typ1'].includes(sig)) fail('UNSUPPORTED_SIGNATURE', 'Unsupported SFNT signature: ' + sig);
    const count = u16(v, offset + 4);
    if (count < 1 || count > MAX_TABLES) fail('INVALID_TABLES', 'Invalid SFNT table count');
    const directory = offset + 12;
    if (directory + count * 16 > v.byteLength) fail('TRUNCATED', 'Truncated SFNT directory');
    const tables = Object.create(null);
    for (let i = 0; i < count; i++) {
      const p = directory + i * 16, name = tag(v, p), tableOffset = u32(v, p + 8), length = u32(v, p + 12);
      if (tableOffset + length > v.byteLength) fail('TRUNCATED_TABLE', 'Table outside file: ' + name);
      tables[name] = { offset: tableOffset, length };
    }
    const names = parseName(v, offset, tables);
    const os2 = tables['OS/2'];
    const weight = os2 && os2.length >= 6 ? u16(v, os2.offset + 4) : null;
    const width = os2 && os2.length >= 8 ? u16(v, os2.offset + 6) : null;
    const fsSelection = os2 && os2.length >= 64 ? u16(v, os2.offset + 62) : null;
    const head = tables.head;
    const unitsPerEm = head && head.length >= 20 ? u16(v, head.offset + 18) : null;
    const maxp = tables.maxp;
    const glyphs = maxp && maxp.length >= 6 ? u16(v, maxp.offset + 4) : null;
    const cmap = cmapCoverage(v, tables.cmap);
    const fvar = parseFvar(v, tables.fvar);
    const avar = parseAvar(v, tables.avar, fvar ? fvar.axes : []);
    const stat = parseStat(v, tables.STAT);
    const face = {
      index: faceIndex, offset, container: ttc ? 'TTC' : 'SFNT', signature: sig,
      family: names.typographicFamily || names.family || names.fullName || 'Unknown family',
      subfamily: names.typographicSubfamily || names.subfamily || 'Unknown style',
      fullName: names.fullName || null, postScriptName: names.postScriptName || null,
      weightClass: weight, widthClass: width, italic: fsSelection === null ? null : !!(fsSelection & 1),
      unitsPerEm, glyphCount: glyphs, cmapFormats: cmap.formats,
      estimatedCodepointCoverage: cmap.codepoints, cmapRangeCount: cmap.ranges,
      cmapWarnings: cmap.warnings || [], variableFont: !!fvar, fvar, avar, stat,
      tables: Object.keys(tables).sort()
    };
    face.quality = qualityReport(face);
    return face;
  }

  function parse(input) {
    const v = viewOf(input);
    if (v.byteLength < 12) fail('TRUNCATED', 'File is too small to be an SFNT font');
    const signature = tag(v, 0);
    if (signature === 'ttcf') {
      if (v.byteLength < 12) fail('TRUNCATED', 'Truncated TTC header');
      const version = u32(v, 4), count = u32(v, 8);
      if (count < 1 || count > MAX_FACES || 12 + count * 4 > v.byteLength) fail('INVALID_TTC', 'Invalid TTC face count');
      const faces = [];
      for (let i = 0; i < count; i++) faces.push(parseFace(v, u32(v, 12 + i * 4), i, true));
      return { ok: true, format: 'TTC', version: '0x' + version.toString(16), faceCount: faces.length, faces };
    }
    const face = parseFace(v, 0, 0, false);
    return { ok: true, format: 'SFNT', faceCount: 1, faces: [face] };
  }

  return { parse, version: '0.2.0', supported: ['TTF', 'OTF', 'TTC'], limitations: ['WOFF/WOFF2 not supported', 'Coverage counts cmap codepoint ranges; it does not prove glyph IDs render correctly', 'STAT axis-value records are not decoded', 'Checksums, hinting, shaping, and actual glyph rendering are not validated'] };
});
