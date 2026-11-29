local _, ns = ...

local PENDING_TIMEOUT = 10
local UPDATE_INTERVAL = 0.05
local MAX_RELOAD_GAP = 1800
local PROXIMITY_ARRIVAL_DIST = 0.015
local PROXIMITY_DEPART_DELTA = 0.004
local PROXIMITY_PASSBY_DIST = 0.035
local PROXIMITY_PASSBY_DELTA = 0.010
local MIN_SUBZONE_ELAPSED = 4
local MIN_ZONE_JUMP_ELAPSED = 5

local taxiSnapshot = nil
local pendingFlight = nil
local activeFlight = nil
local monitorFrame = nil
local updateAccumulator = 0
local hooksInstalled = false
local classicTooltipHooked = false
local retailMixinHooked = false
local hookedRetailPins = setmetatable({}, { __mode = "k" })
local callingEarlyLanding = false

local function GetNow()
	if type(GetTime) == "function" then
		return GetTime()
	end
	if type(time) == "function" then
		return time()
	end
	return 0
end

local function GetEpoch()
	if type(time) == "function" then
		return time()
	end
	return 0
end

local function SafeZoneName(fn)
	if type(fn) ~= "function" then
		return nil
	end
	local ok, result = pcall(fn)
	if ok and type(result) == "string" and result ~= "" then
		return result
	end
	return nil
end

function ns.IsPlayerOnTaxi()
	if type(UnitOnTaxi) ~= "function" then
		return false
	end
	local ok, onTaxi = pcall(UnitOnTaxi, "player")
	return ok and onTaxi and true or false
end

local function IsPlayerDead()
	if type(UnitIsDeadOrGhost) ~= "function" then
		return false
	end
	local ok, dead = pcall(UnitIsDeadOrGhost, "player")
	return ok and dead and true or false
end

function ns.IsInFlight()
	return activeFlight ~= nil
end

function ns.GetActiveFlight()
	return activeFlight
end

local function SaveReloadSnapshot(now)
	if not ns.db then
		return
	end
	if not activeFlight then
		ns.db.activeFlight = nil
		return
	end

	local stopList = nil
	if activeFlight.route and type(activeFlight.route.stops) == "table" then
		stopList = {}
		for i = 1, #activeFlight.route.stops do
			local s = activeFlight.route.stops[i]
			stopList[i] = {
				name = s.name,
				x = s.x,
				y = s.y,
				mapX = s.mapX,
				mapY = s.mapY,
			}
		end
	end

	ns.db.activeFlight = {
		stops = stopList,
		continentMapID = activeFlight.route and activeFlight.route.continentMapID or nil,
		elapsedAtSave = math.max(0, now - activeFlight.startTime),
		savedEpoch = GetEpoch(),
		earlyLandingRequested = activeFlight.earlyLandingRequested and true or false,
		earlyLandingStopIndex = activeFlight.earlyLandingStopIndex,
		speedMultiplier = activeFlight.speedMultiplier,
		observedLeg = activeFlight.observedLeg or 1,
	}
end

local function TryRestoreReloadSnapshot(now)
	if not ns.db or type(ns.db.activeFlight) ~= "table" then
		return nil
	end
	local snap = ns.db.activeFlight
	local epochNow = GetEpoch()
	local savedEpoch = tonumber(snap.savedEpoch) or 0
	local elapsedAtSave = tonumber(snap.elapsedAtSave) or 0
	local gap = 0
	if epochNow > 0 and savedEpoch > 0 then
		gap = epochNow - savedEpoch
	end

	if gap < 0 or gap > MAX_RELOAD_GAP or elapsedAtSave < 0 or elapsedAtSave > MAX_RELOAD_GAP then
		ns.db.activeFlight = nil
		return nil
	end

	local route = nil
	if type(snap.stops) == "table" and #snap.stops >= 2 and ns.BuildRouteFromStops then
		route = ns.BuildRouteFromStops(snap.stops, snap.continentMapID)
	end

	return {
		route = route,
		startTime = now - (elapsedAtSave + gap),
		earlyLandingRequested = snap.earlyLandingRequested and true or false,
		earlyLandingStopIndex = snap.earlyLandingStopIndex,
		speedMultiplier = (type(snap.speedMultiplier) == "number" and snap.speedMultiplier > 0) and snap.speedMultiplier or nil,
		observedLeg = (type(snap.observedLeg) == "number" and snap.observedLeg >= 1) and math.floor(snap.observedLeg) or 1,
		restoredFromReload = true,
	}
end

local function NormalizeLocation(text)
	if type(text) ~= "string" then
		return nil
	end
	local trimmed = text:match("^%s*(.-)%s*$")
	if not trimmed or trimmed == "" then
		return nil
	end
	local lower = trimmed:lower():gsub("%s+", " ")
	local stripped = lower:gsub("^the%s+", "")
	if stripped ~= "" then
		return stripped
	end
	return lower
end

local function LocationMatches(textA, textB)
	local a = NormalizeLocation(textA)
	local b = NormalizeLocation(textB)
	if not a or not b then
		return false
	end
	if a == b then
		return true
	end
	if #a >= 4 and #b >= 4 then
		if a:find(b, 1, true) or b:find(a, 1, true) then
			return true
		end
	end
	return false
end

local function MatchesStopSubZone(stop, zoneText, subZoneText, minimapText)
	if type(stop) ~= "table" or not stop.shortName then
		return false
	end
	return LocationMatches(subZoneText, stop.shortName)
		or LocationMatches(minimapText, stop.shortName)
		or LocationMatches(zoneText, stop.shortName)
end

local function MatchesStopZone(stop, zoneText)
	if type(stop) ~= "table" or not stop.zoneName or not zoneText then
		return false
	end
	return LocationMatches(zoneText, stop.zoneName)
end

local function GetPlayerContinentXY(continentMapID)
	if not continentMapID or not C_Map or type(C_Map.GetPlayerMapPosition) ~= "function" then
		return nil, nil
	end
	local okPos, pos = pcall(C_Map.GetPlayerMapPosition, continentMapID, "player")
	if not okPos or type(pos) ~= "table" or type(pos.GetXY) ~= "function" then
		return nil, nil
	end
	local okXY, px, py = pcall(pos.GetXY, pos)
	if okXY and type(px) == "number" and type(py) == "number" and (px ~= 0 or py ~= 0) then
		return px, py
	end
	return nil, nil
end

local function AdvanceObservedLeg(flight, completedLeg, transitionElapsed, source)
	if not flight or not flight.route then
		return false
	end
	local numHops = flight.route.numHops or 1
	local nextLeg = math.min(completedLeg + 1, numHops)
	if nextLeg <= (flight.observedLeg or 1) then
		return false
	end

	flight.observedLeg = nextLeg
	flight.legTransitions = flight.legTransitions or {}
	if not flight.legTransitions[completedLeg] then
		flight.legTransitions[completedLeg] = {
			elapsed = transitionElapsed,
			source = source,
		}
	end
	return true
end

local function UpdateLiveLegProgress(now)
	if not activeFlight or not activeFlight.route then
		return false
	end
	local route = activeFlight.route
	local numHops = route.numHops or 1
	if numHops <= 1 then
		return false
	end

	local observedLeg = activeFlight.observedLeg or 1
	if observedLeg >= numHops then
		return false
	end

	local elapsed = math.max(0, (now or GetNow()) - activeFlight.startTime)
	local stops = route.stops
	local stopIndex = observedLeg + 1
	local stop = stops and stops[stopIndex]
	local nextStop = stops and stops[stopIndex + 1]
	if not stop then
		return false
	end

	activeFlight.stopTrackers = activeFlight.stopTrackers or {}
	local tracker = activeFlight.stopTrackers[stopIndex]
	if not tracker then
		tracker = {}
		activeFlight.stopTrackers[stopIndex] = tracker
	end

	-- Layer A: Continent map coordinate proximity / closest-approach pass-by
	local continentMapID = route.continentMapID
	if not continentMapID and ns.GetPlayerContinentMapID then
		continentMapID = ns.GetPlayerContinentMapID()
		route.continentMapID = continentMapID
	end
	if continentMapID and type(stop.mapX) == "number" and type(stop.mapY) == "number" then
		local px, py = GetPlayerContinentXY(continentMapID)
		if px and py then
			local dx = px - stop.mapX
			local dy = py - stop.mapY
			local dist = math.sqrt(dx * dx + dy * dy)
			local distToNext = nil
			if nextStop and type(nextStop.mapX) == "number" and type(nextStop.mapY) == "number" then
				local ndx = px - nextStop.mapX
				local ndy = py - nextStop.mapY
				distToNext = math.sqrt(ndx * ndx + ndy * ndy)
			end

			if not tracker.minDist or dist < tracker.minDist then
				tracker.minDist = dist
				tracker.minDistAt = elapsed
				tracker.distToNextAtMin = distToNext
			end

			if dist <= PROXIMITY_ARRIVAL_DIST then
				tracker.nearStop = true
			end

			if tracker.nearStop and dist >= (tracker.minDist + PROXIMITY_DEPART_DELTA) then
				return AdvanceObservedLeg(activeFlight, observedLeg, tracker.minDistAt or elapsed, "proximity")
			end

			if tracker.minDist <= PROXIMITY_PASSBY_DIST and dist >= (tracker.minDist + PROXIMITY_PASSBY_DELTA) then
				local movingTowardNext = (not distToNext or not tracker.distToNextAtMin) or (distToNext < tracker.distToNextAtMin)
				if movingTowardNext then
					return AdvanceObservedLeg(activeFlight, observedLeg, tracker.minDistAt or elapsed, "proximity")
				end
			end
		end
	end

	-- Layer B & C: Live subzone pass-through and entering next stop's distinct zone
	local zoneText = SafeZoneName(GetZoneText)
	local subZoneText = SafeZoneName(GetSubZoneText)
	local minimapText = SafeZoneName(GetMinimapZoneText)

	if activeFlight.originZoneText and zoneText and not LocationMatches(zoneText, activeFlight.originZoneText) then
		activeFlight.leftOriginZone = true
	end

	if MatchesStopZone(stop, zoneText) then
		tracker.enteredZone = true
	end

	-- SubZone arrival + departure (passing directly over intermediate flight master)
	if elapsed >= MIN_SUBZONE_ELAPSED and MatchesStopSubZone(stop, zoneText, subZoneText, minimapText) then
		if not tracker.inSubZone then
			tracker.inSubZone = true
			tracker.enteredSubZoneAt = elapsed
		end
	elseif tracker.inSubZone then
		local passTime = tracker.enteredSubZoneAt and ((tracker.enteredSubZoneAt + elapsed) * 0.5) or elapsed
		return AdvanceObservedLeg(activeFlight, observedLeg, passTime, "subzone")
	end

	-- Entered next stop's distinct zone (guarantees advancement even if middle stop's subzone wasn't triggered)
	if elapsed >= MIN_ZONE_JUMP_ELAPSED and nextStop and nextStop.zoneName and zoneText then
		if MatchesStopZone(nextStop, zoneText) and not MatchesStopZone(stop, zoneText) then
			local originMatchesNext = activeFlight.originZoneText and MatchesStopZone(nextStop, activeFlight.originZoneText)
			if not originMatchesNext or activeFlight.leftOriginZone or tracker.enteredZone then
				return AdvanceObservedLeg(activeFlight, observedLeg, elapsed, "zone")
			end
		end
	end

	return false
end

local function ComputeCurrentLeg(plan, route, elapsed, observedLeg)
	local numHops = (route and route.numHops) or 1
	local currentLeg = math.max(1, tonumber(observedLeg) or 1)

	if plan and plan.stopMarkers and #plan.stopMarkers > 0 then
		local timeLeg = 1
		for i = 1, #plan.stopMarkers do
			local marker = plan.stopMarkers[i]
			if type(marker.arrivalTime) == "number" and elapsed >= marker.arrivalTime then
				timeLeg = i + 1
			else
				break
			end
		end
		if timeLeg > currentLeg then
			currentLeg = timeLeg
		end
	end

	if currentLeg > numHops then
		currentLeg = numHops
	end
	return currentLeg, numHops
end

function ns.GetFlightProgress(now)
	if not activeFlight then
		return nil
	end
	local currentTime = now or GetNow()
	local elapsed = math.max(0, currentTime - activeFlight.startTime)
	local route = activeFlight.route
	local plan = activeFlight.plan
	local currentLeg, numHops = ComputeCurrentLeg(plan, route, elapsed, activeFlight.observedLeg)

	local originShort = (route and route.originShort) or activeFlight.fallbackOrigin or "Origin"
	local destShort = (route and route.destShort) or "In Flight"
	local effectiveDestShort = destShort

	local earlyRequested = activeFlight.earlyLandingRequested and true or false
	local earlyStopIndex = activeFlight.earlyLandingStopIndex
	local earlyStopShort = nil
	if earlyRequested and route and route.stops and earlyStopIndex and route.stops[earlyStopIndex] then
		earlyStopShort = route.stops[earlyStopIndex].shortName
		effectiveDestShort = earlyStopShort
	end

	-- Determine next stop and time to next stop
	local nextStopIndex = math.min(currentLeg + 1, (route and route.stops and #route.stops) or 2)
	local nextStopName = destShort
	local nextStopShort = destShort
	local nextStopIsFinal = (currentLeg >= numHops)
	if route and route.stops and route.stops[nextStopIndex] then
		nextStopName = route.stops[nextStopIndex].name
		nextStopShort = route.stops[nextStopIndex].shortName
	end

	local nextStopArrival = nil
	if plan then
		if currentLeg < numHops and plan.stopMarkers[currentLeg] then
			nextStopArrival = plan.stopMarkers[currentLeg].arrivalTime
		elseif plan.known and type(plan.totalDuration) == "number" then
			nextStopArrival = plan.totalDuration
		end
	end

	local nextStopRemaining = nil
	if type(nextStopArrival) == "number" then
		nextStopRemaining = math.max(0, nextStopArrival - elapsed)
	end

	-- Determine total duration & remaining (adjust for early landing if target stop time is known)
	local known = plan and plan.known or false
	local fullDuration = (plan and plan.totalDuration) or nil
	local effectiveTotalDuration = fullDuration
	if earlyRequested and earlyStopIndex and plan and plan.stopMarkers then
		if earlyStopIndex < (route and #route.stops or 2) then
			local marker = plan.stopMarkers[earlyStopIndex - 1]
			if marker and type(marker.arrivalTime) == "number" then
				effectiveTotalDuration = marker.arrivalTime
				known = true
			end
		end
	end

	local totalRemaining = nil
	local progress = 0
	if known and type(effectiveTotalDuration) == "number" and effectiveTotalDuration > 0 then
		totalRemaining = math.max(0, effectiveTotalDuration - elapsed)
		if fullDuration and fullDuration > 0 then
			progress = ns.Clamp(elapsed / fullDuration, 0, 1)
		else
			progress = ns.Clamp(elapsed / effectiveTotalDuration, 0, 1)
		end
	else
		-- Smooth pulsing/progress visual when learning an unknown route
		progress = (elapsed % 12) / 12
	end

	-- Enrich stop markers with runtime state
	local markers = {}
	if plan and type(plan.stopMarkers) == "table" then
		for i = 1, #plan.stopMarkers do
			local m = plan.stopMarkers[i]
			local state = "upcoming"
			local remaining = nil
			if type(m.arrivalTime) == "number" then
				remaining = math.max(0, m.arrivalTime - elapsed)
			end

			local isPassed = (m.legIndex < currentLeg) or (type(m.arrivalTime) == "number" and elapsed >= m.arrivalTime)
			if earlyRequested and earlyStopIndex then
				if m.stopIndex == earlyStopIndex then
					state = "earlyTarget"
				elseif m.stopIndex > earlyStopIndex then
					state = "skipped"
				elseif isPassed then
					state = "passed"
				else
					state = "upcoming"
				end
			else
				if isPassed then
					state = "passed"
				elseif m.legIndex == currentLeg then
					state = "next"
				else
					state = "upcoming"
				end
			end

			markers[i] = {
				stopIndex = m.stopIndex,
				legIndex = m.legIndex,
				name = m.name,
				shortName = m.shortName,
				fraction = m.fraction,
				arrivalTime = m.arrivalTime,
				legDuration = m.legDuration,
				remaining = remaining,
				state = state,
			}
		end
	end

	return {
		inFlight = true,
		preview = false,
		known = known,
		elapsed = elapsed,
		totalDuration = effectiveTotalDuration,
		fullDuration = fullDuration,
		totalRemaining = totalRemaining,
		progress = progress,
		currentLeg = currentLeg,
		numHops = numHops,
		originShort = originShort,
		destShort = destShort,
		effectiveDestShort = effectiveDestShort,
		nextStopName = nextStopName,
		nextStopShort = nextStopShort,
		nextStopRemaining = nextStopRemaining,
		nextStopIsFinal = nextStopIsFinal or (earlyRequested and earlyStopIndex == nextStopIndex),
		stopMarkers = markers,
		earlyLandingRequested = earlyRequested,
		earlyLandingStopIndex = earlyStopIndex,
		earlyLandingStopShort = earlyStopShort,
		speedMultiplier = activeFlight.speedMultiplier or 1.0,
		canRequestEarlyLanding = type(TaxiRequestEarlyLanding) == "function",
	}
end

local function MarkEarlyLandingRequested()
	if not activeFlight then
		return
	end
	if activeFlight.earlyLandingRequested then
		return
	end

	local now = GetNow()
	local elapsed = math.max(0, now - activeFlight.startTime)
	local currentLeg = ComputeCurrentLeg(activeFlight.plan, activeFlight.route, elapsed, activeFlight.observedLeg)
	local maxStop = (activeFlight.route and activeFlight.route.stops and #activeFlight.route.stops) or 2
	activeFlight.earlyLandingRequested = true
	activeFlight.earlyLandingStopIndex = math.min(currentLeg + 1, maxStop)
	SaveReloadSnapshot(now)

	if ns.UpdateTrackerDisplay then
		ns.UpdateTrackerDisplay()
	end
end

function ns.RequestEarlyLanding()
	-- Allow testing the button smoothly in unlocked preview mode without calling WoW API
	if not activeFlight then
		if ns.db and not ns.db.locked and ns.TogglePreviewEarlyLanding then
			ns.TogglePreviewEarlyLanding()
			return true
		end
		ns.Print("You are not currently on a flight path.")
		return false
	end

	if activeFlight.earlyLandingRequested then
		return true
	end

	if not ns.IsPlayerOnTaxi() then
		return false
	end

	if type(TaxiRequestEarlyLanding) ~= "function" then
		ns.Print("Early landing API is unavailable on this client.")
		return false
	end

	callingEarlyLanding = true
	local ok, err = pcall(TaxiRequestEarlyLanding)
	callingEarlyLanding = false

	if not ok then
		ns.Print("Unable to request early landing: " .. tostring(err))
		return false
	end

	MarkEarlyLandingRequested()
	return true
end

local function OnExternalEarlyLanding()
	if callingEarlyLanding then
		return
	end
	if activeFlight or ns.IsPlayerOnTaxi() then
		MarkEarlyLandingRequested()
	end
end

local function StartFlight(now, restored)
	if activeFlight then
		return
	end

	local route = nil
	local startTime = now
	local earlyRequested = false
	local earlyStopIndex = nil
	local speedMultiplier = nil

	if restored then
		route = restored.route
		startTime = restored.startTime or now
		earlyRequested = restored.earlyLandingRequested and true or false
		earlyStopIndex = restored.earlyLandingStopIndex
		speedMultiplier = restored.speedMultiplier
	elseif pendingFlight and (now - pendingFlight.clickedAt) <= PENDING_TIMEOUT then
		route = pendingFlight.route
		startTime = now
	end

	pendingFlight = nil

	if not speedMultiplier and ns.GetFlightSpeedMultiplier then
		speedMultiplier = ns.GetFlightSpeedMultiplier()
	end
	speedMultiplier = speedMultiplier or 1.0

	local plan = route and ns.ResolveFlightPlan and ns.ResolveFlightPlan(route, speedMultiplier) or {
		known = false,
		totalDuration = nil,
		legDurations = {},
		stopMarkers = {},
		speedMultiplier = speedMultiplier,
	}

	local observedLeg = (restored and restored.observedLeg) or 1

	activeFlight = {
		route = route,
		plan = plan,
		startTime = startTime,
		earlyLandingRequested = earlyRequested,
		earlyLandingStopIndex = earlyStopIndex,
		speedMultiplier = speedMultiplier,
		observedLeg = observedLeg,
		legTransitions = {},
		stopTrackers = {},
		originZoneText = SafeZoneName(GetZoneText),
		leftOriginZone = false,
		fallbackOrigin = SafeZoneName(GetSubZoneText) or SafeZoneName(GetZoneText) or "Origin",
	}

	SaveReloadSnapshot(now)

	if ns.UpdateVisibility then
		ns.UpdateVisibility()
	end
	if ns.UpdateTrackerDisplay then
		ns.UpdateTrackerDisplay()
	end
end

local function EndFlight(now)
	if not activeFlight then
		return
	end

	local finished = activeFlight
	activeFlight = nil

	if ns.db then
		ns.db.activeFlight = nil
	end

	local actualDuration = now - finished.startTime
	if not IsPlayerDead() and finished.route and ns.RecordFlightCompletion then
		local zone = SafeZoneName(GetZoneText)
		local subZone = SafeZoneName(GetSubZoneText)
		local saved = ns.RecordFlightCompletion(finished, actualDuration, zone, subZone)
		if saved and ns.RefreshOptions then
			ns.RefreshOptions()
		end
	end

	if ns.UpdateVisibility then
		ns.UpdateVisibility()
	end
	if ns.UpdateTrackerDisplay then
		ns.UpdateTrackerDisplay()
	end
end

function ns.RefreshActiveFlightSpeed()
	if activeFlight and ns.GetFlightSpeedMultiplier then
		local mult = ns.GetFlightSpeedMultiplier()
		activeFlight.speedMultiplier = mult
		if activeFlight.route and ns.ResolveFlightPlan then
			activeFlight.plan = ns.ResolveFlightPlan(activeFlight.route, mult)
		end
		SaveReloadSnapshot(GetNow())
	end
	if ns.UpdateTrackerDisplay then
		ns.UpdateTrackerDisplay()
	end
end

local function SyncFlightState()
	local now = GetNow()
	local onTaxi = ns.IsPlayerOnTaxi()

	if onTaxi and not activeFlight then
		local restored = nil
		if not pendingFlight or (now - pendingFlight.clickedAt) > PENDING_TIMEOUT then
			restored = TryRestoreReloadSnapshot(now)
		end
		StartFlight(now, restored)
	elseif not onTaxi and activeFlight then
		EndFlight(now)
	elseif not onTaxi and not activeFlight then
		if pendingFlight and (now - pendingFlight.clickedAt) > PENDING_TIMEOUT then
			pendingFlight = nil
		end
	end
end

local function OnTakeTaxiNode(slot)
	if not ns.BuildRouteForSlot then
		return
	end
	local route = ns.BuildRouteForSlot(slot, taxiSnapshot)
	if route then
		pendingFlight = {
			route = route,
			clickedAt = GetNow(),
		}
		updateAccumulator = 0
	end
end

local function OnMonitorUpdate(_, elapsed)
	-- Fast exit when idle (not on taxi and no pending click)
	if not activeFlight and not pendingFlight then
		return
	end

	updateAccumulator = updateAccumulator + (elapsed or 0)
	if updateAccumulator < UPDATE_INTERVAL then
		return
	end
	updateAccumulator = 0

	SyncFlightState()
	if activeFlight then
		if UpdateLiveLegProgress(GetNow()) then
			SaveReloadSnapshot(GetNow())
		end
		if ns.UpdateTrackerDisplay then
			ns.UpdateTrackerDisplay()
		end
	end
end

local function IsGameTooltipUsable()
	if not GameTooltip then
		return false
	end
	if GameTooltip.IsForbidden and GameTooltip:IsForbidden() then
		return false
	end
	return type(GameTooltip.AddLine) == "function" and type(GameTooltip.Show) == "function"
end

function ns.AppendFlightTimeTooltip(slot)
	if ns.db and not ns.db.enabled then
		return false
	end
	if type(slot) ~= "number" or slot <= 0 then
		return false
	end
	if not IsGameTooltipUsable() or not ns.GetRouteTooltipInfo then
		return false
	end

	if (not taxiSnapshot or taxiSnapshot.numNodes == 0) and ns.CaptureTaxiMapNodes then
		taxiSnapshot = ns.CaptureTaxiMapNodes()
	end

	local info = ns.GetRouteTooltipInfo(slot, taxiSnapshot)
	if not info or not info.text then
		return false
	end

	if info.status == "known" then
		GameTooltip:AddLine(info.text, 0.25, 0.85, 0.45)
		GameTooltip:Show()
		return true
	elseif info.status == "partial" then
		GameTooltip:AddLine(info.text, 0.95, 0.78, 0.30)
		GameTooltip:Show()
		return true
	end

	return false
end

local function OnTaxiNodeButtonEnter(button)
	if type(button) ~= "table" or type(button.GetID) ~= "function" then
		return
	end
	local ok, slot = pcall(button.GetID, button)
	if ok and type(slot) == "number" and slot > 0 then
		ns.AppendFlightTimeTooltip(slot)
	end
end

local function ExtractRetailPinSlot(pin)
	if type(pin) ~= "table" then
		return nil
	end
	if type(pin.taxiNodeData) == "table" and type(pin.taxiNodeData.slotIndex) == "number" then
		return pin.taxiNodeData.slotIndex
	end
	if type(pin.slotIndex) == "number" then
		return pin.slotIndex
	end
	if type(pin.GetID) == "function" then
		local ok, id = pcall(pin.GetID, pin)
		if ok and type(id) == "number" and id > 0 then
			return id
		end
	end
	return nil
end

local function OnRetailFlightMapPinEnter(pin)
	local slot = ExtractRetailPinSlot(pin)
	if slot then
		ns.AppendFlightTimeTooltip(slot)
	end
end

local function TryHookClassicTaxiTooltip()
	if classicTooltipHooked or type(hooksecurefunc) ~= "function" then
		return
	end
	if type(TaxiNodeOnButtonEnter) == "function" then
		classicTooltipHooked = true
		hooksecurefunc("TaxiNodeOnButtonEnter", OnTaxiNodeButtonEnter)
	end
end

local function HookExistingRetailPins()
	if type(FlightMapFrame) ~= "table" or type(FlightMapFrame.EnumerateAllPins) ~= "function" then
		return
	end
	local okIter, iter, state, init = pcall(FlightMapFrame.EnumerateAllPins, FlightMapFrame)
	if not okIter or type(iter) ~= "function" then
		return
	end
	local mixinMethod = type(FlightMap_FlightPointPinMixin) == "table" and FlightMap_FlightPointPinMixin.OnMouseEnter or nil
	for pin in iter, state, init do
		if type(pin) == "table" and not hookedRetailPins[pin] and ExtractRetailPinSlot(pin) then
			if type(pin.OnMouseEnter) == "function" then
				-- Skip if already sharing the hooked mixin method
				if not (retailMixinHooked and mixinMethod and pin.OnMouseEnter == mixinMethod) then
					hookedRetailPins[pin] = true
					hooksecurefunc(pin, "OnMouseEnter", OnRetailFlightMapPinEnter)
				end
			elseif type(pin.HookScript) == "function" then
				hookedRetailPins[pin] = true
				pcall(pin.HookScript, pin, "OnEnter", OnRetailFlightMapPinEnter)
			end
		end
	end
end

local function TryHookRetailFlightMap()
	if type(hooksecurefunc) ~= "function" then
		return
	end
	if not retailMixinHooked and type(FlightMap_FlightPointPinMixin) == "table" and type(FlightMap_FlightPointPinMixin.OnMouseEnter) == "function" then
		retailMixinHooked = true
		hooksecurefunc(FlightMap_FlightPointPinMixin, "OnMouseEnter", OnRetailFlightMapPinEnter)
	end
	HookExistingRetailPins()
end

local function OnMonitorEvent(self, event, arg1)
	if event == "ADDON_LOADED" then
		if arg1 == "Blizzard_FlightMap" then
			TryHookRetailFlightMap()
			if retailMixinHooked then
				self:UnregisterEvent("ADDON_LOADED")
			end
		end
	elseif event == "TAXIMAP_OPENED" then
		TryHookClassicTaxiTooltip()
		TryHookRetailFlightMap()
		if ns.CaptureTaxiMapNodes then
			taxiSnapshot = ns.CaptureTaxiMapNodes()
		end
	elseif event == "TAXIMAP_CLOSED" then
		SyncFlightState()
	elseif event == "PLAYER_CONTROL_LOST" or event == "PLAYER_CONTROL_GAINED" then
		SyncFlightState()
	elseif event == "UNIT_FLAGS" then
		if arg1 == "player" then
			SyncFlightState()
		end
	elseif event == "ZONE_CHANGED" or event == "ZONE_CHANGED_NEW_AREA" or event == "ZONE_CHANGED_INDOORS" then
		if activeFlight then
			if UpdateLiveLegProgress(GetNow()) then
				SaveReloadSnapshot(GetNow())
			end
			if ns.UpdateTrackerDisplay then
				ns.UpdateTrackerDisplay()
			end
		end
	elseif event == "PLAYER_ENTERING_WORLD" then
		if ns.IsPlayerOnTaxi() then
			SyncFlightState()
		else
			if activeFlight then
				EndFlight(GetNow())
			elseif ns.db then
				ns.db.activeFlight = nil
			end
			if ns.UpdateVisibility then
				ns.UpdateVisibility()
			end
		end
	elseif event == "PLAYER_LEAVING_WORLD" then
		if activeFlight then
			SaveReloadSnapshot(GetNow())
		end
	end
end

function ns.InitTracker()
	if not hooksInstalled and type(hooksecurefunc) == "function" then
		hooksInstalled = true
		if type(TakeTaxiNode) == "function" then
			hooksecurefunc("TakeTaxiNode", OnTakeTaxiNode)
		end
		if type(TaxiRequestEarlyLanding) == "function" then
			hooksecurefunc("TaxiRequestEarlyLanding", OnExternalEarlyLanding)
		end
	end

	TryHookClassicTaxiTooltip()
	TryHookRetailFlightMap()

	if not monitorFrame then
		monitorFrame = CreateFrame("Frame", "GBFlightTrackerMonitor", UIParent)
		if not retailMixinHooked then
			monitorFrame:RegisterEvent("ADDON_LOADED")
		end
		monitorFrame:RegisterEvent("TAXIMAP_OPENED")
		monitorFrame:RegisterEvent("TAXIMAP_CLOSED")
		monitorFrame:RegisterEvent("PLAYER_CONTROL_LOST")
		monitorFrame:RegisterEvent("PLAYER_CONTROL_GAINED")
		monitorFrame:RegisterEvent("UNIT_FLAGS")
		monitorFrame:RegisterEvent("ZONE_CHANGED")
		monitorFrame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
		monitorFrame:RegisterEvent("ZONE_CHANGED_INDOORS")
		monitorFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
		monitorFrame:RegisterEvent("PLAYER_LEAVING_WORLD")
		monitorFrame:SetScript("OnEvent", OnMonitorEvent)
		monitorFrame:SetScript("OnUpdate", OnMonitorUpdate)
	end

	-- Handle /reload or late addon load while already in flight
	SyncFlightState()
end
