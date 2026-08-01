-- HealRank -- the highscore window: one row per instance, one toggle.
--   Best overall:  the best score anyone reached there (holder shown)
--   Personal best: your own best, runs and deaths per run
-- Scores are always per instance AND difficulty — see History.InstanceKey.
local _, HR = ...
local Leaderboard = {}
HR.Leaderboard = Leaderboard

local MAX_ROWS = 16
local ROW_HEIGHT = 18
local WIDTH = 520
local HEADER_Y = -76
local FIRST_ROW_Y = -94

-- column x offsets (left edge; the right three are right-aligned)
local COL_1 = 16
local COL_2 = 250
local COL_3 = 370
local COL_4 = 452

local VIEW_ALL, VIEW_MINE = "all", "mine"

local frame
local activeView = VIEW_ALL

local function gradeColorCode(score)
	local color = HR.Data.GradeForScore(score).color
	return string.format("|cff%02x%02x%02x", color[1] * 255, color[2] * 255, color[3] * 255)
end

local function classColorCode(classToken)
	local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[classToken]
	if c then
		return string.format("|cff%02x%02x%02x", c.r * 255, c.g * 255, c.b * 255)
	end
	return "|cffffffff"
end

local function gradeText(score)
	return string.format("%s%s (%d)|r", gradeColorCode(score),
		HR.Data.GradeForScore(score).key, score)
end

--------------------------------------------------------------------------
-- Data
--------------------------------------------------------------------------

-- one row per instance: the best score anyone reached and who holds it
local function collectOverall()
	local byKey, rows = {}, {}
	local function consider(key, label, score, holder, class)
		local row = byKey[key]
		if not row then
			row = { key = key, label = label, best = score, holder = holder, class = class }
			byKey[key] = row
			rows[#rows + 1] = row
		elseif score > row.best
			or (score == row.best and holder < row.holder) then -- stable on ties
			row.best, row.holder, row.class = score, holder, class
		end
	end

	for _, stats in ipairs(HR.History.GetInstanceStats()) do
		consider(stats.key, stats.label, stats.best, HR.playerName, HR.playerClass)
	end
	for name, record in pairs(HR.db.leaderboard) do
		for key, instance in pairs(record.instances or {}) do
			consider(key, instance.label, instance.best, name, record.class)
		end
	end

	table.sort(rows, function(a, b)
		if a.best ~= b.best then return a.best > b.best end
		return a.label < b.label
	end)
	return rows
end

-- one row per instance you have run yourself
local function collectPersonal()
	local rows = HR.History.GetInstanceStats()
	table.sort(rows, function(a, b)
		if a.best ~= b.best then return a.best > b.best end
		return a.label < b.label
	end)
	return rows
end

--------------------------------------------------------------------------
-- Frame
--------------------------------------------------------------------------

local function createFrame()
	local template = BackdropTemplateMixin and "BackdropTemplate" or nil
	frame = CreateFrame("Frame", "HealRankLeaderboard", UIParent, template)
	frame:SetSize(WIDTH, 150 + MAX_ROWS * ROW_HEIGHT)
	frame:SetPoint("CENTER")
	frame:SetFrameStrata("DIALOG")
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
	frame:SetClampedToScreen(true)
	frame:Hide()
	table.insert(UISpecialFrames, "HealRankLeaderboard")

	-- colors picked from the popup art: dark navy panel, gold accents
	if frame.SetBackdrop then
		frame:SetBackdrop({
			bgFile = "Interface\\Buttons\\WHITE8x8",
			edgeFile = "Interface\\Buttons\\WHITE8x8",
			edgeSize = 1,
		})
		frame:SetBackdropColor(0.07, 0.09, 0.13, 0.96)
		frame:SetBackdropBorderColor(0.72, 0.58, 0.20, 0.9)
	end

	frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	frame.title:SetPoint("TOP", 0, -14)
	frame.title:SetText("HealRank — Highscores")

	local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -4, -4)

	-- view toggle: the active one is the disabled (pressed-looking) button
	local function makeToggle(text, view, x)
		local button = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
		button:SetSize(130, 22)
		button:SetPoint("TOPLEFT", x, -42)
		button:SetText(text)
		button:SetScript("OnClick", function()
			activeView = view
			Leaderboard.Refresh()
		end)
		return button
	end
	frame.toggleAll = makeToggle("Best overall", VIEW_ALL, 16)
	frame.toggleMine = makeToggle("Personal best", VIEW_MINE, 150)

	local function cell(x, y, justify, fontObject)
		local fs = frame:CreateFontString(nil, "OVERLAY", fontObject)
		if justify == "RIGHT" then
			fs:SetPoint("TOPRIGHT", -(WIDTH - x), y)
			fs:SetJustifyH("RIGHT")
		else
			fs:SetPoint("TOPLEFT", x, y)
			fs:SetJustifyH("LEFT")
		end
		return fs
	end

	-- headers are relabelled per view; both use the same four columns
	frame.headers = {
		cell(COL_1, HEADER_Y, "LEFT", "GameFontNormalSmall"),
		cell(COL_2 + 60, HEADER_Y, "RIGHT", "GameFontNormalSmall"),
		cell(COL_3 + 60, HEADER_Y, "RIGHT", "GameFontNormalSmall"),
		cell(COL_4 + 60, HEADER_Y, "RIGHT", "GameFontNormalSmall"),
	}

	frame.rows = {}
	for i = 1, MAX_ROWS do
		local y = FIRST_ROW_Y - (i - 1) * ROW_HEIGHT
		frame.rows[i] = {
			cell(COL_1, y, "LEFT", "GameFontHighlightSmall"),
			cell(COL_2 + 60, y, "RIGHT", "GameFontHighlightSmall"),
			cell(COL_3 + 60, y, "RIGHT", "GameFontHighlightSmall"),
			cell(COL_4 + 60, y, "RIGHT", "GameFontHighlightSmall"),
		}
	end

	frame.empty = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	frame.empty:SetPoint("TOP", 0, FIRST_ROW_Y - 20)

	frame.more = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	frame.more:SetPoint("BOTTOM", 0, 40)

	frame.refresh = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	frame.refresh:SetSize(90, 22)
	frame.refresh:SetPoint("BOTTOM", 0, 12)
	frame.refresh:SetText("Refresh")
	frame.refresh:SetScript("OnClick", function()
		HR.Comm.RequestSummaries()
	end)
end

--------------------------------------------------------------------------
-- Rendering
--------------------------------------------------------------------------

local function setRow(index, a, b, c, d)
	local row = frame.rows[index]
	row[1]:SetText(a or "")
	row[2]:SetText(b or "")
	row[3]:SetText(c or "")
	row[4]:SetText(d or "")
end

local function setHeaders(a, b, c, d)
	frame.headers[1]:SetText(a)
	frame.headers[2]:SetText(b)
	frame.headers[3]:SetText(c)
	frame.headers[4]:SetText(d)
end

-- never silently truncate: say how many instances are not on screen
local function setOverflowNote(total)
	if total > MAX_ROWS then
		frame.more:SetText(string.format("... and %d more instance%s",
			total - MAX_ROWS, (total - MAX_ROWS) == 1 and "" or "s"))
	else
		frame.more:SetText("")
	end
end

local function renderOverall()
	setHeaders("Instance", "Best", "Held by", "")
	local rows = collectOverall()
	frame.empty:SetText("No scores yet — finish a run, or wait for guild members' scores.")
	frame.empty:SetShown(#rows == 0)
	setOverflowNote(#rows)

	for i = 1, MAX_ROWS do
		local e = rows[i]
		if e then
			local isMe = (e.holder == HR.playerName)
			setRow(i,
				e.label,
				gradeText(e.best),
				string.format("%s%s|r", classColorCode(e.class), e.holder)
					.. (isMe and " |cffffd200(you)|r" or ""),
				"")
		else
			setRow(i)
		end
	end
end

local function renderPersonal()
	setHeaders("Instance", "My best", "Runs", "Deaths/run")
	local rows = collectPersonal()
	frame.empty:SetText("You have no graded runs yet.")
	frame.empty:SetShown(#rows == 0)
	setOverflowNote(#rows)

	for i = 1, MAX_ROWS do
		local e = rows[i]
		if e then
			setRow(i,
				e.label,
				gradeText(e.best),
				tostring(e.runs),
				string.format("%.1f", e.avgDeaths))
		else
			setRow(i)
		end
	end
end

function Leaderboard.Refresh()
	if not frame then return end
	if activeView == VIEW_MINE then
		frame.toggleAll:Enable()
		frame.toggleMine:Disable()
		renderPersonal()
	else
		frame.toggleAll:Disable()
		frame.toggleMine:Enable()
		renderOverall()
	end
end

--------------------------------------------------------------------------
-- Public
--------------------------------------------------------------------------

local function show(view)
	if not frame then createFrame() end
	if frame:IsShown() and activeView == view then
		frame:Hide()
		return
	end
	activeView = view
	Leaderboard.Refresh()
	frame:Show()
	HR.Comm.RequestSummaries() -- answers re-render as they come in
end

function Leaderboard.Toggle()
	show(activeView)
end

function Leaderboard.ShowPersonal()
	show(VIEW_MINE)
end

function Leaderboard.RefreshIfShown()
	if frame and frame:IsShown() then
		Leaderboard.Refresh()
	end
end
