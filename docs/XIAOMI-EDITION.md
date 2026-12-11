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

The advisory planner intentionally returns `writable:false`. Although an
experimental K100PM route exists in the code, **write operations are currently
blocked**: the supplied ROM XML shows a primary `zh-Hans` variable family
(`MiSansVF.ttf`), a generic `zh` fallback (`MiSansL3.otf`), and a separate
`zh-Hans` TTC fallback (face 2). The current backend does not replace and verify
all of these entries as one coherent mapping. It therefore returns
`TARGET_MAP_INCOMPLETE` before creating a mount transaction. Do not enable or
ship this route as a working font replacement. Latin, Traditional Chinese,
Japanese, Korean, serif, emoji and symbols must remain untouched until a
complete mapping, mount visibility and rollback test suite is available.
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

## K100PM observed runtime map

The supplied K100PM profile shows multiple distinct Simplified-Chinese paths: the primary `zh-Hans` family uses the variable `MiSansVF.ttf`; generic `zh` fallback uses `MiSansL3.otf`; a later `zh-Hans` fallback uses NotoSansCJK TTC face 2. Traditional Chinese uses TTC face 3, Japanese face 0, and Korean face 1. This means replacing only `MiSansL3.otf` cannot replace the primary Simplified-Chinese font. A static TTF/OTF cannot safely stand in for the declared variable family without updating and validating its weight/axis mapping. The current branch therefore performs no font writes on this profile. The observed paths are diagnostic evidence only, not an approved write plan.

## Release gate

Do not mark a backend or manager as fully supported until install, apply,
reboot persistence, SystemUI stability, language fallback, rollback and
uninstall have been tested on a real Xiaomi device with that manager.


## CI note

The Xiaomi Edition profile, runtime mapper, guarded overlay, TTC face preservation, and transaction safety checks are included in standard CI. Passing those checks confirms shell/package structure only; it does not certify a writable system-font backend or real-device rendering.
