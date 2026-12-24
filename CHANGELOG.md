# Changelog

## 1.0.0 — 2026-12-24

Initial release of DropTable.

### Added

- Weighted item, nested subtable, and nothing entries via `DropTable.new()` and `DropTable.fromData()`.
- Soft pity, hard pity, custom soft pity curves, and shared pity groups.
- Per-player knockout stock with immutable state serialization and restoration.
- Single/batch rolling (`roll`, `rollMany`) and deterministic seeded `Prng` streams.
- Next-draw probability previews (`getPreview`).
