'use strict';
const assert = require('node:assert/strict');
const parser = require('../module/webroot/v4/font-parser.js');

function makeFace(start) {
  const b = new ArrayBuffer(start + 48);
  const v = new DataView(b);
  v.setUint32(start, 0x00010000);
  v.setUint16(start + 4, 1);
  v.setUint32(start + 12, 0x68656164); // head
  v.setUint32(start + 20, start + 28);
  v.setUint32(start + 24, 20);
  v.setUint16(start + 28 + 18, 2048);
  return b;
}
const ttf = makeFace(0);
let result = parser.parse(ttf);
assert.equal(result.format, 'SFNT');
assert.equal(result.faces[0].unitsPerEm, 2048);
assert.equal(result.faces[0].family, 'Unknown family');

const ttc = new ArrayBuffer(64);
const tv = new DataView(ttc);
tv.setUint32(0, 0x74746366); // ttcf
tv.setUint32(4, 0x00010000);
tv.setUint32(8, 1);
tv.setUint32(12, 16);
const face = makeFace(16);
new Uint8Array(ttc).set(new Uint8Array(face, 16), 16);
result = parser.parse(ttc);
assert.equal(result.format, 'TTC');
assert.equal(result.faceCount, 1);
assert.equal(result.faces[0].unitsPerEm, 2048);

assert.throws(() => parser.parse(new ArrayBuffer(4)), (e) => e.code === 'TRUNCATED');
const bad = new ArrayBuffer(16);
new DataView(bad).setUint32(0, 0x12345678);
assert.throws(() => parser.parse(bad), (e) => e.code === 'UNSUPPORTED_SIGNATURE');
console.log('v4 font parser tests: PASS');
