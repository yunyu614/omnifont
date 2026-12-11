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
    if (doc.name !== 'familyset' && doc.name !== 'fonts-modification') error('FONT_CONFIG_ROOT', 'Expected Android familyset or fonts-modification root');
    const isCustomization = doc.name === 'fonts-modification';
    const families = [], aliases = [], customizationOperations = [];
    function readFamily(node, path) {
        const fonts = children(node, 'font').map(f => {
          const axes = children(f, 'axis').map(axis => ({
            tag: axis.attrs.tag || null,
            styleValue: axis.attrs.stylevalue === undefined ? null : Number(axis.attrs.stylevalue)
          }));
          const validAxes = axes.filter(axis => typeof axis.tag === 'string' && /^[\x20-\x7e]{4}$/.test(axis.tag) && Number.isFinite(axis.styleValue));
          return {
            file: (f.text || '').trim(),
            index: f.attrs.index === undefined ? 0 : Number(f.attrs.index),
            weight: f.attrs.weight === undefined ? 400 : Number(f.attrs.weight),
            style: f.attrs.style || 'normal',
            italic: f.attrs.style === 'italic',
            resolvedStyle: f.attrs.style === 'italic' ? 'italic' : 'normal',
            postScriptName: f.attrs.postScriptName || null,
            fallbackFor: f.attrs.fallbackFor || null,
            axes: validAxes,
            invalidAxisCount: axes.length - validAxes.length,
            supportedAxes: f.attrs.supportedAxes || null
          };
        });
        const validFonts = fonts.filter(f => f.file && Number.isInteger(f.index) && f.index >= 0 &&
          Number.isInteger(f.weight) && f.weight >= 1 && f.weight <= 1000);
        const family = {
          name: node.attrs.name || null, lang: node.attrs.lang || null,
          variant: node.attrs.variant || null,
          legacyFamilyFallbackFor: node.attrs.fallbackFor || null,
          customizationType: node.attrs.customizationType || null,
          operation: node.attrs.operation || null,
          fonts: validFonts, sourcePath: path
        };
        families.push(family);
        return family;
    }
    function addAlias(node, index, path) {
      aliases.push({
        name: node.attrs.name || null, to: node.attrs.to || null,
        weight: node.attrs.weight === undefined ? 400 : Number(node.attrs.weight),
        sourcePath: path, documentOrder: index
      });
    }
    doc.children.forEach((node, index) => {
      const path = '/' + doc.name + '/' + node.name + '[' + index + ']';
      if (!isCustomization) {
        if (node.name === 'family') readFamily(node, path);
        else if (node.name === 'alias') addAlias(node, index, path);
        return;
      }
      if (node.name === 'family') {
        const family = readFamily(node, path);
        customizationOperations.push({
          kind: 'family-customization', customizationType: family.customizationType,
          familyIndex: families.length - 1, familyName: family.name,
          lang: family.lang, operation: family.operation, sourcePath: family.sourcePath
        });
      } else if (node.name === 'family-list') {
        const type = node.attrs.customizationType || null;
        const listIndex = customizationOperations.filter(x => x.kind === 'family-list').length;
        const familyIndexes = [];
        node.children.forEach((child, childIndex) => {
          if (child.name !== 'family') return;
          const family = readFamily(child, path + '/family[' + childIndex + ']');
          family.customizationType = type;
          family.familyListIndex = listIndex;
          familyIndexes.push(families.length - 1);
        });
        customizationOperations.push({
          kind: 'family-list', customizationType: type, sourcePath: path,
          familyIndexes, familyNames: familyIndexes.map(i => families[i].name)
        });
      } else if (node.name === 'alias') addAlias(node, index, path);
    });
    const familyDefinitions = Object.create(null), aliasDefinitions = Object.create(null);
    families.forEach((family, index) => {
      family.documentOrder = index;
      family.role = family.name ? 'named-family' : 'unnamed-family';
      if (family.legacyFamilyFallbackFor) family.legacyFamilyFallbackForWarning = 'nonstandard-family-level-fallbackFor';
      if (family.name) (familyDefinitions[family.name] || (familyDefinitions[family.name] = [])).push(index);
    });
    aliases.forEach((alias, index) => {
      alias.documentOrder = index;
      if (alias.name) (aliasDefinitions[alias.name] || (aliasDefinitions[alias.name] = [])).push(index);
    });
    function resolveAlias(name, trail) {
      if (familyDefinitions[name]) {
        return familyDefinitions[name].length === 1
          ? { status: 'resolved-family', familyIndex: familyDefinitions[name][0], familyName: name, chain: trail }
          : { status: 'ambiguous-family-name', familyIndexes: familyDefinitions[name], chain: trail };
      }
      const matches = aliasDefinitions[name] || [];
      if (!matches.length) return { status: 'unresolved-target', target: name, chain: trail };
      if (matches.length > 1) return { status: 'ambiguous-alias-name', aliasIndexes: matches, chain: trail };
      if (trail.includes(name)) return { status: 'alias-cycle', cycleAt: name, chain: trail.concat(name) };
      const alias = aliases[matches[0]];
      if (!alias.to) return { status: 'incomplete-alias', chain: trail.concat(name) };
      return resolveAlias(alias.to, trail.concat(name));
    }
    const aliasResolutions = aliases.map((alias, index) => {
      if (!alias.name || !alias.to) return { aliasIndex: index, name: alias.name, target: alias.to, status: 'incomplete-alias', chain: [] };
      const resolved = resolveAlias(alias.to, [alias.name]);
      return Object.assign({ aliasIndex: index, name: alias.name, target: alias.to, weight: alias.weight }, resolved);
    });
    const duplicateFamilyNames = Object.keys(familyDefinitions).filter(name => familyDefinitions[name].length > 1);
    const duplicateAliasNames = Object.keys(aliasDefinitions).filter(name => aliasDefinitions[name].length > 1);
    const fallbackGroups = Object.create(null);
    families.forEach((family, familyIndex) => family.fonts.forEach((font, fontIndex) => {
      if (!font.fallbackFor) return;
      (fallbackGroups[font.fallbackFor] || (fallbackGroups[font.fallbackFor] = [])).push({
        familyIndex, fontIndex, familyName: family.name, file: font.file
      });
    }));
    const report = { source: source || 'unknown', familyCount: families.length, aliasCount: aliases.length, fontEntryCount: families.reduce((n, f) => n + f.fonts.length, 0), warnings: [], families, aliases };
    if (!families.length) report.warnings.push('NO_FAMILIES_FOUND');
    families.forEach(f => {
      if (isCustomization && !['new-named-family', 'new-locale-family'].includes(f.customizationType)) report.warnings.push('UNSUPPORTED_CUSTOMIZATION_TYPE:' + (f.customizationType || 'missing'));
      if (!isCustomization && f.customizationType) report.warnings.push('OEM_CUSTOMIZATION_SEMANTICS_UNRESOLVED:' + f.customizationType);
      if (f.legacyFamilyFallbackFor) report.warnings.push('NONSTANDARD_FAMILY_FALLBACK_FOR_ATTRIBUTE:' + f.legacyFamilyFallbackFor);
      if (!f.name) report.warnings.push('FAMILY_WITHOUT_NAME');
      if (!f.fonts.length) report.warnings.push('FAMILY_WITHOUT_VALID_FONT:' + (f.name || 'unnamed'));
      f.fonts.forEach(font => {
        if (!['normal', 'italic'].includes(font.style)) report.warnings.push('FONT_STYLE_UNRECOGNIZED_AOSP_TREATS_AS_NORMAL:' + (font.file || 'unnamed'));
        if (font.invalidAxisCount) report.warnings.push('INVALID_FONT_AXIS_ENTRY:' + (font.file || 'unnamed'));
      });
    });
    aliases.forEach((a, index) => {
      if (!a.name || !a.to) report.warnings.push('INCOMPLETE_ALIAS');
      if (a.weight !== null && (!Number.isInteger(a.weight) || a.weight < 1 || a.weight > 1000)) report.warnings.push('INVALID_ALIAS_WEIGHT:' + (a.name || index));
      const resolution = aliasResolutions[index];
      if (resolution.status === 'unresolved-target') report.warnings.push('ALIAS_TARGET_NOT_DECLARED:' + a.to);
      if (resolution.status === 'alias-cycle') report.warnings.push('ALIAS_CYCLE:' + a.name);
      if (resolution.status === 'ambiguous-family-name' || resolution.status === 'ambiguous-alias-name') report.warnings.push('AMBIGUOUS_ALIAS_TARGET:' + a.name);
    });
    duplicateFamilyNames.forEach(name => report.warnings.push('DUPLICATE_FAMILY_NAME:' + name));
    duplicateAliasNames.forEach(name => report.warnings.push('DUPLICATE_ALIAS_NAME:' + name));
    if (isCustomization) {
      customizationOperations.forEach(entry => {
        if (!entry.customizationType) report.warnings.push('CUSTOMIZATION_TYPE_MISSING');
        else if (entry.customizationType === 'new-locale-family' && !['append', 'prepend', 'replace'].includes(entry.operation)) report.warnings.push('INVALID_LOCALE_FALLBACK_OPERATION:' + (entry.operation || 'missing'));
        else if (entry.customizationType !== 'new-locale-family' && entry.customizationType !== 'new-named-family') report.warnings.push('UNSUPPORTED_CUSTOMIZATION_TYPE:' + entry.customizationType);
      });
    }
    report.rootKind = doc.name;
    report.customizationOperations = customizationOperations;
    report.selectionGraph = {
      model: 'static-xml-structure-only',
      families: families.map((family, index) => ({
        index, name: family.name, role: family.role, lang: family.lang,
        variant: family.variant, customizationType: family.customizationType, operation: family.operation,
        fontFallbacks: family.fonts.map((font, fontIndex) => font.fallbackFor ? { fontIndex, fallbackFor: font.fallbackFor, file: font.file } : null).filter(Boolean),
        documentOrder: family.documentOrder, sourcePath: family.sourcePath
      })),
      fallbackGroups,
      aliasResolutions,
      duplicateFamilyNames,
      duplicateAliasNames,
      runtimeTypefaceSelection: 'not-established',
      interpretation: 'Document order and OEM operations describe declarations only; they do not establish effective merge order, Typeface selection or glyph fallback.'
    };
    return { ok: true, format: 'android-font-familyset', report };
  }
  return { parse, version: '0.4.0', limitations: ['Strict XML subset; unsupported declarations and custom entities are rejected', 'Family, font-level fallback, variation-axis, alias and language/variant structure is extracted without asserting runtime Typeface selection', 'No font file is opened and no system configuration is modified', 'Android XML inheritance and OEM-specific extensions are not interpreted'] };
});