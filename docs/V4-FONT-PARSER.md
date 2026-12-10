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
