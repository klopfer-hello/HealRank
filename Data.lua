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

-- No iLvl baseline table (removed 2026-08-01): heal output is now judged
-- against the damage the group actually took, which normalizes gear and
-- content difficulty on its own — see Score.scoreHealShare.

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

-- Not every death is the healer's to answer for. Losing the tank is a
-- healing failure; a damage dealer who pulls aggro and gets flattened
-- mostly is not, so those deaths count for less instead of not at all
-- (ignoring them entirely would excuse never healing anyone but the tank).
-- The healer's own death keeps full weight: dead healers heal nobody.
Data.DEATH_WEIGHT_TANK = 1.0
Data.DEATH_WEIGHT_SELF = 1.0
Data.DEATH_WEIGHT_OTHER = 0.5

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
-- Final bosses: killing one of these ends the instance, which is the only
-- moment a run is graded (see Tracker).
--
-- Keyed by the instance ID from GetInstanceInfo and matched against the
-- NPC id parsed out of the combat-log GUID, so this works on every client
-- language. IDs verified against the BigWigs/LittleWigs encounter modules.
-- Encounters with several mobs list all of them: the run is finalized when
-- the fight's segment closes, so an early flag costs nothing.
--
-- Instances that are NOT listed (multi-wing dungeons like Dire Maul, or
-- anything unknown) fall back to grading on the way out. Better to leave a
-- gap than to guess an id: a wrong id would silently never grade.
--------------------------------------------------------------------------

Data.FINAL_BOSSES = {
	-- TBC dungeons
	[543] = { [17307] = true, [17537] = true }, -- Hellfire Ramparts: Vazruden, Nazan
	[542] = { [17377] = true },                 -- The Blood Furnace: Keli'dan the Breaker
	[540] = { [16808] = true },                 -- The Shattered Halls: Kargath Bladefist
	[547] = { [17942] = true },                 -- The Slave Pens: Quagmirran
	[546] = { [17882] = true },                 -- The Underbog: The Black Stalker
	[545] = { [17798] = true },                 -- The Steamvault: Warlord Kalithresh
	[557] = { [18344] = true },                 -- Mana-Tombs: Nexus-Prince Shaffar
	[558] = { [18373] = true },                 -- Auchenai Crypts: Exarch Maladaar
	[556] = { [18473] = true },                 -- Sethekk Halls: Talon King Ikiss
	[555] = { [18708] = true },                 -- Shadow Labyrinth: Murmur
	[560] = { [18096] = true },                 -- Old Hillsbrad: Epoch Hunter
	[269] = { [17881] = true },                 -- The Black Morass: Aeonus
	[554] = { [19220] = true },                 -- The Mechanar: Pathaleon the Calculator
	[553] = { [17977] = true },                 -- The Botanica: Warp Splinter
	[552] = { [20912] = true },                 -- The Arcatraz: Harbinger Skyriss
	[585] = { [24664] = true },                 -- Magisters' Terrace: Kael'thas

	-- TBC raids
	[532] = { [15690] = true },                 -- Karazhan: Prince Malchezaar
	[565] = { [19044] = true },                 -- Gruul's Lair: Gruul the Dragonkiller
	[544] = { [17257] = true },                 -- Magtheridon's Lair: Magtheridon
	[548] = { [21212] = true },                 -- Serpentshrine Cavern: Lady Vashj
	[550] = { [19622] = true },                 -- Tempest Keep: Kael'thas Sunstrider
	[534] = { [17968] = true },                 -- Hyjal Summit: Archimonde
	[564] = { [22917] = true },                 -- Black Temple: Illidan Stormrage
	[568] = { [23863] = true },                 -- Zul'Aman: Zul'jin
	[580] = { [25315] = true },                 -- Sunwell Plateau: Kil'jaeden

	-- Classic content still being run
	[36]  = { [639] = true },                   -- The Deadmines: Edwin VanCleef
	[249] = { [10184] = true },                 -- Onyxia's Lair: Onyxia
	[409] = { [11502] = true },                 -- Molten Core: Ragnaros
	[469] = { [11583] = true },                 -- Blackwing Lair: Nefarian
	[309] = { [14834] = true },                 -- Zul'Gurub: Hakkar
	[509] = { [15339] = true },                 -- Ruins of Ahn'Qiraj: Ossirian
	[531] = { [15727] = true },                 -- Temple of Ahn'Qiraj: C'Thun
	[533] = { [15990] = true },                 -- Naxxramas: Kel'Thuzad
}

function Data.HasFinalBoss(instanceID)
	return Data.FINAL_BOSSES[instanceID or 0] ~= nil
end

function Data.IsFinalBoss(instanceID, npcID)
	local bosses = Data.FINAL_BOSSES[instanceID or 0]
	return bosses ~= nil and bosses[npcID] == true
end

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
