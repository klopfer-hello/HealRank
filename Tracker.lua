-- HealRank -- run tracking: instance lifecycle, Details! segment
-- accumulation, own mana spending and HoT uptime sampling.
--
-- A "run" spans one visit to one instance. It survives corpse runs and
-- /reload; it is finalized when the player stays outside the instance
-- longer than the grace period, enters a different instance, or forces it
-- with /healrank end.
local _, HR = ...
local Tracker = {}
HR.Tracker = Tracker

local AURA_SAMPLE_INTERVAL = 0.5
local MAX_BUFFS_PER_UNIT = 40
local RESUME_MAX_AGE = 3600 -- seconds an interrupted run stays resumable
local DISBAND_GRACE = 30 -- short finalize delay once the group is gone
local LEAVE_GRACE_ALIVE = 20 -- fallback only (no completion tracker present)
local LEAVE_SETTLE = 3       -- wait for the loading screen before judging
local RECENT_DEATH = 300     -- own death this fresh still means "coming back"
local ABANDON_GRACE = 600    -- outside this long without a clear: drop the run
local COMPLETION_CHECK_DELAY = 3 -- lets the death tracker record the kill first
local DIFFICULTY_RETRY = { 2, 5, 10 } -- see Tracker.RefreshDifficulty

-- UnitBuff was removed on some modern clients in favor of C_UnitAuras
local UnitBuff = UnitBuff or function(unit, index)
	local aura = C_UnitAuras and C_UnitAuras.GetBuffDataByIndex(unit, index)
	if aura then
		return aura.name, aura.icon, aura.applications, aura.dispelName,
			aura.duration, aura.expirationTime, aura.sourceUnit
	end
end

local GetSpellPowerCost = GetSpellPowerCost
	or (C_Spell and C_Spell.GetSpellPowerCost)

local POWER_MANA = (Enum and Enum.PowerType and Enum.PowerType.Mana) or 0

--------------------------------------------------------------------------
-- Run lifecycle
--------------------------------------------------------------------------

-- Details reports cross-realm actors as "Name-Realm" while UnitName gives
-- the bare name; comparing the two forms would lose the own healing
function Tracker.ShortName(name)
	if not name then return nil end
	if Ambiguate then
		return Ambiguate(name, "short")
	end
	return string.match(name, "^([^%-]+)") or name
end

-- the companion death tracker owns the per-instance boss tables and flags
-- a cleared instance; without it there is no "last boss died" signal
local function completionTrackerPresent()
	return _G.RDTConfig ~= nil
end

local function newRun()
	local name, instanceType, difficultyID, difficultyName,
		_, _, _, instanceID = GetInstanceInfo()
	return {
		version = HR.VERSION,
		instanceName = name,
		instanceID = instanceID,
		instanceType = instanceType,
		difficulty = difficultyName or "",
		difficultyID = difficultyID,
		startedAt = time(),
		lastUpdate = time(),
		class = HR.playerClass,
		myName = HR.playerName,
		combatTime = 0,
		deaths = 0,
		dispels = 0,
		damageTaken = 0,
		manaSpent = 0,
		hotActiveTime = 0,
		groupSize = math.max(GetNumGroupMembers(), 1),
		bossKills = 0,
		healers = {},        -- [playerName] = { total, overheal, absorb }
		processedCombats = {},
		ilvl = Tracker.AverageItemLevel(),
	}
end

-- Right after the loading screen GetInstanceInfo still reports difficulty 0
-- with an empty name; the real value only arrives a moment later, together
-- with the client's "Dungeon Difficulty set to ..." message. A run started
-- in that window would be stored under key "<instanceID>:0" and never rank
-- against the same instance's normal/heroic entries.
function Tracker.RefreshDifficulty(run)
	if not run or (run.difficultyID or 0) > 0 then return end
	local _, _, difficultyID, difficultyName,
		_, _, _, instanceID = GetInstanceInfo()
	-- only read it while actually standing in that instance: outside, the
	-- call describes the open world and would stamp a bogus difficulty on
	-- a run that is being finalized after the zone-out
	if instanceID ~= run.instanceID then return end
	if difficultyID and difficultyID > 0 then
		run.difficultyID = difficultyID
		run.difficulty = difficultyName or ""
	end
end

function Tracker:StartRun()
	HR.db.currentRun = newRun()
	self.run = HR.db.currentRun
	HR:Print("Run started: %s", self.run.instanceName or "?")

	local run = self.run
	for _, delay in ipairs(DIFFICULTY_RETRY) do
		C_Timer.After(delay, function()
			if Tracker.run == run then Tracker.RefreshDifficulty(run) end
		end)
	end
end

function Tracker:CancelFinalizeTimer()
	if self.finalizeTimer then
		self.finalizeTimer:Cancel()
		self.finalizeTimer = nil
	end
	-- the pending leave decision must go too, or walking back in would
	-- still schedule a grace a moment later
	if self.leaveTimer then
		self.leaveTimer:Cancel()
		self.leaveTimer = nil
	end
end

-- finalize = score + save + popup; ungradable runs (too short, no healing,
-- not played as healer) are discarded with a short notice.
-- silent=true grades without the popup (stale runs finalized at login).
function Tracker:FinalizeRun(silent)
	self:CancelFinalizeTimer()
	local run = self.run
	if not run then return end
	self.run = nil
	HR.db.currentRun = nil

	Tracker.RefreshDifficulty(run)

	if not HR.isHealerClass then return end
	if run.combatTime <= 0 and not next(run.healers) then
		-- nothing ever happened in this run (zoned straight back out, or a
		-- run replaced during the zone-in) — dropping it silently, the
		-- "too short" notice would only be noise
		return
	end
	if run.combatTime < (HR.db.options.minCombatTime or 0) then
		HR:Print("Run in %s was too short to grade (%.0fs of combat).",
			run.instanceName or "?", run.combatTime)
		return
	end
	local mine = run.healers[run.myName]
	if not mine or mine.total <= 0 then
		HR:Print("No healing recorded in %s — nothing to grade.", run.instanceName or "?")
		return
	end

	-- role gate: class alone is not enough — an off-spec (Shadow,
	-- Enhancement) heals a little but did not act as the healer; grading
	-- that would put junk into history and onto the leaderboard
	local top = 0
	for _, actor in pairs(run.healers) do
		if actor.total > top then top = actor.total end
	end
	if mine.total < top * HR.Data.HEALER_DETECT_THRESHOLD then
		HR:Print("You were not among the healers in %s — not graded.",
			run.instanceName or "?")
		return
	end

	local result = HR.Score.Compute(run)
	if not result then return end

	local entry = HR.History.AddEntry(run, result)
	HR.Comm.BroadcastInstance(entry)
	if not silent and HR.db.options.autoShowPopup then
		HR.Popup.ShowSafe(entry)
	else
		HR:Print("%s finished — grade %s (score %d). /healrank show",
			run.instanceName or "?", result.grade, result.score)
	end
end

--------------------------------------------------------------------------
-- Zone handling
--------------------------------------------------------------------------

local function inGradableInstance()
	local inInstance, instanceType = IsInInstance()
	return inInstance and (instanceType == "party" or instanceType == "raid")
end

-- back inside (corpse run, summon) vs. a genuinely different instance. A
-- difficulty switch (Normal -> Heroic) is a NEW run, never a resume — but an
-- UNKNOWN difficulty (0, see RefreshDifficulty) is not a switch: treating it
-- as one restarted the run a second after every zone-in.
local function isSameRun(run, instanceID, difficultyID)
	if run.instanceID ~= instanceID then return false end
	if (run.difficultyID or 0) == 0 or (difficultyID or 0) == 0 then
		return true
	end
	return run.difficultyID == difficultyID
end

function Tracker:OnZoneChanged()
	if inGradableInstance() then
		local _, _, difficultyID, _, _, _, _, instanceID = GetInstanceInfo()
		if self.run and isSameRun(self.run, instanceID, difficultyID) then
			self:CancelFinalizeTimer()
			Tracker.RefreshDifficulty(self.run)
		elseif self.run then
			-- walked into a different instance: the old run never finished,
			-- so it is dropped rather than graded
			self:DiscardRun()
			self:StartRun()
		else
			self:StartRun()
		end
		self:StartSampling()
	else
		self:StopSampling()
		if self.run and not self.finalizeTimer and not self.leaveTimer then
			if self.run.groupGone then
				-- group already dissolved — the run cannot be completed
				self:ScheduleFinalize(DISBAND_GRACE, true)
			elseif completionTrackerPresent() then
				-- a run is graded when the last boss dies, nothing else.
				-- Leaving is not an ending: the player may be corpse-running
				-- or stepping out. Keep the run for a while in case they
				-- return, then drop it unfinished.
				self:ScheduleFinalize(ABANDON_GRACE, true)
			else
				-- no completion signal available: fall back to grading on
				-- the way out, decided once the loading screen is done
				-- (a released player can still read as alive during it)
				self.leaveTimer = C_Timer.NewTimer(LEAVE_SETTLE, function()
					Tracker.leaveTimer = nil
					Tracker:DecideLeaveGrace()
				end)
			end
		end
	end
end

-- A player who died is on the way back, not done with the run. The ghost
-- state alone is not enough: right after a zone change it can still read
-- as alive, so a recent own death counts as well. Erring toward "corpse
-- run" only delays grading; erring the other way grades mid-dungeon.
local function isCorpseRun(run)
	if UnitIsDeadOrGhost("player") then return true end
	local diedAt = run.ownDeathAt
	return diedAt ~= nil and (time() - diedAt) <= RECENT_DEATH
end

function Tracker:DecideLeaveGrace()
	local run = self.run
	if not run or self.finalizeTimer or inGradableInstance() then return end

	if isCorpseRun(run) then
		self:ScheduleFinalize(HR.db.options.graceSeconds or 120)
	else
		self:ScheduleFinalize(LEAVE_GRACE_ALIVE)
		HR:Print("Left %s — grading in %d seconds (re-entering cancels).",
			run.instanceName or "the instance", LEAVE_GRACE_ALIVE)
	end
end

-- discard=true drops the run without grading (no history, no broadcast)
function Tracker:ScheduleFinalize(delay, discard)
	self:CancelFinalizeTimer()
	self.finalizeTimer = C_Timer.NewTimer(delay, function()
		Tracker.finalizeTimer = nil
		if discard then
			Tracker:DiscardRun()
		else
			Tracker:FinalizeRun()
		end
	end)
end

-- Only a cleared instance is graded (decision: a partial run is not a
-- result). Every other ending throws the data away.
function Tracker:DiscardRun()
	self:CancelFinalizeTimer()
	local run = self.run
	if not run then return end
	self.run = nil
	HR.db.currentRun = nil

	-- stay quiet about runs that never amounted to anything
	if run.combatTime >= (HR.db.options.minCombatTime or 0) then
		HR:Print("%s dropped — the last boss was not killed.", run.instanceName or "The run")
	end
end

-- Disband guard: when the group dissolves (or the player leaves it), an
-- unfinished run can never be completed — its data is dropped, never
-- graded. The short buffer survives an accidental disband + re-invite
-- (GROUP_JOINED cancels the drop).
function Tracker:OnGroupLeft()
	local run = self.run
	if not run or IsInGroup() then return end
	run.groupGone = true
	self:ScheduleFinalize(DISBAND_GRACE, true)
end

function Tracker:OnGroupJoined()
	local run = self.run
	if not run or not run.groupGone then return end
	run.groupGone = nil
	self:CancelFinalizeTimer()
	if not inGradableInstance() then
		-- back in a group but still outside: treat it like any other time
		-- spent outside the instance
		self:OnZoneChanged()
	end
end

--------------------------------------------------------------------------
-- Details! segment accumulation
--------------------------------------------------------------------------

-- Called on Details' COMBAT_PLAYER_LEAVE: fold the just-closed segment into
-- the run. Segments are identified by combat number so nothing is counted
-- twice (Details can re-fire events around segment cleanup).
-- combatObject is handed over by Details with the event; falling back to
-- the current segment only if a future version stops passing it
function Tracker:OnCombatEnd(combatObject)
	local run = self.run
	if not run or not inGradableInstance() then return end

	local combat = combatObject or Details:GetCombat(0)
	if not combat or not combat.GetCombatTime then return end

	local combatNumber = combat:GetCombatNumber()
	if run.processedCombats[combatNumber] then return end
	run.processedCombats[combatNumber] = true

	run.combatTime = run.combatTime + (combat:GetCombatTime() or 0)
	-- deaths are NOT taken from the segment: Details only records deaths
	-- that happen inside a combat segment and prunes its death log, so
	-- HealRank counts them itself (see the death tracking section)
	if combat.is_boss and combat.is_boss.killed then
		run.bossKills = run.bossKills + 1
	end
	run.groupSize = math.max(run.groupSize, GetNumGroupMembers(), 1)
	run.lastUpdate = time()
	Tracker.RefreshDifficulty(run)

	local healContainer = combat:GetContainer(DETAILS_ATTRIBUTE_HEAL)
	if healContainer then
		for _, actor in healContainer:ListActors() do
			-- group players only; pets report through their owner
			if actor.grupo and not actor.owner then
				local name = Tracker.ShortName((actor.Name and actor:Name()) or actor.nome)
				if name then
					local entry = run.healers[name]
					if not entry then
						entry = { total = 0, overheal = 0, absorb = 0 }
						run.healers[name] = entry
					end
					entry.total = entry.total + (actor.total or 0)
					entry.overheal = entry.overheal + (actor.totalover or 0)
					entry.absorb = entry.absorb + (actor.totalabsorb or 0)
				end
			end
		end
	end

	-- damage the group took: the yardstick for how much healing the run
	-- actually demanded (see Score.scoreHealShare)
	local damageContainer = combat:GetContainer(DETAILS_ATTRIBUTE_DAMAGE)
	if damageContainer then
		for _, actor in damageContainer:ListActors() do
			if actor.grupo and not actor.owner then
				run.damageTaken = (run.damageTaken or 0) + (actor.damage_taken or 0)
			end
		end
	end

	-- own dispels (Cleanse, Remove Curse, Purify, ...) count as bonus points
	local miscContainer = combat:GetContainer(DETAILS_ATTRIBUTE_MISC)
	if miscContainer then
		for _, actor in miscContainer:ListActors() do
			local name = Tracker.ShortName((actor.Name and actor:Name()) or actor.nome)
			if name == run.myName and actor.dispell then
				run.dispels = (run.dispels or 0) + actor.dispell
				break
			end
		end
	end

	-- a fresh gear reading now and then (upgrades looted mid-run)
	run.ilvl = math.max(run.ilvl or 0, Tracker.AverageItemLevel())

	-- remember having seen this instance as unfinished, so a leftover
	-- "cleared" flag from an earlier visit cannot end the run early
	local log = _G.RDTConfig and _G.RDTConfig.raidLog
	if not (log and log.finalDown and log.zone == GetRealZoneText()) then
		run.sawInstanceOpen = true
	end

	-- after a boss died the instance may be cleared — grade on the spot
	if run.bossKills > 0 and not run.completed then
		C_Timer.After(COMPLETION_CHECK_DELAY, function()
			Tracker:CheckInstanceComplete()
		end)
	end
end

--------------------------------------------------------------------------
-- Instance completion (spec: popup after the last boss)
--
-- Soft integration with RaidDeathTracker: it maintains an end-boss and
-- required-boss table per instance and flags its run log as finished the
-- moment the instance is effectively cleared. When it is installed the
-- run is graded right there instead of waiting for the zone-out; without
-- it the normal leave-the-instance flow applies.
--------------------------------------------------------------------------

local function instanceIsComplete(run)
	local config = _G.RDTConfig
	local log = config and config.raidLog
	if not log or not log.finalDown then return false end
	-- the flag must belong to the instance we are actually in
	if log.zone ~= GetRealZoneText() then return false end
	-- ...and to THIS visit: that log is saved state, so a previous clear
	-- of the same instance leaves the flag set. Only trust it when the
	-- kill that set it is newer than the start of the current run.
	local lastKill = log.bosses and log.bosses[#log.bosses]
	if not lastKill or (lastKill.t or 0) < (run.startedAt or 0) then
		return false
	end
	-- ...and we must have seen the flag unset at some point during this
	-- run (see OnCombatEnd). Without that the flag may never have been
	-- cleared from the last visit, and a fresh kill would look like a
	-- completion. Failing this only falls back to grading on the way out.
	return run.sawInstanceOpen == true
end

function Tracker:CheckInstanceComplete()
	local run = self.run
	if not run or run.completed then return end
	if not instanceIsComplete(run) then return end
	run.completed = true
	HR:Print("Instance cleared — grading now.")
	self:FinalizeRun()
end

--------------------------------------------------------------------------
-- Death tracking
--
-- Counted from the combat log rather than from Details' segment death
-- log: deaths outside a segment (fall damage, dying to a lingering DoT
-- after the fight) would otherwise be missed. Two classic pitfalls are
-- handled: a Hunter's Feign Death fires UNIT_DIED without dying, and a
-- Priest's Spirit of Redemption fires it twice.
--------------------------------------------------------------------------

local DEATH_DEBOUNCE = 20        -- seconds; suppresses the SoR double-fire
local FEIGN_CONFIRM_DELAY = 3    -- seconds before a Hunter death is believed

local lastDeathAt = {}           -- [name] = GetTime() of the counted death

local function findUnitToken(name)
	if UnitName("player") == name then
		return "player"
	end
	if IsInRaid() then
		for i = 1, GetNumGroupMembers() do
			local unit = "raid" .. i
			if UnitName(unit) == name then return unit end
		end
	else
		for i = 1, 4 do
			local unit = "party" .. i
			if UnitName(unit) == name then return unit end
		end
	end
	return nil
end

function Tracker:CountDeath(name)
	local run = self.run
	if not run then return end
	local now = GetTime()
	if lastDeathAt[name] and (now - lastDeathAt[name]) < DEATH_DEBOUNCE then
		return
	end
	lastDeathAt[name] = now
	run.deaths = (run.deaths or 0) + 1
	run.lastUpdate = time()
	if name == HR.playerName then
		-- used by the leave logic to tell a corpse run from walking out
		run.ownDeathAt = time()
	end
end

function Tracker:OnCombatLogEvent()
	if not self.run or not inGradableInstance() then return end

	local _, subEvent, _, _, _, _, _, destGUID, destName = CombatLogGetCurrentEventInfo()
	if subEvent ~= "UNIT_DIED" or not destGUID or not destName then return end
	-- players only; creature deaths are irrelevant here
	if destGUID:sub(1, 6) ~= "Player" then return end

	-- the combat log can carry a realm suffix that UnitName never has
	destName = Tracker.ShortName(destName)
	local token = findUnitToken(destName)
	if not token then return end -- not in our group

	if select(2, UnitClass(token)) == "HUNTER" then
		-- Feign Death also fires UNIT_DIED: believe it only if the hunter
		-- is still dead a moment later
		C_Timer.After(FEIGN_CONFIRM_DELAY, function()
			if UnitIsDead(token) and UnitName(token) == destName then
				Tracker:CountDeath(destName)
			end
		end)
		return
	end

	self:CountDeath(destName)
end

--------------------------------------------------------------------------
-- Mana spending (own casts only)
--------------------------------------------------------------------------

function Tracker:OnSpellcastSucceeded(spellID)
	local run = self.run
	if not run or not spellID or not GetSpellPowerCost then return end
	if not UnitAffectingCombat("player") then return end

	local costs = GetSpellPowerCost(spellID)
	if type(costs) ~= "table" then return end
	for _, cost in ipairs(costs) do
		if (cost.type == POWER_MANA or cost.name == "MANA") and cost.cost then
			run.manaSpent = run.manaSpent + cost.cost
		end
	end
end

--------------------------------------------------------------------------
-- HoT uptime sampling
--------------------------------------------------------------------------

-- Every half second of own combat time, check whether at least one tracked
-- own HoT/shield is running on any group member. Aura scanning (instead of
-- combat-log parsing) is immune to combat-log range limits.
local function anyTrackedHotActive()
	local tracked = Tracker.trackedHots
	local function unitHasTrackedHot(unit)
		if not UnitExists(unit) then return false end
		for i = 1, MAX_BUFFS_PER_UNIT do
			local name, _, _, _, _, _, source = UnitBuff(unit, i)
			if not name then break end
			if source == "player" and tracked[name] then
				return true
			end
		end
		return false
	end

	if IsInRaid() then
		for i = 1, GetNumGroupMembers() do
			if unitHasTrackedHot("raid" .. i) then return true end
		end
	else
		if unitHasTrackedHot("player") then return true end
		for i = 1, 4 do
			if unitHasTrackedHot("party" .. i) then return true end
		end
	end
	return false
end

function Tracker:StartSampling()
	if self.sampler or not next(self.trackedHots) then return end
	self.sampler = C_Timer.NewTicker(AURA_SAMPLE_INTERVAL, function()
		local run = Tracker.run
		if run and UnitAffectingCombat("player") and anyTrackedHotActive() then
			run.hotActiveTime = run.hotActiveTime + AURA_SAMPLE_INTERVAL
		end
	end)
end

function Tracker:StopSampling()
	if self.sampler then
		self.sampler:Cancel()
		self.sampler = nil
	end
end

--------------------------------------------------------------------------
-- Item level
--------------------------------------------------------------------------

local ILVL_SLOTS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 }

function Tracker.AverageItemLevel()
	if GetAverageItemLevel then
		local _, equipped = GetAverageItemLevel()
		if equipped and equipped > 0 then
			return math.floor(equipped + 0.5)
		end
	end
	local total, count = 0, 0
	for _, slot in ipairs(ILVL_SLOTS) do
		local link = GetInventoryItemLink("player", slot)
		if link then
			local ilvl
			if GetDetailedItemLevelInfo then
				ilvl = GetDetailedItemLevelInfo(link)
			end
			if not ilvl or ilvl == 0 then
				ilvl = select(4, GetItemInfo(link))
			end
			if ilvl and ilvl > 0 then
				total = total + ilvl
				count = count + 1
			end
		end
	end
	if count == 0 then return 0 end
	return math.floor(total / count + 0.5)
end

--------------------------------------------------------------------------
-- Init
--------------------------------------------------------------------------

function Tracker:Init()
	self.trackedHots = HR.Data.GetTrackedHotNames(HR.playerClass)

	-- resume a run interrupted by /reload or a disconnect
	local saved = HR.db.currentRun
	if saved and saved.version ~= HR.VERSION then
		-- saved by another addon version — the format may not match;
		-- dropping it beats grading garbage
		saved = nil
		HR.db.currentRun = nil
	end
	if saved then
		if (time() - (saved.lastUpdate or 0)) <= RESUME_MAX_AGE then
			self.run = saved
		else
			-- an abandoned run is never graded after the fact: only a
			-- cleared instance counts, and that grades on the spot
			HR.db.currentRun = nil
		end
	end

	local listener = Details:CreateEventListener()
	listener:RegisterEvent("COMBAT_PLAYER_LEAVE", function(_, combatObject)
		Tracker:OnCombatEnd(combatObject)
	end)
	listener:RegisterEvent("DETAILS_DATA_RESET", function()
		-- Details restarts its combat numbering after a data reset; stale
		-- numbers in the dedup table would silently skip new segments
		if Tracker.run then
			Tracker.run.processedCombats = {}
		end
	end)

	HR:RegisterEvent("PLAYER_ENTERING_WORLD", function()
		Tracker:OnZoneChanged()
	end)
	HR:RegisterEvent("ZONE_CHANGED_NEW_AREA", function()
		Tracker:OnZoneChanged()
	end)
	HR:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED", function()
		Tracker:OnCombatLogEvent()
	end)
	HR:RegisterEvent("GROUP_LEFT", function()
		Tracker:OnGroupLeft()
	end)
	HR:RegisterEvent("GROUP_JOINED", function()
		Tracker:OnGroupJoined()
	end)
	HR:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player", function(_, _, _, spellID)
		Tracker:OnSpellcastSucceeded(spellID)
	end)
end

function Tracker:Status()
	local run = self.run
	if not run then
		return "No active run."
	end
	local mine = run.healers[run.myName]
	if not mine then
		-- no own healing folded in yet: either nothing healed, or the
		-- name Details reports differs from ours (realm suffix)
		return string.format(
			"%s — no own healing recorded yet (tracking as \"%s\"), combat %.0fs, deaths %d",
			run.instanceName or "?", run.myName or "?", run.combatTime, run.deaths or 0)
	end
	if self.finalizeTimer then
		HR:Print("Grading is pending — the popup follows shortly.")
	elseif not _G.RDTConfig then
		HR:Print("Grading happens when you leave the instance.")
	end
	return string.format(
		"%s (%s) — combat %.0fs, deaths %d, dispels %d, bosses %d, my healing %s, mana %d, ilvl %d",
		run.instanceName or "?", run.difficulty or "?", run.combatTime, run.deaths,
		run.dispels or 0, run.bossKills, HR.History.FormatNumber(mine.total),
		run.manaSpent, run.ilvl or 0)
end
