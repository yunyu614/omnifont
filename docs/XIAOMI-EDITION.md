# OmniFont Xiaomi Edition v4.1

## Product boundary

OmniFont v4.1 is scoped to Xiaomi and Redmi devices running MIUI or HyperOS. Other Android ROMs are unsupported. Root-manager compatibility is a separate axis: Magisk, KernelSU, KernelSU Next, SukiSU Ultra and APatch are detected through the existing manager adapter, but a detected manager is not proof that its mount provider is active or compatible.

## Current implementation boundary

This branch preserves the font library, parser, WebUI, transaction lock, backup/recovery code, runtime FontManagerService reader and opt-in boot probe. It adds a Xiaomi-specific read-only profile, XML family scanner and structured advisory plan. K100PM font writes are disabled. There is no currently certified systemless write backend for the observed device.

The profile records device and ROM properties, Root manager identity, metamodule/mount namespace observations, font XML/config files and hashes, font directories, and bounded FontManagerService dump output.

The planner combines two independent evidence sources:

- FontManagerService runtime families and resolved font paths.
- XML family/font declarations, including language tags, file names, weight, style, variable axes, TTC face indexes, source paths and line numbers.

The XML scanner is an inventory tool, not an XML rewrite engine. It does not infer that an XML declaration is active in FontManager. Runtime and XML records must be compared rather than silently treated as equivalent.

## Latest K100PM mapping evidence

The latest complete plan report supplied for candidate 813 is valid JSON and contains 801 XML font records from three readable files:

- /system/etc/fonts.xml: 297 records.
- /system/etc/font_fallback.xml: 207 records.
- /system_ext/etc/hyper_fonts.xml: 297 records.

The later candidate-813 report contains no MiSansVF.ttf or MiSansVF_Overlay.ttf. The earlier 2026-12-10 profile bundle did contain MiSansVF_Overlay.ttf in the named sans-serif XML family and MiSansVF.ttf in zh-Hans XML, but its FontManager runtime dump still reported Roboto-Regular.ttf for named sans-serif and NotoSansCJK-Regular.ttc face 2 for zh-Hans. The two captures are different system states; see docs/K100PM-EVIDENCE-TIMELINE.md. MiSansL3.otf is the generic zh fallback, not the zh-Hans family.

The observed Simplified Chinese XML entries in fonts.xml and hyper_fonts.xml point to NotoSansCJK-Regular.ttc, face index 2, with weight declarations 100 through 900 and corresponding wght axes. The runtime FontManager candidate summary also points zh-Hans to NotoSansCJK-Regular.ttc face 2. font_fallback.xml additionally declares NotoSans and NotoSerif CJK fallback entries for zh-Hans, face 2.

Traditional Chinese uses TTC face 3; Korean uses face 1. The XML declares Japanese face 0, while the runtime dump summary did not expose an explicit Japanese index. The runtime summary includes Roboto for the Latin default and MiSansL3 for generic zh.

Earlier notes reflected a historical XML snapshot, not necessarily the active runtime family. A fixture containing MiSansVF is synthetic parser test data only. Runtime FontManager output is the stronger evidence of the family currently resolved by the system service; static XML inventory remains a separate configuration source.

## Why writes remain disabled

A complete replacement map cannot be inferred from file names alone. Before any write is enabled, the implementation must establish:

1. Runtime family resolution and the exact target paths for every intended family, including all weight/style/axis variants.
2. Font binary integrity, cmap coverage, glyph metrics, weight and italic behavior, and variable-font axis compatibility.
3. TTC face count and per-face structure, plus all shared references to the TTC container. No TTC should be rebuilt or replaced until all consumers are accounted for.
4. Root manager/provider behavior and mount timing on the target ROM.
5. Actual target visibility from the system_server mount namespace, not merely from a root shell or module directory.
6. Post-reboot Typeface resolution and visual rendering across Chinese, Traditional Chinese, Japanese, Korean, Latin, punctuation and representative weights.
7. Transaction rollback, interrupted-boot recovery, disable and uninstall.

The K100PM apply entry currently returns TARGET_MAP_INCOMPLETE before creating a transaction or touching system font paths. Restore is retained only for a matching historical transaction from an earlier candidate. Do not ship this route as a working font replacement.

## CLI

- sh module/core/xiaomi/profile.sh detect
- sh module/core/xiaomi/profile.sh report
- sh module/core/xiaomi/profile.sh plan
- sh module/core/xiaomi/apply.sh apply
- sh module/core/xiaomi/apply.sh restore

Profile, plan and mount-visibility are read-only. The mount-visibility probe reads the system_server PID, mount namespace, mountinfo and the system_server-visible font files through /proc; it compares file hashes against module payloads when present. An inaccessible /proc/<pid>/root path is reported as unavailable evidence, never treated as a successful mount. Review device identifiers and build fingerprint before sharing a profile report.

## Validation matrix

| Area | Current state |
|---|---|
| Xiaomi / Redmi detection | Implemented, read-only |
| MIUI / HyperOS identification | Implemented, read-only |
| Root manager detection | Existing adapter retained; per-manager device tests pending |
| Runtime FontManager reader | Existing reader retained; K100PM report supplied |
| XML family inventory | Read-only scanner; fixture coverage and device report available |
| Runtime/XML comparison | Inventory available; precedence and full family graph still need formal validation |
| Font binary cmap/metrics/axis validation | Existing parser utilities; comprehensive validation incomplete |
| TTC shared-reference graph | Not implemented / not certified |
| K100PM system_server mount visibility | Not proven |
| K100PM write backend | Disabled |
| Actual Typeface and glyph rendering | Requires device testing |
| Recovery and uninstall | Existing mechanisms retained; Xiaomi historical transaction path needs full audit |

## Release rule

CI and ZIP packaging are necessary but insufficient. No release may claim working K100PM font replacement until the mapping, font compatibility, system_server mount visibility, real rendering, rollback and reboot tests all pass on the target device.