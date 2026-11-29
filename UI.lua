local _, ns = ...

local FRAME_WIDTH = 340
local FRAME_HEIGHT_WITH_BUTTON = 108
local FRAME_HEIGHT_COMPACT = 80
local BAR_WIDTH = FRAME_WIDTH - 24
local BAR_HEIGHT = 18

local VALID_POINTS = {
	TOPLEFT = true,
	TOP = true,
	TOPRIGHT = true,
	LEFT = true,
	CENTER = true,
	RIGHT = true,
	BOTTOMLEFT = true,
	BOTTOM = true,
	BOTTOMRIGHT = true,
}

local trackerFrame = nil
local exportFrame = nil
local markerPool = {}
local previewEarlyLanding = false

local function SetSolidColor(tex, r, g, b, a)
	if tex.SetColorTexture then
		tex:SetColorTexture(r, g, b, a)
	elseif tex.SetTexture then
		tex:SetTexture(r, g, b, a)
	end
end

local function IsTooltipSafe()
	if not GameTooltip then
		return false
	end
	if GameTooltip.IsForbidden and GameTooltip:IsForbidden() then
		return false
	end
	return true
end

local function SanitizePosition(pos)
	local defaults = ns.DEFAULTS.position
	if type(pos) ~= "table" then
		pos = {}
	end
	if not VALID_POINTS[pos.point] then
		pos.point = defaults.point
	end
	if not VALID_POINTS[pos.relativePoint] then
		pos.relativePoint = defaults.relativePoint
	end
	if type(pos.x) ~= "number" then
		pos.x = defaults.x
	end
	if type(pos.y) ~= "number" then
		pos.y = defaults.y
	end
	return pos
end

local function ApplyFramePosition()
	if not trackerFrame or not ns.db then
		return
	end
	local pos = SanitizePosition(ns.db.position)
	ns.db.position = pos
	trackerFrame:ClearAllPoints()
	trackerFrame:SetPoint(pos.point, UIParent, pos.relativePoint, pos.x, pos.y)
end

local function ApplyFrameScale()
	if not trackerFrame or not ns.db then
		return
	end
	local scale = ns.Clamp(ns.db.scale, ns.SCALE_MIN, ns.SCALE_MAX)
	ns.db.scale = scale
	trackerFrame:SetScale(scale)
end

local function ApplyFrameLayout()
	if not trackerFrame or not ns.db then
		return
	end
	local showButton = ns.db.showRequestStop and true or false
	trackerFrame:SetHeight(showButton and FRAME_HEIGHT_WITH_BUTTON or FRAME_HEIGHT_COMPACT)
	if trackerFrame.stopButton then
		if showButton then
			trackerFrame.stopButton:Show()
		else
			trackerFrame.stopButton:Hide()
		end
	end
end

local function SaveFramePosition(frame)
	local point, _, relativePoint, x, y = frame:GetPoint(1)
	if not point or not ns.db then
		return
	end
	ns.db.position.point = VALID_POINTS[point] and point or ns.DEFAULTS.position.point
	ns.db.position.relativePoint = VALID_POINTS[relativePoint] and relativePoint or ns.db.position.point
	ns.db.position.x = ns.Round(x or 0)
	ns.db.position.y = ns.Round(y or 0)

	if ns.RefreshOptions then
		ns.RefreshOptions()
	end
end

local function GetPreviewSnapshot()
	local early = previewEarlyLanding and true or false
	local mult = ns.GetFlightSpeedMultiplier and ns.GetFlightSpeedMultiplier() or 1.0
	local fullDuration = 190 / mult
	local stop1Arrival = 78 / mult
	local stop2Arrival = 136 / mult
	local elapsed = 52 / mult
	local totalDuration = early and stop1Arrival or fullDuration
	local totalRemaining = math.max(0, totalDuration - elapsed)
	local stop1Rem = math.max(0, stop1Arrival - elapsed)
	local stop2Rem = math.max(0, stop2Arrival - elapsed)

	return {
		inFlight = false,
		preview = true,
		known = true,
		elapsed = elapsed,
		totalDuration = totalDuration,
		fullDuration = fullDuration,
		totalRemaining = totalRemaining,
		progress = elapsed / fullDuration,
		currentLeg = 1,
		numHops = 3,
		originShort = "Stormwind",
		destShort = "Booty Bay",
		effectiveDestShort = early and "Sentinel Hill" or "Booty Bay",
		nextStopName = "Sentinel Hill, Westfall",
		nextStopShort = "Sentinel Hill",
		nextStopRemaining = stop1Rem,
		nextStopIsFinal = early,
		earlyLandingRequested = early,
		earlyLandingStopIndex = early and 2 or nil,
		earlyLandingStopShort = early and "Sentinel Hill" or nil,
		speedMultiplier = mult,
		canRequestEarlyLanding = true,
		stopMarkers = {
			{
				stopIndex = 2,
				legIndex = 1,
				name = "Sentinel Hill, Westfall",
				shortName = "Sentinel Hill",
				fraction = 78 / 190,
				arrivalTime = stop1Arrival,
				legDuration = stop1Arrival,
				remaining = stop1Rem,
				state = early and "earlyTarget" or "next",
			},
			{
				stopIndex = 3,
				legIndex = 2,
				name = "Darkshire, Duskwood",
				shortName = "Darkshire",
				fraction = 136 / 190,
				arrivalTime = stop2Arrival,
				legDuration = 58 / mult,
				remaining = stop2Rem,
				state = early and "skipped" or "upcoming",
			},
		},
	}
end

function ns.TogglePreviewEarlyLanding()
	previewEarlyLanding = not previewEarlyLanding
	if ns.UpdateTrackerDisplay then
		ns.UpdateTrackerDisplay()
	end
end

local function AcquireStopMarker(index)
	if markerPool[index] then
		return markerPool[index]
	end

	local parent = trackerFrame.markerLayer
	local marker = CreateFrame("Frame", nil, parent)
	marker:SetSize(12, BAR_HEIGHT + 6)
	marker:EnableMouse(true)

	local tick = marker:CreateTexture(nil, "OVERLAY")
	tick:SetSize(2, BAR_HEIGHT)
	tick:SetPoint("CENTER", marker, "CENTER", 0, 0)
	SetSolidColor(tick, 1.0, 0.85, 0.25, 0.95)
	marker.tick = tick

	local pip = marker:CreateTexture(nil, "OVERLAY")
	pip:SetSize(6, 6)
	pip:SetPoint("TOP", tick, "TOP", 0, 2)
	SetSolidColor(pip, 1.0, 0.92, 0.40, 1.0)
	marker.pip = pip

	marker:SetScript("OnEnter", function(self)
		if not self.markerData or not IsTooltipSafe() then
			return
		end
		local data = self.markerData
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Stop " .. tostring(data.legIndex) .. ": " .. tostring(data.name), 1.0, 0.85, 0.25)

		if data.state == "passed" then
			GameTooltip:AddLine("Status: Passed", 0.35, 0.85, 0.50)
		elseif data.state == "earlyTarget" then
			GameTooltip:AddLine("Status: Stopping here (Early Landing)", 1.0, 0.55, 0.15)
		elseif data.state == "skipped" then
			GameTooltip:AddLine("Status: Skipped (Early Landing active)", 0.65, 0.65, 0.65)
		elseif data.state == "next" then
			GameTooltip:AddLine("Status: Next Stop", 1.0, 1.0, 1.0)
		else
			GameTooltip:AddLine("Status: Upcoming Stop", 0.85, 0.85, 0.85)
		end

		if type(data.remaining) == "number" and data.state ~= "passed" and data.state ~= "skipped" then
			GameTooltip:AddLine("ETA: " .. ns.FormatTime(data.remaining), 0.9, 0.9, 0.9)
		elseif data.state ~= "passed" and data.state ~= "skipped" then
			GameTooltip:AddLine("ETA: Learning...", 0.75, 0.75, 0.75)
		end

		GameTooltip:Show()
	end)

	marker:SetScript("OnLeave", function()
		if IsTooltipSafe() then
			GameTooltip:Hide()
		end
	end)

	markerPool[index] = marker
	return marker
end

local function RenderStopMarkers(markers)
	local showMarkers = ns.db and ns.db.showStopMarkers and type(markers) == "table" and #markers > 0
	local barWidth = trackerFrame.progressBar:GetWidth()
	if not barWidth or barWidth <= 0 then
		barWidth = BAR_WIDTH
	end

	local count = showMarkers and #markers or 0
	for i = 1, count do
		local data = markers[i]
		local marker = AcquireStopMarker(i)
		marker.markerData = data

		local xOffset = ns.Round(ns.Clamp(data.fraction or 0.5, 0.04, 0.96) * barWidth)
		marker:ClearAllPoints()
		marker:SetPoint("CENTER", trackerFrame.progressBar, "LEFT", xOffset, 0)

		if data.state == "passed" then
			SetSolidColor(marker.tick, 0.35, 0.85, 0.50, 0.95)
			SetSolidColor(marker.pip, 0.45, 0.95, 0.60, 1.0)
			marker:SetAlpha(0.85)
		elseif data.state == "earlyTarget" then
			SetSolidColor(marker.tick, 1.0, 0.55, 0.15, 1.0)
			SetSolidColor(marker.pip, 1.0, 0.65, 0.20, 1.0)
			marker:SetAlpha(1.0)
		elseif data.state == "skipped" then
			SetSolidColor(marker.tick, 0.45, 0.45, 0.45, 0.7)
			SetSolidColor(marker.pip, 0.5, 0.5, 0.5, 0.7)
			marker:SetAlpha(0.45)
		elseif data.state == "next" then
			SetSolidColor(marker.tick, 1.0, 0.92, 0.35, 1.0)
			SetSolidColor(marker.pip, 1.0, 1.0, 0.60, 1.0)
			marker:SetAlpha(1.0)
		else
			SetSolidColor(marker.tick, 0.95, 0.80, 0.25, 0.9)
			SetSolidColor(marker.pip, 0.95, 0.85, 0.35, 0.95)
			marker:SetAlpha(0.9)
		end

		marker:Show()
	end

	for i = count + 1, #markerPool do
		markerPool[i].markerData = nil
		markerPool[i]:Hide()
	end
end

local function CreateTrackerFrame()
	local template = BackdropTemplateMixin and "BackdropTemplate" or nil
	local frame = CreateFrame("Frame", "GBFlightTrackerFrame", UIParent, template)
	frame:SetSize(FRAME_WIDTH, FRAME_HEIGHT_WITH_BUTTON)
	frame:SetFrameStrata("MEDIUM")
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	if frame.SetDontSavePosition then
		frame:SetDontSavePosition(true)
	end

	if frame.SetBackdrop then
		frame:SetBackdrop({
			bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			tile = true,
			tileSize = 16,
			edgeSize = 12,
			insets = { left = 3, right = 3, top = 3, bottom = 3 },
		})
		frame:SetBackdropColor(0.06, 0.09, 0.11, 0.90)
		frame:SetBackdropBorderColor(0.20, 0.76, 0.42, 0.95)
	else
		local bg = frame:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		SetSolidColor(bg, 0.06, 0.09, 0.11, 0.90)
		frame.fallbackBg = bg
	end

	-- Row 1: Route header & leg/mode indicator
	local legText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	legText:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -12, -11)
	legText:SetJustifyH("RIGHT")
	legText:SetTextColor(0.70, 0.88, 0.76)
	frame.legText = legText

	local routeText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	routeText:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -10)
	routeText:SetPoint("RIGHT", legText, "LEFT", -8, 0)
	routeText:SetJustifyH("LEFT")
	if routeText.SetWordWrap then
		routeText:SetWordWrap(false)
	end
	frame.routeText = routeText

	-- Row 2: Next Stop ETA & Total Remaining
	local totalText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	totalText:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -12, -29)
	totalText:SetJustifyH("RIGHT")
	frame.totalText = totalText

	local nextStopText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	nextStopText:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -29)
	nextStopText:SetPoint("RIGHT", totalText, "LEFT", -8, 0)
	nextStopText:SetJustifyH("LEFT")
	if nextStopText.SetWordWrap then
		nextStopText:SetWordWrap(false)
	end
	frame.nextStopText = nextStopText

	-- Row 3: Progress Bar with inset background and marker overlay
	local barContainer = CreateFrame("Frame", nil, frame)
	barContainer:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -48)
	barContainer:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -12, -48)
	barContainer:SetHeight(BAR_HEIGHT)

	local barBg = barContainer:CreateTexture(nil, "BACKGROUND")
	barBg:SetAllPoints()
	SetSolidColor(barBg, 0.03, 0.04, 0.05, 0.92)

	local progressBar = CreateFrame("StatusBar", "GBFlightTrackerProgressBar", barContainer)
	progressBar:SetPoint("TOPLEFT", barContainer, "TOPLEFT", 1, -1)
	progressBar:SetPoint("BOTTOMRIGHT", barContainer, "BOTTOMRIGHT", -1, 1)
	progressBar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
	progressBar:SetMinMaxValues(0, 1)
	progressBar:SetValue(0)
	progressBar:SetStatusBarColor(0.18, 0.72, 0.38, 1.0)
	frame.progressBar = progressBar

	local markerLayer = CreateFrame("Frame", nil, progressBar)
	markerLayer:SetAllPoints(progressBar)
	markerLayer:SetFrameLevel(progressBar:GetFrameLevel() + 2)
	frame.markerLayer = markerLayer

	local barText = markerLayer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	barText:SetPoint("CENTER", progressBar, "CENTER", 0, 0)
	barText:SetTextColor(1, 1, 1)
	frame.barText = barText

	-- Row 4: Request Stop button & compact status/hint
	local stopButton = CreateFrame("Button", "GBFlightTrackerStopButton", frame, "UIPanelButtonTemplate")
	stopButton:SetSize(156, 22)
	stopButton:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 12, 10)
	stopButton:SetText("Request Stop")
	stopButton:SetScript("OnClick", function()
		if ns.RequestEarlyLanding then
			ns.RequestEarlyLanding()
		end
	end)
	stopButton:SetScript("OnEnter", function(self)
		if not IsTooltipSafe() then
			return
		end
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		local snap = ns.IsInFlight and ns.IsInFlight() and ns.GetFlightProgress() or GetPreviewSnapshot()
		if snap.earlyLandingRequested then
			GameTooltip:SetText("Early Landing Requested", 1.0, 0.65, 0.20)
			if snap.earlyLandingStopShort then
				GameTooltip:AddLine("You will land at " .. snap.earlyLandingStopShort .. ".", 1, 1, 1, true)
			else
				GameTooltip:AddLine("You will land at the next flight master.", 1, 1, 1, true)
			end
		elseif not snap.canRequestEarlyLanding then
			GameTooltip:SetText("Request Stop Unavailable", 0.8, 0.4, 0.4)
			GameTooltip:AddLine("TaxiRequestEarlyLanding is unavailable on this client.", 0.8, 0.8, 0.8, true)
		else
			GameTooltip:SetText("Request Stop", 0.2, 0.85, 0.45)
			GameTooltip:AddLine("Request an early landing at the next flight master along your route.", 1, 1, 1, true)
			if snap.preview then
				GameTooltip:AddLine("Preview mode: clicking toggles the active stop preview without calling WoW's API.", 0.7, 0.7, 0.7, true)
			end
		end
		GameTooltip:Show()
	end)
	stopButton:SetScript("OnLeave", function()
		if IsTooltipSafe() then
			GameTooltip:Hide()
		end
	end)
	frame.stopButton = stopButton

	local hintText = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	hintText:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -12, 15)
	hintText:SetJustifyH("RIGHT")
	frame.hintText = hintText

	-- Dragging & right-click lock when unlocked
	frame:SetScript("OnDragStart", function(self)
		if ns.db and not ns.db.locked then
			self:StartMoving()
		end
	end)

	frame:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		if self.SetUserPlaced then
			self:SetUserPlaced(false)
		end
		SaveFramePosition(self)
	end)

	frame:SetScript("OnMouseUp", function(_, button)
		if button == "RightButton" and ns.db and not ns.db.locked then
			ns.SetLocked(true)
			ns.Print("Flight tracker locked.")
		end
	end)

	frame:Hide()
	return frame
end

function ns.UpdateTrackerDisplay()
	if not trackerFrame or not ns.db then
		return
	end

	local inFlight = ns.IsInFlight and ns.IsInFlight() or false
	local unlocked = not ns.db.locked
	if not inFlight and not unlocked then
		return
	end

	local data = inFlight and ns.GetFlightProgress() or GetPreviewSnapshot()
	if not data then
		return
	end

	-- Border color reflects state
	if trackerFrame.SetBackdropBorderColor then
		if data.earlyLandingRequested then
			trackerFrame:SetBackdropBorderColor(0.92, 0.58, 0.16, 0.98)
		elseif data.preview then
			trackerFrame:SetBackdropBorderColor(0.25, 0.85, 0.50, 0.98)
		elseif not data.known then
			trackerFrame:SetBackdropBorderColor(0.30, 0.65, 0.90, 0.95)
		else
			trackerFrame:SetBackdropBorderColor(0.20, 0.76, 0.42, 0.95)
		end
	end

	-- Route header
	if data.earlyLandingRequested and data.earlyLandingStopShort then
		trackerFrame.routeText:SetText(data.originShort .. " -> " .. data.earlyLandingStopShort)
	else
		trackerFrame.routeText:SetText(data.originShort .. " -> " .. data.destShort)
	end

	-- Leg / Preview badge (with subtle active speed tag when ~= 1.00x)
	local speedTag = ""
	if type(data.speedMultiplier) == "number" and math.abs(data.speedMultiplier - 1.0) >= 0.005 then
		speedTag = string.format(" (%.2fx)", data.speedMultiplier)
	end
	if data.preview then
		trackerFrame.legText:SetText("PREVIEW" .. speedTag)
		trackerFrame.legText:SetTextColor(0.35, 0.95, 0.55)
	elseif data.numHops and data.numHops > 1 then
		trackerFrame.legText:SetText(string.format("Leg %d/%d%s", data.currentLeg or 1, data.numHops, speedTag))
		trackerFrame.legText:SetTextColor(0.75, 0.90, 0.80)
	else
		trackerFrame.legText:SetText("Direct" .. speedTag)
		trackerFrame.legText:SetTextColor(0.75, 0.85, 0.90)
	end

	-- Next Stop timer
	local nextLabel = data.nextStopIsFinal and "Landing" or "Next"
	if type(data.nextStopRemaining) == "number" then
		trackerFrame.nextStopText:SetText(string.format("%s: %s (%s)", nextLabel, data.nextStopShort, ns.FormatTime(data.nextStopRemaining)))
	else
		trackerFrame.nextStopText:SetText(string.format("%s: %s (Learning...)", nextLabel, data.nextStopShort))
	end

	-- Total remaining timer
	if data.known and type(data.totalRemaining) == "number" then
		trackerFrame.totalText:SetText("Total: " .. ns.FormatTime(data.totalRemaining))
		trackerFrame.totalText:SetTextColor(1.0, 0.95, 0.75)
	else
		trackerFrame.totalText:SetText("Learning... (" .. ns.FormatTime(data.elapsed) .. ")")
		trackerFrame.totalText:SetTextColor(0.65, 0.85, 1.0)
	end

	-- Progress bar color & value
	trackerFrame.progressBar:SetValue(ns.Clamp(data.progress or 0, 0, 1))
	if data.earlyLandingRequested then
		trackerFrame.progressBar:SetStatusBarColor(0.88, 0.56, 0.14, 1.0)
	elseif not data.known then
		trackerFrame.progressBar:SetStatusBarColor(0.25, 0.58, 0.86, 1.0)
	else
		trackerFrame.progressBar:SetStatusBarColor(0.18, 0.72, 0.38, 1.0)
	end

	if data.known and type(data.totalDuration) == "number" and data.totalDuration > 0 then
		local pct = ns.Round(ns.Clamp(data.elapsed / data.totalDuration, 0, 1) * 100)
		trackerFrame.barText:SetText(string.format("%s / %s (%d%%)", ns.FormatTime(data.elapsed), ns.FormatTime(data.totalDuration), pct))
	else
		trackerFrame.barText:SetText("Elapsed: " .. ns.FormatTime(data.elapsed))
	end

	-- Stop markers along timeline
	RenderStopMarkers(data.stopMarkers)

	-- Request Stop button state
	local btn = trackerFrame.stopButton
	if btn then
		if data.earlyLandingRequested then
			btn:SetText("Stopping at next...")
			if data.preview then
				btn:Enable()
			else
				btn:Disable()
			end
		elseif not data.canRequestEarlyLanding then
			btn:SetText("Stop Unavailable")
			btn:Disable()
		else
			btn:SetText("Request Stop")
			btn:Enable()
		end
	end

	-- Right-side footer hint/status
	if unlocked then
		trackerFrame.hintText:SetText("Drag | Right-click to lock")
	elseif data.earlyLandingRequested then
		trackerFrame.hintText:SetText("Stopping at next stop")
	elseif not data.known then
		trackerFrame.hintText:SetText("Learning route...")
	elseif data.stopMarkers and #data.stopMarkers > 0 then
		local n = #data.stopMarkers
		trackerFrame.hintText:SetText(n == 1 and "1 stop" or (tostring(n) .. " stops"))
	else
		trackerFrame.hintText:SetText("Direct flight")
	end
end

function ns.UpdateVisibility()
	if not trackerFrame or not ns.db then
		return
	end

	local inFlight = ns.IsInFlight and ns.IsInFlight() or false
	local shouldShow = (ns.db.enabled and inFlight) or (not ns.db.locked)

	if shouldShow then
		trackerFrame:Show()
		ns.UpdateTrackerDisplay()
	else
		trackerFrame:Hide()
	end
end

function ns.SetEnabled(enabled)
	if not ns.db then
		return
	end
	ns.db.enabled = enabled and true or false
	ns.UpdateVisibility()
	if ns.RefreshOptions then
		ns.RefreshOptions()
	end
end

function ns.SetLocked(locked)
	if not ns.db then
		return
	end
	ns.db.locked = locked and true or false
	if ns.db.locked then
		previewEarlyLanding = false
	end
	ns.UpdateVisibility()
	if ns.RefreshOptions then
		ns.RefreshOptions()
	end
end

function ns.SetScale(scale)
	if not ns.db then
		return 1.0
	end
	local clamped = ns.Clamp(tonumber(scale) or ns.DEFAULTS.scale, ns.SCALE_MIN, ns.SCALE_MAX)
	clamped = math.floor(clamped * 100 + 0.5) / 100
	ns.db.scale = clamped
	ApplyFrameScale()
	if ns.RefreshOptions then
		ns.RefreshOptions()
	end
	return clamped
end

function ns.SetShowStopMarkers(show)
	if not ns.db then
		return
	end
	ns.db.showStopMarkers = show and true or false
	ns.UpdateTrackerDisplay()
	if ns.RefreshOptions then
		ns.RefreshOptions()
	end
end

function ns.SetShowRequestStop(show)
	if not ns.db then
		return
	end
	ns.db.showRequestStop = show and true or false
	ApplyFrameLayout()
	ns.UpdateTrackerDisplay()
	if ns.RefreshOptions then
		ns.RefreshOptions()
	end
end

function ns.ResetFramePosition()
	if not ns.db then
		return
	end
	local defaults = ns.DEFAULTS.position
	ns.db.position.point = defaults.point
	ns.db.position.relativePoint = defaults.relativePoint
	ns.db.position.x = defaults.x
	ns.db.position.y = defaults.y
	ApplyFramePosition()
	if ns.RefreshOptions then
		ns.RefreshOptions()
	end
end

function ns.GetFramePositionSummary()
	if not ns.db or not ns.db.position then
		return "Unavailable"
	end
	local pos = SanitizePosition(ns.db.position)
	return string.format("%s (%d, %d)", pos.point, pos.x, pos.y)
end

local function CreateExportFrame()
	local template = BackdropTemplateMixin and "BackdropTemplate" or nil
	local modal = CreateFrame("Frame", "GBFlightTrackerExportFrame", UIParent, template)
	modal:SetSize(560, 360)
	modal:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
	modal:SetFrameStrata("DIALOG")
	modal:SetClampedToScreen(true)
	modal:SetMovable(true)
	modal:EnableMouse(true)
	modal:RegisterForDrag("LeftButton")
	if modal.SetDontSavePosition then
		modal:SetDontSavePosition(true)
	end

	if modal.SetBackdrop then
		modal:SetBackdrop({
			bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
			tile = true,
			tileSize = 16,
			edgeSize = 14,
			insets = { left = 4, right = 4, top = 4, bottom = 4 },
		})
		modal:SetBackdropColor(0.06, 0.08, 0.10, 0.96)
		modal:SetBackdropBorderColor(0.20, 0.76, 0.42, 0.95)
	else
		local bg = modal:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		SetSolidColor(bg, 0.06, 0.08, 0.10, 0.96)
		modal.fallbackBg = bg
	end

	modal:SetScript("OnDragStart", function(self)
		self:StartMoving()
	end)
	modal:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		if self.SetUserPlaced then
			self:SetUserPlaced(false)
		end
	end)

	local title = modal:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", modal, "TOPLEFT", 16, -14)
	title:SetText(ns.TITLE .. " - Export Learned Routes")

	local subtitle = modal:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
	subtitle:SetText("Press Ctrl+C to copy, then paste inside ns.DefaultRoutes in DefaultRoutes.lua.")

	local scrollContainer = CreateFrame("Frame", nil, modal)
	scrollContainer:SetPoint("TOPLEFT", modal, "TOPLEFT", 14, -54)
	scrollContainer:SetPoint("BOTTOMRIGHT", modal, "BOTTOMRIGHT", -14, 46)

	local boxBg = scrollContainer:CreateTexture(nil, "BACKGROUND")
	boxBg:SetAllPoints()
	SetSolidColor(boxBg, 0.03, 0.04, 0.05, 0.95)

	local scrollFrame = CreateFrame("ScrollFrame", "GBFlightTrackerExportScroll", scrollContainer, "UIPanelScrollFrameTemplate")
	scrollFrame:SetPoint("TOPLEFT", scrollContainer, "TOPLEFT", 8, -8)
	scrollFrame:SetPoint("BOTTOMRIGHT", scrollContainer, "BOTTOMRIGHT", -28, 8)
	modal.scrollFrame = scrollFrame

	local editBox = CreateFrame("EditBox", "GBFlightTrackerExportEditBox", scrollFrame)
	editBox:SetMultiLine(true)
	editBox:SetAutoFocus(false)
	editBox:SetWidth(490)
	if editBox.SetFontObject then
		editBox:SetFontObject("ChatFontNormal")
	end
	if editBox.SetMaxLetters then
		editBox:SetMaxLetters(0)
	end
	editBox:SetScript("OnEscapePressed", function(self)
		self:ClearFocus()
		modal:Hide()
	end)
	editBox:SetScript("OnTextChanged", function(self, userInput)
		if userInput and self._exportText then
			self:SetText(self._exportText)
			self:HighlightText()
		end
	end)
	scrollFrame:SetScrollChild(editBox)
	modal.editBox = editBox

	scrollContainer:EnableMouse(true)
	scrollContainer:SetScript("OnMouseDown", function()
		editBox:SetFocus()
		editBox:HighlightText()
	end)

	local summaryText = modal:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	summaryText:SetPoint("BOTTOMLEFT", modal, "BOTTOMLEFT", 16, 17)
	summaryText:SetJustifyH("LEFT")
	modal.summaryText = summaryText

	local closeButton = CreateFrame("Button", "GBFlightTrackerExportCloseButton", modal, "UIPanelButtonTemplate")
	closeButton:SetSize(96, 24)
	closeButton:SetPoint("BOTTOMRIGHT", modal, "BOTTOMRIGHT", -14, 12)
	closeButton:SetText("Close")
	closeButton:SetScript("OnClick", function()
		modal:Hide()
	end)
	modal.closeButton = closeButton

	local selectAllButton = CreateFrame("Button", "GBFlightTrackerExportSelectAllButton", modal, "UIPanelButtonTemplate")
	selectAllButton:SetSize(110, 24)
	selectAllButton:SetPoint("RIGHT", closeButton, "LEFT", -8, 0)
	selectAllButton:SetText("Select All")
	selectAllButton:SetScript("OnClick", function()
		editBox:SetFocus()
		editBox:HighlightText()
	end)
	modal.selectAllButton = selectAllButton

	if type(UISpecialFrames) == "table" then
		local alreadyAdded = false
		for i = 1, #UISpecialFrames do
			if UISpecialFrames[i] == "GBFlightTrackerExportFrame" then
				alreadyAdded = true
				break
			end
		end
		if not alreadyAdded then
			UISpecialFrames[#UISpecialFrames + 1] = "GBFlightTrackerExportFrame"
		end
	end

	modal:Hide()
	return modal
end

function ns.ShowExportPopup()
	if not exportFrame then
		exportFrame = CreateExportFrame()
		ns.exportFrame = exportFrame
	end

	local exportText, legCount, routeCount = "", 0, 0
	if ns.FormatExportRoutes then
		exportText, legCount, routeCount = ns.FormatExportRoutes()
	end

	exportFrame.editBox._exportText = exportText
	exportFrame.editBox:SetText(exportText)
	if exportFrame.editBox.SetCursorPosition then
		exportFrame.editBox:SetCursorPosition(0)
	end
	if exportFrame.scrollFrame and exportFrame.scrollFrame.SetVerticalScroll then
		exportFrame.scrollFrame:SetVerticalScroll(0)
	end
	if exportFrame.summaryText then
		exportFrame.summaryText:SetText(string.format("%d direct legs, %d multi-hop routes", legCount or 0, routeCount or 0))
	end

	exportFrame:Show()
	exportFrame.editBox:SetFocus()
	exportFrame.editBox:HighlightText()
end

function ns.InitUI()
	trackerFrame = CreateTrackerFrame()
	ns.trackerFrame = trackerFrame
	ApplyFramePosition()
	ApplyFrameScale()
	ApplyFrameLayout()
	ns.UpdateVisibility()
end
