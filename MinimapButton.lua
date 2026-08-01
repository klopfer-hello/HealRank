-- HealRank -- minimap button (self-contained, no libraries; same
-- positioning approach as the author's other addons)
local _, HR = ...
local MMB = {}
HR.MinimapButton = MMB

local EDGE_MARGIN = 5 -- button centre offset beyond the minimap ring
local ICON_CROP = 2 / 64 -- icon art content spans px 2..61 of the 64px canvas
local btn

local function Opts()
	return HR.db.options.minimap
end

-- place the button on the minimap ring; radius follows the map's actual
-- size so it hugs the edge on resized minimaps, and square minimaps
-- (GetMinimapShape) clamp to the square edge
local function UpdatePosition()
	local mm = _G.Minimap
	local angle = math.rad(Opts().angle or 200)
	local x, y = math.cos(angle), math.sin(angle)
	local w = (mm:GetWidth() / 2) + EDGE_MARGIN
	local h = (mm:GetHeight() / 2) + EDGE_MARGIN
	local shape = (GetMinimapShape and GetMinimapShape()) or "ROUND"
	if shape == "ROUND" then
		x, y = x * w, y * h
	else
		local dw = math.sqrt(2 * w * w) - 10
		local dh = math.sqrt(2 * h * h) - 10
		x = math.max(-w, math.min(x * dw, w))
		y = math.max(-h, math.min(y * dh, h))
	end
	btn:SetPoint("CENTER", mm, "CENTER", x, y)
end

function MMB.UpdateShown()
	if not btn then
		return
	end
	if Opts().hide then
		btn:Hide()
	else
		btn:Show()
	end
end

function MMB.Create()
	if btn then
		return
	end
	btn = CreateFrame("Button", "HealRankMinimapButton", _G.Minimap)
	btn:SetSize(31, 31)
	btn:SetFrameStrata("MEDIUM")
	btn:SetFrameLevel(8)
	btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	btn:RegisterForDrag("LeftButton")
	btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

	local overlay = btn:CreateTexture(nil, "OVERLAY")
	overlay:SetSize(53, 53)
	overlay:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	overlay:SetPoint("TOPLEFT")

	-- standard tracking-border geometry: 17px icon at (7,-6) sits centered
	-- in the ring's circular window
	local background = btn:CreateTexture(nil, "BACKGROUND")
	background:SetSize(20, 20)
	background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	background:SetPoint("TOPLEFT", 7, -5)

	local icon = btn:CreateTexture(nil, "ARTWORK")
	icon:SetSize(17, 17)
	icon:SetTexture(HR.Data.MEDIA .. "icon_healrank_64")
	icon:SetTexCoord(ICON_CROP, 1 - ICON_CROP, ICON_CROP, 1 - ICON_CROP)
	icon:SetPoint("TOPLEFT", 7, -6)

	btn:SetScript("OnDragStart", function(self)
		self:SetScript("OnUpdate", function()
			local mx, my = _G.Minimap:GetCenter()
			local cx, cy = GetCursorPosition()
			local scale = _G.Minimap:GetEffectiveScale()
			Opts().angle = math.deg(math.atan2(cy / scale - my, cx / scale - mx))
			UpdatePosition()
		end)
	end)
	btn:SetScript("OnDragStop", function(self)
		self:SetScript("OnUpdate", nil)
	end)
	btn:SetScript("OnClick", function(_, mouseButton)
		if mouseButton == "RightButton" then
			HR.Popup.ShowLast()
		elseif IsShiftKeyDown() then
			HR.Options.Toggle()
		else
			HR.Leaderboard.Toggle()
		end
	end)
	btn:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetText("HealRank")
		GameTooltip:AddLine("click: leaderboard", 1, 1, 1)
		GameTooltip:AddLine("right-click: last result", 1, 1, 1)
		GameTooltip:AddLine("shift-click: options", 1, 1, 1)
		GameTooltip:AddLine("drag: move this button", 0.8, 0.8, 0.8)
		GameTooltip:Show()
	end)
	btn:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)
	UpdatePosition()
	-- re-place shortly after login: minimap-resizer addons may load after us
	if C_Timer and C_Timer.After then
		C_Timer.After(2, UpdatePosition)
	end
	MMB.UpdateShown()
end
