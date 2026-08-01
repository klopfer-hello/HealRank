-- HealRank -- slash commands
local _, HR = ...

local function fakeTestEntry()
	return {
		instance = "Karazhan (test)",
		score = 96,
		grade = HR.Data.GradeForScore(96).key,
		bonus = 5,
		dispels = 8,
		dispelBonus = 4,
		isPersonalBest = true,
		metrics = {
			{ key = "healShare", label = HR.Data.METRIC_LABELS.healShare, score = 98, weight = 30, detail = "41% of heals, 612 HPS" },
			{ key = "deaths", label = HR.Data.METRIC_LABELS.deaths, score = 94, weight = 25, detail = "1 death" },
			{ key = "overheal", label = HR.Data.METRIC_LABELS.overheal, score = 100, weight = 20, detail = "18% overheal" },
			{ key = "mana", label = HR.Data.METRIC_LABELS.mana, score = 91, weight = 15, detail = "3.4 healing per mana" },
			{ key = "uptime", label = HR.Data.METRIC_LABELS.uptime, score = 97, weight = 10, detail = "74% uptime" },
		},
	}
end

local COMMANDS = {
	show = function()
		HR.Popup.ShowLast()
	end,
	history = function()
		HR.Leaderboard.ShowPersonal()
	end,
	log = function()
		HR.History.PrintRecent(10)
	end,
	brag = function()
		HR.History.Brag()
	end,
	options = function()
		HR.Options.Toggle()
	end,
	config = function()
		HR.Options.Toggle()
	end,
	board = function()
		HR.Leaderboard.Toggle()
	end,
	leaderboard = function()
		HR.Leaderboard.Toggle()
	end,
	status = function()
		HR:Print(HR.Tracker:Status())
	end,
	undo = function()
		local removed = HR.History.RemoveLast()
		if removed then
			HR:Print("Removed the last run: %s, %d / 100.",
				HR.History.InstanceLabel(removed), removed.score)
		else
			HR:Print("No graded runs to remove.")
		end
	end,
	reset = function()
		HR.Widgets.ResetPositions()
		HR:Print("Window positions reset.")
	end,
	test = function()
		-- preview the popup with sample data (no history entry is written)
		HR.Popup.Show(fakeTestEntry())
	end,
}

local function printHelp()
	HR:Print("v%s — commands:", HR.VERSION)
	local lines = {
		"/healrank show — show the last result popup",
		"/healrank board — open the highscore window",
		"/healrank history — the window on your personal bests",
		"/healrank log — list the last 10 graded runs in chat",
		"/healrank status — info about the current run",
		"/healrank brag — post your average rank to the group chat",
		"/healrank options — open the options",
		"/healrank undo — delete the last graded run",
		"/healrank reset — move the windows back to their default spot",
		"/healrank test — preview the popup with sample data",
	}
	for _, line in ipairs(lines) do
		DEFAULT_CHAT_FRAME:AddMessage("  " .. line)
	end
end

SLASH_HEALRANK1 = "/healrank"
SlashCmdList["HEALRANK"] = function(input)
	if not HR.db then return end
	local command = string.lower(string.match(input or "", "^%s*(%S*)") or "")
	local handler = COMMANDS[command]
	if handler then
		handler()
	else
		printHelp()
	end
end
