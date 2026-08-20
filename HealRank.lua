-- HealRank -- core: namespace, saved variables, event dispatch
local ADDON_NAME, HR = ...
_G.HealRank = HR

HR.VERSION = "0.2.0"
HR.PREFIX = "|cff58c9f5HealRank|r: "

--------------------------------------------------------------------------
-- Saved variables / defaults
--------------------------------------------------------------------------

local DEFAULTS = {
	options = {
		autoShowPopup = true,
		playSound = true,          -- fanfare on S rank
		bragEnabled = false,       -- chat brag feature (off by default per spec)
		bragChannel = "AUTO",      -- AUTO | PARTY | RAID
		graceSeconds = 120,        -- time outside the instance before a run is finalized
		minCombatTime = 180,       -- ignore runs with less combat than this (seconds)
		shareResults = true,       -- broadcast summaries to other HealRank users
		minimap = { hide = false, angle = 200 },
		framePositions = {},       -- where the user dragged each window
	},
	history = {},                  -- array of finished run records
	leaderboard = {},              -- [playerName] = summary received via comm
	currentRun = nil,              -- in-progress run (survives /reload)
}

local function copyDefaults(src, dst)
	for k, v in pairs(src) do
		if type(v) == "table" then
			if type(dst[k]) ~= "table" then
				dst[k] = {}
			end
			copyDefaults(v, dst[k])
		elseif dst[k] == nil then
			dst[k] = v
		end
	end
end

--------------------------------------------------------------------------
-- Utilities
--------------------------------------------------------------------------

function HR:Print(msg, ...)
	if select("#", ...) > 0 then
		msg = string.format(msg, ...)
	end
	DEFAULT_CHAT_FRAME:AddMessage(HR.PREFIX .. msg)
end

function HR.Round(value, decimals)
	local mult = 10 ^ (decimals or 0)
	return math.floor(value * mult + 0.5) / mult
end

function HR.Clamp(value, minValue, maxValue)
	if value < minValue then return minValue end
	if value > maxValue then return maxValue end
	return value
end

--------------------------------------------------------------------------
-- Event dispatch
--------------------------------------------------------------------------

HR.eventFrame = CreateFrame("Frame")
HR.events = {}

HR.eventFrame:SetScript("OnEvent", function(_, event, ...)
	local handler = HR.events[event]
	if handler then
		handler(HR, ...)
	end
end)

function HR:RegisterEvent(event, handler)
	HR.events[event] = handler
	HR.eventFrame:RegisterEvent(event)
end

function HR:RegisterUnitEvent(event, unit, handler)
	HR.events[event] = handler
	HR.eventFrame:RegisterUnitEvent(event, unit)
end

--------------------------------------------------------------------------
-- Boot
--------------------------------------------------------------------------

HR:RegisterEvent("ADDON_LOADED", function(self, name)
	if name ~= ADDON_NAME then return end
	HealRankDB = HealRankDB or {}
	copyDefaults(DEFAULTS, HealRankDB)
	-- migration: weights were briefly user-configurable; they are fixed now
	-- so shared leaderboard scores stay comparable
	HealRankDB.options.weights = nil
	-- migration: the scale changed to S..F, so stored letters may name a
	-- tier that no longer exists — the score itself stays valid
	for _, entry in ipairs(HealRankDB.history) do
		entry.grade = self.Data.GradeForScore(entry.score).key
	end
	self.db = HealRankDB
end)

HR:RegisterEvent("PLAYER_LOGIN", function(self)
	if not Details then
		self:Print("|cffff4444Details! Damage Meter not found — HealRank is disabled.|r")
		return
	end
	local _, classToken = UnitClass("player")
	self.playerClass = classToken
	self.playerName = UnitName("player")
	self.isHealerClass = self.Data.HEALER_CLASSES[classToken] or false

	self.Tracker:Init()
	self.Comm.Init()
	self.Options.Create()
	self.MinimapButton.Create()
	self:Print("v%s loaded. Type /healrank for commands.", self.VERSION)
end)
