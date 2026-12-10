# OmniFont v4 Profile Report

## Command

Run on-device from the module's v4 core directory:

```sh
sh cli.sh profile-report
```

To explicitly export the discovered XML contents for offline analysis, run:

```sh
sh cli.sh profile-dump
```

For a single collection containing both device metadata/font inventory and the explicitly exported XML, use:

```sh
sh cli.sh profile-bundle
```

This emits `omnifont.profile-bundle.v1` with nested `profile` (`omnifont.profile-report.v1`) and `configuration_dump` (`omnifont.profile-dump.v1`) objects. It is the preferred collection command for offline diagnosis because the XML references and observed partition inventory travel together. The same 4 MiB per-file and 12 MiB aggregate XML limits apply.

`profile-dump` emits `omnifont.profile-dump.v1` JSON with each source path, SHA-256, status and XML text. It is opt-in and read-only. Each XML is capped at 4 MiB and the combined included content at 12 MiB; oversized or unreadable sources are listed with a status and `xml: null`. These hard ceilings cannot be raised by environment variables. The output can contain system font configuration contents, so review it before sharing.

The command prints one JSON object with schema `omnifont.profile-report.v1`. It includes:
- device manufacturer, product device, build incremental, Android release and SDK;
- detected manager, confidence, mount provider, overlay capability and metamodule hint;
- ROM family/version, confidence, conflicting-signal flag, property evidence and Xiaomi-specific version/device properties;
- discovered font configuration paths with SHA-256 values;
- existing font directories, selected observed font symlinks and relevant mountinfo;
- a bounded, shallow inventory of font files (`.ttf`, `.otf`, `.ttc`, `.otc`, `.woff`, `.woff2`) with path, basename, existence, symlink flag and byte size.

## Interpretation

This report is an inventory, not a compatibility verdict. ROM family confidence remains low when based on a single property. A conflict is represented explicitly and must not be resolved by guessing. A configuration file's hash identifies the observed bytes but does not establish that Android currently consumes that file.

The normal profile report deliberately does not include full XML contents or hash font files. Use the separate, explicit `profile-dump` command when XML content is needed for offline parsing. Font inventory is metadata-only, scans only the top level of known font directories, and is capped at 5,000 entries by default and hard-limited to 50,000 (`OFV4_FONT_INVENTORY_LIMIT` can lower the cap or raise it up to that ceiling). File sizes use `stat` metadata rather than reading font contents. It does not recurse into directories. A symlink's size is the size of its readable target when available; dangling symlinks are marked `exists: false` and the symlink flag remains explicit. This inventory can be normalized into the aggregator's caller-supplied `{ path, exists, isSymlink, size }` records, but it does not itself prove which file Android selected. The multi-source JavaScript aggregator accepts XML and a separate caller-supplied file inventory for offline/controlled analysis. It rejects unsafe font paths and reports ambiguous cross-partition matches.

## Safety

The command is read-only. It does not edit configuration files, change permissions, create mounts, install fonts, or execute an apply operation. `plan` and `apply` remain fail-closed.

## Runtime FontManagerService evidence

The opt-in `profile-dump` and `profile-bundle` commands also attempt the read-only AOSP shell command `cmd font dump`. OmniFont never invokes `update`, `update-family`, `clear`, or `restart`. Captured output is streamed through a 2 MiB hard cap before being retained. Unsupported services, permission failures, empty output, and vendor-specific output formats remain unavailable or unrecognized evidence; they are not treated as proof that runtime font management is absent.

The offline runtime evidence parser recognizes AOSP named-family, fallback-family, font path, TTC index, variation-axis, and updated-from records. It reports the current FontManagerService configuration returned by the service command. This is stronger than merely reading a static XML file, but it does **not** prove that a particular application process, Typeface request, or text run selected or rendered a given font. Runtime paths are cross-referenced against the shallow file inventory without claiming the inventory is exhaustive.

The bundle also emits `runtimeFamilyAssessment` (`omnifont.runtime-family-resolution.v1`). It correlates runtime named-family entries with same-name static family definitions, and runtime fallback entries with static locale-family declarations. Within each family it compares runtime font basenames (including the original path for updated fonts) against the static family font list and records weight, slant, and TTC index where available. This can identify a service-level mismatch such as a runtime family referencing a different font file from the static definition, or a runtime family absent from the collected XML. Duplicate static family definitions remain ambiguous. These are configuration correlations only: they do not simulate Android alias resolution, OEM merge precedence, per-app font fallback, or an app's actual Typeface request.

The offline bundle analyzer also emits `fontLoadingSummary` and `fontLoadingAssessment` (`omnifont.font-loading-assessment.v1`). For every font filename referenced by parsed static configuration, it correlates:
- parsed configuration references and their source paths;
- matching candidate paths in the collected font inventory, including missing and dangling-symlink states;
- mount visibility for candidate paths in the collector's mount namespace;
- same-basename paths in the FontManagerService dump, including an `updated-from` original path when present.

Stage labels are intentionally conservative: `candidate-mount-visible` is not proof of mount ownership or success; `runtime-basename-observed` means only that a matching basename appears in the service dump; `not-observed-in-runtime-config` is not a failure verdict when the dump is truncated or OEM-formatted. A missing runtime dump is reported as unavailable, not as evidence that Android has no FontManagerService. The final two stages, app Typeface selection and glyph rendering, remain `not-established` because this offline collector has no per-process Typeface instrumentation or rendering probe.

Android 12 introduced FontManagerService-managed updatable fonts. AOSP stores managed font files under `/data/fonts` (including `/data/fonts/files`) and keeps a guarded configuration under `/data/fonts/config`. OmniFont inventories file metadata under `/data/fonts/files`; it does not read private service configuration files or modify the updatable-font store. Android 15+ `font_fallback.xml` is included among configuration candidates alongside legacy `fonts.xml`.

AOSP references:
- FontManagerService and current configuration serialization: https://android.googlesource.com/platform/frameworks/base/+/main/services/core/java/com/android/server/graphics/fonts/FontManagerService.java
- FontManager shell dump output and read-only command: https://android.googlesource.com/platform/frameworks/base/+/main/services/core/java/com/android/server/graphics/fonts/FontManagerShellCommand.java
- Android custom font fallback and Android 12/15 behavior: https://source.android.com/docs/core/fonts/custom-font-fallback
