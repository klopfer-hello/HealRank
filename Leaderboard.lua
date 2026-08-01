-- HealRank -- leaderboard (spec 9): all known HealRank users (guild and
-- group) with their average and latest grade, sorted by average score.
-- Data arrives via Comm; opening the board asks peers for fresh summaries.
local _, HR = ...
local Leaderboard = {}
HR.Leaderboard = Leaderboard

local MAX_ROWS = 14
local ROW_HEIGHT = 18
local WIDTH = 520

-- column x offsets (left edge, except score columns which right-align)
local COL_NAME = 16
local COL_LAST = 190
local COL_AVG = 280
local COL_DEATHS = 360
local COL_RUNS = 440

local frame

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

-- own live entry so the board never lags behind the own history
local function ownEntry()
	local stats = HR.History.GetStats()
	local last = HR.History.GetLast()
	if not stats or not last then return nil end
	return {
		name = HR.playerName,
		class = HR.playerClass,
		lastScore = last.score,
		lastGrade = last.grade,
		avgScore = stats.avgScore,
		avgDeaths = stats.avgDeaths,
		runs = stats.count,
	}
end

local function collectEntries()
	local entries = {}
	for name, e in pairs(HR.db.leaderboard) do
		if name ~= HR.playerName then
			entries[#entries + 1] = {
				name = name, class = e.class,
				lastScore = e.lastScore, lastGrade = e.lastGrade,
				avgScore = e.avgScore, avgDeaths = e.avgDeaths, runs = e.runs,
			}
		end
	end
	local mine = ownEntry()
	if mine then entries[#entries + 1] = mine end
	table.sort(entries, function(a, b)
		if a.avgScore ~= b.avgScore then return a.avgScore > b.avgScore end
		return a.name < b.name -- stable order for equal scores
	end)
	return entries
end

--------------------------------------------------------------------------
-- Frame
--------------------------------------------------------------------------

local function createFrame()
	local template = BackdropTemplateMixin and "BackdropTemplate" or nil
	frame = CreateFrame("Frame", "HealRankLeaderboard", UIParent, template)
	frame:SetSize(WIDTH, 120 + MAX_ROWS * ROW_HEIGHT)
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
	frame.title:SetText("HealRank — Leaderboard")

	local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -4, -4)

	-- column headers
	local function header(text, x, justify)
		local fs = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		if justify == "RIGHT" then
			fs:SetPoint("TOPRIGHT", -(WIDTH - x), -44)
			fs:SetJustifyH("RIGHT")
		else
			fs:SetPoint("TOPLEFT", x, -44)
			fs:SetJustifyH("LEFT")
		end
		fs:SetText(text)
		return fs
	end
	header("Healer", COL_NAME)
	header("Last", COL_LAST + 50, "RIGHT")
	header("Average", COL_AVG + 60, "RIGHT")
	header("Deaths/run", COL_DEATHS + 60, "RIGHT")
	header("Runs", COL_RUNS + 50, "RIGHT")

	frame.rows = {}
	for i = 1, MAX_ROWS do
		local y = -62 - (i - 1) * ROW_HEIGHT
		local row = {}
		local function cell(x, justify)
			local fs = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			if justify == "RIGHT" then
				fs:SetPoint("TOPRIGHT", -(WIDTH - x), y)
				fs:SetJustifyH("RIGHT")
			else
				fs:SetPoint("TOPLEFT", x, y)
				fs:SetJustifyH("LEFT")
			end
			return fs
		end
		row.name = cell(COL_NAME)
		row.last = cell(COL_LAST + 50, "RIGHT")
		row.avg = cell(COL_AVG + 60, "RIGHT")
		row.deaths = cell(COL_DEATHS + 60, "RIGHT")
		row.runs = cell(COL_RUNS + 50, "RIGHT")
		frame.rows[i] = row
	end

	frame.empty = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	frame.empty:SetPoint("TOP", 0, -100)
	frame.empty:SetText("No results yet. Finish a run, or wait for guild members' summaries to arrive.")

	local refresh = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	refresh:SetSize(90, 22)
	refresh:SetPoint("BOTTOM", 0, 12)
	refresh:SetText("Refresh")
	refresh:SetScript("OnClick", function()
		HR.Comm.RequestSummaries()
	end)
end

local function render()
	local entries = collectEntries()
	frame.empty:SetShown(#entries == 0)

	for i = 1, MAX_ROWS do
		local row = frame.rows[i]
		local e = entries[i]
		if e then
			local marker = (e.name == HR.playerName) and " (you)" or ""
			row.name:SetText(string.format("%d. %s%s%s|r",
				i, classColorCode(e.class), e.name, marker))
			row.last:SetText(string.format("%s%s (%d)|r",
				gradeColorCode(e.lastScore), e.lastGrade or "?", e.lastScore or 0))
			row.avg:SetText(string.format("%s%s (%.1f)|r",
				gradeColorCode(e.avgScore), HR.Data.GradeForScore(e.avgScore).key, e.avgScore))
			row.deaths:SetText(string.format("%.1f", e.avgDeaths or 0))
			row.runs:SetText(tostring(e.runs or 0))
		else
			row.name:SetText("")
			row.last:SetText("")
			row.avg:SetText("")
			row.deaths:SetText("")
			row.runs:SetText("")
		end
	end
end

--------------------------------------------------------------------------
-- Public
--------------------------------------------------------------------------

function Leaderboard.Toggle()
	if not frame then createFrame() end
	if frame:IsShown() then
		frame:Hide()
		return
	end
	render()
	frame:Show()
	HR.Comm.RequestSummaries() -- answers re-render as they come in
end

function Leaderboard.RefreshIfShown()
	if frame and frame:IsShown() then
		render()
	end
end
