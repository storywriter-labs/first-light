# Changelog

What changed, newest first. One section per release; work in progress sits
under **Unreleased** until it ships.

## Unreleased — Path 1: ship the single trip

The goal of this phase is to turn the single-trip loop into a short, finished
game that can be handed to strangers as a Windows build. No new progression
systems.

### M1: Windows build and repo hygiene

- **Windows export works.** The exported game could not load its font,
  because `UI.gd` parsed the raw `font.fnt` with `load_bitmap_font()` and an
  export ships only the imported copy. It now uses `load()` on the imported
  `FontFile`, and the 10 booking-card screenshots are pixel-identical before
  and after.
- README: removed the `make` instructions and the `Makefile` entry; neither has
  ever existed. The plain commands are now the primary instructions, with the
  export step and where the export templates come from.
- README: the count of gear items borrowing an icon is 14, not ten.
- Architecture notes: the repo is on GitHub and calathea holds a clone; there
  are five minigame kinds, not four; new testing note on checking an export
  headless.
- Added this changelog.
