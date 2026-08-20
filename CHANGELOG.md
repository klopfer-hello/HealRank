# Changelog

All notable changes to this project will be documented in this file.
The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.2.0] - 2026-08-20

A rework of when a run counts and how it is scored. Runs are graded on the
last boss dying rather than on the way out of the instance, the grade scale
is now S–F, and heal output is judged against the damage the group actually
took instead of a fixed table.

### Added

- Own table of final bosses per instance (every TBC dungeon and raid, plus the
  Classic raids and Deadmines), matched by NPC id from the combat-log GUID —
  completion detection is self-contained and language-independent.
- Dispel bonus: each own dispel adds 0.5 points, capped at +5. A bonus rather
  than a weighted metric, so runs without dispellable debuffs lose nothing.
- Highscores ranked per instance *and* difficulty, so a heroic clear no longer
  competes with a normal one. The leaderboard gained an instance selector.
- One window for both views, toggling between the best score anyone reached in
  an instance and your own best. `/healrank history` opens the personal view.
- `/healrank log` — the chronological run list that used to be `history`.
- `/healrank undo` — drop a run that was graded by mistake and re-broadcast the
  corrected best.
- Both windows remember where they were dragged, per character. A position off
  the current screen is discarded so a resolution change cannot strand them.

### Changed

- **Grades are now S A B C D E F**, coloured along the Warcraft Logs parse
  ladder. Everything shown is on the same 0–100 scale and the internal weights
  are no longer displayed. Stored grades are recomputed from their score on
  load, so old entries do not keep a tier letter that no longer exists.
- **Heal output is judged against the damage the group took**, summed per
  segment and split across the healers present, instead of a fixed HPS table
  per item-level bracket. Quiet content lowers the target along with the
  healing, so the metric normalises for gear and difficulty on its own. Runs
  without recorded damage fall back to the share half alone.
- **Deaths are weighted by role**: the tank and the healer count full, everyone
  else counts half. The tank is whoever took the most damage during the run,
  since this client exposes no role information.
- Deaths are counted from `UNIT_DIED` rather than the Details segment death log,
  with a 3s confirmation for Hunters (Feign Death) and a 20s per-name debounce
  (Spirit of Redemption fires twice).
- A run is graded on exactly one event — the instance being cleared. Leaving,
  wiping, disbanding or zoning elsewhere discards it. Clients without a final
  boss entry for the instance keep grading shortly after leaving.
- Off-spec players below the healer detection threshold are no longer graded.
- Sync protocol goes to **2**: one `INS` message per instance highscore, sent
  through a queue so sharing a full history does not burst. Leaderboard entries
  in the old shape are dropped on load.
- Incoming leaderboard summaries are range- and enum-validated, so tampered
  scores are rejected.
- Window buttons are built from textures in the addon palette and the active
  view is highlighted in gold instead of drawn greyed out.

### Fixed

- The options panel opens again on 2.5.6, which replaced the legacy Interface
  Options frame with the Settings panel.
- A run is no longer graded mid-dungeon because an earlier visit to the same
  instance was completed.
- Releasing after a death no longer looks like walking out alive and grades the
  run early.
- `GetInstanceInfo` reporting difficulty 0 right after the loading screen no
  longer reads as a switch to another instance and restarts the run.
- A cleared instance is graded even when the group leaves or disbands
  immediately after the last boss.
- Own healing is no longer lost on cross-realm names — actor names are
  realm-normalised, and own deaths are matched through the short-name form too.
- Runs with no combat and no healing are dropped without a notice.

### Removed

- `/healrank end` — grading happens only through the normal flow.
- The placeholder item-level HPS baseline table, replaced by the damage-taken
  yardstick.

## [0.1.0] - 2026-08-01

### Added

- Automatic grading of your healing after each dungeon or raid (E to S rank)
- Five scored metrics: heal share, deaths, overheal, mana efficiency, HoT uptime
- Item-level-aware baselines so gear differences are judged fairly
- Result popup with rank artwork, score and per-metric breakdown
- Per-character run history (`/healrank history`)
- Optional chat brag (`/healrank brag`, off by default)
- Guild/group leaderboard via addon communication (`/healrank board`)
- Minimap button (leaderboard, last result, options)
- Options panel under Interface > AddOns > HealRank
