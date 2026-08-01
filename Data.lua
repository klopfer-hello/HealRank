-- HealRank -- static data: grades, tracked effects, iLvl baselines, tuning values
local _, HR = ...
local Data = {}
HR.Data = Data

local MEDIA = "Interface\\AddOns\\HealRank\\Media\\"
Data.MEDIA = MEDIA
Data.POPUP_FRAME_TEXTURE = MEDIA .. "popup_frame"

--------------------------------------------------------------------------
-- Tier scale S..F (spec 5.3) — first entry whose minScore <= score wins.
-- Colors follow the Warcraft Logs parse ladder (gold > pink > orange >
-- purple > blue > green > grey) so the color reads the same way players
-- already know from logs: high score = "expensive" color, never red.
--------------------------------------------------------------------------

Data.GRADES = {
	{ key = "S", minScore = 95, texture = MEDIA .. "rank_s", color = { 0.90, 0.80, 0.50 } },
	{ key = "A", minScore = 85, texture = MEDIA .. "rank_a", color = { 0.89, 0.41, 0.66 } },
	{ key = "B", minScore = 70, texture = MEDIA .. "rank_b", color = { 1.00, 0.50, 0.00 } },
	{ key = "C", minScore = 55, texture = MEDIA .. "rank_c", color = { 0.64, 0.21, 0.93 } },
	{ key = "D", minScore = 40, texture = MEDIA .. "rank_d", color = { 0.00, 0.44, 1.00 } },
	{ key = "E", minScore = 25, texture = MEDIA .. "rank_e", color = { 0.12, 1.00, 0.00 } },
	{ key = "F", minScore = 0,  texture = MEDIA .. "rank_f", color = { 0.62, 0.62, 0.62 } },
}

Data.VALID_GRADES = {}
for _, grade in ipairs(Data.GRADES) do
	Data.VALID_GRADES[grade.key] = true
end

function Data.GradeForScore(score)
	for _, grade in ipairs(Data.GRADES) do
		if score >= grade.minScore then
			return grade
		end
	end
	return Data.GRADES[#Data.GRADES]
end

--------------------------------------------------------------------------
-- Healer classes and tracked HoT/shield effects (spec 3.2)
-- Representative spell IDs (any rank) are resolved to names at load so all
-- ranks match. TBC 2.5.6: Riptide and Beacon of Light do not exist yet;
-- Paladins have no trackable HoT — the uptime metric is skipped for them
-- and its weight is redistributed.
--------------------------------------------------------------------------

Data.HEALER_CLASSES = { PRIEST = true, DRUID = true, SHAMAN = true, PALADIN = true }

local TRACKED_HOT_IDS = {
	DRUID  = { 774, 8936, 33763 },      -- Rejuvenation, Regrowth, Lifebloom
	PRIEST = { 139, 33076, 17 },        -- Renew, Prayer of Mending, Power Word: Shield
	SHAMAN = { 974 },                   -- Earth Shield
	PALADIN = {},
}

-- fraction of combat time a good healer keeps at least one tracked effect running
Data.UPTIME_TARGET = {
	DRUID = 0.75,
	PRIEST = 0.55,
	SHAMAN = 0.65,
	PALADIN = 0,
}

function Data.GetTrackedHotNames(classToken)
	local names = {}
	for _, spellId in ipairs(TRACKED_HOT_IDS[classToken] or {}) do
		local name = GetSpellInfo(spellId)
		if name then
			names[name] = true
		end
	end
	return names
end

--------------------------------------------------------------------------
-- iLvl brackets with expected baseline HPS per class (spec 4)
-- PLACEHOLDER VALUES — tune with real log data over the season.
-- Brackets roughly follow TBC phases: pre-raid, T4, T5, T6, Sunwell.
--------------------------------------------------------------------------

Data.ILVL_BRACKETS = {
	{ minIlvl = 0,   maxIlvl = 99,  baselineHPS = { PRIEST = 400, DRUID = 380, SHAMAN = 370, PALADIN = 390 } },
	{ minIlvl = 100, maxIlvl = 114, baselineHPS = { PRIEST = 550, DRUID = 520, SHAMAN = 510, PALADIN = 540 } },
	{ minIlvl = 115, maxIlvl = 127, baselineHPS = { PRIEST = 700, DRUID = 660, SHAMAN = 650, PALADIN = 690 } },
	{ minIlvl = 128, maxIlvl = 140, baselineHPS = { PRIEST = 850, DRUID = 800, SHAMAN = 790, PALADIN = 840 } },
	{ minIlvl = 141, maxIlvl = 999, baselineHPS = { PRIEST = 1000, DRUID = 950, SHAMAN = 930, PALADIN = 990 } },
}

function Data.BaselineHPS(ilvl, classToken)
	for _, bracket in ipairs(Data.ILVL_BRACKETS) do
		if ilvl >= bracket.minIlvl and ilvl <= bracket.maxIlvl then
			return bracket.baselineHPS[classToken]
		end
	end
	return nil
end

-- expected healing per mana point (PLACEHOLDER — tune with log data)
Data.BASELINE_HPM = {
	PRIEST = 3.5,
	DRUID = 3.8,
	SHAMAN = 3.2,
	PALADIN = 4.0,
}

--------------------------------------------------------------------------
-- Scoring tuning (spec 5)
--------------------------------------------------------------------------

-- overheal below FREE is not punished (pre-hotting, downtime top-offs);
-- score falls linearly to 0 at ZERO (simplified context model, spec 3.1/12)
Data.OVERHEAL_FREE = 0.20
Data.OVERHEAL_ZERO = 0.65

-- per-death penalty scales with group size: 60/size, clamped
Data.DEATH_PENALTY_BASE = 60
Data.DEATH_PENALTY_MIN = 2.5
Data.DEATH_PENALTY_MAX = 15

-- players healing at least this fraction of the top healer count as healers
Data.HEALER_DETECT_THRESHOLD = 0.25

-- bonus/malus vs other healers present (spec 5.2)
Data.RELATIVE_BONUS = 5

-- dispels are bonus points, not a weighted metric: opportunities cannot be
-- normalized (a run without dispellable debuffs would zero a metric), so
-- they can only ever help. Fixed like the weights — leaderboard fairness.
Data.DISPEL_POINTS = 0.5
Data.DISPEL_BONUS_MAX = 5

-- Metric weights (spec 5.1). HARD-CODED by design: results are shared to
-- the guild leaderboard, so the formula must be identical for everyone —
-- user-tunable weights would make scores incomparable and gameable.
Data.WEIGHTS = {
	healShare = 30,
	deaths = 25,
	overheal = 20,
	mana = 15,
	uptime = 10,
}

Data.METRIC_LABELS = {
	healShare = "Heal share",
	deaths = "Deaths",
	overheal = "Overheal",
	mana = "Mana efficiency",
	uptime = "HoT uptime",
}

Data.METRIC_ORDER = { "healShare", "deaths", "overheal", "mana", "uptime" }

--------------------------------------------------------------------------
-- UI palette, sampled from the popup art (dark navy panel, gold accents)
--------------------------------------------------------------------------

Data.PALETTE = {
	panelBg = { 0.07, 0.09, 0.13, 0.96 },
	panelBorder = { 0.72, 0.58, 0.20, 0.90 },
	buttonBg = { 0.11, 0.14, 0.19, 1 },
	buttonBorder = { 0.30, 0.26, 0.16, 1 },
	buttonText = { 0.78, 0.78, 0.82 },
	buttonHoverBg = { 0.16, 0.20, 0.27, 1 },
	buttonActiveBg = { 0.20, 0.16, 0.06, 1 },
	buttonActiveBorder = { 0.85, 0.68, 0.25, 1 },
	buttonActiveText = { 1.00, 0.82, 0.20 },
}
