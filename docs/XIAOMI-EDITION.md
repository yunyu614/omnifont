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
probe. It adds a Xiaomi-specific read-only profile, XML family scanner and
structured advisory plan. K100PM font writes are disabled; there is no
currently certified systemless write backend.

The profile records:
- Xiaomi/Redmi device and ROM properties;
- Root manager identity and confidence;
- metamodule link and current mount namespace evidence;
- existing font XML/config files and SHA-256;
- available font directories;
- bounded `cmd font dump` output, status, byte count and checksum.

The read-only planner now combines two independent evidence sources:
- `cmd font dump` runtime families and their resolved font paths;
- XML `<family>` / `<font>` declarations from `fonts.xml`,
  `font_fallback.xml` and `hyper_fonts.xml`, including language tags, weight,
  style, variable-font `<axis>` declarations and TTC face indexes.

The XML scanner is an inventory tool, not an XML rewrite engine. It reports
source file and line number, and it does not infer that an XML declaration is
active in FontManager. Runtime and XML records must be compared rather than
silently treated as equivalent.

The advisory planner intentionally returns `writable:false`. **Write operations are currently blocked**: the supplied ROM XML shows a primary `zh-Hans` variable family
(`MiSansVF.ttf`), a generic `zh` fallback (`MiSansL3.otf`), and a separate
`zh-Hans` TTC fallback (face 2). No writable backend currently replaces and verifies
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

The profile and plan are read-only. The K100PM apply command is a hard
fail-closed guard and returns `TARGET_MAP_INCOMPLETE`; it does not create a
mount transaction. Restore remains available only to recover a matching
historical transaction created by an earlier candidate. Share the profile JSON
only after reviewing device identifiers and build fingerprint for privacy.

## Validation matrix

| Area | Current state |
|---|---|
| Xiaomi / Redmi detection | Implemented, read-only |
| MIUI / HyperOS identification | Implemented, read-only |
| Root manager detection | Existing adapter retained |
| Runtime font config | Existing reader retained; Xiaomi profile wraps it |\n| XML family inventory | Read-only family/weight/axis/TTC-index scanner; CI fixture coverage |
| Advisory target report | Runtime + XML inventory implemented; non-writable |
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

The Xiaomi Edition profile, read-only XML/runtime inventory, fail-closed write guard, and transaction safety checks are included in standard CI. Passing those checks confirms parser behavior against fixtures and package structure only; it does not certify active FontManager mappings, mount visibility or real-device rendering.
