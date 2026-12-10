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
