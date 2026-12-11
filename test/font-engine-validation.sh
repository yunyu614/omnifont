#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT HUP INT TERM
node - "$TMP" <<'NODE'
const fs=require('node:fs'), path=require('node:path');
const dir=process.argv[2];
function u16(n){const b=Buffer.alloc(2);b.writeUInt16BE(n);return b}
function u32(n){const b=Buffer.alloc(4);b.writeUInt32BE(n);return b}
function tag(s){return Buffer.from(s,'ascii')}
function fontBytes(weight=400, cmap=true){
  const tables=[];
  const os2=Buffer.alloc(6);os2.writeUInt16BE(weight,4);
  const maxp=Buffer.alloc(6);maxp.writeUInt32BE(0x00010000,0);maxp.writeUInt16BE(2,4);
  tables.push(["OS/2",os2],["maxp",maxp]);
  if(cmap){
    const c=Buffer.concat([u16(0),u16(1),u16(3),u16(10),u32(12),u16(12),u16(0),u32(28),u32(0),u32(1),u32(0x4e00),u32(0x4e00),u32(1)]);
    tables.push(["cmap",c]);
  }
  const header=Buffer.alloc(12);header.writeUInt32BE(0x00010000,0);header.writeUInt16BE(tables.length,4);
  const directory=Buffer.alloc(tables.length*16);
  let pos=12+directory.length, chunks=[];
  tables.forEach(([name,data],i)=>{
    const r=i*16;tag(name).copy(directory,r);directory.writeUInt32BE(0,r+4);directory.writeUInt32BE(pos,r+8);directory.writeUInt32BE(data.length,r+12);
    chunks.push(data);pos+=Math.ceil(data.length/4)*4;
  });
  const out=Buffer.concat([header,directory,...chunks.map((b,i)=>{
    const pad=(4-b.length%4)%4;return pad?Buffer.concat([b,Buffer.alloc(pad)]):b;
  })]);
  return out;
}
const a=fontBytes(400),b=fontBytes(700);
fs.writeFileSync(path.join(dir,'sample.ttf'),a);
const ttcHeader=Buffer.alloc(20);tag('ttcf').copy(ttcHeader,0);ttcHeader.writeUInt32BE(0x00010000,4);ttcHeader.writeUInt32BE(2,8);
const offsets=[20,20+a.length];ttcHeader.writeUInt32BE(offsets[0],12);ttcHeader.writeUInt32BE(offsets[1],16);
function appendFace(src,base){
  const out=Buffer.from(src);
  const count=src.readUInt16BE(4);
  for(let i=0;i<count;i++){
    const rec=12+i*16;
    const off=src.readUInt32BE(rec+8);
    out.writeUInt32BE(off+base,rec+8);
  }
  return out;
}
const faceA=appendFace(a,20),faceB=appendFace(b,20+a.length);
fs.writeFileSync(path.join(dir,'sample.ttc'),Buffer.concat([ttcHeader,faceA,faceB]));
const broken=Buffer.from(Buffer.concat([ttcHeader,faceA,faceB]));
const face1=offsets[1];broken.writeUInt32BE(broken.length+100,face1+12+8);
fs.writeFileSync(path.join(dir,'broken.ttc'),broken);
NODE
MODDIR="$ROOT/module" sh "$ROOT/module/font/engine.sh" validate "$TMP/sample.ttf" > "$TMP/ttf.json"
node - "$TMP/ttf.json" <<'NODE'
const fs=require('node:fs');const x=JSON.parse(fs.readFileSync(process.argv[2],'utf8'));
if(!x.ok||x.faces!==1||x.items[0].tables!==3)throw Error('valid TTF validation failed: '+JSON.stringify(x));
NODE
MODDIR="$ROOT/module" sh "$ROOT/module/font/engine.sh" info "$TMP/sample.ttc" > "$TMP/info.json"
node - "$TMP/info.json" <<'NODE'
const fs=require('node:fs');const x=JSON.parse(fs.readFileSync(process.argv[2],'utf8'));
if(!x.ok||x.faces!==2||x.tables!==3||x.glyphs!==2||x.cmapOk!==1)throw Error('TTC face-0 info mapping failed: '+JSON.stringify(x));
NODE
MODDIR="$ROOT/module" sh "$ROOT/module/font/engine.sh" validate "$TMP/sample.ttc" > "$TMP/ttc.json"
node - "$TMP/ttc.json" <<'NODE'
const fs=require('node:fs');const x=JSON.parse(fs.readFileSync(process.argv[2],'utf8'));
if(!x.ok||x.faces!==2||x.tablesTotal!==6)throw Error('valid TTC face validation failed: '+JSON.stringify(x));
NODE
if MODDIR="$ROOT/module" sh "$ROOT/module/font/engine.sh" validate "$TMP/broken.ttc" > "$TMP/broken.json"; then
  echo "corrupt TTC unexpectedly passed"; exit 1
fi
node - "$TMP/broken.json" <<'NODE'
const fs=require('node:fs');const x=JSON.parse(fs.readFileSync(process.argv[2],'utf8'));
if(x.ok!==false)throw Error('corrupt TTC did not return structured failure');
console.log('SFNT/TTC validation tests: PASS');
NODE
