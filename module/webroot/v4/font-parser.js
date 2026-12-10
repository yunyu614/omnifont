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
    if (!table || table.length < 4) return { formats: [], codepoints: null, ranges: 0 };
    const base = table.offset, count = u16(v, base + 2), formats = [];
    let best = null, bestScore = -1;
    for (let i = 0; i < Math.min(count, 128); i++) {
      const p = base + 4 + i * 8;
      if (p + 8 > base + table.length) break;
      const platform = u16(v, p), encoding = u16(v, p + 2), off = u32(v, p + 4);
      const sub = base + off;
      if (sub + 2 > v.byteLength) continue;
      const format = u16(v, sub);
      if (!formats.includes(format)) formats.push(format);
      const score = (format === 12 ? 100 : format === 4 ? 80 : 0) + (platform === 3 ? 5 : 0) + (encoding === 10 ? 3 : 0);
      if (score > bestScore && (format === 4 || format === 12)) { best = { sub, format }; bestScore = score; }
    }
    if (!best) return { formats, codepoints: null, ranges: 0 };
    let total = 0, ranges = 0;
    if (best.format === 12) {
      const n = u32(v, best.sub + 12);
      if (n > MAX_CMAP_RANGES || best.sub + 16 + n * 12 > v.byteLength) fail('INVALID_CMAP', 'Invalid cmap format 12');
      for (let i = 0; i < n; i++) {
        const p = best.sub + 16 + i * 12, a = u32(v, p), b = u32(v, p + 4);
        if (b >= a && b <= 0x10ffff) { total += b - a + 1; ranges++; }
      }
    } else {
      const length = u16(v, best.sub + 2), segCount = u16(v, best.sub + 6) / 2;
      if (!Number.isInteger(segCount) || segCount < 1 || segCount > MAX_CMAP_RANGES || best.sub + length > v.byteLength) fail('INVALID_CMAP', 'Invalid cmap format 4');
      const endBase = best.sub + 14;
      for (let i = 0; i < segCount; i++) {
        const a = u16(v, endBase + i * 2);
        const b = u16(v, endBase + segCount * 2 + 2 + i * 2);
        if (a <= b && a !== 0xffff) { total += b - a + 1; ranges++; }
      }
    }
    return { formats, codepoints: Math.min(total, 0x110000), ranges };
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
    return {
      index: faceIndex, offset, container: ttc ? 'TTC' : 'SFNT', signature: sig,
      family: names.typographicFamily || names.family || names.fullName || 'Unknown family',
      subfamily: names.typographicSubfamily || names.subfamily || 'Unknown style',
      fullName: names.fullName || null, postScriptName: names.postScriptName || null,
      weightClass: weight, widthClass: width, italic: fsSelection === null ? null : !!(fsSelection & 1),
      unitsPerEm, glyphCount: glyphs, cmapFormats: cmap.formats,
      estimatedCodepointCoverage: cmap.codepoints, cmapRangeCount: cmap.ranges,
      tables: Object.keys(tables).sort()
    };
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

  return { parse, version: '0.1.0', supported: ['TTF', 'OTF', 'TTC'], limitations: ['WOFF/WOFF2 not supported', 'Coverage is an estimate from cmap ranges; it is not a glyph-rendering test', 'Checksums and variable-font axis values are not yet validated'] };
});
