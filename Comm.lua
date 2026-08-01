-- HealRank -- addon communication (spec 9): shares per-instance
-- highscores with other HealRank users and collects theirs for the
-- leaderboard. Addon-internal only — never posts to visible chat.
--
-- Wire format (fields joined by "|"), protocol 2:
--   2|INS|class|key|label|best|runs|avgDeaths   one per instance+difficulty
--   2|REQ                                       please send me yours
-- key is "<instanceID>:<difficultyID>", so normal and heroic runs of the
-- same dungeon rank separately.
local _, HR = ...
local Comm = {}
HR.Comm = Comm

local PREFIX = "HealRank"
local PROTO = "2"
local REPLY_MIN_INTERVAL = 10    -- seconds between REQ replies (anti-burst)
local REPLY_JITTER = 2           -- random delay so a raid answers staggered
local ENTRY_MAX_AGE = 30 * 24 * 3600
local MAX_SHARED_INSTANCES = 30  -- newest instances win if there are more
local SEND_INTERVAL = 0.35       -- classic clients drop addon-message bursts
local MAX_LABEL_LENGTH = 60

local lastReplyAt = 0
local sendQueue = {}
local drainTicker

--------------------------------------------------------------------------
-- Transport
--------------------------------------------------------------------------

local function dispatch(message)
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

-- queued so sharing a full history does not burst dozens of messages
local function enqueue(message)
	sendQueue[#sendQueue + 1] = message
	if drainTicker then return end
	drainTicker = C_Timer.NewTicker(SEND_INTERVAL, function()
		local next = table.remove(sendQueue, 1)
		if not next then
			drainTicker:Cancel()
			drainTicker = nil
			return
		end
		dispatch(next)
	end)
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

local function encodeInstance(stats)
	return table.concat({
		PROTO, "INS", HR.playerClass, stats.key,
		string.sub(stats.label, 1, MAX_LABEL_LENGTH),
		stats.best, stats.runs, string.format("%.1f", stats.avgDeaths),
	}, "|")
end

-- shares every instance highscore (answer to REQ / first contact)
function Comm.BroadcastAll()
	if HR.db.options.shareResults == false then return end
	local all = HR.History.GetInstanceStats()
	for i = 1, math.min(#all, MAX_SHARED_INSTANCES) do
		enqueue(encodeInstance(all[i]))
	end
end

-- shares just the instance that was played (after a graded run)
function Comm.BroadcastInstance(entry)
	if HR.db.options.shareResults == false or not entry then return end
	local stats = HR.History.GetStatsForKey(HR.History.InstanceKey(entry))
	if stats then
		enqueue(encodeInstance(stats))
	end
end

function Comm.RequestSummaries()
	dispatch(PROTO .. "|REQ")
end

--------------------------------------------------------------------------
-- Incoming
--------------------------------------------------------------------------

local function onInstance(sender, class, key, label, best, runs, avgDeaths)
	best, runs, avgDeaths = tonumber(best), tonumber(runs), tonumber(avgDeaths)
	if not (best and runs and avgDeaths and label and label ~= "") then
		return
	end
	-- reject impossible values: the scale is 0..100 by construction, so
	-- anything outside is a tampered or corrupt message
	if best < 0 or best > 100 then return end
	if avgDeaths < 0 or avgDeaths > 100 then return end
	if runs < 1 or runs > 100000 then return end
	if not string.match(key, "^%d+:%d+$") then return end
	if not HR.Data.HEALER_CLASSES[class] then return end

	local record = HR.db.leaderboard[sender]
	if not record or not record.instances then
		record = { instances = {} }
		HR.db.leaderboard[sender] = record
	end
	record.class = class
	record.updated = time()
	record.instances[key] = {
		label = string.sub(label, 1, MAX_LABEL_LENGTH),
		best = best,
		runs = runs,
		avgDeaths = avgDeaths,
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
		Comm.BroadcastAll()
	end)
end

local function onMessage(prefix, message, _, sender)
	if prefix ~= PREFIX or type(message) ~= "string" then return end
	if shortName(sender) == HR.playerName then return end

	local proto, msgType, rest = string.match(message, "^([^|]*)|([^|]*)|?(.*)$")
	if proto ~= PROTO then return end

	if msgType == "INS" then
		local class, key, label, best, runs, avgDeaths =
			string.match(rest, "^([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)|([^|]*)$")
		if class then
			onInstance(shortName(sender), class, key, label, best, runs, avgDeaths)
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

	local now = time()
	for name, record in pairs(HR.db.leaderboard) do
		-- drop stale entries and anything still in the pre-instance format
		if not record.instances or now - (record.updated or 0) > ENTRY_MAX_AGE then
			HR.db.leaderboard[name] = nil
		end
	end

	HR:RegisterEvent("CHAT_MSG_ADDON", function(_, ...)
		onMessage(...)
	end)
end
