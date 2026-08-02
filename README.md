# HealRank

**How well did you really heal that run?** HealRank watches your dungeon and
raid runs and grades your healing performance on a tier list from **F** to
**S** — big rank plate, fanfare included.

For World of Warcraft: The Burning Crusade Classic Anniversary.

## The tiers

Everything is scored on the same 0–100 scale — each metric, and the final
result. The total lands you in a tier, coloured like a Warcraft Logs parse
so a good score never looks like a bad one:

| Tier | Score | Colour |
|---|---|---|
| **S** | 95–100 | gold |
| **A** | 85–94 | pink |
| **B** | 70–84 | orange |
| **C** | 55–69 | purple |
| **D** | 40–54 | blue |
| **E** | 25–39 | green |
| **F** | 0–24 | grey |

## What it scores

After each completed instance your run is condensed into one score (0–100)
built from five metrics:

- **Heal share** — your part of the group's healing, and how much of the
  damage the group took you healed back
- **Deaths** — every group death counts, scaled by group size
- **Overheal** — with a free allowance for pre-hotting and top-offs
- **Mana efficiency** — healing done per mana spent
- **HoT uptime** — time your class's HoTs/shields were running

On top of the weighted metrics, **dispels earn bonus points** (Cleanse,
Remove Curse, Purify and friends): +0.5 per dispel, capped at +5. They can
only ever help — a run with nothing to dispel costs you nothing.

How much each metric counts is **fixed by design** — results are shared to
the guild leaderboard, so the formula has to be identical (and un-gameable)
for everyone. Metrics that don't apply to your class (Paladins have no HoT
in TBC) are skipped and the rest re-weighted automatically.

Supported healers: Holy Priest, Restoration Druid, Restoration Shaman,
Holy Paladin.

## Requirements

- **[Details! Damage Meter](https://www.curseforge.com/wow/addons/details)** —
  hard requirement; HealRank reads its combat segments.
- **RaidDeathTracker** — strongly recommended. It knows which boss ends
  each instance, which is what lets HealRank grade exactly when the run
  is finished. Without it, grading falls back to leaving the instance.

## Usage

Just run dungeons and heal. **The grade popup appears when the last boss
dies** — that is the only thing that counts as a finished run. Anything
else (leaving early, a wipe, the group disbanding) drops the run without
grading it, so a half-cleared dungeon never lands in your history.

Without RaidDeathTracker there is no way to know which boss was the last
one, so HealRank falls back to grading shortly after you leave the
instance; corpse runs don't end a run.

The minimap button opens the leaderboard (right-click: last result,
shift-click: options).

| Command | Effect |
|---|---|
| `/healrank show` | Reopen the last result popup |
| `/healrank board` | Open the highscore window |
| `/healrank history` | Open it on your personal bests |
| `/healrank log` | List your last 10 graded runs in chat |
| `/healrank status` | Info about the run in progress |
| `/healrank brag` | Post your average rank to party/raid chat |
| `/healrank options` | Open the options panel |
| `/healrank undo` | Delete the last graded run from your history |
| `/healrank reset` | Move the windows back to their default spot |
| `/healrank test` | Preview the popup with sample data |

## Highscores

Scores are ranked **per instance and difficulty** — a heroic Slave Pens
run competes with other heroic Slave Pens runs, not with your Karazhan
night. The highscore window (minimap button or `/healrank board`) lists
one row per instance and toggles between two views:

- **Best overall** — the best score anyone reached there, and who holds it
- **Personal best** — your own best, runs and deaths per run

HealRank users in your guild and group exchange these highscores
addon-to-addon (never in visible chat). Sharing can be turned off in
the options.

Healing output is judged against the **damage the group actually took**,
not against a fixed HPS target. You can only heal as much as the fight
demands, so a calm dungeon lowers the yardstick along with your healing
instead of dragging your score down.

## Fair play notes

- Scores are per-instance, not per-boss; trash counts too.
- The mana-efficiency baselines are early estimates and will be tuned over
  the season — expect grading to get sharper with updates.
- The chat brag is **manual only** and off by default. HealRank never posts
  to chat on its own.

## License

MIT — see [LICENSE](LICENSE). Bundled Ace3 libraries retain their own
licenses (see `Libs/LICENSE.txt`).
