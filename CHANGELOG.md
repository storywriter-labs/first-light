# Changelog

What changed, newest first. One section per release; work in progress sits
under **Unreleased** until it ships.

## Unreleased — Path 1: ship the single trip

The goal of this phase is to turn the single-trip loop into a short, finished
game that can be handed to strangers as a Windows build. No new progression
systems.

### M2: Pick guests one by one

- **GUESTS opens a guest sheet** over the booking card. The top row holds the
  five pre-made parties as quick picks; below it, one row each for the kid,
  adult and dog slot cycles nobody and every guest of that role. Each guest
  shows a portrait, who they are, how keen they are (word and bar) and what
  they like and hate. The trip's overall keenness sits at the foot.
- One guest per role is unchanged, and still enforced in one place,
  `Game.set_party()`. `Game.party_id` now follows the guest list: a pre-made
  id when the list matches one, `""` when it is hand-built.
- BOOK IT refuses a trip with nobody on it.
- Self-test: drives the sheet with real input and checks all 60 kid × adult ×
  dog combinations; new `--guests a,b` flag plays a hand-built party.
  `rangershots.gd` captures the sheet.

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
