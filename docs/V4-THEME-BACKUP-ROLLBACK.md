# HyperOS / MIUI Theme Font Backup and Rollback

The theme-copy backend stores its first pre-apply snapshot under
`backup/theme-orig`. The backup is built in a staging directory and published
only after every required copy/link capture and metadata write succeeds.

## Backup integrity

- Records whether the target and WebView path were files, symlinks, or absent.
- Copies regular files with metadata preservation and records SHA-256 digests.
- Stores symlink targets as link text rather than following them.
- Validates the stored object type and digest before reporting a usable backup.
- Refuses to apply if an existing backup is incomplete or has been modified.

## Rollback ownership guard

The backend records the SHA-256 of the exact font payload immediately before
replacing the target. Rollback restores the original target only if the current
target still matches that recorded payload. If another actor has changed the
target since OmniFont applied it, rollback reports a conflict and leaves that
file untouched.

The WebView path is restored only while it still points to OmniFont's target.
A path changed by the system or user after application is not overwritten.

## Evidence boundary

A successful backup or rollback confirms filesystem operations and backup
integrity only. It does not prove Android selected the font, that all glyphs
rendered correctly, or that every application uses the replacement.

Regression test:

```sh
sh -n module/mount/backend/theme_copy.sh
sh test/theme-backup-rollback.sh
```
