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

  function faceDirectory(v, offset) {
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
      if (Object.prototype.hasOwnProperty.call(tables, name)) fail('DUPLICATE_TABLE', 'Duplicate table: ' + name);
      tables[name] = { offset: tableOffset, length };
    }
    return { sig, tables };
  }

  function parseFace(v, offset, faceIndex, ttc) {
    const { sig, tables } = faceDirectory(v, offset);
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

  // Report explicit Unicode scalar mappings, not cmap range membership.
  // This is a conservative static check, not an Android cmap/shaping emulator.
  function glyphMappings(input, faceIndex, codepoints) {
    const v = viewOf(input);
    if (!Array.isArray(codepoints) || codepoints.length > 512 || codepoints.some(cp =>
      !Number.isInteger(cp) || cp < 0 || cp > 0x10ffff || (cp >= 0xd800 && cp <= 0xdfff))) {
      fail('INVALID_CODEPOINTS', 'Expected at most 512 Unicode scalar values');
    }
    if (!Number.isInteger(faceIndex) || faceIndex < 0) fail('INVALID_FACE', 'Invalid face index');
    if (v.byteLength < 12) fail('TRUNCATED', 'File is too small to be an SFNT font');
    let offset = 0;
    if (tag(v, 0) === 'ttcf') {
      const version = u32(v, 4), count = u32(v, 8);
      if (version !== 0x10000 && version !== 0x20000) fail('INVALID_TTC', 'Unknown TTC version');
      const header = 12 + count * 4 + (version === 0x20000 ? 12 : 0);
      if (!count || count > MAX_FACES || header > v.byteLength || faceIndex >= count) fail('INVALID_FACE', 'Unavailable TTC face');
      offset = u32(v, 12 + 4 * faceIndex);
      if (offset < header || offset > v.byteLength - 12) fail('INVALID_FACE', 'TTC face outside file');
    } else if (faceIndex !== 0) fail('INVALID_FACE', 'Standalone font only has face 0');
    const { tables } = faceDirectory(v, offset);
    const c = tables.cmap, m = tables.maxp;
    if (!m || m.length < 6 || !c || c.length < 4 || u16(v, c.offset) !== 0) fail('INVALID_CMAP', 'Missing cmap or maxp');
    const glyphCount = u16(v, m.offset + 4), count = u16(v, c.offset + 2), recordEnd = 4 + count * 8;
    if (glyphCount < 2 || count < 1 || count > 128 || recordEnd > c.length) fail('INVALID_CMAP', 'Invalid cmap directory or glyph count');
    const maps = [], seen = new Set();
    let recordsChecked = 0;
    function charge(n) {
      recordsChecked += n;
      if (recordsChecked > MAX_CMAP_RANGES * 2) fail('INVALID_CMAP', 'Too many Unicode cmap ranges');
    }
    for (let i = 0; i < count; i++) {
      const record = c.offset + 4 + 8 * i;
      const platform = u16(v, record), encoding = u16(v, record + 2);
      if (!(platform === 0 && encoding <= 6 || platform === 3 && (encoding === 1 || encoding === 10))) continue;
      const relative = u32(v, record + 4);
      if (relative < recordEnd || relative > c.length - 2) fail('INVALID_CMAP', 'Invalid Unicode cmap offset');
      if (seen.has(relative)) continue;
      seen.add(relative);
      const b = c.offset + relative, room = c.length - relative, format = u16(v, b);
      if (format !== 4 && format !== 12) continue;
      let lookup;
      if (format === 4) {
        if (room < 16) fail('INVALID_CMAP', 'Truncated cmap 4');
        const len = u16(v, b + 2), doubled = u16(v, b + 6), n = doubled / 2;
        if (!doubled || doubled % 2 || len % 2 || len > room || 16 + n * 8 > len) fail('INVALID_CMAP', 'Invalid cmap 4 dimensions');
        charge(n);
        const ends = b + 14, starts = ends + 2 * n + 2, deltas = starts + 2 * n, offsets = deltas + 2 * n;
        let last = -1;
        for (let j = 0; j < n; j++) {
          const start = u16(v, starts + 2*j), end = u16(v, ends + 2*j), word = offsets + 2*j, distance = u16(v, word);
          if (start > end || start <= last || distance % 2 || (distance &&
              (word + distance < offsets + 2*n || word + distance + 2*(end-start) + 2 > b + len))) fail('INVALID_CMAP', 'Invalid cmap 4 segment');
          last = end;
        }
        if (last !== 0xffff) fail('INVALID_CMAP', 'Missing cmap 4 sentinel');
        lookup = cp => {
          if (cp >= 0xffff) return 0;
          let lo = 0, hi = n;
          while (lo < hi) { const mid = (lo + hi) >>> 1; if (u16(v, ends + 2*mid) < cp) lo = mid + 1; else hi = mid; }
          const start = u16(v, starts + 2*lo);
          if (cp < start) return 0;
          const word = offsets + 2*lo, distance = u16(v, word), delta = i16(v, deltas + 2*lo);
          if (!distance) return (cp + delta) & 0xffff;
          const mapped = u16(v, word + distance + 2*(cp-start));
          return mapped ? (mapped + delta) & 0xffff : 0;
        };
      } else {
        if (room < 16) fail('INVALID_CMAP', 'Truncated cmap 12');
        const len = u32(v, b + 4), n = u32(v, b + 12), groups = b + 16;
        if (!n || n > MAX_CMAP_RANGES || 16 + 12*n > len || len > room) fail('INVALID_CMAP', 'Invalid cmap 12 dimensions');
        charge(n);
        let last = -1;
        for (let j = 0; j < n; j++) {
          const r = groups + 12*j, start = u32(v, r), end = u32(v, r+4), first = u32(v, r+8);
          if (start > end || start <= last || end > 0x10ffff || first + end - start >= glyphCount) fail('INVALID_CMAP', 'Invalid cmap 12 group');
          last = end;
        }
        lookup = cp => {
          let lo = 0, hi = n;
          while (lo < hi) { const mid = (lo + hi) >>> 1; if (u32(v, groups + 12*mid + 4) < cp) lo = mid + 1; else hi = mid; }
          if (lo === n) return 0;
          const r = groups + 12*lo, start = u32(v, r);
          return cp < start ? 0 : u32(v, r+8) + cp - start;
        };
      }
      maps.push({ format, platform, encoding, lookup });
    }
    if (!maps.length) fail('UNSUPPORTED_CMAP', 'No supported Unicode cmap 4/12');
    const mappings = [...new Set(codepoints)].map(codepoint => {
      const applicable = maps.filter(map => map.format === 12 || codepoint < 0xffff);
      const glyphIds = [...new Set(applicable.map(map => map.lookup(codepoint)))];
      if (glyphIds.some(glyph => glyph >= glyphCount)) fail('INVALID_GLYPH_ID', 'cmap references an out-of-range glyph');
      const status = !glyphIds.length ? 'unverified' : glyphIds.length > 1 ? 'ambiguous' : glyphIds[0] === 0 ? 'missing' : 'mapped';
      return { codepoint, status, glyphId: status === 'mapped' ? glyphIds[0] : null };
    });
    return { faceIndex, glyphCount, mappings, formats: [...new Set(maps.map(map => map.format))] };
  }

  return { parse, glyphMappings, version: '0.2.0', supported: ['TTF', 'OTF', 'TTC'], limitations: ['WOFF/WOFF2 not supported', 'Coverage counts cmap codepoint ranges; it does not prove glyph IDs render correctly', 'STAT axis-value records are not decoded', 'Checksums, hinting, shaping, and actual glyph rendering are not validated'] };
});
