-- HealRank -- result popup: the big gamified grade reveal (spec 7).
-- Uses the delivered art: popup_frame as backdrop, one rank plate per grade.
-- Anchor offsets are derived from the 512px frame art (inner plate window
-- and the ruled list area in its lower third).
local _, HR = ...
local Popup = {}
HR.Popup = Popup

local FRAME_SIZE = 420
local RANK_SIZE = 155
local METRIC_LINES = 6
local LEVELUP_SOUNDKIT_ID = 888

local frame

local function createFrame()
	frame = CreateFrame("Frame", "HealRankPopup", UIParent)
	frame:SetSize(FRAME_SIZE, FRAME_SIZE)
	frame:SetPoint("CENTER", 0, 60)
	frame:SetFrameStrata("DIALOG")
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
	frame:SetClampedToScreen(true)
	frame:Hide()
	table.insert(UISpecialFrames, "HealRankPopup") -- ESC closes it

	local bg = frame:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetTexture(HR.Data.POPUP_FRAME_TEXTURE)

	frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	frame.title:SetPoint("TOP", 0, -30)
	frame.title:SetText("HealRank")

	-- rank plate sits in the frame art's inner window
	frame.rank = frame:CreateTexture(nil, "ARTWORK")
	frame.rank:SetSize(RANK_SIZE, RANK_SIZE)
	frame.rank:SetPoint("TOP", 0, -98)

	frame.best = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	frame.best:SetPoint("TOP", frame.rank, "BOTTOM", 0, -2)
	frame.best:SetTextColor(1, 0.82, 0.2)
	frame.best:SetText("New personal best!")

	frame.score = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
	frame.score:SetPoint("TOP", 0, -262)

	-- metric rows on the ruled lines of the lower third
	frame.metricLeft = {}
	frame.metricRight = {}
	for i = 1, METRIC_LINES do
		local y = -292 - (i - 1) * 17
		local left = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		left:SetPoint("TOPLEFT", 76, y)
		left:SetJustifyH("LEFT")
		local right = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		right:SetPoint("TOPRIGHT", -76, y)
		right:SetJustifyH("RIGHT")
		frame.metricLeft[i] = left
		frame.metricRight[i] = right
	end

	local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -14, -14)

	frame.brag = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	frame.brag:SetSize(110, 22)
	frame.brag:SetPoint("BOTTOM", 0, 14)
	frame.brag:SetText("Post to chat")
	frame.brag:SetScript("OnClick", function()
		HR.History.Brag()
	end)
end

--------------------------------------------------------------------------
-- Public
--------------------------------------------------------------------------

function Popup.Show(entry)
	if not frame then createFrame() end

	local grade = HR.Data.GradeForScore(entry.score)
	local r, g, b = grade.color[1], grade.color[2], grade.color[3]

	frame.title:SetText(entry.instance or "HealRank")
	frame.rank:SetTexture(grade.texture)
	frame.score:SetText(string.format("Score  %d / 100", entry.score))
	frame.score:SetTextColor(r, g, b)
	frame.best:SetShown(entry.isPersonalBest == true)

	local line = 0
	for _, metric in ipairs(entry.metrics or {}) do
		line = line + 1
		if line > METRIC_LINES then break end
		frame.metricLeft[line]:SetText(string.format("%s  (%d%%)", metric.label, metric.weight))
		frame.metricRight[line]:SetText(string.format("%s — %d", metric.detail or "", metric.score))
	end
	if entry.bonus and entry.bonus ~= 0 and line < METRIC_LINES then
		line = line + 1
		frame.metricLeft[line]:SetText("Healer comparison")
		frame.metricRight[line]:SetText(string.format("%+d", entry.bonus))
	end
	for i = line + 1, METRIC_LINES do
		frame.metricLeft[i]:SetText("")
		frame.metricRight[i]:SetText("")
	end

	frame.brag:SetShown(HR.db.options.bragEnabled == true)
	frame:Show()

	if grade.key == "S" and HR.db.options.playSound then
		pcall(PlaySound, LEVELUP_SOUNDKIT_ID)
	end
end

function Popup.ShowLast()
	local entry = HR.History.GetLast()
	if not entry then
		HR:Print("No graded runs yet.")
		return
	end
	Popup.Show(entry)
end

function Popup.Hide()
	if frame then frame:Hide() end
end
