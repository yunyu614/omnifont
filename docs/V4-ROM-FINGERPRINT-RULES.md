# OmniFont v4 ROM Fingerprint Rules

## Purpose

The fingerprint evaluator is a read-only classifier for explicit, reviewable ROM profile rules. It is deliberately separate from generic ROM-family detection. It combines evidence that may include the detected ROM family/version, build fingerprint, configuration paths and SHA-256 values, and parsed XML family/alias structure.

## Rule contract

The rule library uses `omnifont.rom-profile-rules.v1`:

- `id`, `family`, `validationStatus`, and `match` are required.
- Supported families: HyperOS, MIUI, ColorOS, OriginOS, One UI, EMUI, MagicOS and AOSP-derived.
- Match predicates are conjunctive: `romFamily`, `versionPrefix`, `fingerprintContains`, `configPathsAll`, `configSha256All`, `familyNamesAll`, `aliasNamesAll`, and `minFamilyCount`.
- `validationStatus` is `unverified`, `lab-verified` or `device-verified`. Unverified rules are capped at low confidence; lab-verified rules cannot claim high confidence.
- `evidence` and `provenance` should identify the sample source and validation record. The evaluator does not treat those labels as proof.

The repository rule set intentionally starts empty. No HyperOS/MIUI model-specific hashes or structural signatures are asserted without a real collected device bundle and independently reviewed provenance.

## Result semantics

- `unknown`: no rule matched, including when the rule set is empty.
- `matched`: one or more rules matched one ROM family.
- `ambiguous`: conflicting generic ROM evidence or matches across multiple families.

A matching fingerprint is not a compatibility verdict. A config hash does not prove Android consumes that file; XML structure does not prove Typeface selection. This evaluator never authorizes `plan`, `apply`, mounts, writes or reboot operations.

## Integration

`rom-font-profile-bundle.js` invokes the evaluator using an explicitly supplied `options.romProfileRules` rule set. Parsed XML reports are passed internally for structural predicates. If no rule set is supplied, the evaluator receives an empty rule set and returns `unknown`. The normal font-reference audit remains independent and available.

## Validation

Run:

```sh
node --check module/webroot/v4/rom-profile-rules.js
node test/v4-rom-profile-rules.cjs
node test/v4-rom-font-profile-bundle.cjs
```
