-- HealRank -- score engine: turns a finished run's raw numbers into
-- per-metric scores (0-100), a weighted total and a grade (spec 5).
-- Metrics that could not be measured (no mana API, class without HoTs)
-- return nil and their weight is redistributed across the rest.
local _, HR = ...
local Score = {}
HR.Score = Score

local Data
local Clamp

--------------------------------------------------------------------------
-- Per-metric scores
--------------------------------------------------------------------------

-- Heal share (spec 3 #1 + 4): blend of "share vs expected share among the
-- healers present" and "share of the damage the group actually took".
--
-- The second half is measured against incoming damage instead of a fixed
-- HPS table on purpose: HPS is capped by how much damage there is to heal,
-- so an absolute target punishes quiet content and rewards chaotic runs.
-- Damage-relative is self-normalizing — a calm dungeon lowers the yardstick
-- along with the healing — and it needs no per-phase tuning table.
-- The share half still matters: it is what separates two healers who
-- together covered the same damage.
local function scoreHealShare(run, result)
	local mine = run.healers[run.myName]
	if not mine or mine.total <= 0 or run.combatTime <= 0 then
		return nil
	end

	-- who counts as a healer: everyone healing at least a fraction of the top
	local top = 0
	for _, actor in pairs(run.healers) do
		if actor.total > top then
			top = actor.total
		end
	end
	local healerCount, healerTotal = 0, 0
	for _, actor in pairs(run.healers) do
		if actor.total >= top * Data.HEALER_DETECT_THRESHOLD then
			healerCount = healerCount + 1
			healerTotal = healerTotal + actor.total
		end
	end
	if healerCount == 0 or healerTotal <= 0 then
		return nil
	end

	local share = mine.total / healerTotal
	local expected = 1 / healerCount
	local shareRatio = share / expected

	-- how much of the incoming damage you personally healed back, against
	-- the fair split of it for the number of healers present
	local coverage, coverageRatio
	if (run.damageTaken or 0) > 0 then
		coverage = mine.total / run.damageTaken
		coverageRatio = coverage * healerCount
	else
		-- no damage recorded (nothing to heal): fall back to the share half
		coverageRatio = shareRatio
	end

	result.healerCount = healerCount
	result.share = share
	result.coverage = coverage

	local ratio = 0.5 * Clamp(shareRatio, 0, 1) + 0.5 * Clamp(coverageRatio, 0, 1)
	local detail
	if coverage then
		detail = string.format("%.0f%% heals · %.0f%% of dmg", share * 100, coverage * 100)
	else
		detail = string.format("%.0f%% of heals", share * 100)
	end
	return Clamp(ratio, 0, 1) * 100, detail
end

-- whoever soaked the most damage was tanking; no role API exists on this
-- client, and the damage totals are already collected for the heal metric
local function findTank(run)
	local tank, most = nil, 0
	for name, taken in pairs(run.damageTakenBy or {}) do
		if taken > most then
			tank, most = name, taken
		end
	end
	return tank
end

-- Deaths (spec 3 #3): every group death counts, but not equally — the
-- tank and the healer themselves weigh full, everyone else less (a damage
-- dealer pulling aggro is not a healing failure). The penalty per death
-- also scales with group size so a 25-man is not judged like a 5-man.
local function scoreDeaths(run)
	local size = math.max(run.groupSize or 5, 1)
	local penalty = Clamp(Data.DEATH_PENALTY_BASE / size,
		Data.DEATH_PENALTY_MIN, Data.DEATH_PENALTY_MAX)

	local deaths = run.deaths or 0
	local weighted, byPlayer = 0, run.deathsByPlayer
	if byPlayer and next(byPlayer) then
		local tank = findTank(run)
		for name, count in pairs(byPlayer) do
			local weight
			if name == run.myName then
				weight = Data.DEATH_WEIGHT_SELF
			elseif name == tank then
				weight = Data.DEATH_WEIGHT_TANK
			else
				weight = Data.DEATH_WEIGHT_OTHER
			end
			weighted = weighted + count * weight
		end
	else
		weighted = deaths -- no per-player data: fall back to counting them flat
	end

	local score = math.max(0, 100 - weighted * penalty)
	local detail = string.format("%d death%s", deaths, deaths == 1 and "" or "s")
	if weighted < deaths then
		detail = detail .. string.format(" · counts as %.1f", weighted)
	end
	return score, detail
end

-- Overheal (spec 3.1, simplified context model for v1): a free allowance
-- covers pre-hotting and downtime top-offs; above it the score falls
-- linearly and reaches 0 at OVERHEAL_ZERO.
local function scoreOverheal(run)
	local mine = run.healers[run.myName]
	if not mine or (mine.total + mine.overheal) <= 0 then
		return nil
	end
	local oh = mine.overheal / (mine.total + mine.overheal)
	local score
	if oh <= Data.OVERHEAL_FREE then
		score = 100
	else
		score = Clamp((Data.OVERHEAL_ZERO - oh) / (Data.OVERHEAL_ZERO - Data.OVERHEAL_FREE), 0, 1) * 100
	end
	return score, string.format("%.0f%% overheal", oh * 100)
end

-- Mana efficiency (spec 3 #4): healing per mana point vs class baseline.
local function scoreMana(run)
	local mine = run.healers[run.myName]
	if not mine or not run.manaSpent or run.manaSpent <= 0 then
		return nil
	end
	local hpm = mine.total / run.manaSpent
	local baseline = Data.BASELINE_HPM[run.class]
	if not baseline then
		return nil
	end
	return Clamp(hpm / baseline, 0, 1) * 100, string.format("%.1f healing per mana", hpm)
end

-- HoT/shield uptime (spec 3 #5): share of combat time with at least one
-- tracked own effect running on somebody, vs a per-class target.
local function scoreUptime(run)
	local target = Data.UPTIME_TARGET[run.class] or 0
	if target <= 0 or run.combatTime <= 0 then
		return nil
	end
	local uptime = (run.hotActiveTime or 0) / run.combatTime
	return Clamp(uptime / target, 0, 1) * 100, string.format("%.0f%% uptime", uptime * 100)
end

--------------------------------------------------------------------------
-- Total
--------------------------------------------------------------------------

-- Bonus/malus layer (spec 5.2): best healer of the run gets a small boost,
-- the last one a small dent — only when several healers were present.
local function relativeBonus(run, result)
	if not result.healerCount or result.healerCount < 2 then
		return 0
	end
	local mine = run.healers[run.myName]
	local top, isTop, isBottom = 0, true, true
	for _, actor in pairs(run.healers) do
		if actor.total > top then top = actor.total end
	end
	for name, actor in pairs(run.healers) do
		if actor.total >= top * Data.HEALER_DETECT_THRESHOLD and name ~= run.myName then
			if actor.total > mine.total then isTop = false end
			if actor.total < mine.total then isBottom = false end
		end
	end
	if isTop and not isBottom then return Data.RELATIVE_BONUS end
	if isBottom and not isTop then return -Data.RELATIVE_BONUS end
	return 0
end

local SCORERS = {
	healShare = scoreHealShare,
	deaths = scoreDeaths,
	overheal = scoreOverheal,
	mana = scoreMana,
	uptime = scoreUptime,
}

-- Computes the final result for a finished run.
-- Returns nil if there is not enough data to grade anything.
function Score.Compute(run)
	Data = HR.Data
	Clamp = HR.Clamp

	local result = { metrics = {} }
	-- fixed weights (Data.WEIGHTS): scores are shared and compared across
	-- players, so the formula is not user-configurable
	local weights = Data.WEIGHTS
	local weightedSum, weightTotal = 0, 0

	for _, key in ipairs(Data.METRIC_ORDER) do
		local metricScore, detail = SCORERS[key](run, result)
		if metricScore ~= nil then
			local weight = weights[key] or 0
			weightedSum = weightedSum + metricScore * weight
			weightTotal = weightTotal + weight
			result.metrics[#result.metrics + 1] = {
				key = key,
				label = Data.METRIC_LABELS[key],
				score = HR.Round(metricScore),
				weight = weight,
				detail = detail,
			}
		end
	end

	if weightTotal <= 0 then
		return nil
	end

	local total = weightedSum / weightTotal
	result.bonus = relativeBonus(run, result)
	result.dispels = run.dispels or 0
	result.dispelBonus = math.min(result.dispels * Data.DISPEL_POINTS, Data.DISPEL_BONUS_MAX)
	total = Clamp(total + result.bonus + result.dispelBonus, 0, 100)

	result.score = HR.Round(total)
	result.grade = Data.GradeForScore(result.score).key
	return result
end
