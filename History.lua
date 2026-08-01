-- HealRank -- per-character run history (spec 8) and the aggregate
-- statistics used by the chat brag (spec 9.1).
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
-- Writing
--------------------------------------------------------------------------

function History.AddEntry(run, result)
	local mine = run.healers[run.myName] or {}
	local entry = {
		instance = run.instanceName,
		instanceID = run.instanceID,
		instanceType = run.instanceType,
		difficulty = run.difficulty,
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

-- true when no earlier visit to the same instance scored higher
function History.IsPersonalBest(entry)
	for _, other in ipairs(HR.db.history) do
		if other ~= entry and other.instanceID == entry.instanceID
			and other.score >= entry.score then
			return false
		end
	end
	return true
end

function History.GetStats()
	local history = HR.db.history
	local count = #history
	if count == 0 then return nil end

	local scoreSum, deathSum = 0, 0
	for _, entry in ipairs(history) do
		scoreSum = scoreSum + entry.score
		deathSum = deathSum + (entry.deaths or 0)
	end
	local avgScore = scoreSum / count
	return {
		count = count,
		avgScore = HR.Round(avgScore, 1),
		avgGrade = HR.Data.GradeForScore(avgScore).key,
		avgDeaths = HR.Round(deathSum / count, 1),
	}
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
		local grade = HR.Data.GradeForScore(e.score)
		local r, g, b = grade.color[1] * 255, grade.color[2] * 255, grade.color[3] * 255
		DEFAULT_CHAT_FRAME:AddMessage(string.format(
			"  %s — |cff%02x%02x%02x%s|r (%d) — %d deaths — %s",
			date("%d.%m.%Y", e.date), r, g, b, e.grade, e.score,
			e.deaths or 0, e.instance or "?"))
	end
end

--------------------------------------------------------------------------
-- Chat brag (spec 9.1) — manual only, never automatic
--------------------------------------------------------------------------

function History.Brag()
	local stats = History.GetStats()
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
		"[HealRank] My average rank: %s (score %.1f) | %.1f deaths per run over %d instance%s",
		stats.avgGrade, stats.avgScore, stats.avgDeaths, stats.count,
		stats.count == 1 and "" or "s")
	SendChatMessage(msg, channel)
end
