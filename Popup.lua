-- HealRank -- result popup: the big gamified grade reveal (spec 7).
--
-- All anchor offsets are derived from measured pixel positions in the
-- 512px frame art (see CLAUDE.md): the art is cropped to its border
-- (10..501), so with FRAME_SIZE=420 an art row maps to frame y via
-- (artY - ART_CROP_PX) * FRAME_SIZE / ART_VISIBLE_PX. Key art rows:
-- title bar 22..74, plate window 104..335, divider 356, ruled lines
-- 396/432/468, bottom accent 489.
local _, HR = ...
local Popup = {}
HR.Popup = Popup

local FRAME_SIZE = 420

-- crop the "print sheet" registration marks out of the textures
local FRAME_CROP = 10.5 / 512          -- frame art: border starts at px 10
local PLATE_CROP_MIN = 22 / 256        -- rank plates: plate spans 22..233
local PLATE_CROP_MAX = 234 / 256

local TITLE_Y = -24                    -- centered in the 22..74 title bar
local BEST_Y = -58                     -- gap between gold line (74) and window (104)
local PLATE_Y = -86                    -- window 104..335 -> 80..278; 185px plate centered
local PLATE_SIZE = 185
local SCORE_Y = -279                   -- between window bottom (278) and divider (296)
local METRIC_X = 80                    -- inset of the metric columns
local METRIC_ROWS_Y = { -332, -346, -364, -378, -394, -408 } -- 2 rows per ruled gap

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
	bg:SetTexCoord(FRAME_CROP, 1 - FRAME_CROP, FRAME_CROP, 1 - FRAME_CROP)

	frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	frame.title:SetPoint("TOP", 0, TITLE_Y)
	frame.title:SetText("HealRank")

	frame.best = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	frame.best:SetPoint("TOP", 0, BEST_Y)
	frame.best:SetTextColor(1, 0.82, 0.2)
	frame.best:SetText("New personal best!")

	-- rank plate centered in the frame art's inner window
	frame.rank = frame:CreateTexture(nil, "ARTWORK")
	frame.rank:SetSize(PLATE_SIZE, PLATE_SIZE)
	frame.rank:SetPoint("TOP", 0, PLATE_Y)
	frame.rank:SetTexCoord(PLATE_CROP_MIN, PLATE_CROP_MAX, PLATE_CROP_MIN, PLATE_CROP_MAX)

	frame.score = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	frame.score:SetPoint("TOP", 0, SCORE_Y)

	-- metric rows in the ruled list area; the ruled lines fall between row pairs
	frame.metricLeft = {}
	frame.metricRight = {}
	for i, y in ipairs(METRIC_ROWS_Y) do
		local left = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		left:SetPoint("TOPLEFT", METRIC_X, y)
		left:SetJustifyH("LEFT")
		local right = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		right:SetPoint("TOPRIGHT", -METRIC_X, y)
		right:SetJustifyH("RIGHT")
		frame.metricLeft[i] = left
		frame.metricRight[i] = right
	end

	local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -14, -14)

	-- hangs below the frame like a tab — the art has no button zone
	frame.brag = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
	frame.brag:SetSize(110, 22)
	frame.brag:SetPoint("TOP", frame, "BOTTOM", 0, 4)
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

	frame.title:SetText(HR.History.InstanceLabel(entry))
	frame.rank:SetTexture(grade.texture)

	-- the relative bonus/malus vs the other healers rides on the score line
	local scoreText = string.format("Score  %d / 100", entry.score)
	if entry.bonus and entry.bonus ~= 0 then
		scoreText = scoreText .. string.format("  (%+d vs healers)", entry.bonus)
	end
	frame.score:SetText(scoreText)
	frame.score:SetTextColor(r, g, b)
	frame.best:SetShown(entry.isPersonalBest == true)

	local line = 0
	for _, metric in ipairs(entry.metrics or {}) do
		line = line + 1
		if line > #METRIC_ROWS_Y then break end
		frame.metricLeft[line]:SetText(string.format("%s  (%d%%)", metric.label, metric.weight))
		frame.metricRight[line]:SetText(string.format("%s — %d", metric.detail or "", metric.score))
	end
	if (entry.dispels or 0) > 0 and line < #METRIC_ROWS_Y then
		line = line + 1
		frame.metricLeft[line]:SetText("Dispels  (bonus)")
		frame.metricRight[line]:SetText(string.format("%d dispel%s — %+.1f",
			entry.dispels, entry.dispels == 1 and "" or "s", entry.dispelBonus or 0))
	end
	for i = line + 1, #METRIC_ROWS_Y do
		frame.metricLeft[i]:SetText("")
		frame.metricRight[i]:SetText("")
	end

	frame.brag:SetShown(HR.db.options.bragEnabled == true)
	frame:Show()

	if grade.key == "S" and HR.db.options.playSound then
		pcall(PlaySound, LEVELUP_SOUNDKIT_ID)
	end
end

-- the finalize grace can expire mid-fight (mobs on the way out): hold the
-- popup until the player leaves combat instead of popping it into a pull
local pendingEntry

HR:RegisterEvent("PLAYER_REGEN_ENABLED", function()
	if pendingEntry then
		local entry = pendingEntry
		pendingEntry = nil
		Popup.Show(entry)
	end
end)

function Popup.ShowSafe(entry)
	if UnitAffectingCombat("player") then
		pendingEntry = entry
		return
	end
	Popup.Show(entry)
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
