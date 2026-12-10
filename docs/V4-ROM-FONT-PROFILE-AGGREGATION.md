# OmniFont v4 ROM Font Profile Aggregation

This layer combines multiple caller-supplied Android font configuration XML documents with a caller-supplied, read-only font inventory.

## Input contract

`aggregate(sources, inventory, options)` accepts. The `profile-dump` command provides a bounded JSON export of XML sources; extract only entries whose `status` is `included` and pass their `path`, `sha256` and `xml` fields to this API. The font inventory remains a separate input from `profile-report`.
- `sources[]`: `{ path, sha256, xml, customizationType? }`. XML is parsed by the strict `rom-font-profile.js` parser. The path and hash remain attached to each report as provenance.
- `inventory[]`: `{ path, exists?, isSymlink? / is_symlink?, size? / size_bytes?, sha256? }`. This is produced by a read-only device inventory step; the aggregator does not access the filesystem. When `exists` is omitted, the aggregator records `existence-unverified` rather than assuming that the path exists.
- `options.fontRoots`: optional subset of the known partition font roots.

## Safety and interpretation

Only a basename is accepted from an XML `<font>` entry. Absolute paths, slash/backslash paths, NUL, dot segments and traversal are rejected. Matching is exact and restricted to known partition font roots. Duplicate names across partitions are all reported; no partition precedence is inferred. A missing inventory entry means `not-in-inventory`, not proof that a file does not exist.

The per-font `inventory` result distinguishes `present`, `symlink-target-present`, `missing`, `dangling-symlink`, `existence-unverified`, `not-in-inventory`, `multiple-candidates` and rejected unsafe paths. The top-level `fontReferenceAudit` consolidates repeated XML references by filename, deduplicates candidate paths, records source provenance and reports status counts in `summary.fontReferenceStatusCounts`. A repeated reference to the same path is not incorrectly counted as a second partition candidate. `missing` and `dangling-symlink` are distinct states; neither is silently treated as a usable font. Multiple partition candidates remain ambiguous, and the aggregator does not choose precedence. The aggregator also reports repeated family definitions and aliases with conflicting targets/weights. OEM customization documents are flagged as unresolved. Android inheritance, OEM customization semantics, actual Typeface selection and mount precedence are deliberately not interpreted.

This is a read-only evidence report, not a compatibility verdict or modification plan. It does not read files, hash files, modify XML, mount partitions, or enable `plan`/`apply`.
