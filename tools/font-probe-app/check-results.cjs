const fs = require('node:fs');
const { TextDecoder } = require('node:util');

const locales = ['zh-Hans-CN', 'zh-Hant-TW', 'ja-JP'];
const weights = ['400', '700'];
const codepoints = ['U+4E2D', 'U+9AA8', 'U+9AD4', 'U+FF0C', 'U+3002', 'U+0041'];

function analyze(text) {
  let lines = text.trimEnd().split(/\r?\n/);
  if (lines[0] === 'OMNIFONT_APP_REPORT_V1') {
    if (lines.length !== 4 || lines[1] !== 'font-map=zygote-app-inherited' ||
        !lines[2].startsWith('glyphs-base64=') || lines[3] !== 'END_OMNIFONT_APP_REPORT') {
      throw new Error('Incomplete launcher report');
    }
    lines = [`INSTRUMENTATION_RESULT: ${lines[1]}`, `INSTRUMENTATION_RESULT: ${lines[2]}`, 'INSTRUMENTATION_CODE: -1'];
  }
  const result = new Map();
  for (const line of lines) {
    const match = /^INSTRUMENTATION_RESULT: ([^=]+)=(.*)$/.exec(line);
    if (!match) continue;
    if (result.has(match[1])) throw new Error('Duplicate instrumentation result key');
    result.set(match[1], match[2]);
  }
  if (lines.at(-1) !== 'INSTRUMENTATION_CODE: -1' || result.has('error') ||
      result.get('font-map') !== 'zygote-app-inherited') {
    throw new Error('App instrumentation did not complete successfully');
  }
  const encoded = result.get('glyphs-base64') || '';
  const data = Buffer.from(encoded, 'base64');
  if (!encoded || data.toString('base64') !== encoded) throw new Error('Invalid glyph payload encoding');
  const expected = new Set(locales.flatMap(locale => weights.flatMap(weight =>
    codepoints.map(cp => `${locale}\t${weight}\t${cp}`))));
  const glyphs = new Map();
  for (const row of new TextDecoder('utf-8', { fatal: true }).decode(data).trimEnd().split(/\r?\n/)) {
    const [locale, weight, cp, glyph, path, face, axes, ...extra] = row.split('\t');
    const key = `${locale}\t${weight}\t${cp}`;
    if (extra.length || !expected.has(key) || !/^\d+$/.test(glyph || '') || Number(glyph) > 65535 ||
        !/^\d+$/.test(face || '') || !Number.isSafeInteger(Number(face)) || !path || !/^\[.*\]$/.test(axes || '')) {
      throw new Error('Invalid glyph row');
    }
    if (!glyphs.has(key)) glyphs.set(key, []);
    glyphs.get(key).push({ glyph: Number(glyph), path: path === 'null' ? null : path, face: Number(face), axes });
  }
  const missingSamples = [...expected].filter(key => !glyphs.has(key));
  const unresolvedSamples = [...glyphs].filter(([, items]) => items.some(item => item.glyph === 0 || item.path === null)).map(([key]) => key);
  return { sampleCount: glyphs.size, missingSamples, unresolvedSamples, glyphs: Object.fromEntries(glyphs) };
}

if (require.main === module) {
  try {
    if (process.argv.length !== 3) throw new Error('Usage: node check-results.cjs INSTRUMENTATION_OUTPUT');
    const stat = fs.statSync(process.argv[2]);
    if (!stat.isFile() || stat.size > 128 * 1024) throw new Error('Invalid instrumentation output file');
    const report = analyze(fs.readFileSync(process.argv[2], 'utf8'));
    console.log(JSON.stringify(report, null, 2));
    if (report.missingSamples.length || report.unresolvedSamples.length) process.exitCode = 1;
  } catch (error) {
    console.error(error.message);
    process.exitCode = 2;
  }
}
module.exports = { analyze };
