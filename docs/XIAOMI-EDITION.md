# OmniFont Xiaomi Edition v4.1

## Product boundary

OmniFont v4.1 is scoped to Xiaomi and Redmi devices running MIUI or HyperOS.
Other Android ROMs are unsupported. Root-manager compatibility is a separate
axis: Magisk, KernelSU, KernelSU Next, SukiSU Ultra and APatch are detected
through the existing manager adapter, but a detected manager is not proof that
its mount provider is active or compatible.

## Current implementation boundary

This branch preserves the existing font library, parser, WebUI, transaction
lock, backup/recovery code, runtime FontManagerService reader and opt-in boot
probe. It adds a Xiaomi-specific read-only profile and structured advisory plan, plus an opt-in experimental systemless backend limited to the validated Redmi K100PM / songyuan / HyperOS / Android 17 runtime map.

The profile records:
- Xiaomi/Redmi device and ROM properties;
- Root manager identity and confidence;
- metamodule link and current mount namespace evidence;
- existing font XML/config files and SHA-256;
- available font directories;
- bounded `cmd font dump` output, status, byte count and checksum.

The advisory planner intentionally returns `writable:false`. The separate
experimental apply command accepts only the K100PM / songyuan / HyperOS / SDK 37
profile and the exact runtime paths observed in the supplied profile. It checks
Latin/CJK cmap thresholds, validates the original four-face NotoSansCJK
collection, extracts and preserves Japanese/Korean faces 0/1, replaces only
Chinese TTC face index 2/3 with the same selected CJK source, while preserving
Japanese/Korean TTC face index 0/1, then writes three files
through the existing systemless transaction backend. This does not preserve the
original SC/TC-specific glyph-outline differences; cmap thresholds are coarse
filters, not proof of complete character coverage. KSU-family managers must
also expose the target mountpoint and metadata-confirmed provider state. The
command is opt-in, requires reboot, and includes a restore action. It remains
unverified on the actual phone until the user tests it. The apply transaction persists checksums for its three overlay files; the opt-in boot probe compares those checksums with the active /system/fonts files at post-mount, service-commit and boot-completed stages, recording match/mismatch/missing evidence.
## Why this is strict

A static `fonts.xml` file may differ from the FontManagerService runtime dump.
A theme font copy is not proof of system-wide FontManager coverage. TTC files
can be shared by multiple fallback families with different face indexes.
Replacing a TTC container with one TTF can break language fallback. Root
manager detection and a metamodule marker do not prove that a mount happened
in the process namespace used by system services.

## CLI

- `sh module/core/xiaomi/profile.sh detect`
- `sh module/core/xiaomi/profile.sh report`
- `sh module/core/xiaomi/profile.sh plan`
- `sh module/core/xiaomi/apply.sh apply`
- `sh module/core/xiaomi/apply.sh restore`

The profile and plan are read-only. Apply/restore are explicit write
operations routed through the module operation lock. Share the profile JSON
only after reviewing device identifiers and build fingerprint for privacy.

## Validation matrix

| Area | Current state |
|---|---|
| Xiaomi / Redmi detection | Implemented, read-only |
| MIUI / HyperOS identification | Implemented, read-only |
| Root manager detection | Existing adapter retained |
| Runtime font config | Existing reader retained; Xiaomi profile wraps it |
| Advisory target report | Implemented; non-writable |
| Full system-family replacement | Not implemented / not certified |
| Chinese fallback and TTC face-preserving replacement | Not implemented / not certified |
| Root-manager mount timing on each supported manager | Requires device testing |
| Actual Typeface and glyph rendering | Requires device testing |
| Recovery and uninstall | Existing mechanisms retained; Xiaomi backend audit required |

## K100PM experimental runtime map

The supplied K100PM profile reports `sans-serif` → `/system/fonts/Roboto-Regular.ttf`, generic `zh` → `/system/fonts/MiSansL3.otf`, `zh-Hans` → `/system/fonts/NotoSansCJK-Regular.ttc` face 2, `zh-Hant,zh-Bopo` → the same TTC face 3, Japanese → face 0, and Korean → face 1. The experimental builder keeps face 0/1 from the original collection and inserts the selected CJK source into face 2/3. It does not replace NotoSerifCJK, emoji, symbols, or other language fallback families. This is a targeted first test, not universal system-font coverage.

## Release gate

Do not mark a backend or manager as fully supported until install, apply,
reboot persistence, SystemUI stability, language fallback, rollback and
uninstall have been tested on a real Xiaomi device with that manager.


## CI note

The Xiaomi Edition profile, runtime mapper, guarded overlay, TTC face preservation, and transaction safety checks are included in standard CI. Passing those checks confirms shell/package structure only; it does not certify a writable system-font backend or real-device rendering.
