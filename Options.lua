local _, ns = ...

local controls = {}
local isRefreshing = false

local SPEED_OPTIONS = {
	{ key = "auto", name = "GBFlightTrackerSpeedAutoButton", label = "Auto (Detect)" },
	{ key = 1.0, name = "GBFlightTrackerSpeed100Button", label = "1.00x (Base)" },
	{ key = 1.2, name = "GBFlightTrackerSpeed120Button", label = "1.20x (Frequent Flier)" },
	{ key = 1.25, name = "GBFlightTrackerSpeed125Button", label = "1.25x (Ride Like the Wind)" },
}

local function IsSpeedOptionSelected(optionKey, currentMode)
	if optionKey == "auto" then
		return currentMode == nil or currentMode == "auto"
	end
	if type(currentMode) == "number" and type(optionKey) == "number" then
		return math.abs(currentMode - optionKey) < 0.005
	end
	return false
end

local function SetCheckboxText(checkbox, text)
	local label = checkbox.Text or (checkbox:GetName() and _G[checkbox:GetName() .. "Text"])
	if label then
		label:SetText(text)
	end
end

local function SetSolidColor(tex, r, g, b, a)
	if tex.SetColorTexture then
		tex:SetColorTexture(r, g, b, a)
	elseif tex.SetTexture then
		tex:SetTexture(r, g, b, a)
	end
end

local function CreateScaleSlider(parent)
	local slider = CreateFrame("Slider", "GBFlightTrackerScaleSlider", parent)
	slider:SetSize(220, 16)
	slider:SetOrientation("HORIZONTAL")
	slider:SetMinMaxValues(ns.SCALE_MIN, ns.SCALE_MAX)
	slider:SetValueStep(ns.SCALE_STEP)
	if slider.SetObeyStepOnDrag then
		slider:SetObeyStepOnDrag(true)
	end

	local track = slider:CreateTexture(nil, "BACKGROUND")
	track:SetPoint("LEFT", slider, "LEFT", 0, 0)
	track:SetPoint("RIGHT", slider, "RIGHT", 0, 0)
	track:SetHeight(6)
	SetSolidColor(track, 0.16, 0.18, 0.20, 0.95)

	local thumb = slider:CreateTexture(nil, "OVERLAY")
	thumb:SetSize(16, 20)
	thumb:SetTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
	slider:SetThumbTexture(thumb)

	local label = slider:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	label:SetPoint("BOTTOMLEFT", slider, "TOPLEFT", 0, 6)
	label:SetText("Frame Scale: 100%")
	slider.label = label

	local lowText = slider:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	lowText:SetPoint("TOPLEFT", slider, "BOTTOMLEFT", 0, -4)
	lowText:SetText(string.format("%d%%", ns.Round(ns.SCALE_MIN * 100)))

	local highText = slider:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	highText:SetPoint("TOPRIGHT", slider, "BOTTOMRIGHT", 0, -4)
	highText:SetText(string.format("%d%%", ns.Round(ns.SCALE_MAX * 100)))

	slider:SetScript("OnValueChanged", function(self, value)
		if isRefreshing then
			return
		end
		local snapped = ns.Round(value / ns.SCALE_STEP) * ns.SCALE_STEP
		snapped = ns.Clamp(snapped, ns.SCALE_MIN, ns.SCALE_MAX)
		if ns.SetScale then
			ns.SetScale(snapped)
		end
		if self.label then
			self.label:SetText(string.format("Frame Scale: %d%%", ns.Round(snapped * 100)))
		end
	end)

	return slider
end

function ns.RefreshOptions()
	if not ns.db then
		return
	end

	isRefreshing = true

	if controls.enableCheck then
		controls.enableCheck:SetChecked(ns.db.enabled)
	end
	if controls.lockCheck then
		controls.lockCheck:SetChecked(ns.db.locked)
	end
	if controls.markersCheck then
		controls.markersCheck:SetChecked(ns.db.showStopMarkers)
	end
	if controls.stopButtonCheck then
		controls.stopButtonCheck:SetChecked(ns.db.showRequestStop)
	end
	if controls.scaleSlider then
		local scale = ns.Clamp(ns.db.scale, ns.SCALE_MIN, ns.SCALE_MAX)
		controls.scaleSlider:SetValue(scale)
		if controls.scaleSlider.label then
			controls.scaleSlider.label:SetText(string.format("Frame Scale: %d%%", ns.Round(scale * 100)))
		end
	end
	if controls.speedButtons then
		local mode = ns.db.flightSpeedMode
		for i = 1, #controls.speedButtons do
			local btn = controls.speedButtons[i]
			local opt = SPEED_OPTIONS[i]
			if IsSpeedOptionSelected(opt.key, mode) then
				btn:Disable()
				btn:SetText("[" .. opt.label .. "]")
			else
				btn:Enable()
				btn:SetText(opt.label)
			end
		end
	end
	if controls.speedStatusText and ns.GetFlightSpeedMultiplier then
		local mult, source = ns.GetFlightSpeedMultiplier()
		local modeLabel = (ns.db.flightSpeedMode == nil or ns.db.flightSpeedMode == "auto") and "Auto" or "Manual"
		controls.speedStatusText:SetText(string.format("Active Flight Speed: %.2fx (%s: %s)", mult, modeLabel, source or "Base"))
	end
	if controls.toggleLockButton then
		controls.toggleLockButton:SetText(ns.db.locked and "Unlock / Preview" or "Lock Frame")
	end
	if controls.positionText and ns.GetFramePositionSummary then
		local scalePct = ns.Round((ns.db.scale or 1.0) * 100)
		controls.positionText:SetText(string.format("Saved Position: %s | Scale: %d%%", ns.GetFramePositionSummary(), scalePct))
	end
	if controls.statsText and ns.GetLearnedStats then
		local legs, routes = ns.GetLearnedStats()
		local seeded = ns.GetSeededRouteCount and ns.GetSeededRouteCount() or 0
		controls.statsText:SetText(string.format("Learned Timings: %d legs, %d multi-hop routes (%d built-in)", legs, routes, seeded))
	end

	isRefreshing = false
end

function ns.OpenOptions()
	if type(InCombatLockdown) == "function" and InCombatLockdown() then
		ns.Print("Cannot open settings while in combat.")
		return
	end

	if Settings and Settings.OpenToCategory and ns.settingsCategory then
		local categoryID = ns.settingsCategory.GetID and ns.settingsCategory:GetID() or ns.settingsCategory.ID
		if categoryID then
			Settings.OpenToCategory(categoryID)
			return
		end
	end

	if type(InterfaceOptionsFrame_OpenToCategory) == "function" and ns.optionsPanel then
		InterfaceOptionsFrame_OpenToCategory(ns.optionsPanel)
		InterfaceOptionsFrame_OpenToCategory(ns.optionsPanel)
	end
end

local function BuildOptionsPanel()
	local panel = CreateFrame("Frame", "GBFlightTrackerOptionsPanel", UIParent)
	panel.name = ns.TITLE

	local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 16, -16)
	title:SetText(ns.TITLE)

	local subtitle = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
	subtitle:SetText("Displays flight time to next stop, total remaining time, stop markers, and early landing while in flight.")

	local enableCheck = CreateFrame("CheckButton", "GBFlightTrackerEnableCheck", panel, "UICheckButtonTemplate")
	enableCheck:SetPoint("TOPLEFT", subtitle, "BOTTOMLEFT", -2, -16)
	SetCheckboxText(enableCheck, "Enable GB Flight Tracker while in flight")
	enableCheck:SetScript("OnClick", function(self)
		if ns.SetEnabled then
			ns.SetEnabled(self:GetChecked())
		end
	end)
	controls.enableCheck = enableCheck

	local lockCheck = CreateFrame("CheckButton", "GBFlightTrackerLockCheck", panel, "UICheckButtonTemplate")
	lockCheck:SetPoint("TOPLEFT", enableCheck, "BOTTOMLEFT", 0, -6)
	SetCheckboxText(lockCheck, "Lock tracker frame (in-flight only visibility)")
	lockCheck:SetScript("OnClick", function(self)
		if ns.SetLocked then
			ns.SetLocked(self:GetChecked())
		end
	end)
	controls.lockCheck = lockCheck

	local lockHint = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	lockHint:SetPoint("TOPLEFT", lockCheck, "BOTTOMLEFT", 26, -2)
	lockHint:SetText("Uncheck to show the draggable preview frame. Right-click the frame to lock and hide it again.")

	local markersCheck = CreateFrame("CheckButton", "GBFlightTrackerMarkersCheck", panel, "UICheckButtonTemplate")
	markersCheck:SetPoint("TOPLEFT", lockHint, "BOTTOMLEFT", -26, -10)
	SetCheckboxText(markersCheck, "Show stop markers on multi-hop progress bar")
	markersCheck:SetScript("OnClick", function(self)
		if ns.SetShowStopMarkers then
			ns.SetShowStopMarkers(self:GetChecked())
		end
	end)
	controls.markersCheck = markersCheck

	local stopButtonCheck = CreateFrame("CheckButton", "GBFlightTrackerStopButtonCheck", panel, "UICheckButtonTemplate")
	stopButtonCheck:SetPoint("TOPLEFT", markersCheck, "BOTTOMLEFT", 0, -6)
	SetCheckboxText(stopButtonCheck, "Show \"Request Stop\" button on tracker frame")
	stopButtonCheck:SetScript("OnClick", function(self)
		if ns.SetShowRequestStop then
			ns.SetShowRequestStop(self:GetChecked())
		end
	end)
	controls.stopButtonCheck = stopButtonCheck

	local scaleSlider = CreateScaleSlider(panel)
	scaleSlider:SetPoint("TOPLEFT", stopButtonCheck, "BOTTOMLEFT", 4, -28)
	controls.scaleSlider = scaleSlider

	local speedHeader = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	speedHeader:SetPoint("TOPLEFT", scaleSlider, "BOTTOMLEFT", -2, -22)
	speedHeader:SetText("Flight Speed Perk / Multiplier")

	controls.speedButtons = {}
	for i = 1, #SPEED_OPTIONS do
		local opt = SPEED_OPTIONS[i]
		local btn = CreateFrame("Button", opt.name, panel, "UIPanelButtonTemplate")
		btn:SetSize(185, 22)
		if i == 1 then
			btn:SetPoint("TOPLEFT", speedHeader, "BOTTOMLEFT", 0, -6)
		elseif i == 2 then
			btn:SetPoint("LEFT", controls.speedButtons[1], "RIGHT", 10, 0)
		elseif i == 3 then
			btn:SetPoint("TOPLEFT", controls.speedButtons[1], "BOTTOMLEFT", 0, -6)
		else
			btn:SetPoint("LEFT", controls.speedButtons[3], "RIGHT", 10, 0)
		end
		btn:SetText(opt.label)
		btn:SetScript("OnClick", function()
			if ns.SetFlightSpeedMode then
				ns.SetFlightSpeedMode(opt.key)
			end
		end)
		controls.speedButtons[i] = btn
	end

	local speedStatusText = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	speedStatusText:SetPoint("TOPLEFT", controls.speedButtons[3], "BOTTOMLEFT", 2, -6)
	controls.speedStatusText = speedStatusText

	local toggleLockButton = CreateFrame("Button", "GBFlightTrackerToggleLockButton", panel, "UIPanelButtonTemplate")
	toggleLockButton:SetSize(155, 24)
	toggleLockButton:SetPoint("TOPLEFT", speedStatusText, "BOTTOMLEFT", -2, -14)
	toggleLockButton:SetText("Unlock / Preview")
	toggleLockButton:SetScript("OnClick", function()
		if ns.SetLocked then
			ns.SetLocked(not ns.db.locked)
		end
	end)
	controls.toggleLockButton = toggleLockButton

	local resetButton = CreateFrame("Button", "GBFlightTrackerResetButton", panel, "UIPanelButtonTemplate")
	resetButton:SetSize(155, 24)
	resetButton:SetPoint("LEFT", toggleLockButton, "RIGHT", 12, 0)
	resetButton:SetText("Reset Position")
	resetButton:SetScript("OnClick", function()
		if ns.ResetFramePosition then
			ns.ResetFramePosition()
		end
		if ns.SetScale then
			ns.SetScale(ns.DEFAULTS.scale)
		end
		ns.Print("Flight tracker position and scale reset to default.")
	end)

	local exportButton = CreateFrame("Button", "GBFlightTrackerExportButton", panel, "UIPanelButtonTemplate")
	exportButton:SetSize(155, 24)
	exportButton:SetPoint("TOPLEFT", toggleLockButton, "BOTTOMLEFT", 0, -10)
	exportButton:SetText("Export Learned Routes")
	exportButton:SetScript("OnClick", function()
		if ns.ShowExportPopup then
			ns.ShowExportPopup()
		end
	end)
	controls.exportButton = exportButton

	local clearButton = CreateFrame("Button", "GBFlightTrackerClearButton", panel, "UIPanelButtonTemplate")
	clearButton:SetSize(155, 24)
	clearButton:SetPoint("LEFT", exportButton, "RIGHT", 12, 0)
	clearButton:SetText("Clear Learned Routes")
	clearButton:SetScript("OnClick", function()
		if ns.ClearLearnedRoutes then
			ns.ClearLearnedRoutes()
			ns.Print("Cleared all learned flight durations.")
		end
	end)

	local positionText = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	positionText:SetPoint("TOPLEFT", exportButton, "BOTTOMLEFT", 2, -16)
	controls.positionText = positionText

	local statsText = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	statsText:SetPoint("TOPLEFT", positionText, "BOTTOMLEFT", 0, -8)
	controls.statsText = statsText

	local slashHint = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	slashHint:SetPoint("TOPLEFT", statsText, "BOTTOMLEFT", 0, -14)
	slashHint:SetText("Slash commands: /gbft, /flighttracker (unlock, lock, toggle, reset, scale, speed, stop, export, clear, help)")

	panel:SetScript("OnShow", function()
		ns.RefreshOptions()
	end)
	panel.refresh = ns.RefreshOptions

	return panel
end

local PARENT_CATEGORY_NAME = "GreenBrickSoftware"

local function RegisterAddonInRegistry(registry, title, description)
	registry.addons = registry.addons or {}
	for i = 1, #registry.addons do
		local entry = registry.addons[i]
		if type(entry) == "table" and entry.name == title then
			entry.description = description or entry.description
			return
		elseif entry == title then
			registry.addons[i] = { name = title, description = description }
			return
		end
	end
	registry.addons[#registry.addons + 1] = {
		name = title,
		description = description,
	}
end

local function RefreshParentAddonList(registry, listFontString)
	if not listFontString then
		return
	end
	local entries = {}
	if type(registry.addons) == "table" then
		for i = 1, #registry.addons do
			local item = registry.addons[i]
			if type(item) == "table" and type(item.name) == "string" then
				entries[#entries + 1] = item
			elseif type(item) == "string" then
				entries[#entries + 1] = { name = item }
			end
		end
	end
	table.sort(entries, function(a, b)
		return a.name < b.name
	end)

	if #entries == 0 then
		listFontString:SetText("Expand GreenBrickSoftware in the left sidebar to configure installed addons.")
		return
	end

	local lines = { "Installed GreenBrickSoftware AddOns:" }
	for i = 1, #entries do
		local e = entries[i]
		if e.description and e.description ~= "" then
			lines[#lines + 1] = string.format("  - %s: %s", e.name, e.description)
		else
			lines[#lines + 1] = "  - " .. e.name
		end
	end
	listFontString:SetText(table.concat(lines, "\n"))
end

local function BuildParentOverviewPanel(registry)
	local parentFrame = CreateFrame("Frame", "GreenBrickSoftwareOptionsPanel", UIParent)
	parentFrame.name = PARENT_CATEGORY_NAME

	local title = parentFrame:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 16, -16)
	title:SetText(PARENT_CATEGORY_NAME)

	local subtitle = parentFrame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
	subtitle:SetText("Suite of lightweight World of Warcraft addons.")

	local hint = parentFrame:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	hint:SetPoint("TOPLEFT", subtitle, "BOTTOMLEFT", 0, -8)
	hint:SetText("Expand GreenBrickSoftware in the AddOns list to configure each addon.")

	local addonsList = parentFrame:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	addonsList:SetPoint("TOPLEFT", hint, "BOTTOMLEFT", 0, -16)
	addonsList:SetJustifyH("LEFT")
	parentFrame.addonsList = addonsList

	local function RefreshParent()
		RefreshParentAddonList(registry, addonsList)
	end

	parentFrame:SetScript("OnShow", RefreshParent)
	parentFrame.refresh = RefreshParent
	registry.refreshParent = RefreshParent
	RefreshParent()

	return parentFrame
end

function ns.InitOptions()
	local panel = BuildOptionsPanel()
	ns.optionsPanel = panel

	_G.GBAddonSettings = _G.GBAddonSettings or {}
	local registry = _G.GBAddonSettings
	RegisterAddonInRegistry(registry, ns.TITLE, "In-flight progress tracker, stop markers, hover travel times, and early landing.")

	if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
		if Settings.RegisterCanvasLayoutSubcategory then
			if not registry.parentCategory then
				local parentFrame = registry.parentFrame or BuildParentOverviewPanel(registry)
				local parentCategory = Settings.RegisterCanvasLayoutCategory(parentFrame, PARENT_CATEGORY_NAME)
				Settings.RegisterAddOnCategory(parentCategory)
				registry.parentCategory = parentCategory
				registry.parentFrame = parentFrame
			end

			local subCategory = Settings.RegisterCanvasLayoutSubcategory(registry.parentCategory, panel, panel.name)
			Settings.RegisterAddOnCategory(subCategory)
			ns.settingsCategory = subCategory
		else
			local category = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
			Settings.RegisterAddOnCategory(category)
			ns.settingsCategory = category
		end
	elseif type(InterfaceOptions_AddCategory) == "function" then
		if not registry.legacyParentFrame then
			local legacyParentFrame = registry.parentFrame or BuildParentOverviewPanel(registry)
			legacyParentFrame.name = PARENT_CATEGORY_NAME
			InterfaceOptions_AddCategory(legacyParentFrame)
			registry.legacyParentFrame = legacyParentFrame
			registry.parentFrame = legacyParentFrame
		end
		panel.parent = PARENT_CATEGORY_NAME
		InterfaceOptions_AddCategory(panel)
	end

	if type(registry.refreshParent) == "function" then
		registry.refreshParent()
	end

	ns.RefreshOptions()
end
