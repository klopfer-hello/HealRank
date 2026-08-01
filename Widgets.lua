-- HealRank -- shared themed widgets.
--
-- Built from plain textures rather than Blizzard's button/backdrop
-- templates: the stock look clashes with the addon's art, and pixel
-- borders render identically on every client.
local _, HR = ...
local Widgets = {}
HR.Widgets = Widgets

-- Draws a one-pixel border inside `owner`.
-- Returns a setter so the color can change with the widget's state.
function Widgets.PixelBorder(owner)
	local edges = {}
	for i = 1, 4 do
		edges[i] = owner:CreateTexture(nil, "BORDER")
	end
	edges[1]:SetPoint("TOPLEFT")
	edges[1]:SetPoint("TOPRIGHT")
	edges[1]:SetHeight(1)
	edges[2]:SetPoint("BOTTOMLEFT")
	edges[2]:SetPoint("BOTTOMRIGHT")
	edges[2]:SetHeight(1)
	edges[3]:SetPoint("TOPLEFT")
	edges[3]:SetPoint("BOTTOMLEFT")
	edges[3]:SetWidth(1)
	edges[4]:SetPoint("TOPRIGHT")
	edges[4]:SetPoint("BOTTOMRIGHT")
	edges[4]:SetWidth(1)

	return function(color)
		for _, edge in ipairs(edges) do
			edge:SetColorTexture(color[1], color[2], color[3], color[4] or 1)
		end
	end
end

--------------------------------------------------------------------------
-- Draggable frames that remember where they were put
--------------------------------------------------------------------------

-- Saved as point/relativePoint plus offset against UIParent, so the
-- position survives a resolution change as long as it stays on screen.
function Widgets.SavePosition(frame, key)
	local point, _, relativePoint, x, y = frame:GetPoint()
	if not point then return end
	HR.db.options.framePositions[key] = {
		point = point,
		relativePoint = relativePoint or point,
		x = x or 0,
		y = y or 0,
	}
end

function Widgets.RestorePosition(frame, key, defaultPoint, defaultX, defaultY)
	local stored = HR.db.options.framePositions[key]
	frame:ClearAllPoints()

	-- a stored spot from a larger screen can land the frame out of reach;
	-- fall back to the default rather than hiding it off-screen
	if stored and stored.point then
		local maxX, maxY = UIParent:GetWidth(), UIParent:GetHeight()
		if math.abs(stored.x) <= maxX and math.abs(stored.y) <= maxY then
			frame:SetPoint(stored.point, UIParent, stored.relativePoint, stored.x, stored.y)
			return
		end
		HR.db.options.framePositions[key] = nil
	end
	frame:SetPoint(defaultPoint or "CENTER", UIParent, defaultPoint or "CENTER",
		defaultX or 0, defaultY or 0)
end

local movables = {} -- every draggable frame, so a reset can move them live

function Widgets.MakeMovable(frame, key, defaultPoint, defaultX, defaultY)
	movables[#movables + 1] = {
		frame = frame, key = key,
		point = defaultPoint, x = defaultX, y = defaultY,
	}
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:SetClampedToScreen(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		Widgets.SavePosition(self, key)
	end)
	Widgets.RestorePosition(frame, key, defaultPoint, defaultX, defaultY)
end

function Widgets.ResetPositions()
	HR.db.options.framePositions = {}
	for _, movable in ipairs(movables) do
		Widgets.RestorePosition(movable.frame, movable.key,
			movable.point, movable.x, movable.y)
	end
end

-- Panel background + border in the addon's palette.
function Widgets.SkinPanel(frame)
	local palette = HR.Data.PALETTE
	local background = frame:CreateTexture(nil, "BACKGROUND")
	background:SetAllPoints()
	background:SetColorTexture(unpack(palette.panelBg))
	Widgets.PixelBorder(frame)(palette.panelBorder)
	return background
end

-- Themed button. Call :SetActive(true) to mark it as the current choice.
function Widgets.Button(parent, width, height, text)
	local palette = HR.Data.PALETTE
	local button = CreateFrame("Button", nil, parent)
	button:SetSize(width, height)

	local background = button:CreateTexture(nil, "BACKGROUND")
	background:SetAllPoints()
	local setBorder = Widgets.PixelBorder(button)

	local label = button:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	label:SetPoint("CENTER")
	label:SetText(text)

	button.isActive = false

	function button:ApplyState(hovered)
		if self.isActive then
			background:SetColorTexture(unpack(palette.buttonActiveBg))
			setBorder(palette.buttonActiveBorder)
			label:SetTextColor(unpack(palette.buttonActiveText))
		else
			background:SetColorTexture(unpack(hovered and palette.buttonHoverBg or palette.buttonBg))
			setBorder(hovered and palette.buttonActiveBorder or palette.buttonBorder)
			label:SetTextColor(unpack(palette.buttonText))
		end
	end

	-- active = highlighted, never greyed out: a dimmed button reads as
	-- "unavailable", which is the opposite of "this is what you see"
	function button:SetActive(active)
		self.isActive = active
		self:ApplyState(false)
	end

	function button:SetLabel(newText)
		label:SetText(newText)
	end

	button:SetScript("OnEnter", function(self) self:ApplyState(true) end)
	button:SetScript("OnLeave", function(self) self:ApplyState(false) end)
	button:ApplyState(false)
	return button
end
