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

The advisory planner intentionally returns `writable:false`. The normal Apply
button routes the validated K100PM / songyuan / HyperOS / SDK 37 profile through
the guarded systemless backend. The selected font is copied byte-for-byte to
the generic Chinese fallback `/system/fonts/MiSansL3.otf`. Unless the user has
explicitly selected a Latin font, the original `Roboto-Regular.ttf` is retained.
The original four-face `NotoSansCJK-Regular.ttc` is copied unchanged and remains
the final locale-specific fallback; OmniFont does not extract, repack or rewrite
its face indexes in this compatibility build. The staged SFNT files are checked
for format, cmap range coverage and byte identity before the mount transaction.
No font name-table rewriting is performed. This deliberately favors valid,
readable rendering over forcing every CJK glyph into one selected font; glyphs
missing from the selected font continue to come from the OEM fallback.
Before reboot, the apply path verifies the staged module payload and checksums;
it does not claim that system services can already see the new overlay in the
current session. The change requires a full reboot and includes a restore action.
After reboot, the opt-in boot probe compares the active `/system/fonts` files
with the recorded payload checksums. Real Typeface selection and glyph rendering
still require device validation.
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

The supplied K100PM profile reports `sans-serif` → `/system/fonts/Roboto-Regular.ttf`, generic `zh` → `/system/fonts/MiSansL3.otf`, `zh-Hans` → `/system/fonts/NotoSansCJK-Regular.ttc` face 2, `zh-Hant,zh-Bopo` → the same TTC face 3, Japanese → face 0, and Korean → face 1. This compatibility build changes only the generic `zh` fallback (and an explicitly selected Latin font); it keeps the OEM TTC unchanged, so the Simplified/Traditional/Japanese/Korean faces retain their original data and indexes. Fonts that lack a glyph fall back to the OEM collection. NotoSerifCJK, emoji, symbols, and other language families are not replaced. This prioritizes stable readable text over forcing incomplete CJK coverage.

## Release gate

Do not mark a backend or manager as fully supported until install, apply,
reboot persistence, SystemUI stability, language fallback, rollback and
uninstall have been tested on a real Xiaomi device with that manager.


## CI note

The Xiaomi Edition profile, runtime mapper, guarded overlay, TTC face preservation, and transaction safety checks are included in standard CI. Passing those checks confirms shell/package structure only; it does not certify a writable system-font backend or real-device rendering.
