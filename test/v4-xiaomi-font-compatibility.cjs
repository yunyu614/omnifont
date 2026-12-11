const assert = require('node:assert/strict');
const { glyphMappings } = require('../module/webroot/v4/font-parser.js');
const { compare } = require('../module/webroot/v4/xiaomi-font-compatibility.js');
const sample = compare(Buffer.alloc(0)).sample;
const cp = [...new Set(Array.from(sample, c => c.codePointAt(0)))].sort((a,b)=>a-b);
const scalar = 0x20000, punct = '，'.codePointAt(0);
function cmap12(points, override = {}) {
  const d=Buffer.alloc(16+12*points.length); d.writeUInt16BE(12); d.writeUInt32BE(d.length,4); d.writeUInt32BE(points.length,12);
  points.forEach((v,i)=>{ const o=16+i*12; d.writeUInt32BE(v,o); d.writeUInt32BE(v,o+4); d.writeUInt32BE(override[v] ?? i+1,o+8); });
  return d;
}
function cmap4(glyph) {
  const d=Buffer.alloc(34); d.writeUInt16BE(4); d.writeUInt16BE(d.length,2); d.writeUInt16BE(4,6);
  d.writeUInt16BE(punct,14); d.writeUInt16BE(0xffff,16);
  d.writeUInt16BE(punct,20); d.writeUInt16BE(0xffff,22);
  d.writeInt16BE(1,24); d.writeInt16BE(1,26); d.writeUInt16BE(4,28); d.writeUInt16BE(glyph,32);
  return d;
}
function font(maps, variable=true) {
  const header=Buffer.alloc(4+8*maps.length); header.writeUInt16BE(maps.length,2);
  let at=header.length;
  maps.forEach(([encoding, map], i)=>{header.writeUInt16BE(3,4+i*8); header.writeUInt16BE(encoding,6+i*8); header.writeUInt32BE(at,8+i*8); at+=map.length;});
  const maxp=Buffer.alloc(6), os2=Buffer.alloc(64), axis=Buffer.alloc(36);
  maxp.writeUInt16BE(100,4); os2.writeUInt16BE(400,4); axis.writeUInt16BE(1,0); axis.writeUInt16BE(16,4);
  axis.writeUInt16BE(1,8); axis.writeUInt16BE(20,10); axis.writeUInt16BE(8,14); axis.write('wght',16);
  axis.writeInt32BE(150*65536,20); axis.writeInt32BE(330*65536,24); axis.writeInt32BE(700*65536,28);
  const tables=[['cmap',Buffer.concat([header,...maps.map(m=>m[1])])],['maxp',maxp],['OS/2',os2]];
  if(variable)tables.push(['fvar',axis]);
  const dir=Buffer.alloc(12+tables.length*16); dir.writeUInt32BE(65536); dir.writeUInt16BE(tables.length,4); at=dir.length;
  tables.forEach(([name, data],i)=>{const o=12+i*16; dir.write(name,o); dir.writeUInt32BE(at,o+8); dir.writeUInt32BE(data.length,o+12); at+=data.length;});
  return Buffer.concat([dir,...tables.map(t=>t[1])]);
}
const candidate = font([[10,cmap12([...cp,scalar])]]);
const expected = {faceIndex:0,slant:0,axes:[{tag:'wght',values:[150,330,700]}],extraCodepoints:[scalar]};
assert.equal(compare(candidate,expected).status,'sample-and-declared-axes-compatible');
assert.equal(compare(candidate,expected).writable,false);
assert(compare(candidate,{...expected,axes:[{tag:'wght',values:[701]}]}).blockers.includes('required-axis-coordinate-not-supported'));
assert(compare(font([[10,cmap12(cp)]],false),expected).blockers.includes('required-axis-coordinate-not-supported'));
assert(compare(candidate,{...expected,slant:1}).blockers.includes('candidate-slant-not-established-or-incompatible'));
const missing = font([[10,cmap12(cp,{[punct]:0})]]);
assert.equal(glyphMappings(missing,0,[punct]).mappings[0].status,'missing');
assert(compare(missing,expected).blockers.includes('required-glyph-missing-or-ambiguous'));
assert.equal(glyphMappings(font([[1,cmap4(0)]]),0,[punct]).mappings[0].status,'missing');
assert.equal(glyphMappings(font([[1,cmap4(4)]]),0,[punct]).mappings[0].glyphId,5);
assert.equal(glyphMappings(font([[1,cmap4(4)],[10,cmap12([punct])]]),0,[punct]).mappings[0].status,'ambiguous');
assert.throws(()=>glyphMappings(font([[1,cmap4(99)]]),0,[punct]),{code:'INVALID_GLYPH_ID'});
assert.throws(()=>glyphMappings(candidate,1,[punct]),{code:'INVALID_FACE'});
console.log('Xiaomi static glyph and axis screening: PASS');
