# Font Apply Preflight

OmniFont's legacy mount transaction now runs a strict preflight before it writes
the transaction marker or invokes a mount backend.

## Checks

- Selected font names must be plain leaf names; path separators, traversal
  sequences, hidden names, and unexpected characters are rejected.
- Only TTF, OTF, and TTC are accepted by this apply path.
- The selected file must be a non-empty regular file inside the module font
  library, not a symlink, and no larger than 128 MiB.
- TTF/OTF table bounds and TTC face tables are checked by the existing font
  engine. A parser failure or non-zero parser exit rejects the operation.
- A supported root manager must be positively identified by both the legacy adapter and the v4 detector; conflicting results are rejected.\n- KernelSU-family and APatch installations must expose a metadata-confirmed, enabled metamodule link. A manager signature alone is not treated as proof of a usable system overlay.\n- The current standalone bind implementation is probe-only and cannot replace the real Android font slots; it is never accepted as a global font-apply fallback, even if its probe reports available.
- HyperOS/MIUI require the theme-copy backend and font-name rewrite component.
- The generated slot plan is checked for safe names, known partitions, and
  existing source files; an empty plan is rejected.

## Safety boundary

Preflight is a rejection gate, not proof that Android has loaded the font.
A successful preflight means only that the selected inputs and the generated
plan passed these checks. Backend verification, boot-guard verification,
Android Typeface selection, glyph rendering, and third-party application
behavior remain separate evidence levels.

The manager skip variable used by the isolated regression test is
`OMNI_PREFLIGHT_SKIP_MANAGER=1`; it is not enabled by normal installation.

## Regression coverage

Run:

```sh
sh -n module/core/preflight.sh
sh -n test/preflight.sh
sh test/preflight.sh
```
