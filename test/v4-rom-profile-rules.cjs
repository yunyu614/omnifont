'use strict';
const assert = require('node:assert/strict');
const api = require('../module/webroot/v4/rom-profile-rules.js');
const bundle = {
  profile: {
    rom: { family: 'hyperos', version: '2.0', confidence: 'low', fingerprint: 'xiaomi/device/release' },
    font_configs: [{ path: '/system/etc/fonts.xml', sha256: 'a'.repeat(64) }]
  },
  configuration_dump: { sources: [{ status: 'included', xml: '<familyset/>' }] },
  _parsedSources: [{ familyCount: 12, families: [{ name: 'sans-serif' }, { name: 'serif' }], aliases: [{ name: 'sans' }] }]
};
const empty = api.evaluate(bundle, { schema: api.schema, rules: [] });
assert.equal(empty.status, 'unknown');
assert.equal(empty.family, 'unknown');
const rules = { schema: api.schema, rules: [{
  id: 'fixture-hyperos-2', family: 'hyperos', profile: 'fixture',
  validationStatus: 'unverified', confidence: 'high',
  evidence: ['rom-version', 'config-sha256', 'xml-family-names'],
  match: {
    romFamily: 'hyperos', versionPrefix: '2.',
    fingerprintContains: 'xiaomi/device',
    configPathsAll: ['/system/etc/fonts.xml'],
    configSha256All: [{ path: '/system/etc/fonts.xml', sha256: 'a'.repeat(64) }],
    familyNamesAll: ['sans-serif', 'serif'], aliasNamesAll: ['sans'], minFamilyCount: 10
  }
}] };
const matched = api.evaluate(bundle, rules);
assert.equal(matched.status, 'matched');
assert.equal(matched.family, 'hyperos');
assert.equal(matched.confidence, 'low', 'unverified rule must be capped at low');
const conflict = structuredClone(bundle);
conflict.profile.rom.conflict = 'true';
assert.equal(api.evaluate(conflict, rules).status, 'ambiguous');
const wrong = structuredClone(bundle);
wrong.profile.rom.version = '3.0';
assert.equal(api.evaluate(wrong, rules).status, 'unknown');
const multi = structuredClone(rules);
multi.rules.push({ id: 'fixture-miui', family: 'miui', validationStatus: 'device-verified', match: { romFamily: 'hyperos' } });
assert.equal(api.evaluate(bundle, multi).status, 'ambiguous');
assert.throws(() => api.evaluate(bundle, { rules: [] }), e => e.code === 'ROM_RULE_SCHEMA');
const malformed = { schema: api.schema, rules: [{ id: 'bad', family: 'hyperos', validationStatus: 'device-verified', match: { configSha256All: [{ path: '/x', sha256: 'bad' }] } }] };
assert.equal(api.evaluate(bundle, malformed).rejectedRules[0].reason, 'invalid-configSha256All');
console.log('v4 ROM profile rule evaluator tests: PASS');
