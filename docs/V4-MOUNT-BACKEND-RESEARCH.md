# OmniFont v4 Mount Backend Research

Research snapshot: 2026-12-10. This is an implementation design note, not a support declaration.

## Executive decision

OmniFont must separate three questions that were previously easy to conflate:

1. Which root manager is present?
2. Which module-mount provider is actually installed and active?
3. Does that provider expose a usable, verified mount path for the target ROM and boot mode?

A manager name alone never answers questions 2 or 3. In particular, KernelSU requires an active metamodule for system partition overlays; APatch's newer releases also support the metamodule architecture. A visible symlink or a manager capability flag is only an inventory clue, not proof that a font mount succeeded.

No write-capable backend should be enabled by this research.

## Provider comparison

| Manager/provider | Systemless mount implementation | Lifecycle relevant to OmniFont | Required runtime evidence |
|---|---|---|---|
| Magisk built-in | Magic Mount is integrated into Magisk; module `system/` content is mounted by Magisk. | `post-fs-data.sh` runs before module mounts and is blocking; `service.sh` is late-start and non-blocking. | Runtime Magisk version/environment, module enabled state, target mount namespace, mountinfo proving the exact target is overlaid, and post-reboot persistence. |
| KernelSU + metamodule | KernelSU delegates mounting to one active metamodule. Available strategies include OverlayFS, Magisk-compatible Magic Mount, and other implementations. Without a metamodule, regular module system files are not mounted. | Standard module hooks include `post-fs-data.sh`, `post-mount.sh`, `service.sh`, `boot-completed.sh`. The metamodule's `metamount.sh` performs mounting; post-mount hooks run after it. | Exact KSU version/build, active `/data/adb/metamodule` target, target module's enabled/skip flags, metamodule identity/version, actual mountinfo and mount source, SELinux context, and reboot persistence. |
| APatch integrated/legacy APM | APatch APM documentation describes system partition overlays using OverlayFS. | Includes `post-fs-data.sh`, `post-mount.sh`, `service.sh`, and `boot-completed.sh`. | APatch version/build and actual mount state; do not assume old integrated behavior on current releases. |
| APatch + metamodule | Newer APatch versions adopted the metamodule model and support KernelSU-compatible metamodules. Only one metamodule may be active. | APatch module lifecycle includes post-fs-data, post-mount, service and boot-completed. Its docs also describe Lua lifecycle functions and a `superkey` that distinguishes KernelSU compatibility mode. | APatch version/build, active metamodule path/identity/version, compatibility mode, actual mountinfo and mount source, and reboot persistence. |

## Important implementation distinctions

### Magisk

Magisk's developer documentation states that module `post-fs-data.sh` runs before modules are mounted, while `service.sh` is late-start and non-blocking. Magisk's internal boot description places module magic mounts in the post-fs-data phase. Therefore OmniFont must not use a late service hook to prepare files that must exist before the mount operation.

### KernelSU

KernelSU's current documentation explicitly says that mounting `system/` requires a metamodule and that no system files are mounted when none is installed. The active metamodule is exposed through `/data/adb/metamodule`; the official guide describes this as a symlink to the selected module directory. The mount hook is `metamount.sh`, and KernelSU requires mount source/device name `KSU` for mounts created by a metamodule. The official `meta-overlayfs` implementation is one strategy, not a guarantee that every device/ROM combination works.

KernelSU's documented ordering is especially important: regular modules' `post-fs-data.sh` runs before the metamodule's `metamount.sh`; regular modules' `post-mount.sh` runs after mounting. The current module capability report may record that the hook exists, but it must not infer successful mounting from that lifecycle capability.

### APatch

APatch's APM guide describes OverlayFS-based systemless changes and provides a `post-mount.sh` stage. Its newer metamodule documentation states that APatch adopted the metamodule mechanism and supports KernelSU metamodules. The APM guide also exposes `APATCH=true` and Lua module lifecycle functions; in KernelSU compatibility mode the Lua `superkey` is `kernelsu`, otherwise it carries APatch's own key. Therefore manager identification and provider identification must remain separate, especially when APatch is running in compatibility mode.

## OmniFont backend capability gates

The runtime capability model should evolve from a single `system_overlay=yes/no` into independent fields:

- `manager_identity`: detected manager, version, evidence and confidence.
- `provider_identity`: provider type (`magisk-magic-mount`, `meta-overlayfs`, `meta-magicmount`, other/unknown), provider ID, version and source.
- `provider_active`: active/disabled/unknown, derived from runtime state and module flags.
- `mount_api`: overlayfs/magic-mount/unknown.
- `mount_observed`: true only when the exact expected mount target is visible in the relevant mount namespace.
- `mount_source_verified`: true only when source/device identity and mount options match the provider contract.
- `boot_stage_observed`: lifecycle stage and timestamp/evidence.
- `persistence_verified`: true only after a reboot and a fresh post-boot inspection.
- `rom_profile_match`: separately supplied ROM fingerprint result; never inferred from provider presence.

Each field must support `unknown`; absence of evidence must not be silently converted to `false` or `true`.

### Minimum evidence before any font plan

1. A collected profile bundle for the exact device/build/ROM.
2. A versioned, active provider identity; for KSU/APatch metamodule mode, resolve the active link and validate its target's `module.prop` rather than trusting link presence.
3. A read-only observation of the exact target path and relevant mount namespace.
4. A known-good, reversible test fixture that proves a harmless test path can be mounted and then restored.
5. A second read-only observation after reboot proving persistence and correct ordering.
6. Fault-injection tests for interrupted install, partial mount, rollback, disabled module, missing provider and provider update.
7. Explicit ROM/profile rule match. A generic ROM property or family name is insufficient.

A font change must additionally verify that Android actually selects the intended font configuration/file; observing a mount alone is not enough.

## Current OmniFont status and required corrections

The read-only provider inspector now resolves the active `/data/adb/metamodule` link, requires its canonical target to remain inside the configured modules directory, reads (but never sources or executes) `module.prop`, checks `metamodule=1/true`, and verifies that the declared module ID matches the target directory name. It also reports `disable`, `skip_mount` and `remove` flags, provider name/version/versionCode, and validation evidence. A target outside the modules directory or an ID mismatch is rejected.

The resulting state is deliberately conservative: an enabled-looking active link with valid metadata is reported as `metamodule-present-unverified`, not as an active or successful mount. `disable`, `skip_mount` and pending-removal states are surfaced separately. The provider mount observation and system-overlay result remain `unknown` until a provider-specific target observation can be tied to the current mount namespace.


- The current code is still read-only for ROM profile collection and analysis; `plan` and `apply` remain disabled.
- KernelSU detection currently treats `/data/adb/metamodule` symlink presence as `unknown`, which is correct. The next improvement is to resolve its target and parse provider metadata without executing provider scripts.
- APatch currently reports `apatch-overlayfs-unverified`. This must be refined to distinguish legacy integrated behavior from current APatch + metamodule behavior based on version and observed active provider.
- Magisk's built-in Magic Mount may be identified as a manager-provided mechanism, but successful target mounting still requires mountinfo evidence.
- Do not implement generic direct `mount`, `mount --bind`, OverlayFS or remount fallbacks. The backend must call a provider-specific, versioned adapter only after all gates pass.
- Do not change the current fail-closed state based on documentation alone.

## Primary references

- Magisk developer guide: https://magisk.readthedocs.io/en/latest/developers/guides.html
- Magisk internal boot details: https://magisk.readthedocs.io/en/latest/developers/internaldetails.html
- KernelSU module guide: https://kernelsu.org/guide/module.html
- KernelSU metamodule guide: https://kernelsu.org/guide/metamodule.html
- KernelSU differences from Magisk: https://kernelsu.org/guide/difference-with-magisk.html
- APatch APM guide: https://apatch.dev/apm-guide.html
- APatch metamodule guide: https://apatch.dev/meta-module.html

All behavior above is scoped to the cited documentation snapshot. Runtime versions, provider builds, device kernel configuration, ROM mount namespaces and OEM boot behavior still require direct inspection and testing.


## Read-only mountinfo observation parser

The v4 profile collector now preserves newline-delimited, target-relevant records from `/proc/self/mountinfo` instead of flattening them into a semicolon-delimited string. It filters to the root mount and mountpoints under `/system`, `/system_ext`, `/product`, `/vendor`, `/odm`, and `/data/system/theme`. The capture is read-only and limited to the first 20,000 source lines.

The WebUI analysis adapter parses those records into `omnifont.mountinfo-observation.v1`. It records mount ID, parent ID, major:minor, filesystem root, mountpoint, mount options, optional propagation fields, filesystem type, source and super options. It decodes the kernel's octal path escapes (including space, tab, newline and backslash), filters relevant target relationships, and applies a 2 MiB / 20,000-line parser limit.

Interpretation remains deliberately narrow:
- `overlay-filesystem` means only that the observed filesystem type is `overlay`.
- A non-root filesystem root is a `bind-or-subtree-candidate`, not proof of a bind mount or provider ownership.
- Mountinfo belongs to the current process's mount namespace; it may differ from Android system_server or another app's namespace.
- Provider identity and successful Android font selection remain `unknown` / `not-established`.
- Malformed records are reported and make the parsed observation incomplete; limits fail closed.

The kernel documentation defines mountinfo as per-process mount-namespace data and specifies the mount ID, parent ID, device, root, mountpoint, options, filesystem type and source fields. It also documents the octal escapes. See https://docs.kernel.org/filesystems/proc.html and https://man7.org/linux/man-pages/man5/proc_pid_mountinfo.5.html.


## Boot-time FontManagerService snapshots

The opt-in boot probe can now capture a bounded, read-only FontManagerService snapshot at the post-mount, service-commit, and boot-completed stages. It records only the named `sans-serif` family and Chinese `zh` / `zh-Hans` / `zh-Hant` fallback entries, plus a checksum and byte count; it does not persist the full service dump.

The snapshot command is guarded by the probe's explicit enable marker and requires a `timeout` command. It has a two-second execution limit and a 4 KiB filtered-output limit. If the command is unavailable, times out, or the output format is unrecognized, the probe records an unavailable status rather than treating missing evidence as success. No font files, XML, mounts, or FontManager settings are changed.

This allows a later profile bundle to compare:
- the runtime paths visible after the module mount callback;
- the paths visible after late-start verification/commit;
- the paths visible at boot-completed.

A difference between these snapshots can help identify lifecycle ordering or late FontManager updates. Identical paths still do not prove the file bytes, app Typeface selection, or rendered glyphs; those require separate evidence.
 
## Target-path and mount-namespace observations

The mountinfo parser now emits a target observation for each known system/font directory. For each target it finds visible mountpoints that are equal to, or ancestors of, that target, then reports the longest matching mountpoint as the nearest covering candidate. It distinguishes an exact mountpoint from a path merely covered by an ancestor mount and reports duplicate candidates at the same depth as ambiguous/stacked.

This is a path-coverage calculation, not a claim about the final VFS mount stack or font selection. Candidate records retain mount IDs so later observations can be compared without guessing provider ownership. The parser never promotes a candidate to a verified provider mount.

The collector also records the current process mount-namespace link (for example, `mnt:[402653xxxx]`). This makes separate profile bundles easier to compare and helps detect that two observations came from different mount namespaces. The namespace identifier is not a stable cross-reboot identity; it is only a runtime namespace inode label.

When comparing an app/CLI observation with a system service observation, do not assume they share a namespace. A future collector must obtain mountinfo from the exact process context being evaluated, or explicitly report that the comparison is unavailable. Even a matching namespace label and exact target mountpoint do not establish Android Typeface selection or persistence after reboot.


## Font-reference to mount-candidate correlation

The profile inventory now records a resolved target path for an existing symlink when the platform's `readlink -f` can resolve it. A dangling link, unsupported readlink implementation, or unresolved link keeps an empty target and is not guessed.

During bundle analysis, each font-reference inventory candidate is correlated against the same mountinfo snapshot twice where possible: the visible inventory path and the resolved symlink target. The analysis returns the nearest visible covering mountpoint and its mount ID, parent ID, device, root, filesystem type and source. Multiple mount records at the same nearest mountpoint remain ambiguous.

This is deliberately an association, not an attribution. A mountinfo snapshot can show the directory path is covered by a particular mount record, but it cannot prove which stacked mount wins for every lookup, who created the mount, whether a font file's bytes came from the apparent source, or whether Android's Typeface implementation selected that file. Provider identity and font selection remain `unknown` / `not-established`.
