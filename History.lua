-- HealRank -- per-character run history (spec 8) and the per-instance
-- highscores that drive the leaderboard and the chat brag (spec 9.1).
--
-- The history stays a flat chronological list (source of truth); every
-- per-instance view is derived from it. Highscores are kept per instance
-- AND difficulty: a heroic clear is not comparable to a normal one.
local _, HR = ...
local History = {}
HR.History = History

local MAX_ENTRIES = 500

function History.FormatNumber(value)
	value = value or 0
	if value >= 1000000 then
		return string.format("%.1fm", value / 1000000)
	elseif value >= 1000 then
		return string.format("%.1fk", value / 1000)
	end
	return string.format("%d", value)
end

--------------------------------------------------------------------------
-- Instance identity
--------------------------------------------------------------------------

function History.InstanceKey(entry)
	return string.format("%d:%d", entry.instanceID or 0, entry.difficultyID or 0)
end

-- "Karazhan" / "Slave Pens (Heroic)" — the difficulty name comes from the
-- client, so it is already localized
function History.InstanceLabel(entry)
	local name = entry.instance or "Unknown"
	local difficulty = entry.difficulty
	if difficulty and difficulty ~= "" and not string.find(name, difficulty, 1, true) then
		return string.format("%s (%s)", name, difficulty)
	end
	return name
end

--------------------------------------------------------------------------
-- Writing
--------------------------------------------------------------------------

function History.AddEntry(run, result)
	local mine = run.healers[run.myName] or {}
	local entry = {
		instance = run.instanceName,
		instanceID = run.instanceID,
		instanceType = run.instanceType,
		difficulty = run.difficulty,
		difficultyID = run.difficultyID,
		date = time(),
		score = result.score,
		grade = result.grade,
		bonus = result.bonus,
		metrics = result.metrics,
		deaths = run.deaths,
		dispels = result.dispels,
		dispelBonus = result.dispelBonus,
		bossKills = run.bossKills,
		combatTime = HR.Round(run.combatTime),
		healing = HR.Round(mine.total or 0),
		overheal = HR.Round(mine.overheal or 0),
		manaSpent = HR.Round(run.manaSpent or 0),
		damageTaken = HR.Round(run.damageTaken or 0),
		ilvl = run.ilvl,
		groupSize = run.groupSize,
	}

	local history = HR.db.history
	history[#history + 1] = entry
	while #history > MAX_ENTRIES do
		table.remove(history, 1)
	end

	entry.isPersonalBest = History.IsPersonalBest(entry)
	return entry
end

--------------------------------------------------------------------------
-- Reading
--------------------------------------------------------------------------

function History.GetLast()
	local history = HR.db.history
	return history[#history]
end

-- drops the most recent run (a mis-graded one, for instance) and pushes
-- the corrected best for that instance out to the other clients
function History.RemoveLast()
	local history = HR.db.history
	local removed = table.remove(history)
	if not removed then return nil end
	HR.Comm.BroadcastInstance(removed)
	if HR.Leaderboard then
		HR.Leaderboard.RefreshIfShown()
	end
	return removed
end

-- best score ever reached in this exact instance and difficulty
function History.IsPersonalBest(entry)
	local key = History.InstanceKey(entry)
	for _, other in ipairs(HR.db.history) do
		if other ~= entry and History.InstanceKey(other) == key
			and other.score >= entry.score then
			return false
		end
	end
	return true
end

-- Per-instance highscores, newest activity first.
-- Returns an array of { key, label, best, bestGrade, runs, avgDeaths,
-- lastScore, lastDate }.
function History.GetInstanceStats()
	local byKey, order = {}, {}
	for _, entry in ipairs(HR.db.history) do
		local key = History.InstanceKey(entry)
		local stats = byKey[key]
		if not stats then
			stats = {
				key = key,
				label = History.InstanceLabel(entry),
				best = entry.score,
				runs = 0,
				deathSum = 0,
			}
			byKey[key] = stats
			order[#order + 1] = stats
		end
		stats.runs = stats.runs + 1
		stats.deathSum = stats.deathSum + (entry.deaths or 0)
		if entry.score > stats.best then
			stats.best = entry.score
		end
		stats.lastScore = entry.score
		stats.lastDate = entry.date
	end

	for _, stats in ipairs(order) do
		stats.bestGrade = HR.Data.GradeForScore(stats.best).key
		stats.avgDeaths = HR.Round(stats.deathSum / stats.runs, 1)
		stats.deathSum = nil
	end
	table.sort(order, function(a, b)
		if a.lastDate ~= b.lastDate then return a.lastDate > b.lastDate end
		return a.label < b.label -- stable order for same-second entries
	end)
	return order
end

function History.GetStatsForKey(key)
	for _, stats in ipairs(History.GetInstanceStats()) do
		if stats.key == key then return stats end
	end
	return nil
end

--------------------------------------------------------------------------
-- Chat output
--------------------------------------------------------------------------

local function gradeColored(score, grade)
	local color = HR.Data.GradeForScore(score).color
	return string.format("|cff%02x%02x%02x%s|r",
		color[1] * 255, color[2] * 255, color[3] * 255, grade)
end

function History.PrintRecent(limit)
	local history = HR.db.history
	if #history == 0 then
		HR:Print("No graded runs yet.")
		return
	end
	limit = math.min(limit or 10, #history)
	HR:Print("Last %d run%s:", limit, limit == 1 and "" or "s")
	for i = #history, #history - limit + 1, -1 do
		local e = history[i]
		DEFAULT_CHAT_FRAME:AddMessage(string.format(
			"  %s — %s %d/100 — %d deaths — %s",
			date("%d.%m.%Y", e.date), gradeColored(e.score, e.grade), e.score,
			e.deaths or 0, History.InstanceLabel(e)))
	end
end

--------------------------------------------------------------------------
-- Chat brag (spec 9.1) — manual only, never automatic
--------------------------------------------------------------------------

-- brags about the instance you are in, else the one you ran last
local function bragStats()
	local last = History.GetLast()
	if not last then return nil end
	if IsInInstance() then
		local _, _, difficultyID, _, _, _, _, instanceID = GetInstanceInfo()
		local current = History.GetStatsForKey(
			string.format("%d:%d", instanceID or 0, difficultyID or 0))
		if current then return current end
	end
	return History.GetStatsForKey(History.InstanceKey(last))
end

function History.Brag()
	local stats = bragStats()
	if not stats then
		HR:Print("Nothing to brag about yet — finish a run first.")
		return
	end

	local channel = HR.db.options.bragChannel
	if channel == "AUTO" or not channel then
		channel = IsInRaid() and "RAID" or IsInGroup() and "PARTY" or nil
	end
	if not channel or (channel == "RAID" and not IsInRaid())
		or (channel == "PARTY" and not IsInGroup()) then
		HR:Print("You are not in a matching group — brag not sent.")
		return
	end

	-- SendChatMessage must not contain color escapes
	local msg = string.format(
		"[HealRank] %s — my best: %s (%d) | %.1f deaths per run over %d run%s",
		stats.label, stats.bestGrade, stats.best, stats.avgDeaths,
		stats.runs, stats.runs == 1 and "" or "s")
	SendChatMessage(msg, channel)
end
