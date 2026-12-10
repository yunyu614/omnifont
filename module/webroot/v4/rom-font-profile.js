/* OmniFont v4 Android fonts.xml profile reader.
 * Strict, dependency-free XML subset parser. Read-only; never writes device files.
 */
(function (root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  if (root) root.OmniFontRomFontProfile = api;
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';
  const MAX_XML = 4 * 1024 * 1024, MAX_NODES = 50000, MAX_DEPTH = 64;
  function error(code, message) { const e = new Error(message); e.code = code; throw e; }
  function decode(s) {
    return s.replace(/&(#x[0-9a-f]+|#\d+|amp|lt|gt|quot|apos);/gi, function (_, x) {
      if (x === 'amp') return '&'; if (x === 'lt') return '<'; if (x === 'gt') return '>'; if (x === 'quot') return '"'; if (x === 'apos') return "'";
      const n = x.slice(0, 2).toLowerCase() === '#x' ? parseInt(x.slice(2), 16) : parseInt(x.slice(1), 10);
      if (!Number.isInteger(n) || n < 1 || n > 0x10ffff || (n >= 0xd800 && n <= 0xdfff)) error('XML_ENTITY', 'Invalid numeric XML entity');
      return String.fromCodePoint(n);
    }).replace(/&[^;\s]+;/g, function (x) { error('XML_ENTITY', 'Unsupported XML entity: ' + x); });
  }
  function parseXml(xml) {
    if (typeof xml !== 'string' || !xml.length || xml.length > MAX_XML) error('XML_SIZE', 'XML input is empty or exceeds 4 MiB');
    if (/<!DOCTYPE|<!ENTITY/i.test(xml)) error('XML_DTD_DISABLED', 'DOCTYPE and custom entities are disabled');
    const root = { name: '#document', attrs: {}, children: [] }, stack = [root];
    let i = 0, nodes = 0;
    while (i < xml.length) {
      if (xml[i] !== '<') { const end = xml.indexOf('<', i), stop = end < 0 ? xml.length : end; const raw = xml.slice(i, stop); if (raw.trim()) stack[stack.length - 1].text = (stack[stack.length - 1].text || '') + decode(raw); i = stop; continue; }
      if (xml.slice(i, i + 4) === '<!--') { const end = xml.indexOf('-->', i + 4); if (end < 0) error('XML_SYNTAX', 'Unclosed comment'); i = end + 3; continue; }
      if (xml.slice(i, i + 2) === '<?') { const end = xml.indexOf('?>', i + 2); if (end < 0) error('XML_SYNTAX', 'Unclosed processing instruction'); i = end + 2; continue; }
      if (xml.slice(i, i + 2) === '<!') error('XML_DECLARATION', 'Unsupported XML declaration');
      const end = xml.indexOf('>', i + 1); if (end < 0) error('XML_SYNTAX', 'Unclosed tag');
      let body = xml.slice(i + 1, end), closing = body[0] === '/', selfClose = /\/$/.test(body);
      if (closing) { const name = body.slice(1).trim(); if (stack.length < 2 || stack[stack.length - 1].name !== name) error('XML_NESTING', 'Mismatched closing tag: ' + name); stack.pop(); i = end + 1; continue; }
      if (selfClose) body = body.slice(0, -1).trim();
      const m = /^([A-Za-z_][\w:.-]*)/.exec(body); if (!m) error('XML_SYNTAX', 'Invalid element name');
      const name = m[1], attrs = {}, rest = body.slice(m[0].length); let p = 0;
      while (p < rest.length) { while (/\s/.test(rest[p] || '')) p++; if (p >= rest.length) break; const am = /^([A-Za-z_][\w:.-]*)\s*=\s*("[^"]*"|'[^']*')/.exec(rest.slice(p)); if (!am) error('XML_ATTRIBUTE', 'Malformed attribute in ' + name); if (Object.prototype.hasOwnProperty.call(attrs, am[1])) error('XML_ATTRIBUTE', 'Duplicate attribute: ' + am[1]); attrs[am[1]] = decode(am[2].slice(1, -1)); p += am[0].length; }
      const node = { name, attrs, children: [] }; stack[stack.length - 1].children.push(node);
      if (++nodes > MAX_NODES) error('XML_LIMIT', 'XML node limit exceeded');
      if (!selfClose) { stack.push(node); if (stack.length > MAX_DEPTH) error('XML_LIMIT', 'XML nesting limit exceeded'); }
      i = end + 1;
    }
    if (stack.length !== 1) error('XML_NESTING', 'Unclosed XML element');
    if (root.children.length !== 1) error('XML_ROOT', 'Expected exactly one document root');
    return root.children[0];
  }
  function children(node, name) { return node.children.filter(x => x.name === name); }
  function parse(xml, source) {
    const doc = parseXml(xml);
    if (doc.name !== 'familyset') error('FONT_CONFIG_ROOT', 'Expected Android familyset root');
    const families = [], aliases = [];
    function walk(node, path) {
      if (node.name === 'family') {
        const fonts = children(node, 'font').map(f => ({
          file: (f.text || '').trim(), weight: f.attrs.weight === undefined ? 400 : Number(f.attrs.weight),
          style: f.attrs.style || 'normal', postScriptName: f.attrs.postScriptName || null,
          supportedAxes: f.attrs.supportedAxes || null
        }));
        const validFonts = fonts.filter(f => f.file && Number.isInteger(f.weight) && f.weight >= 1 && f.weight <= 1000 && ['normal', 'italic'].includes(f.style));
        families.push({ name: node.attrs.name || null, lang: node.attrs.lang || null, variant: node.attrs.variant || null, fallbackFor: node.attrs['fallbackFor'] || null, customizationType: node.attrs.customizationType || null, fonts: validFonts, sourcePath: path });
      }
      if (node.name === 'alias') aliases.push({ name: node.attrs.name || null, to: node.attrs.to || null, weight: node.attrs.weight === undefined ? null : Number(node.attrs.weight) });
      node.children.forEach((child, index) => walk(child, path + '/' + child.name + '[' + index + ']'));
    }
    walk(doc, '/familyset');
    const familyNames = new Set(families.map(f => f.name).filter(Boolean));
    const report = { source: source || 'unknown', familyCount: families.length, aliasCount: aliases.length, fontEntryCount: families.reduce((n, f) => n + f.fonts.length, 0), warnings: [], families, aliases };
    if (!families.length) report.warnings.push('NO_FAMILIES_FOUND');
    families.forEach(f => { if (f.customizationType) report.warnings.push('OEM_CUSTOMIZATION_SEMANTICS_UNRESOLVED:' + f.customizationType); if (!f.name) report.warnings.push('FAMILY_WITHOUT_NAME'); if (!f.fonts.length) report.warnings.push('FAMILY_WITHOUT_VALID_FONT:' + (f.name || 'unnamed')); });
    aliases.forEach(a => { if (!a.name || !a.to) report.warnings.push('INCOMPLETE_ALIAS'); else if (!familyNames.has(a.to) && !aliases.some(x => x.name === a.to)) report.warnings.push('ALIAS_TARGET_NOT_DECLARED:' + a.to); });
    return { ok: true, format: 'android-font-familyset', report };
  }
  return { parse, version: '0.1.0', limitations: ['Strict XML subset; unsupported declarations and custom entities are rejected', 'Only family/font/alias metadata is extracted', 'No font file is opened and no system configuration is modified', 'Android XML inheritance and OEM-specific extensions are not interpreted'] };
});