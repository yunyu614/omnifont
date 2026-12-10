# OmniFont v4 Font Parser

The v4 parser is a read-only inspection component. It does not install fonts, edit system XML, mount partitions, or write to system paths.

## Supported containers

- SFNT TrueType-flavoured fonts (TTF)
- OpenType CFF-flavoured fonts (OTF)
- TrueType Collections (TTC), with a bounded face count

WOFF and WOFF2 are not supported by this parser.

## Inspected metadata

- Name IDs for family, subfamily, full name, PostScript name, and typographic family/subfamily
- OS/2 weight class, width class, and italic selection bit
- head units-per-em and maxp glyph count
- cmap format 4 and format 12 codepoint groups, with table/subtable boundary and ordering checks
- fvar axes and named-instance coordinates
- avar axis segment maps
- STAT design-axis metadata and bounds-checked axis-value record offsets
- A warning-oriented quality report for missing names, implausible metrics, and absent/very low cmap coverage

## Interpretation and limitations

estimatedCodepointCoverage is a count of codepoints described by the selected cmap ranges. It is not a count of distinct non-zero glyph mappings and does not prove that glyphs can be shaped or rendered. A range can still map some codepoints to glyph zero. The parser does not validate table checksums, outlines, hinting programs, OpenType layout/shaping tables, color glyph tables, or rendered output.

STAT axis-value records are bounds-checked but their individual formats and semantics are not decoded. The parser does not instantiate variable fonts or apply variation deltas. fvar and avar inspection is metadata-only.

## Safety contract

Malformed or out-of-bounds structures must fail parsing with a stable error code; callers must treat a parse failure as an invalid/untrusted font and must not attempt installation. Quality warnings are advisory and are not equivalent to a security verdict or a guarantee of compatibility.

This parser is one component of the v4 pipeline. A successful parse is not evidence that a font is compatible with a particular ROM, that its Chinese glyph coverage is sufficient, or that applying it to a device is safe.


## Android family, alias and fallback graph

The ROM font XML reader also emits a static `selectionGraph` for each parsed `familyset`:

- Family definitions retain document order and expose their declared name, `lang`, and `variant` attributes.
- Font entries retain `index`, `weight`, `style`, `postScriptName`, and font-level `fallbackFor`.
- Nested `axis` entries are parsed as four-character tags with numeric `stylevalue`; malformed axes are reported.
- Fallback font entries are grouped by their literal font-level `fallbackFor` value. The parser does not reinterpret locale matching or framework fallback policy.
- Alias chains are followed structurally until they reach one uniquely declared family, an unresolved target, a duplicate/ambiguous name, or a cycle.
- Duplicate family names, duplicate alias names, incomplete aliases, and invalid alias weights are reported as warnings.
- Alias weight is preserved as configuration metadata. It is not converted into a runtime font matching decision.

The graph is evidence about the XML structure only. Document order is not asserted to be runtime precedence, and an alias resolving to a family does not prove that Android selected that family for a particular text run. Runtime Typeface selection remains `not-established`.


## OEM customization XML

The reader recognizes both Android XML roots:

- `familyset` for the base font configuration.
- `fonts-modification` for OEM/product customization configuration.

For `fonts-modification`, it structurally records direct `family`, `family-list`, and `alias` entries. It recognizes the AOSP customization types `new-named-family` and `new-locale-family`; locale operations `append`, `prepend`, and `replace` are recorded as declared metadata. A family-list's named family members are retained individually.

This is not a full reimplementation of Android's merge pipeline. In particular, the analyzer does not apply OEM overrides to the base family set, execute locale fallback operations, resolve framework flags, inspect updated-font maps, or prove that every declared font file survives Android's runtime validation. Unknown customization types are warnings, not silently interpreted behavior.

The implementation was cross-checked against AOSP `FontListParser` and `FontCustomizationParser`:
- https://android.googlesource.com/platform/frameworks/base/+/4fda9095ba9b/graphics/java/android/graphics/FontListParser.java
- https://android.googlesource.com/platform/frameworks/base.git/+/master/graphics/java/android/graphics/fonts/FontCustomizationParser.java
- https://android.googlesource.com/platform/prebuilts/fullsdk/sources/android-35/+/refs/heads/androidx-swiperefreshlayout-release/android-35/android/graphics/fonts/FontCustomizationParser.java


## Cross-source customization merge candidates

When a bundle contains both base `familyset` reports and OEM `fonts-modification` reports, aggregation emits `customizationMergePlan`:

- OEM `new-named-family` definitions with names already present in the base configuration are listed as potential base-family overrides.
- OEM named families whose names do not occur in the base configuration are listed as potential additions.
- OEM aliases are retained separately.
- `new-locale-family` operations are listed with their declared locale and operation.

This mirrors the broad structure of the AOSP merge path, where OEM named families can override same-named base families and OEM aliases are added to the font configuration. It deliberately does not execute the merge, apply locale fallback operations, or resolve product/ROM-specific deviations. The plan is marked `candidate-only`, with `mergeApplied: false` and runtime Typeface selection `not-established`.

AOSP reference: `FontListParser.readFamilies` combines OEM named families and aliases with the base `familyset`: https://android.googlesource.com/platform/frameworks/base/+/4fda9095ba9b/graphics/java/android/graphics/FontListParser.java


## Source-aware font directory resolution

Font references are now checked against a source-specific font directory when the configuration path provides a defensible clue. Canonical AOSP paths such as `/system/etc/fonts.xml` and `/product/etc/fonts_customization.xml` map to `/system/fonts` and `/product/fonts` respectively. Other known partition `/etc/` paths use a medium-confidence partition inference. Unknown source paths fall back to all known font roots with low confidence; callers may provide an explicit `fontRoots` override.

A same-basename file found in different source roots is not automatically treated as an ambiguity: if each XML source resolves to one candidate in its own inferred root, the audit reports `present-in-multiple-source-roots`. Multiple candidates within the same source remain `multiple-candidates` and require review. This prevents a base system font and an OEM product font with the same filename from being incorrectly conflated.


The font entry parser follows AOSP's current `FontListParser` treatment of the `style` attribute: only the literal `italic` sets the italic flag; other values are treated as upright/normal for the parsed style and retained with a warning rather than silently discarded. Font collection `index` defaults to zero and is preserved.
