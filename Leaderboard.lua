-- HealRank -- leaderboard (spec 9): a highscore table per instance and
-- difficulty. Pick an instance at the top; the rows are every known
-- HealRank user's best score there, own entry computed live from the
-- local history, everyone else's received via Comm.
local _, HR = ...
local Leaderboard = {}
HR.Leaderboard = Leaderboard

local MAX_ROWS = 14
local ROW_HEIGHT = 18
local WIDTH = 520
local HEADER_Y = -78
local FIRST_ROW_Y = -96

-- column x offsets (left edge; score columns are right-aligned)
local COL_NAME = 16
local COL_BEST = 250
local COL_RUNS = 360
local COL_DEATHS = 450

local frame
local selectedKey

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

--------------------------------------------------------------------------
-- Data
--------------------------------------------------------------------------

-- every instance anyone has a score for, own history first
local function collectInstances()
	local labels, order = {}, {}
	local function add(key, label)
		if not labels[key] then
			labels[key] = label
			order[#order + 1] = { key = key, label = label }
		end
	end
	for _, stats in ipairs(HR.History.GetInstanceStats()) do
		add(stats.key, stats.label)
	end
	for _, record in pairs(HR.db.leaderboard) do
		for key, instance in pairs(record.instances or {}) do
			add(key, instance.label)
		end
	end
	table.sort(order, function(a, b) return a.label < b.label end)
	return order
end

local function collectRows(key)
	local rows = {}
	local mine = key and HR.History.GetStatsForKey(key)
	if mine then
		rows[#rows + 1] = {
			name = HR.playerName, class = HR.playerClass,
			best = mine.best, runs = mine.runs, avgDeaths = mine.avgDeaths,
			isMe = true,
		}
	end
	for name, record in pairs(HR.db.leaderboard) do
		local instance = record.instances and record.instances[key]
		if instance and name ~= HR.playerName then
			rows[#rows + 1] = {
				name = name, class = record.class,
				best = instance.best, runs = instance.runs,
				avgDeaths = instance.avgDeaths,
			}
		end
	end
	table.sort(rows, function(a, b)
		if a.best ~= b.best then return a.best > b.best end
		return a.name < b.name -- stable order for equal scores
	end)
	return rows
end

-- default view: the instance played most recently
local function defaultKey()
	local last = HR.History.GetLast()
	if last then
		return HR.History.InstanceKey(last)
	end
	local instances = collectInstances()
	return instances[1] and instances[1].key
end

--------------------------------------------------------------------------
-- Frame
--------------------------------------------------------------------------

local function labelForKey(key)
	for _, instance in ipairs(collectInstances()) do
		if instance.key == key then return instance.label end
	end
	return "No instance"
end

local function initDropDown(dropDown)
	UIDropDownMenu_Initialize(dropDown, function()
		for _, instance in ipairs(collectInstances()) do
			local info = UIDropDownMenu_CreateInfo()
			info.text = instance.label
			info.checked = (instance.key == selectedKey)
			info.func = function()
				selectedKey = instance.key
				UIDropDownMenu_SetText(dropDown, instance.label)
				Leaderboard.Refresh()
			end
			UIDropDownMenu_AddButton(info)
		end
	end)
end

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

	frame.dropDown = CreateFrame("Frame", "HealRankLeaderboardDropDown", frame,
		"UIDropDownMenuTemplate")
	frame.dropDown:SetPoint("TOPLEFT", -6, -38)
	UIDropDownMenu_SetWidth(frame.dropDown, 240)
	initDropDown(frame.dropDown)

	local function header(text, x, justify)
		local fs = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		if justify == "RIGHT" then
			fs:SetPoint("TOPRIGHT", -(WIDTH - x), HEADER_Y)
			fs:SetJustifyH("RIGHT")
		else
			fs:SetPoint("TOPLEFT", x, HEADER_Y)
			fs:SetJustifyH("LEFT")
		end
		fs:SetText(text)
		return fs
	end
	header("Healer", COL_NAME)
	header("Best", COL_BEST + 60, "RIGHT")
	header("Runs", COL_RUNS + 50, "RIGHT")
	header("Deaths/run", COL_DEATHS + 60, "RIGHT")

	frame.rows = {}
	for i = 1, MAX_ROWS do
		local y = FIRST_ROW_Y - (i - 1) * ROW_HEIGHT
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
		row.best = cell(COL_BEST + 60, "RIGHT")
		row.runs = cell(COL_RUNS + 50, "RIGHT")
		row.deaths = cell(COL_DEATHS + 60, "RIGHT")
		frame.rows[i] = row
	end

	frame.empty = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	frame.empty:SetPoint("TOP", 0, FIRST_ROW_Y - 20)
	frame.empty:SetText("No scores for this instance yet.")

	local refresh = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	refresh:SetSize(90, 22)
	refresh:SetPoint("BOTTOM", 0, 12)
	refresh:SetText("Refresh")
	refresh:SetScript("OnClick", function()
		HR.Comm.RequestSummaries()
	end)
end

function Leaderboard.Refresh()
	if not frame then return end
	local rows = collectRows(selectedKey)
	frame.empty:SetShown(#rows == 0)

	for i = 1, MAX_ROWS do
		local row = frame.rows[i]
		local e = rows[i]
		if e then
			local marker = e.isMe and " (you)" or ""
			row.name:SetText(string.format("%d. %s%s%s|r",
				i, classColorCode(e.class), e.name, marker))
			row.best:SetText(string.format("%s%s (%d)|r",
				gradeColorCode(e.best), HR.Data.GradeForScore(e.best).key, e.best))
			row.runs:SetText(tostring(e.runs or 0))
			row.deaths:SetText(string.format("%.1f", e.avgDeaths or 0))
		else
			row.name:SetText("")
			row.best:SetText("")
			row.runs:SetText("")
			row.deaths:SetText("")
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
	-- keep the previous pick as long as it still exists; it may be an
	-- instance only other players have scores for
	local known = false
	for _, instance in ipairs(collectInstances()) do
		if instance.key == selectedKey then known = true break end
	end
	if not known then
		selectedKey = defaultKey()
	end
	UIDropDownMenu_SetText(frame.dropDown, labelForKey(selectedKey))
	Leaderboard.Refresh()
	frame:Show()
	HR.Comm.RequestSummaries() -- answers re-render as they come in
end

function Leaderboard.RefreshIfShown()
	if frame and frame:IsShown() then
		Leaderboard.Refresh()
	end
end
