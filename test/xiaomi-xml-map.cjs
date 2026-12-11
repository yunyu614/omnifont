const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const root = path.resolve(__dirname, '..');
const script = path.join(root, 'module/core/xiaomi/xml-map.sh');
const fixture = (name) => path.join(__dirname, 'fixtures/xiaomi', name);
const layout = fixture('xml-map-layout.xml');
const base = fixture('k100pm-fonts.xml');
const oem = fixture('k100pm-mi-customization.xml');
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'omni-xml-map-'));

function scan(files, ok) {
  const result = spawnSync('sh', [script, 'scan', ...files], { cwd: dir, encoding: 'utf8' });
  if (result.error) throw result.error;
  assert.equal(result.status, ok ? 0 : 2, `${files}: ${result.stderr}`);
  const rows = JSON.parse(result.stdout);
  assert.ok(Array.isArray(rows));
  if (!ok) assert.deepEqual(rows, [], 'invalid input leaked partial source evidence');
  return rows;
}

try {
  const rows = scan([layout], true);
  assert.deepEqual(rows.map(({ file }) => file), [
    'Mi&<Sans>中😀"\'\\VF.ttf', 'Second.ttc', 'Append.ttf', 'Replace.ttf',
    'Unknown.ttf', 'Unspecified.ttf', 'Named.ttf', 'Traditional.ttf',
  ]);
  assert.ok(rows.every(row => row.source === layout && row.evidence_level === 'static-xml' && row.source_kind === 'oem-customization'));
  assert.deepEqual(rows.slice(0, 2).map(({ line, family_line, lang, weight, style, index, axes, post_script_name }) =>
    [line, family_line, lang, weight, style, index, axes, post_script_name]), [
    [8, 5, 'zh-Hans', '100', 'normal', '2', 'wght=150;wdth=80', 'A&B'],
    [15, 5, 'zh-Hans', '400', 'normal', '3', '', 'Second'],
  ]);
  assert.deepEqual(rows.slice(0, 6).map(({ customization_type, operation, role, precedence }) =>
    [customization_type, operation, role, precedence]), [
    ['new-locale-family', 'prepend', 'customization-prepend', 'prepend-before-base'],
    ['new-locale-family', 'prepend', 'customization-prepend', 'prepend-before-base'],
    ['new-locale-family', 'append', 'customization-append', 'append-after-base'],
    ['new-locale-family', 'replace', 'customization-replace', 'replace-base'],
    ['new-locale-family', 'not-recognized', 'customization-operation-unknown', 'unresolved'],
    ['new-locale-family', '', 'customization-operation-unknown', 'unresolved'],
  ]);
  assert.equal(rows[6].family_name, 'named\tfamily');
  assert.equal(rows[6].post_script_name, 'Literal&lt;');
  assert.equal(rows[6].customization_type, '');
  assert.equal(rows[7].lang, 'zh-Hant,zh-Bopo');

  const baseRows = scan([base], true);
  const combined = scan([base, layout, oem, base], true);
  assert.deepEqual(combined.slice(0, baseRows.length), baseRows);
  assert.deepEqual(combined.slice(-baseRows.length), baseRows, 'subsequent scan must reset declared order');
  assert.ok(baseRows.every(row => row.source_kind === 'base' && row.precedence === 'declared-order'));
  assert.equal(baseRows.find(row => row.lang === 'zh-Hans' && row.role === 'fallback').index, '2');
  assert.deepEqual(combined.filter(row => row.source === oem && row.lang === 'zh-Hans').map(row => [row.post_script_name, row.axes]),
    [['MiSansVF', 'wght=150'], ['MiSansVF', 'wght=400'], ['MiSansVF', 'wght=700']]);

  // Literal path (not an awk option/assignment) and JSON-safe control chars.
  const relative = '-source="\\\t\n.xml';
  fs.writeFileSync(path.join(dir, relative), '\ufeff<?xml version="1.0"?>\r\n<familyset>\r<family lang="zh-Hans"/>\r<family lang="zh-Hans"><font>&#x9;字体.ttf</font></family></familyset>');
  const [one] = scan([relative], true);
  assert.equal(one.source, relative);
  assert.equal(one.file, '字体.ttf');
  assert.equal(one.role, 'primary');
  assert.equal(one.line, 4);
  assert.equal(one.family_line, 4);

  fs.writeFileSync(path.join(dir, 'no-fonts.xml'), '<familyset><family /><alias name="font" to="sans-serif" /></familyset>');
  assert.deepEqual(scan(['no-fonts.xml'], true), []);
  scan([], false);
  scan([base, 'missing.xml'], false);

  const badInputs = [
    '', '\n<!-- missing root -->',
    '<familyset><family><font>Complete.ttf</font></family>',
    '<familyset><family><font>Bad.ttf</family></font></familyset>',
    '<familyset><family lang="zh-Hans" lang="zh" /></familyset>',
    '<familyset xmlns:a="urn:one" xmlns:b="urn:one" a:x="1" b:x="2"/>',
    '<familyset xmlns:xml="urn:not-xml"/>',
    '<familyset><n:family/></familyset>',
    '<familyset lang="unclosed>', '<familyset><family lang="zh"name="x"/></familyset>',
    '<familyset><family lang="<"/></familyset>',
    '<familyset><!-- bad -- comment --></familyset>',
    '<familyset>&madeup;</familyset>', '<familyset>&#xD800;</familyset>',
    '<familyset>&#x110000;</familyset>', '<familyset>&#0;</familyset>',
    '<familyset>&amp</familyset>', '<familyset>]]></familyset>',
    '<familyset/><familyset/>', '<familyset/>tail',
    ' <!-- prelude --><?xml version="1.0"?><familyset/>',
    '<?xml version="1&#46;0"?><familyset/>',
    '<?xml version="1.0" encoding="UTF-16"?><familyset/>',
    '<!DOCTYPE familyset SYSTEM "never-read.dtd"><familyset/>',
    '<not-a-font-config><family><font>NotInventory.ttf</font></family></not-a-font-config>',
    '<familyset><family><font>BadAxis.ttf<axis tag="wght"/></font></family></familyset>',
    '<familyset>' + '<nest>'.repeat(64) + '</nest>'.repeat(64) + '</familyset>',
    Buffer.concat([Buffer.from('<familyset>'), Buffer.from([0x00]), Buffer.from('</familyset>')]),
    Buffer.concat([Buffer.from('<familyset>'), Buffer.from([0xe0, 0x80, 0x80]), Buffer.from('</familyset>')]),
  ];
  for (const [idx, xml] of badInputs.entries()) {
    const bad = `bad-${idx}.xml`;
    fs.writeFileSync(path.join(dir, bad), xml);
    scan([bad], false);
    scan([base, bad], false);
  }
  console.log('Xiaomi XML parser layout, static provenance and failure tests: PASS');
} finally {
  fs.rmSync(dir, { recursive: true, force: true });
}
