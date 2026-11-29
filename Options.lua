local _, ns = ...

local controls = {}
local isRefreshing = false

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
	scaleSlider:SetPoint("TOPLEFT", stopButtonCheck, "BOTTOMLEFT", 4, -30)
	controls.scaleSlider = scaleSlider

	local toggleLockButton = CreateFrame("Button", "GBFlightTrackerToggleLockButton", panel, "UIPanelButtonTemplate")
	toggleLockButton:SetSize(155, 24)
	toggleLockButton:SetPoint("TOPLEFT", scaleSlider, "BOTTOMLEFT", -2, -26)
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
	slashHint:SetText("Slash commands: /gbft, /flighttracker (unlock, lock, toggle, reset, scale, stop, export, clear, help)")

	panel:SetScript("OnShow", function()
		ns.RefreshOptions()
	end)
	panel.refresh = ns.RefreshOptions

	return panel
end

function ns.InitOptions()
	local panel = BuildOptionsPanel()
	ns.optionsPanel = panel

	if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
		local category = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
		Settings.RegisterAddOnCategory(category)
		ns.settingsCategory = category
	elseif type(InterfaceOptions_AddCategory) == "function" then
		InterfaceOptions_AddCategory(panel)
	end

	ns.RefreshOptions()
end
