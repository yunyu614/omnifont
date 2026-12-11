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

The device evidence collected on 2026-12-11 supersedes the older candidate-813 XML snapshot for the current K100PM configuration. The current device has:

- `/product/etc/mi_fonts_customization.xml`, containing `customizationType="new-locale-family"`, `operation="prepend"`, `lang="zh-Hans"` and MiSansVF.ttf entries with PostScript name MiSansVF and wght axes.
- The same Xiaomi customization file separately prepends MiSansTCVF.ttf for `zh-Hant,zh-Bopo`.
- `/system/etc/fonts.xml` and `/system_ext/etc/hyper_fonts.xml` are byte-identical in the supplied capture. Both contain a zh-Hans MiSansVF family near the beginning, a generic zh MiSansL3 family, and a later zh-Hans NotoSansCJK-Regular.ttc face-2 family.
- The system_server process can read the referenced font files. The observed system_server /system/fonts mount is a KSU overlay whose lowerdir includes the OmniFont module path; this proves mount-chain presence, not that a payload font is active or that the overlay is writable.
- The theme font path is a separate chain: MiSansVF_Overlay.ttf resolves through the theme webview link to /data/system/theme/fonts/Roboto-Regular.ttf. It must not be conflated with the locale-specific zh-Hans MiSansVF family.

The XML inventory now includes `/product/etc/mi_fonts_customization.xml` and preserves `customizationType`, `operation`, and an explicit source-level precedence label (`prepend-before-base`, `append-after-base`, or `replace-base`). These labels describe the XML operation, not a complete emulation of the OEM FontManager merge algorithm. Runtime family dumps, source XML, theme links and app Typeface selection remain distinct evidence layers.

The older candidate-813 report did not contain MiSansVF. That report is a historical capture and must not be used as the current K100PM configuration. The current evidence corrects the old conclusion that zh-Hans only mapped to Noto TTC face 2. MiSansVF is explicitly prepended by Xiaomi customization, while Noto TTC face 2 remains another configured zh-Hans family entry. MiSansL3 remains the separate generic zh fallback.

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
| XML family inventory | Read-only scanner includes Xiaomi mi_fonts_customization.xml and preserves prepend/append/replace provenance; OEM merge semantics still require runtime correlation |
| Runtime/XML comparison | Source-level OEM operation captured; effective merged family order and locale matching still require runtime validation |
| Font binary cmap/metrics/axis validation | Existing parser utilities; comprehensive validation incomplete |
| TTC shared-reference graph | Not implemented / not certified |
| K100PM system_server mount visibility | Not proven |
| K100PM write backend | Disabled |
| Actual Typeface and glyph rendering | Requires device testing |
| Recovery and uninstall | Existing mechanisms retained; Xiaomi historical transaction path needs full audit |

## Release rule

CI and ZIP packaging are necessary but insufficient. No release may claim working K100PM font replacement until the mapping, font compatibility, system_server mount visibility, real rendering, rollback and reboot tests all pass on the target device.