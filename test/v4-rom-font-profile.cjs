'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const parser = require('../module/webroot/v4/rom-font-profile.js');
const xml = '<?xml version="1.0"?><familyset><family name="sans-serif" lang="und"><font weight="400">Roboto-Regular.ttf</font><font weight="700" style="normal">Roboto-Bold.ttf</font></family><family name="serif"><font> NotoSerif-Regular.ttf </font></family><alias name="sans" to="sans-serif"/></familyset>';
const result = parser.parse(xml, '/system/etc/fonts.xml');
assert.equal(result.ok, true);
assert.equal(result.report.familyCount, 2);
assert.equal(result.report.fontEntryCount, 3);
assert.equal(result.report.aliases[0].to, 'sans-serif');
assert.equal(result.report.families[0].fonts[1].weight, 700);
const unusualStyle = parser.parse('<familyset><family name="x"><font style="oblique" index="2">Face.ttc</font></family></familyset>').report;
assert.equal(unusualStyle.families[0].fonts.length, 1);
assert.equal(unusualStyle.families[0].fonts[0].index, 2);
assert.equal(unusualStyle.families[0].fonts[0].italic, false);
assert.equal(unusualStyle.families[0].fonts[0].resolvedStyle, 'normal');
assert.ok(unusualStyle.warnings.includes('FONT_STYLE_UNRECOGNIZED_AOSP_TREATS_AS_NORMAL:Face.ttc'));
assert.equal(result.report.source, '/system/etc/fonts.xml');
const graphXml = '<familyset><family name="sans-serif"><font>Regular.ttf</font></family><family name="sans-serif-medium" lang="und" variant="compact"><font>Medium.ttf</font></family><family name="emoji"><font fallbackFor="sans-serif">Emoji.ttf<axis tag="wght" stylevalue="650"/><axis tag="wdth" stylevalue="90"/></font></family><alias name="sans" to="sans-chain" weight="500"/><alias name="sans-chain" to="sans-serif"/><alias name="cycle-a" to="cycle-b"/><alias name="cycle-b" to="cycle-a"/><alias name="bad" to="missing-family" weight="0"/></familyset>';
const graph = parser.parse(graphXml).report.selectionGraph;
assert.equal(graph.model, 'static-xml-structure-only');
assert.equal(graph.families[0].role, 'named-family');
assert.equal(graph.families[2].role, 'named-family');
assert.deepEqual(graph.fallbackGroups['sans-serif'], [{ familyIndex: 2, fontIndex: 0, familyName: 'emoji', file: 'Emoji.ttf' }]);
assert.deepEqual(graph.families[2].fontFallbacks, [{ fontIndex: 0, fallbackFor: 'sans-serif', file: 'Emoji.ttf' }]);
assert.equal(graph.aliasResolutions[0].status, 'resolved-family');
assert.equal(graph.aliasResolutions[0].familyName, 'sans-serif');
assert.deepEqual(graph.aliasResolutions[0].chain, ['sans', 'sans-chain']);
assert.equal(graph.aliasResolutions[2].status, 'alias-cycle');
assert.equal(graph.aliasResolutions[4].status, 'unresolved-target');
assert.equal(graph.runtimeTypefaceSelection, 'not-established');
const customizationXml = '<fonts-modification version="1"><family customizationType="new-named-family" name="custom-sans"><font weight="400">Custom.ttf</font></family><family-list customizationType="new-named-family"><family name="custom-serif"><font>CustomSerif.ttf</font></family><family name="custom-mono"><font>CustomMono.ttf</font></family></family-list><family customizationType="new-locale-family" lang="ja" operation="prepend"><font fallbackFor="sans-serif">Japanese.ttf</font></family><alias name="custom" to="custom-sans"/></fonts-modification>';
const customization = parser.parse(customizationXml, '/product/etc/fonts_customization.xml').report;
assert.equal(customization.rootKind, 'fonts-modification');
assert.equal(customization.familyCount, 4);
assert.equal(customization.aliasCount, 1);
assert.equal(customization.customizationOperations.length, 3);
assert.deepEqual(customization.customizationOperations[1].familyNames, ['custom-serif', 'custom-mono']);
assert.equal(customization.customizationOperations[2].customizationType, 'new-locale-family');
assert.equal(customization.customizationOperations[2].lang, 'ja');
assert.equal(customization.customizationOperations[2].operation, 'prepend');
assert.equal(customization.families[3].operation, 'prepend');
assert.equal(customization.selectionGraph.families[3].operation, 'prepend');
assert.equal(customization.selectionGraph.families[1].customizationType, 'new-named-family');
assert.equal(customization.selectionGraph.families[1].operation, null);
assert.equal(customization.customizationOperations[1].sourcePath, '/fonts-modification/family-list[1]');
assert.equal(customization.customizationOperations[2].sourcePath, '/fonts-modification/family[2]');
assert.equal(customization.selectionGraph.families[3].sourcePath, customization.customizationOperations[2].sourcePath);
assert.equal(customization.selectionGraph.fallbackGroups['sans-serif'][0].file, 'Japanese.ttf');
assert.equal(customization.warnings.some(x => x.startsWith('UNSUPPORTED_CUSTOMIZATION_TYPE')), false);
const xiaomiXml = fs.readFileSync(path.join(__dirname, 'fixtures/xiaomi/k100pm-mi-customization.xml'), 'utf8');
const xiaomi = parser.parse(xiaomiXml, '/product/etc/mi_fonts_customization.xml').report;
assert.deepEqual(xiaomi.selectionGraph.families.map(f => [f.lang, f.customizationType, f.operation]), [
  ['zh-Hans', 'new-locale-family', 'prepend'],
  ['zh-Hant,zh-Bopo', 'new-locale-family', 'prepend']
]);
assert.deepEqual(xiaomi.families[0].fonts.map(f => [f.file, f.postScriptName, f.weight, f.axes[0].styleValue]), [
  ['MiSansVF.ttf', 'MiSansVF', 100, 150], ['MiSansVF.ttf', 'MiSansVF', 400, 400], ['MiSansVF.ttf', 'MiSansVF', 950, 700]
]);
assert.equal(xiaomi.selectionGraph.runtimeTypefaceSelection, 'not-established');
assert.match(xiaomi.selectionGraph.interpretation, /do not establish effective merge order/);
const otherOperations = parser.parse(`<fonts-modification version="1">
  <family lang="ja" customizationType="new-locale-family" operation="append"><font>Append.ttf</font></family>
  <family lang="ko" customizationType="new-locale-family" operation="replace"><font>Replace.ttf</font></family>
  <family lang="th" customizationType="new-locale-family" operation="unknown"><font>Unknown.ttf</font></family>
</fonts-modification>`).report;
for (const projection of [otherOperations.families, otherOperations.selectionGraph.families, otherOperations.customizationOperations]) {
  assert.deepEqual(projection.map(f => f.operation), ['append', 'replace', 'unknown']);
}
assert.ok(otherOperations.warnings.includes('INVALID_LOCALE_FALLBACK_OPERATION:unknown'));
const graphReport = parser.parse(graphXml).report;
assert.deepEqual(graphReport.families[2].fonts[0].axes, [
  { tag: 'wght', styleValue: 650 }, { tag: 'wdth', styleValue: 90 }
]);
assert.equal(graphReport.families[2].fonts[0].fallbackFor, 'sans-serif');
const duplicateGraph = parser.parse('<familyset><family name="x"><font>A.ttf</font></family><family name="x"><font>B.ttf</font></family><alias name="x-alias" to="x"/></familyset>').report.selectionGraph;
assert.deepEqual(duplicateGraph.duplicateFamilyNames, ['x']);
assert.equal(duplicateGraph.aliasResolutions[0].status, 'ambiguous-family-name');
assert.throws(() => parser.parse('<!DOCTYPE x><familyset/>'), e => e.code === 'XML_DTD_DISABLED');
assert.throws(() => parser.parse('<familyset><family></familyset>'), e => e.code === 'XML_NESTING');
assert.throws(() => parser.parse('<familyset><family name="x" name="y"/></familyset>'), e => e.code === 'XML_ATTRIBUTE');
assert.throws(() => parser.parse('<wrong/>'), e => e.code === 'FONT_CONFIG_ROOT');
console.log('v4 ROM font profile tests: PASS');
