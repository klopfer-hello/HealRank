-- HealRank -- addon communication (spec 9): shares the own result summary
-- with other HealRank users over the guild and group addon channels and
-- collects theirs for the leaderboard. Addon-internal only — never posts
-- to visible chat.
--
-- Wire format (fields joined by "|"):
--   1|SUM|class|lastScore|lastGrade|lastInstance|avgScore|avgDeaths|runs
--   1|REQ                      (please send me your summary)
local _, HR = ...
local Comm = {}
HR.Comm = Comm

local PREFIX = "HealRank"
local PROTO = "1"
local REPLY_MIN_INTERVAL = 10   -- seconds between REQ replies (anti-burst)
local REPLY_JITTER = 2          -- random delay so a raid answers staggered
local ENTRY_MAX_AGE = 30 * 24 * 3600

local lastReplyAt = 0

--------------------------------------------------------------------------
-- Transport
--------------------------------------------------------------------------

local function send(message)
	if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
	if IsInGuild() then
		C_ChatInfo.SendAddonMessage(PREFIX, message, "GUILD")
	end
	if IsInRaid() then
		C_ChatInfo.SendAddonMessage(PREFIX, message, "RAID")
	elseif IsInGroup() then
		C_ChatInfo.SendAddonMessage(PREFIX, message, "PARTY")
	end
end

local function shortName(fullName)
	if Ambiguate then
		return Ambiguate(fullName, "short")
	end
	return string.match(fullName, "^([^%-]+)") or fullName
end

--------------------------------------------------------------------------
-- Outgoing
--------------------------------------------------------------------------

local function buildSummary()
	local stats = HR.History.GetStats()
	local last = HR.History.GetLast()
	if not stats or not last then return nil end
	return table.concat({
		PROTO, "SUM", HR.playerClass,
		last.score, last.grade, last.instance or "?",
		string.format("%.1f", stats.avgScore),
		string.format("%.1f", stats.avgDeaths),
		stats.count,
	}, "|")
end

function Comm.BroadcastSummary()
	if HR.db.options.shareResults == false then return end
	local message = buildSummary()
	if message then
		send(message)
	end
end

function Comm.RequestSummaries()
	send(PROTO .. "|REQ")
end

--------------------------------------------------------------------------
-- Incoming
--------------------------------------------------------------------------

local function onSummary(sender, class, lastScore, lastGrade, lastInstance,
		avgScore, avgDeaths, runs)
	lastScore, avgScore = tonumber(lastScore), tonumber(avgScore)
	avgDeaths, runs = tonumber(avgDeaths), tonumber(runs)
	if not (lastScore and avgScore and avgDeaths and runs and lastGrade) then
		return
	end
	-- reject impossible values: the scale is 0..100 by construction, so
	-- anything outside is a tampered or corrupt message — it must never
	-- reach the leaderboard
	if lastScore < 0 or lastScore > 100 or avgScore < 0 or avgScore > 100 then
		return
	end
	if avgDeaths < 0 or avgDeaths > 100 or runs < 1 or runs > 100000 then
		return
	end
	if not HR.Data.VALID_GRADES[lastGrade] or not HR.Data.HEALER_CLASSES[class] then
		return
	end
	HR.db.leaderboard[sender] = {
		class = class,
		lastScore = lastScore,
		lastGrade = lastGrade,
		lastInstance = lastInstance,
		avgScore = avgScore,
		avgDeaths = avgDeaths,
		runs = runs,
		updated = time(),
	}
	if HR.Leaderboard then
		HR.Leaderboard.RefreshIfShown()
	end
end

local function onRequest()
	if HR.db.options.shareResults == false then return end
	local now = time()
	if now - lastReplyAt < REPLY_MIN_INTERVAL then return end
	lastReplyAt = now
	C_Timer.After(math.random() * REPLY_JITTER, function()
		Comm.BroadcastSummary()
	end)
end

local function onMessage(prefix, message, _, sender)
	if prefix ~= PREFIX or type(message) ~= "string" then return end
	if shortName(sender) == HR.playerName then return end

	local proto, msgType, rest = string.match(message, "^([^|]*)|([^|]*)|?(.*)$")
	if proto ~= PROTO then return end

	if msgType == "SUM" then
		local class, lastScore, lastGrade, lastInstance, avgScore, avgDeaths, runs =
			string.match(rest, "^([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)$")
		if class then
			onSummary(shortName(sender), class, lastScore, lastGrade,
				lastInstance, avgScore, avgDeaths, runs)
		end
	elseif msgType == "REQ" then
		onRequest()
	end
end

--------------------------------------------------------------------------
-- Init
--------------------------------------------------------------------------

function Comm.Init()
	if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
		C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
	end

	-- drop leaderboard entries nobody refreshed in a month
	local now = time()
	for name, entry in pairs(HR.db.leaderboard) do
		if now - (entry.updated or 0) > ENTRY_MAX_AGE then
			HR.db.leaderboard[name] = nil
		end
	end

	HR:RegisterEvent("CHAT_MSG_ADDON", function(_, ...)
		onMessage(...)
	end)
end
