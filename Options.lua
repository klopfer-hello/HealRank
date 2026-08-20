-- HealRank -- options (AceConfig)
-- Same pattern as the author's other addons: an AceConfig table mounted
-- under Interface > AddOns, opened via /healrank options.
--
-- Deliberately NOT configurable: the metric weights. Scores are shared to
-- the leaderboard, so the formula is fixed for everyone (Data.WEIGHTS).
local _, HR = ...
local Options = {}
HR.Options = Options

local function opts()
	return HR.db.options
end

local function BuildOptionsTable()
	return {
		type = "group",
		childGroups = "tree",
		args = {
			general = {
				type = "group", name = "General", order = 1,
				args = {
					head = { type = "header", name = "General", order = 0 },
					minimap = {
						type = "toggle", name = "Show minimap button", order = 1, width = "full",
						desc = "Shows or hides the round HealRank button on the minimap edge.",
						get = function() return not opts().minimap.hide end,
						set = function(_, v)
							opts().minimap.hide = not v
							HR.MinimapButton.UpdateShown()
						end,
					},
					autoShow = {
						type = "toggle", name = "Show result popup automatically", order = 2, width = "full",
						desc = "Shows the grade popup when a run is finalized. When off, a chat line appears instead (/healrank show opens the popup).",
						get = function() return opts().autoShowPopup end,
						set = function(_, v) opts().autoShowPopup = v end,
					},
					sound = {
						type = "toggle", name = "Play fanfare on an S rank", order = 3, width = "full",
						desc = "Plays a level-up fanfare when you score an S.",
						get = function() return opts().playSound end,
						set = function(_, v) opts().playSound = v end,
					},
					grace = {
						type = "range", name = "Finalize after leaving (seconds)", order = 4, width = "full",
						desc = "How long you can stay outside the instance (corpse runs, quick repairs) before the run is closed and graded.",
						min = 30, max = 600, step = 10,
						get = function() return opts().graceSeconds end,
						set = function(_, v) opts().graceSeconds = v end,
					},
					minCombat = {
						type = "range", name = "Minimum combat time (seconds)", order = 5, width = "full",
						desc = "Runs with less total combat time than this are not graded.",
						min = 0, max = 900, step = 30,
						get = function() return opts().minCombatTime end,
						set = function(_, v) opts().minCombatTime = v end,
					},
				},
			},
			leaderboard = {
				type = "group", name = "Highscores", order = 2,
				args = {
					head = { type = "header", name = "Highscores", order = 0 },
					note = {
						type = "description", order = 1,
						name = "Highscores are ranked per instance and difficulty, and exchanged addon-to-addon with other HealRank users in your guild and group — nothing is posted to visible chat. The score formula is identical for everyone so entries stay comparable.\n",
					},
					share = {
						type = "toggle", name = "Share my results", order = 2, width = "full",
						desc = "Sends your best score per instance to other HealRank users after each graded run and answers their leaderboard refreshes. When off you can still see others.",
						get = function() return opts().shareResults ~= false end,
						set = function(_, v) opts().shareResults = v end,
					},
				},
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
	if not blizPanel then return end
	-- 2.5.6 replaced the legacy Interface Options frame with the Settings
	-- panel, so InterfaceOptionsFrame_OpenToCategory no longer navigates
	-- anywhere (it can survive as a dead stub). Settings comes first now;
	-- AceConfigDialog:AddToBlizOptions already registers us there and
	-- blizPanel.name holds the category ID it returned.
	if Settings and Settings.OpenToCategory then
		Settings.OpenToCategory(blizPanel.name or "HealRank")
	elseif InterfaceOptionsFrame_OpenToCategory then
		-- classic quirk: the first call may not navigate on a cold frame
		InterfaceOptionsFrame_OpenToCategory(blizPanel)
		InterfaceOptionsFrame_OpenToCategory(blizPanel)
	end
end
