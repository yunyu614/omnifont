# OmniFont v4 Profile Report

## Command

Run on-device from the module's v4 core directory:

```sh
sh cli.sh profile-report
```

The command prints one JSON object with schema `omnifont.profile-report.v1`. It includes:
- device manufacturer, product device, build incremental, Android release and SDK;
- detected manager, confidence, mount provider, overlay capability and metamodule hint;
- ROM family/version, confidence, conflicting-signal flag, property evidence and Xiaomi-specific version/device properties;
- discovered font configuration paths with SHA-256 values;
- existing font directories, selected observed font symlinks and relevant mountinfo.

## Interpretation

This report is an inventory, not a compatibility verdict. ROM family confidence remains low when based on a single property. A conflict is represented explicitly and must not be resolved by guessing. A configuration file's hash identifies the observed bytes but does not establish that Android currently consumes that file.

The report deliberately does not include full XML contents or hash every font file. The multi-source JavaScript aggregator accepts XML and a separate caller-supplied file inventory for offline/controlled analysis. It rejects unsafe font paths and reports ambiguous cross-partition matches.

## Safety

The command is read-only. It does not edit configuration files, change permissions, create mounts, install fonts, or execute an apply operation. `plan` and `apply` remain fail-closed.
