-- HealRank -- options (AceConfig)
-- Same pattern as the author's other addons: an AceConfig table mounted
-- under Interface > AddOns, opened via /healrank options.
local _, HR = ...
local Options = {}
HR.Options = Options

local WEIGHT_ORDER = { "healShare", "deaths", "overheal", "mana", "uptime" }

local function opts()
	return HR.db.options
end

local function weightOption(key, order)
	return {
		type = "range", name = HR.Data.METRIC_LABELS[key], order = order,
		desc = "Weight of this metric in the total score. Weights do not have to add up to 100 — they are normalized.",
		min = 0, max = 50, step = 1, width = "full",
		get = function() return opts().weights[key] end,
		set = function(_, v) opts().weights[key] = v end,
	}
end

local function BuildOptionsTable()
	local weightArgs = {
		head = { type = "header", name = "Metric weights", order = 0 },
		note = {
			type = "description", order = 1,
			name = "How much each metric counts. Metrics that cannot be measured for your class (e.g. HoT uptime on a Paladin) are skipped and the rest is re-weighted.\n",
		},
	}
	for i, key in ipairs(WEIGHT_ORDER) do
		weightArgs[key] = weightOption(key, i + 1)
	end

	return {
		type = "group",
		childGroups = "tree",
		args = {
			general = {
				type = "group", name = "General", order = 1,
				args = {
					head = { type = "header", name = "General", order = 0 },
					autoShow = {
						type = "toggle", name = "Show result popup automatically", order = 1, width = "full",
						desc = "Shows the grade popup when a run is finalized. When off, a chat line appears instead (/healrank show opens the popup).",
						get = function() return opts().autoShowPopup end,
						set = function(_, v) opts().autoShowPopup = v end,
					},
					sound = {
						type = "toggle", name = "Play fanfare on an S rank", order = 2, width = "full",
						desc = "Plays a level-up fanfare when you score an S.",
						get = function() return opts().playSound end,
						set = function(_, v) opts().playSound = v end,
					},
					grace = {
						type = "range", name = "Finalize after leaving (seconds)", order = 3, width = "full",
						desc = "How long you can stay outside the instance (corpse runs, quick repairs) before the run is closed and graded.",
						min = 30, max = 600, step = 10,
						get = function() return opts().graceSeconds end,
						set = function(_, v) opts().graceSeconds = v end,
					},
					minCombat = {
						type = "range", name = "Minimum combat time (seconds)", order = 4, width = "full",
						desc = "Runs with less total combat time than this are not graded.",
						min = 0, max = 900, step = 30,
						get = function() return opts().minCombatTime end,
						set = function(_, v) opts().minCombatTime = v end,
					},
				},
			},
			weights = {
				type = "group", name = "Score weights", order = 2,
				args = weightArgs,
			},
			brag = {
				type = "group", name = "Chat brag", order = 3,
				args = {
					head = { type = "header", name = "Chat brag", order = 0 },
					note = {
						type = "description", order = 1,
						name = "Posts your average rank and deaths per run to the group — only ever manually, via /healrank brag or the popup button.\n",
					},
					enabled = {
						type = "toggle", name = "Enable the brag button", order = 2, width = "full",
						desc = "Shows the 'Post to chat' button on the result popup. The /healrank brag command works regardless.",
						get = function() return opts().bragEnabled end,
						set = function(_, v) opts().bragEnabled = v end,
					},
					channel = {
						type = "select", name = "Channel", order = 3,
						desc = "Where the brag line is posted. Auto picks raid when you are in a raid, party otherwise.",
						values = { AUTO = "Auto", PARTY = "Party", RAID = "Raid" },
						sorting = { "AUTO", "PARTY", "RAID" },
						get = function() return opts().bragChannel end,
						set = function(_, v) opts().bragChannel = v end,
					},
				},
			},
		},
	}
end

-- registration ------------------------------------------------------------------

local registered = false
local blizPanel

function Options.Create()
	if registered then
		return
	end
	local AceConfig = LibStub and LibStub("AceConfig-3.0", true)
	local AceConfigDialog = LibStub and LibStub("AceConfigDialog-3.0", true)
	if not (AceConfig and AceConfigDialog) then
		return
	end
	registered = true
	AceConfig:RegisterOptionsTable("HealRank", BuildOptionsTable())
	blizPanel = AceConfigDialog:AddToBlizOptions("HealRank", "HealRank")
end

function Options.Toggle()
	Options.Create()
	if blizPanel and InterfaceOptionsFrame_OpenToCategory then
		-- classic quirk: the first call may not navigate on a cold frame
		InterfaceOptionsFrame_OpenToCategory(blizPanel)
		InterfaceOptionsFrame_OpenToCategory(blizPanel)
	elseif Settings and Settings.OpenToCategory and blizPanel then
		Settings.OpenToCategory(blizPanel.name or "HealRank")
	end
end
