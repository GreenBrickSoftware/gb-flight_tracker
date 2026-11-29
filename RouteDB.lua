local _, ns = ...

local MIN_VALID_DURATION = 2
local MAX_VALID_DURATION = 3600
local MAX_AVG_WEIGHT = 4

local function SafeCall(fn, ...)
	if type(fn) ~= "function" then
		return false
	end
	return pcall(fn, ...)
end

local function RoundTenths(num)
	return math.floor(num * 10 + 0.5) / 10
end

local function NormalizeNodeName(name)
	if type(name) ~= "string" then
		return nil
	end
	local trimmed = name:match("^%s*(.-)%s*$")
	if not trimmed or trimmed == "" then
		return nil
	end
	return trimmed:gsub("%s+", " ")
end

function ns.ShortNodeName(name)
	local normalized = NormalizeNodeName(name)
	if not normalized then
		return "Unknown"
	end
	local short = normalized:match("^([^,]+)")
	if short and short ~= "" then
		return short:match("^%s*(.-)%s*$")
	end
	return normalized
end

function ns.StopZoneName(name)
	local normalized = NormalizeNodeName(name)
	if not normalized then
		return nil
	end
	local zonePart = normalized:match(",%s*(.+)$")
	if zonePart and zonePart ~= "" then
		return zonePart:match("^%s*(.-)%s*$")
	end
	return nil
end

function ns.GetPlayerContinentMapID()
	if not C_Map or type(C_Map.GetBestMapForUnit) ~= "function" then
		return nil
	end
	local ok, mapID = SafeCall(C_Map.GetBestMapForUnit, "player")
	if not ok or type(mapID) ~= "number" or mapID <= 0 then
		return nil
	end
	if type(C_Map.GetMapInfo) ~= "function" then
		return mapID
	end
	local current = mapID
	for _ = 1, 8 do
		local okInfo, info = SafeCall(C_Map.GetMapInfo, current)
		if not okInfo or type(info) ~= "table" then
			break
		end
		if info.mapType == 2 then
			return current
		end
		if type(info.parentMapID) ~= "number" or info.parentMapID <= 0 or info.parentMapID == current then
			break
		end
		current = info.parentMapID
	end
	return mapID
end

function ns.BuildRouteKey(stops)
	if type(stops) ~= "table" or #stops < 2 then
		return nil
	end
	local parts = {}
	for i = 1, #stops do
		local name = type(stops[i]) == "table" and stops[i].name or stops[i]
		name = NormalizeNodeName(name)
		if not name then
			return nil
		end
		parts[i] = name
	end
	return table.concat(parts, "|")
end

local function ComputeDistance(nodeA, nodeB)
	if type(nodeA) ~= "table" or type(nodeB) ~= "table" then
		return 0
	end
	if type(nodeA.x) ~= "number" or type(nodeA.y) ~= "number" then
		return 0
	end
	if type(nodeB.x) ~= "number" or type(nodeB.y) ~= "number" then
		return 0
	end
	local dx = nodeB.x - nodeA.x
	local dy = nodeB.y - nodeA.y
	return math.sqrt(dx * dx + dy * dy)
end

local function FindNearestNode(nodesBySlot, targetX, targetY)
	if type(nodesBySlot) ~= "table" or type(targetX) ~= "number" or type(targetY) ~= "number" then
		return nil
	end
	local bestNode = nil
	local bestDistSq = nil
	for _, node in pairs(nodesBySlot) do
		if type(node.x) == "number" and type(node.y) == "number" then
			local dx = node.x - targetX
			local dy = node.y - targetY
			local distSq = dx * dx + dy * dy
			if not bestDistSq or distSq < bestDistSq then
				bestDistSq = distSq
				bestNode = node
			end
		end
	end
	if bestNode and bestDistSq and bestDistSq <= 0.01 then
		return bestNode
	end
	return nil
end

local function EnrichNodesWithContinentCoords(snapshot, continentMapID)
	if not continentMapID or not C_TaxiMap or type(C_TaxiMap.GetAllTaxiNodes) ~= "function" then
		return
	end
	local okList, taxiNodes = SafeCall(C_TaxiMap.GetAllTaxiNodes, continentMapID)
	if not okList or type(taxiNodes) ~= "table" then
		return
	end

	local byName = {}
	for _, node in pairs(snapshot.nodesBySlot) do
		if node.name then
			byName[node.name] = node
		end
	end

	for _, info in ipairs(taxiNodes) do
		if type(info) == "table" and info.position and type(info.position.GetXY) == "function" then
			local okXY, mx, my = SafeCall(info.position.GetXY, info.position)
			if okXY and type(mx) == "number" and type(my) == "number" then
				local target = (info.slotIndex and snapshot.nodesBySlot[info.slotIndex]) or nil
				if not target then
					local name = NormalizeNodeName(info.name)
					target = name and byName[name] or nil
				end
				if target then
					target.mapX = mx
					target.mapY = my
				end
			end
		end
	end
end

function ns.CaptureTaxiMapNodes()
	local continentMapID = ns.GetPlayerContinentMapID()
	local snapshot = {
		nodesBySlot = {},
		currentSlot = nil,
		numNodes = 0,
		continentMapID = continentMapID,
	}

	local okNum, numNodes = SafeCall(NumTaxiNodes)
	if okNum and type(numNodes) == "number" and numNodes > 0 then
		snapshot.numNodes = numNodes
		for slot = 1, numNodes do
			local okName, rawName = SafeCall(TaxiNodeName, slot)
			local name = okName and NormalizeNodeName(rawName) or nil
			local okType, nodeType = SafeCall(TaxiNodeGetType, slot)
			local okPos, x, y = SafeCall(TaxiNodePosition, slot)

			if name then
				local node = {
					slot = slot,
					name = name,
					shortName = ns.ShortNodeName(name),
					zoneName = ns.StopZoneName(name),
					nodeType = okType and nodeType or nil,
					x = (okPos and type(x) == "number") and x or nil,
					y = (okPos and type(y) == "number") and y or nil,
				}
				snapshot.nodesBySlot[slot] = node
				if node.nodeType == "CURRENT" then
					snapshot.currentSlot = slot
				end
			end
		end
		EnrichNodesWithContinentCoords(snapshot, continentMapID)
		return snapshot
	end

	-- Optional Retail fallback if C_TaxiMap is present and NumTaxiNodes returned 0
	if C_TaxiMap and type(C_TaxiMap.GetAllTaxiNodes) == "function" then
		local mapID = nil
		if type(GetTaxiMapID) == "function" then
			local okMap, id = SafeCall(GetTaxiMapID)
			if okMap and id then
				mapID = id
			end
		end
		mapID = mapID or continentMapID
		if mapID then
			snapshot.continentMapID = snapshot.continentMapID or mapID
			local okList, taxiNodes = SafeCall(C_TaxiMap.GetAllTaxiNodes, mapID)
			if okList and type(taxiNodes) == "table" then
				for _, info in ipairs(taxiNodes) do
					local slot = info.slotIndex
					local name = NormalizeNodeName(info.name)
					if slot and name then
						local x, y
						if info.position and type(info.position.GetXY) == "function" then
							local okXY, px, py = SafeCall(info.position.GetXY, info.position)
							if okXY then
								x, y = px, py
							end
						end
						local nodeType = nil
						if info.state == 0 or info.state == "CURRENT" then
							nodeType = "CURRENT"
							snapshot.currentSlot = slot
						elseif info.state == 1 or info.state == "REACHABLE" then
							nodeType = "REACHABLE"
						end
						snapshot.nodesBySlot[slot] = {
							slot = slot,
							name = name,
							shortName = ns.ShortNodeName(name),
							zoneName = ns.StopZoneName(name),
							nodeType = nodeType,
							x = x,
							y = y,
							mapX = (mapID == continentMapID) and x or nil,
							mapY = (mapID == continentMapID) and y or nil,
						}
						snapshot.numNodes = snapshot.numNodes + 1
					end
				end
				if mapID ~= continentMapID and continentMapID then
					EnrichNodesWithContinentCoords(snapshot, continentMapID)
				end
			end
		end
	end

	return snapshot
end

local function CloneNode(node)
	if type(node) ~= "table" then
		return nil
	end
	return {
		slot = node.slot,
		name = node.name,
		shortName = node.shortName or ns.ShortNodeName(node.name),
		zoneName = node.zoneName or ns.StopZoneName(node.name),
		x = node.x,
		y = node.y,
		mapX = node.mapX,
		mapY = node.mapY,
	}
end

local function ResolveHopNode(destSlot, hopIndex, isStart, nodesBySlot)
	-- Preferred: TaxiGetNodeSlot(slot, hopIndex, isStart)
	if type(TaxiGetNodeSlot) == "function" then
		local okSlot, hopSlot = SafeCall(TaxiGetNodeSlot, destSlot, hopIndex, isStart)
		if okSlot and type(hopSlot) == "number" and hopSlot > 0 then
			if nodesBySlot[hopSlot] then
				return CloneNode(nodesBySlot[hopSlot])
			end
			local okName, rawName = SafeCall(TaxiNodeName, hopSlot)
			local name = okName and NormalizeNodeName(rawName) or nil
			if name then
				local okPos, x, y = SafeCall(TaxiNodePosition, hopSlot)
				return {
					slot = hopSlot,
					name = name,
					shortName = ns.ShortNodeName(name),
					x = (okPos and type(x) == "number") and x or nil,
					y = (okPos and type(y) == "number") and y or nil,
				}
			end
		end
	end

	-- Fallback: match TaxiGetSrcX/Y or TaxiGetDestX/Y against taxi map coordinates
	local xFn = isStart and TaxiGetSrcX or TaxiGetDestX
	local yFn = isStart and TaxiGetSrcY or TaxiGetDestY
	if type(xFn) == "function" and type(yFn) == "function" then
		local okX, px = SafeCall(xFn, destSlot, hopIndex)
		local okY, py = SafeCall(yFn, destSlot, hopIndex)
		if okX and okY and type(px) == "number" and type(py) == "number" then
			local matched = FindNearestNode(nodesBySlot, px, py)
			if matched then
				return CloneNode(matched)
			end
		end
	end

	return nil
end

function ns.BuildRouteForSlot(destSlot, taxiSnapshot)
	if type(destSlot) ~= "number" or destSlot <= 0 then
		return nil
	end

	local snapshot = taxiSnapshot
	if not snapshot or not snapshot.nodesBySlot or snapshot.numNodes == 0 then
		snapshot = ns.CaptureTaxiMapNodes()
	end
	local nodesBySlot = snapshot.nodesBySlot or {}

	local destNode = nodesBySlot[destSlot] and CloneNode(nodesBySlot[destSlot]) or nil
	if not destNode then
		local okName, rawName = SafeCall(TaxiNodeName, destSlot)
		local name = okName and NormalizeNodeName(rawName) or nil
		if not name then
			return nil
		end
		local okPos, x, y = SafeCall(TaxiNodePosition, destSlot)
		destNode = {
			slot = destSlot,
			name = name,
			shortName = ns.ShortNodeName(name),
			x = (okPos and type(x) == "number") and x or nil,
			y = (okPos and type(y) == "number") and y or nil,
		}
	end

	-- Ignore clicks on CURRENT or NONE slots
	local okType, destType = SafeCall(TaxiNodeGetType, destSlot)
	if okType and (destType == "CURRENT" or destType == "NONE" or destType == "DISTANT") then
		return nil
	end

	local originNode = nil
	if snapshot.currentSlot and nodesBySlot[snapshot.currentSlot] then
		originNode = CloneNode(nodesBySlot[snapshot.currentSlot])
	end
	if not originNode then
		originNode = ResolveHopNode(destSlot, 1, true, nodesBySlot)
	end
	if not originNode then
		local fallbackOrigin = (type(GetSubZoneText) == "function" and NormalizeNodeName(GetSubZoneText()))
			or (type(GetZoneText) == "function" and NormalizeNodeName(GetZoneText()))
			or "Origin"
		originNode = {
			name = fallbackOrigin,
			shortName = ns.ShortNodeName(fallbackOrigin),
		}
	end

	if originNode.name == destNode.name then
		return nil
	end

	local numHops = 1
	local okRoutes, rawRoutes = SafeCall(GetNumRoutes, destSlot)
	if okRoutes and type(rawRoutes) == "number" and rawRoutes >= 1 then
		numHops = math.floor(rawRoutes)
	end

	local stops = { originNode }
	if numHops > 1 then
		for hop = 1, numHops do
			local hopEnd = ResolveHopNode(destSlot, hop, false, nodesBySlot)
			if hopEnd and hopEnd.name ~= stops[#stops].name then
				stops[#stops + 1] = hopEnd
			end
		end
	end

	if stops[#stops].name ~= destNode.name then
		stops[#stops + 1] = destNode
	end

	if #stops < 2 then
		return nil
	end

	return ns.BuildRouteFromStops(stops, snapshot.continentMapID)
end

function ns.BuildRouteFromStops(stops, continentMapID)
	if type(stops) ~= "table" or #stops < 2 then
		return nil
	end

	local cleanStops = {}
	for i = 1, #stops do
		local s = stops[i]
		local name = type(s) == "table" and NormalizeNodeName(s.name) or NormalizeNodeName(s)
		if name then
			if #cleanStops == 0 or cleanStops[#cleanStops].name ~= name then
				cleanStops[#cleanStops + 1] = {
					name = name,
					shortName = ns.ShortNodeName(name),
					zoneName = (type(s) == "table" and s.zoneName) or ns.StopZoneName(name),
					x = type(s) == "table" and s.x or nil,
					y = type(s) == "table" and s.y or nil,
					mapX = type(s) == "table" and s.mapX or nil,
					mapY = type(s) == "table" and s.mapY or nil,
				}
			end
		end
	end

	if #cleanStops < 2 then
		return nil
	end

	local legs = {}
	for i = 1, #cleanStops - 1 do
		local a = cleanStops[i]
		local b = cleanStops[i + 1]
		legs[i] = {
			index = i,
			from = a.name,
			to = b.name,
			fromShort = a.shortName,
			toShort = b.shortName,
			dist = ComputeDistance(a, b),
		}
	end

	return {
		stops = cleanStops,
		legs = legs,
		routeKey = ns.BuildRouteKey(cleanStops),
		origin = cleanStops[1].name,
		originShort = cleanStops[1].shortName,
		dest = cleanStops[#cleanStops].name,
		destShort = cleanStops[#cleanStops].shortName,
		numHops = #legs,
		continentMapID = continentMapID,
	}
end

local DEFAULT_ROUTE_SEP = " -> "
local SPELL_RIDE_LIKE_THE_WIND = 117983
local ACHIEVEMENT_KHAZ_ALGAR_FLIGHT_MASTER = 40430

local function HasPlayerAuraByName(targetName)
	if type(targetName) ~= "string" or targetName == "" then
		return false
	end

	if C_UnitAuras then
		if type(C_UnitAuras.GetAuraDataBySpellName) == "function" then
			local ok, aura = pcall(C_UnitAuras.GetAuraDataBySpellName, "player", targetName, "HELPFUL")
			if ok and aura then
				return true
			end
		end
		if type(C_UnitAuras.GetBuffDataByIndex) == "function" then
			for i = 1, 40 do
				local ok, aura = pcall(C_UnitAuras.GetBuffDataByIndex, "player", i)
				if not ok or type(aura) ~= "table" then
					break
				end
				if aura.name == targetName then
					return true
				end
			end
		end
	end

	if type(UnitBuff) == "function" then
		for i = 1, 40 do
			local ok, name = pcall(UnitBuff, "player", i)
			if not ok or not name then
				break
			end
			if name == targetName then
				return true
			end
		end
	end

	return false
end

local function HasPlayerSpell(spellID)
	if type(spellID) ~= "number" or spellID <= 0 then
		return false
	end
	if type(IsPlayerSpell) == "function" then
		local ok, known = pcall(IsPlayerSpell, spellID)
		if ok and known then
			return true
		end
	end
	if type(IsSpellKnown) == "function" then
		local ok, known = pcall(IsSpellKnown, spellID)
		if ok and known then
			return true
		end
	end
	return false
end

local function FindSpellIDByName(spellName)
	if type(spellName) ~= "string" or spellName == "" then
		return nil
	end
	if C_Spell and type(C_Spell.GetSpellInfo) == "function" then
		local ok, info = pcall(C_Spell.GetSpellInfo, spellName)
		if ok and type(info) == "table" and type(info.spellID) == "number" then
			return info.spellID
		end
	end
	if type(GetSpellInfo) == "function" then
		local ok, _, _, _, _, _, _, spellID = pcall(GetSpellInfo, spellName)
		if ok and type(spellID) == "number" then
			return spellID
		end
	end
	return nil
end

local function HasPlayerSpellByName(spellName)
	local spellID = FindSpellIDByName(spellName)
	if spellID then
		return HasPlayerSpell(spellID)
	end
	return false
end

local function HasCompletedAchievement(achievementID)
	if type(achievementID) ~= "number" or type(GetAchievementInfo) ~= "function" then
		return false
	end
	local ok, _, _, _, completed = pcall(GetAchievementInfo, achievementID)
	return ok and completed and true or false
end

function ns.GetFlightSpeedMultiplier()
	if ns.db and type(ns.db.flightSpeedMode) == "number" then
		local minSpd = ns.SPEED_MIN or 0.5
		local maxSpd = ns.SPEED_MAX or 3.0
		local clamped = ns.Clamp(ns.db.flightSpeedMode, minSpd, maxSpd)
		clamped = math.floor(clamped * 100 + 0.5) / 100
		return clamped, "Manual"
	end

	-- Auto-detect known taxi speed perks across Retail, MoP Classic, and Classic Forever
	if HasPlayerSpell(SPELL_RIDE_LIKE_THE_WIND) or HasPlayerAuraByName("Ride Like the Wind") or HasPlayerSpellByName("Ride Like the Wind") then
		return 1.25, "Ride Like the Wind"
	end

	if HasPlayerAuraByName("Khaz Algar Flight Master") or HasCompletedAchievement(ACHIEVEMENT_KHAZ_ALGAR_FLIGHT_MASTER) or HasPlayerSpellByName("Khaz Algar Flight Master") then
		return 1.25, "Khaz Algar Flight Master"
	end

	if HasPlayerAuraByName("Frequent Flier") or HasPlayerSpellByName("Frequent Flier") then
		return 1.20, "Frequent Flier"
	end

	return 1.00, "Base"
end

function ns.SetFlightSpeedMode(mode)
	if not ns.db then
		return 1.0
	end
	if mode == nil or mode == "auto" then
		ns.db.flightSpeedMode = "auto"
	else
		local num = tonumber(mode)
		if not num then
			return ns.GetFlightSpeedMultiplier()
		end
		local minSpd = ns.SPEED_MIN or 0.5
		local maxSpd = ns.SPEED_MAX or 3.0
		local clamped = ns.Clamp(num, minSpd, maxSpd)
		clamped = math.floor(clamped * 100 + 0.5) / 100
		ns.db.flightSpeedMode = clamped
	end

	if ns.RefreshActiveFlightSpeed then
		ns.RefreshActiveFlightSpeed()
	end
	if ns.RefreshOptions then
		ns.RefreshOptions()
	end

	local mult = ns.GetFlightSpeedMultiplier()
	return mult
end

local function IsValidSeedDuration(val)
	return type(val) == "number" and val >= MIN_VALID_DURATION and val <= MAX_VALID_DURATION
end

local function LookupSeedLeg(fromNode, toNode)
	if type(ns.DefaultRoutes) ~= "table" or not fromNode or not toNode then
		return nil
	end

	local flatKey = fromNode .. DEFAULT_ROUTE_SEP .. toNode
	local seedDur = ns.DefaultRoutes[flatKey]
	if IsValidSeedDuration(seedDur) then
		return {
			duration = RoundTenths(seedDur),
			samples = 0,
			estimated = false,
			seeded = true,
		}
	end

	-- Optional nested-table support: ns.DefaultRoutes[fromNode][toNode]
	local nested = ns.DefaultRoutes[fromNode]
	if type(nested) == "table" and IsValidSeedDuration(nested[toNode]) then
		return {
			duration = RoundTenths(nested[toNode]),
			samples = 0,
			estimated = false,
			seeded = true,
		}
	end

	return nil
end

local function LookupSeedRoute(routeKey)
	if type(ns.DefaultRoutes) ~= "table" or type(routeKey) ~= "string" then
		return nil
	end

	local arrowKey = routeKey:gsub("|", DEFAULT_ROUTE_SEP)
	local seedDur = ns.DefaultRoutes[arrowKey]
	if not IsValidSeedDuration(seedDur) then
		seedDur = ns.DefaultRoutes[routeKey]
	end
	if IsValidSeedDuration(seedDur) then
		return {
			duration = RoundTenths(seedDur),
			samples = 0,
			seeded = true,
		}
	end

	return nil
end

function ns.GetLegRecord(fromNode, toNode)
	local estimatedRec = nil
	if ns.db and type(ns.db.legs) == "table" then
		local fromMap = ns.db.legs[fromNode]
		if type(fromMap) == "table" then
			local rec = fromMap[toNode]
			if type(rec) == "table" and type(rec.duration) == "number" and rec.duration >= MIN_VALID_DURATION then
				if not rec.estimated then
					return rec
				end
				estimatedRec = rec
			end
		end
	end
	local seeded = LookupSeedLeg(fromNode, toNode)
	if seeded then
		return seeded
	end
	return estimatedRec
end

function ns.GetRouteRecord(routeKey)
	if routeKey and ns.db and type(ns.db.routes) == "table" then
		local rec = ns.db.routes[routeKey]
		if type(rec) == "table" and type(rec.duration) == "number" and rec.duration >= MIN_VALID_DURATION then
			return rec
		end
	end
	return LookupSeedRoute(routeKey)
end

local function ComputeLegWeights(legs, indices)
	local weights = {}
	local totalDist = 0
	local hasAllDist = true
	for _, idx in ipairs(indices) do
		local d = legs[idx] and legs[idx].dist or 0
		if d <= 0 then
			hasAllDist = false
		end
		totalDist = totalDist + d
	end

	if hasAllDist and totalDist > 0 then
		for _, idx in ipairs(indices) do
			weights[idx] = legs[idx].dist / totalDist
		end
	else
		local equal = 1 / #indices
		for _, idx in ipairs(indices) do
			weights[idx] = equal
		end
	end
	return weights
end

function ns.ResolveFlightPlan(route, speedMultiplier)
	local mult = (type(speedMultiplier) == "number" and speedMultiplier > 0) and speedMultiplier or ns.GetFlightSpeedMultiplier()
	if type(route) ~= "table" or type(route.legs) ~= "table" or #route.legs == 0 then
		return {
			known = false,
			totalDuration = nil,
			legDurations = {},
			stopMarkers = {},
			speedMultiplier = mult,
		}
	end

	local legs = route.legs
	local stops = route.stops
	local numLegs = #legs
	local legDurations = {}
	local observedSum = 0
	local observedCount = 0
	local playerObservedCount = 0
	local anyRecordCount = 0
	local anyRecordSum = 0
	local missingObservedIndices = {}

	for i = 1, numLegs do
		local rec = ns.GetLegRecord(legs[i].from, legs[i].to)
		if rec then
			anyRecordCount = anyRecordCount + 1
			anyRecordSum = anyRecordSum + rec.duration
			if not rec.estimated then
				observedCount = observedCount + 1
				observedSum = observedSum + rec.duration
				legDurations[i] = rec.duration
				if not rec.seeded then
					playerObservedCount = playerObservedCount + 1
				end
			else
				missingObservedIndices[#missingObservedIndices + 1] = i
				legDurations[i] = rec.duration
			end
		else
			missingObservedIndices[#missingObservedIndices + 1] = i
			legDurations[i] = nil
		end
	end

	local routeRec = (numLegs > 1) and ns.GetRouteRecord(route.routeKey) or nil
	local known = false
	local totalDuration = nil

	if observedCount == numLegs then
		-- All legs have observed or seeded base durations
		known = true
		local useRouteTotal = routeRec and observedSum > 0 and (not routeRec.seeded or playerObservedCount < numLegs)
		if useRouteTotal then
			local scale = routeRec.duration / observedSum
			totalDuration = routeRec.duration
			for i = 1, numLegs do
				legDurations[i] = RoundTenths(legDurations[i] * scale)
			end
		else
			totalDuration = RoundTenths(observedSum)
		end
	elseif routeRec then
		-- Full route base duration is known; distribute remaining time to non-observed legs
		known = true
		totalDuration = routeRec.duration
		if observedCount > 0 and observedSum < (routeRec.duration - MIN_VALID_DURATION) then
			local remaining = routeRec.duration - observedSum
			local weights = ComputeLegWeights(legs, missingObservedIndices)
			for _, idx in ipairs(missingObservedIndices) do
				legDurations[idx] = RoundTenths(remaining * weights[idx])
			end
		else
			local allIndices = {}
			for i = 1, numLegs do
				allIndices[i] = i
			end
			local weights = ComputeLegWeights(legs, allIndices)
			for i = 1, numLegs do
				legDurations[i] = RoundTenths(routeRec.duration * weights[i])
			end
		end
	elseif anyRecordCount == numLegs then
		-- Every leg has at least an estimated base duration
		known = true
		totalDuration = RoundTenths(anyRecordSum)
	else
		-- First-time unknown route (keep any known leading leg durations for Next Stop ETA)
		known = false
		totalDuration = nil
	end

	-- Apply active flight speed multiplier: effectiveSeconds = baseSeconds / mult
	if mult ~= 1.0 then
		if type(totalDuration) == "number" then
			totalDuration = RoundTenths(totalDuration / mult)
		end
		for i = 1, numLegs do
			if type(legDurations[i]) == "number" then
				legDurations[i] = RoundTenths(legDurations[i] / mult)
			end
		end
	end

	-- Compute intermediate stop markers (stops[2] .. stops[#stops - 1])
	local stopMarkers = {}
	if numLegs > 1 then
		if known and totalDuration and totalDuration > 0 then
			local cumulative = 0
			for i = 1, numLegs - 1 do
				cumulative = cumulative + (legDurations[i] or 0)
				local frac = ns.Clamp(cumulative / totalDuration, 0.04, 0.96)
				stopMarkers[i] = {
					stopIndex = i + 1,
					legIndex = i,
					name = stops[i + 1].name,
					shortName = stops[i + 1].shortName,
					fraction = frac,
					arrivalTime = RoundTenths(cumulative),
					legDuration = legDurations[i],
				}
			end
		else
			local allIndices = {}
			for i = 1, numLegs do
				allIndices[i] = i
			end
			local weights = ComputeLegWeights(legs, allIndices)
			local cumWeight = 0
			local cumKnownTime = 0
			local allLeadingKnown = true
			for i = 1, numLegs - 1 do
				cumWeight = cumWeight + weights[i]
				if allLeadingKnown and legDurations[i] then
					cumKnownTime = cumKnownTime + legDurations[i]
				else
					allLeadingKnown = false
				end
				stopMarkers[i] = {
					stopIndex = i + 1,
					legIndex = i,
					name = stops[i + 1].name,
					shortName = stops[i + 1].shortName,
					fraction = ns.Clamp(cumWeight, 0.04, 0.96),
					arrivalTime = allLeadingKnown and RoundTenths(cumKnownTime) or nil,
					legDuration = legDurations[i],
				}
			end
		end
	end

	return {
		known = known,
		totalDuration = totalDuration,
		legDurations = legDurations,
		stopMarkers = stopMarkers,
		speedMultiplier = mult,
	}
end

local function FormatSpeedSuffix(parts, mult)
	if type(mult) == "number" and math.abs(mult - 1.0) >= 0.005 then
		parts[#parts + 1] = string.format("%.2fx", mult)
	end
	if #parts == 0 then
		return ""
	end
	return " (" .. table.concat(parts, ", ") .. ")"
end

function ns.GetRouteTooltipInfo(slot, taxiSnapshot)
	local route = ns.BuildRouteForSlot(slot, taxiSnapshot)
	if not route or not route.legs or #route.legs == 0 then
		return nil
	end

	local mult = ns.GetFlightSpeedMultiplier()
	local plan = ns.ResolveFlightPlan(route, mult)
	local numHops = route.numHops or #route.legs
	local numStops = math.max(0, numHops - 1)

	if plan.known and type(plan.totalDuration) == "number" and plan.totalDuration > 0 then
		local formatted = ns.FormatDurationWords and ns.FormatDurationWords(plan.totalDuration) or ns.FormatTime(plan.totalDuration)
		if not formatted then
			return nil
		end
		local suffixParts = {}
		if numStops == 1 then
			suffixParts[#suffixParts + 1] = "1 stop"
		elseif numStops > 1 then
			suffixParts[#suffixParts + 1] = string.format("%d stops", numStops)
		end
		local text = "Est. Flight Time: " .. formatted .. FormatSpeedSuffix(suffixParts, mult)
		return {
			status = "known",
			duration = plan.totalDuration,
			speedMultiplier = mult,
			numStops = numStops,
			unknownLegs = 0,
			text = text,
		}
	end

	local knownSum = 0
	local knownLegs = 0
	for i = 1, numHops do
		local d = plan.legDurations and plan.legDurations[i]
		if type(d) == "number" and d > 0 then
			knownSum = knownSum + d
			knownLegs = knownLegs + 1
		end
	end

	local unknownLegs = numHops - knownLegs
	if knownLegs > 0 and knownSum > 0 and unknownLegs > 0 then
		local formatted = ns.FormatDurationWords and ns.FormatDurationWords(knownSum) or ns.FormatTime(knownSum)
		if not formatted then
			return nil
		end
		local legWord = unknownLegs == 1 and "unknown leg" or "unknown legs"
		local suffixParts = { string.format("%d %s", unknownLegs, legWord) }
		return {
			status = "partial",
			duration = knownSum,
			speedMultiplier = mult,
			numStops = numStops,
			unknownLegs = unknownLegs,
			text = "Known Flight Time: " .. formatted .. "+" .. FormatSpeedSuffix(suffixParts, mult),
		}
	end

	return {
		status = "unknown",
		duration = nil,
		speedMultiplier = mult,
		numStops = numStops,
		unknownLegs = numHops,
		text = nil,
	}
end

local function SaveLegDuration(fromNode, toNode, duration, isEstimated)
	if not ns.db or not fromNode or not toNode then
		return
	end
	if type(duration) ~= "number" or duration < MIN_VALID_DURATION or duration > MAX_VALID_DURATION then
		return
	end

	if type(ns.db.legs) ~= "table" then
		ns.db.legs = {}
	end
	if type(ns.db.legs[fromNode]) ~= "table" then
		ns.db.legs[fromNode] = {}
	end

	local existing = ns.db.legs[fromNode][toNode]
	if isEstimated then
		-- Never overwrite a directly observed leg duration with an estimate
		if existing and not existing.estimated then
			return
		end
		ns.db.legs[fromNode][toNode] = {
			duration = RoundTenths(duration),
			samples = 1,
			estimated = true,
		}
		return
	end

	if existing and not existing.estimated and type(existing.duration) == "number" then
		local samples = tonumber(existing.samples) or 1
		local weight = math.min(samples, MAX_AVG_WEIGHT)
		local smoothed = (existing.duration * weight + duration) / (weight + 1)
		ns.db.legs[fromNode][toNode] = {
			duration = RoundTenths(smoothed),
			samples = samples + 1,
			estimated = false,
		}
	else
		ns.db.legs[fromNode][toNode] = {
			duration = RoundTenths(duration),
			samples = 1,
			estimated = false,
		}
	end
end

local function SaveRouteDuration(routeKey, duration)
	if not ns.db or not routeKey then
		return
	end
	if type(duration) ~= "number" or duration < MIN_VALID_DURATION or duration > MAX_VALID_DURATION then
		return
	end

	if type(ns.db.routes) ~= "table" then
		ns.db.routes = {}
	end

	local existing = ns.db.routes[routeKey]
	if existing and type(existing.duration) == "number" then
		local samples = tonumber(existing.samples) or 1
		local weight = math.min(samples, MAX_AVG_WEIGHT)
		local smoothed = (existing.duration * weight + duration) / (weight + 1)
		ns.db.routes[routeKey] = {
			duration = RoundTenths(smoothed),
			samples = samples + 1,
		}
	else
		ns.db.routes[routeKey] = {
			duration = RoundTenths(duration),
			samples = 1,
		}
	end
end

local function MatchStopByZone(stops, zoneName, subZoneName)
	local z = NormalizeNodeName(zoneName)
	local sz = NormalizeNodeName(subZoneName)
	if not z and not sz then
		return nil
	end
	local zLower = z and z:lower() or nil
	local szLower = sz and sz:lower() or nil

	for i = 2, #stops do
		local stopFull = stops[i].name:lower()
		local stopShort = stops[i].shortName:lower()
		if szLower and (stopShort == szLower or stopFull:find(szLower, 1, true)) then
			return i
		end
		if zLower and stopShort == zLower then
			return i
		end
	end
	return nil
end

function ns.RecordFlightCompletion(flight, observedDuration, landedZone, landedSubZone)
	if not ns.db or type(flight) ~= "table" or type(flight.route) ~= "table" then
		return false
	end
	if type(observedDuration) ~= "number" or observedDuration < MIN_VALID_DURATION or observedDuration > MAX_VALID_DURATION then
		return false
	end

	-- Normalize observed duration back to canonical 1.0x unbuffed base seconds
	local mult = (type(flight.speedMultiplier) == "number" and flight.speedMultiplier > 0) and flight.speedMultiplier or ns.GetFlightSpeedMultiplier()
	local actualDuration = RoundTenths(observedDuration * mult)
	if actualDuration < MIN_VALID_DURATION or actualDuration > MAX_VALID_DURATION then
		return false
	end

	local route = flight.route
	local stops = route.stops
	local legs = route.legs
	if type(stops) ~= "table" or type(legs) ~= "table" or #legs == 0 then
		return false
	end

	-- Handle early landing cleanly without corrupting full-route durations
	if flight.earlyLandingRequested and #legs > 1 then
		local landedStopIndex = MatchStopByZone(stops, landedZone, landedSubZone)
		if not landedStopIndex and type(flight.earlyLandingStopIndex) == "number" then
			landedStopIndex = flight.earlyLandingStopIndex
		end
		if not landedStopIndex or landedStopIndex < 2 or landedStopIndex > #stops then
			return false
		end

		if landedStopIndex == 2 then
			SaveLegDuration(stops[1].name, stops[2].name, actualDuration, false)
			return true
		elseif landedStopIndex < #stops then
			local subStops = {}
			for i = 1, landedStopIndex do
				subStops[i] = stops[i]
			end
			local subKey = ns.BuildRouteKey(subStops)
			if subKey then
				SaveRouteDuration(subKey, actualDuration)
				return true
			end
		end
		return false
	end

	-- Direct 1-hop flight: record exact leg duration
	if #legs == 1 then
		SaveLegDuration(legs[1].from, legs[1].to, actualDuration, false)
		return true
	end

	-- Multi-hop full completion: record exact route duration
	SaveRouteDuration(route.routeKey, actualDuration)

	-- Record any accurately observed intermediate leg transitions (from proximity or subzone pass)
	if type(flight.legTransitions) == "table" then
		local prevElapsed = 0
		local prevValid = true
		for i = 1, #legs do
			if i < #legs then
				local tr = flight.legTransitions[i]
				if type(tr) == "table" and type(tr.elapsed) == "number" and (tr.source == "proximity" or tr.source == "subzone") then
					if prevValid then
						local segObserved = tr.elapsed - prevElapsed
						local segBase = RoundTenths(segObserved * mult)
						if segBase >= MIN_VALID_DURATION and segBase < actualDuration then
							local existing = ns.db.legs and ns.db.legs[legs[i].from] and ns.db.legs[legs[i].from][legs[i].to]
							if not existing or existing.estimated then
								SaveLegDuration(legs[i].from, legs[i].to, segBase, false)
							end
						end
					end
					prevElapsed = tr.elapsed
					prevValid = true
				else
					prevValid = false
				end
			elseif prevValid and prevElapsed > 0 then
				local finalObserved = observedDuration - prevElapsed
				local finalBase = RoundTenths(finalObserved * mult)
				if finalBase >= MIN_VALID_DURATION and finalBase < actualDuration then
					local existing = ns.db.legs and ns.db.legs[legs[i].from] and ns.db.legs[legs[i].from][legs[i].to]
					if not existing or existing.estimated then
						SaveLegDuration(legs[i].from, legs[i].to, finalBase, false)
					end
				end
			end
		end
	end

	-- Check player-observed vs unobserved legs
	local observedSum = 0
	local missingIndices = {}
	for i = 1, #legs do
		local rec = ns.GetLegRecord(legs[i].from, legs[i].to)
		if rec and not rec.estimated and not rec.seeded then
			observedSum = observedSum + rec.duration
		else
			missingIndices[#missingIndices + 1] = i
		end
	end

	if #missingIndices == 1 then
		-- Deduce exact missing leg duration by subtraction
		local deduced = actualDuration - observedSum
		if deduced >= MIN_VALID_DURATION then
			local idx = missingIndices[1]
			SaveLegDuration(legs[idx].from, legs[idx].to, deduced, false)
		end
	elseif #missingIndices > 1 then
		-- Store distance-proportioned estimates for unobserved legs
		local remaining = actualDuration - observedSum
		if remaining >= (MIN_VALID_DURATION * #missingIndices) then
			local weights = ComputeLegWeights(legs, missingIndices)
			for _, idx in ipairs(missingIndices) do
				SaveLegDuration(legs[idx].from, legs[idx].to, remaining * weights[idx], true)
			end
		else
			local allIndices = {}
			for i = 1, #legs do
				allIndices[i] = i
			end
			local weights = ComputeLegWeights(legs, allIndices)
			for _, idx in ipairs(missingIndices) do
				SaveLegDuration(legs[idx].from, legs[idx].to, actualDuration * weights[idx], true)
			end
		end
	end

	return true
end

function ns.GetLearnedStats()
	local legCount = 0
	local routeCount = 0
	if ns.db and type(ns.db.legs) == "table" then
		for _, destinations in pairs(ns.db.legs) do
			if type(destinations) == "table" then
				for _, rec in pairs(destinations) do
					if type(rec) == "table" and type(rec.duration) == "number" then
						legCount = legCount + 1
					end
				end
			end
		end
	end
	if ns.db and type(ns.db.routes) == "table" then
		for _, rec in pairs(ns.db.routes) do
			if type(rec) == "table" and type(rec.duration) == "number" then
				routeCount = routeCount + 1
			end
		end
	end
	return legCount, routeCount
end

function ns.GetSeededRouteCount()
	local count = 0
	if type(ns.DefaultRoutes) ~= "table" then
		return 0
	end
	for _, value in pairs(ns.DefaultRoutes) do
		if IsValidSeedDuration(value) then
			count = count + 1
		elseif type(value) == "table" then
			for _, subVal in pairs(value) do
				if IsValidSeedDuration(subVal) then
					count = count + 1
				end
			end
		end
	end
	return count
end

local function EscapeLuaString(str)
	local escaped = tostring(str or "")
	escaped = escaped:gsub("\\", "\\\\")
	escaped = escaped:gsub("\"", "\\\"")
	escaped = escaped:gsub("[\r\n]", " ")
	return escaped
end

local function FormatExportDuration(duration)
	local rounded = RoundTenths(duration)
	local whole = math.floor(rounded + 0.5)
	if math.abs(rounded - whole) < 0.05 then
		return tostring(whole)
	end
	return string.format("%.1f", rounded)
end

function ns.FormatExportRoutes()
	local legEntries = {}
	if ns.db and type(ns.db.legs) == "table" then
		for fromNode, destinations in pairs(ns.db.legs) do
			if type(destinations) == "table" then
				for toNode, rec in pairs(destinations) do
					if type(rec) == "table" and not rec.estimated and IsValidSeedDuration(rec.duration) then
						legEntries[#legEntries + 1] = {
							key = fromNode .. DEFAULT_ROUTE_SEP .. toNode,
							duration = rec.duration,
						}
					end
				end
			end
		end
	end

	local routeEntries = {}
	if ns.db and type(ns.db.routes) == "table" then
		for routeKey, rec in pairs(ns.db.routes) do
			if type(rec) == "table" and IsValidSeedDuration(rec.duration) then
				routeEntries[#routeEntries + 1] = {
					key = routeKey:gsub("|", DEFAULT_ROUTE_SEP),
					duration = rec.duration,
				}
			end
		end
	end

	table.sort(legEntries, function(a, b)
		return a.key < b.key
	end)
	table.sort(routeEntries, function(a, b)
		return a.key < b.key
	end)

	if #legEntries == 0 and #routeEntries == 0 then
		return "-- No learned flight routes recorded yet.\n-- Complete a flight path and run /gbft export again.", 0, 0
	end

	local lines = {
		"-- Paste inside ns.DefaultRoutes = { ... } in DefaultRoutes.lua",
		"-- Base unbuffed (1.0x) durations in seconds",
		string.format("-- Direct legs: %d | Multi-hop routes: %d", #legEntries, #routeEntries),
	}

	if #legEntries > 0 then
		lines[#lines + 1] = "\t-- Direct legs"
		for i = 1, #legEntries do
			local e = legEntries[i]
			lines[#lines + 1] = string.format("\t[\"%s\"] = %s,", EscapeLuaString(e.key), FormatExportDuration(e.duration))
		end
	end

	if #routeEntries > 0 then
		lines[#lines + 1] = "\t-- Multi-hop routes"
		for i = 1, #routeEntries do
			local e = routeEntries[i]
			lines[#lines + 1] = string.format("\t[\"%s\"] = %s,", EscapeLuaString(e.key), FormatExportDuration(e.duration))
		end
	end

	return table.concat(lines, "\n"), #legEntries, #routeEntries
end

local function NormalizeKeyPart(val)
	local normalized = NormalizeNodeName(val)
	if not normalized then
		return nil
	end
	return normalized:lower()
end

local function NormalizeIDPart(val)
	if type(val) == "number" then
		local n = math.floor(val)
		if n > 0 then
			return tostring(n)
		end
		return nil
	end
	if type(val) == "string" then
		local digits = val:match("^%s*(%d+)%s*$")
		if digits and tonumber(digits) and tonumber(digits) > 0 then
			return digits
		end
	end
	return nil
end

function ns.FormatLocationName(zone, subZone, minimapZone)
	local z = NormalizeNodeName(zone)
	local sz = NormalizeNodeName(subZone)
	local mz = NormalizeNodeName(minimapZone)
	local sub = sz or mz
	if sub and z then
		if sub:lower() == z:lower() then
			return z
		end
		return sub .. ", " .. z
	end
	return sub or z
end

local function FindNearestTaxiNodeOnMap(mapID, maxDistSq)
	if type(mapID) ~= "number" or mapID <= 0 then
		return nil
	end
	if not C_Map or type(C_Map.GetPlayerMapPosition) ~= "function" then
		return nil
	end
	if not C_TaxiMap or type(C_TaxiMap.GetAllTaxiNodes) ~= "function" then
		return nil
	end

	local okPos, pos = SafeCall(C_Map.GetPlayerMapPosition, mapID, "player")
	if not okPos or type(pos) ~= "table" or type(pos.GetXY) ~= "function" then
		return nil
	end
	local okXY, px, py = SafeCall(pos.GetXY, pos)
	if not okXY or type(px) ~= "number" or type(py) ~= "number" or (px == 0 and py == 0) then
		return nil
	end

	local okList, taxiNodes = SafeCall(C_TaxiMap.GetAllTaxiNodes, mapID)
	if not okList or type(taxiNodes) ~= "table" then
		return nil
	end

	local bestNode = nil
	local bestDistSq = nil
	for _, info in ipairs(taxiNodes) do
		if type(info) == "table" and info.position and type(info.position.GetXY) == "function" then
			local name = NormalizeNodeName(info.name)
			if name then
				local okNXY, nx, ny = SafeCall(info.position.GetXY, info.position)
				if okNXY and type(nx) == "number" and type(ny) == "number" then
					local dx = nx - px
					local dy = ny - py
					local distSq = dx * dx + dy * dy
					if distSq <= maxDistSq and (not bestDistSq or distSq < bestDistSq) then
						bestDistSq = distSq
						bestNode = {
							name = name,
							shortName = ns.ShortNodeName(name),
							x = nx,
							y = ny,
						}
					end
				end
			end
		end
	end

	return bestNode
end

local function FindNearestTaxiMapNodeForPlayer()
	if not C_Map or type(C_Map.GetBestMapForUnit) ~= "function" then
		return nil
	end
	if not C_TaxiMap or type(C_TaxiMap.GetAllTaxiNodes) ~= "function" then
		return nil
	end

	local okMap, zoneMapID = SafeCall(C_Map.GetBestMapForUnit, "player")
	if not okMap or type(zoneMapID) ~= "number" or zoneMapID <= 0 then
		return nil
	end

	local continentMapID = nil
	if type(C_Map.GetMapInfo) == "function" then
		local current = zoneMapID
		for _ = 1, 8 do
			local okInfo, info = SafeCall(C_Map.GetMapInfo, current)
			if not okInfo or type(info) ~= "table" then
				break
			end
			if info.mapType == 2 then
				continentMapID = current
				break
			end
			if type(info.parentMapID) ~= "number" or info.parentMapID <= 0 or info.parentMapID == current then
				break
			end
			current = info.parentMapID
		end
	end

	if continentMapID then
		local matched = FindNearestTaxiNodeOnMap(continentMapID, 0.001225)
		if matched then
			return matched
		end
	end

	if zoneMapID ~= continentMapID then
		local matched = FindNearestTaxiNodeOnMap(zoneMapID, 0.01)
		if matched then
			return matched
		end
	end

	return nil
end

local function MatchNodeNameInList(nodeNames, targetLower)
	if not targetLower then
		return nil
	end
	local best = nil
	for _, fullName in ipairs(nodeNames) do
		local shortLower = ns.ShortNodeName(fullName):lower()
		local fullLower = fullName:lower()
		if shortLower == targetLower or fullLower == targetLower then
			-- Prefer canonical "Subzone, Zone" node names when multiple match
			if not best or (fullName:find(",", 1, true) and not best:find(",", 1, true)) then
				best = fullName
			end
		end
	end
	return best
end

local function MatchKnownNodeByLocation(zone, subZone, minimapZone, taxiSnapshot)
	local szLower = NormalizeKeyPart(subZone)
	local mzLower = NormalizeKeyPart(minimapZone)
	local zLower = NormalizeKeyPart(zone)
	if not szLower and not mzLower and not zLower then
		return nil
	end

	local targets = {}
	if szLower then
		targets[#targets + 1] = szLower
	end
	if mzLower and mzLower ~= szLower then
		targets[#targets + 1] = mzLower
	end
	if zLower and zLower ~= szLower and zLower ~= mzLower then
		targets[#targets + 1] = zLower
	end

	if type(taxiSnapshot) == "table" and type(taxiSnapshot.nodesBySlot) == "table" then
		local snapNames = {}
		local snapByName = {}
		for _, node in pairs(taxiSnapshot.nodesBySlot) do
			if type(node) == "table" and type(node.name) == "string" and not snapByName[node.name] then
				snapByName[node.name] = node
				snapNames[#snapNames + 1] = node.name
			end
		end
		table.sort(snapNames)
		for i = 1, #targets do
			local matchedName = MatchNodeNameInList(snapNames, targets[i])
			if matchedName and snapByName[matchedName] then
				return CloneNode(snapByName[matchedName])
			end
		end
	end

	if ns.db and type(ns.db.legs) == "table" then
		local knownSet = {}
		local knownNames = {}
		for fromName, destinations in pairs(ns.db.legs) do
			if type(fromName) == "string" and not knownSet[fromName] then
				knownSet[fromName] = true
				knownNames[#knownNames + 1] = fromName
			end
			if type(destinations) == "table" then
				for toName in pairs(destinations) do
					if type(toName) == "string" and not knownSet[toName] then
						knownSet[toName] = true
						knownNames[#knownNames + 1] = toName
					end
				end
			end
		end
		table.sort(knownNames)
		for i = 1, #targets do
			local matchedName = MatchNodeNameInList(knownNames, targets[i])
			if matchedName then
				return {
					name = matchedName,
					shortName = ns.ShortNodeName(matchedName),
				}
			end
		end
	end

	return nil
end

function ns.ResolveDestinationNodeForLocation(zone, subZone, minimapZone, taxiSnapshot)
	local nearest = FindNearestTaxiMapNodeForPlayer()
	if nearest then
		return nearest
	end

	local known = MatchKnownNodeByLocation(zone, subZone, minimapZone, taxiSnapshot)
	if known then
		return known
	end

	local formatted = ns.FormatLocationName(zone, subZone, minimapZone)
	if not formatted then
		return nil
	end
	return {
		name = formatted,
		shortName = ns.ShortNodeName(formatted),
	}
end

local function BuildDedicatedKeyInfo(ctx)
	local info = {
		specificKeys = {},
		npcKeys = {},
		locationKey = nil,
		optionKey = nil,
		hasNpc = false,
		isMultiOption = false,
	}
	if type(ctx) ~= "table" then
		return info
	end

	local npcID = NormalizeIDPart(ctx.npcID)
	local npcName = NormalizeKeyPart(ctx.npcName)
	local optID = NormalizeIDPart(ctx.gossipOptionID)
	local optText = NormalizeKeyPart(ctx.gossipOptionText)
	local originKey = NormalizeKeyPart(ctx.originName)
	local factionKey = NormalizeKeyPart(ctx.faction)

	if optID then
		info.optionKey = "id:" .. optID
	elseif optText then
		info.optionKey = "text:" .. optText
	end

	if type(ctx.numGossipOptions) == "number" and ctx.numGossipOptions > 1 then
		info.isMultiOption = true
	end

	local npcParts = {}
	if npcID then
		npcParts[#npcParts + 1] = "id:" .. npcID
	end
	if npcName then
		npcParts[#npcParts + 1] = "name:" .. npcName
	end

	if #npcParts > 0 then
		info.hasNpc = true
		for i = 1, #npcParts do
			local npcPart = npcParts[i]
			if optID then
				info.specificKeys[#info.specificKeys + 1] = "npc:" .. npcPart .. "|optid:" .. optID
			end
			if optText then
				info.specificKeys[#info.specificKeys + 1] = "npc:" .. npcPart .. "|opt:" .. optText
			end
			info.npcKeys[#info.npcKeys + 1] = "npc:" .. npcPart
		end
	end

	if originKey then
		if factionKey then
			info.locationKey = "loc:" .. factionKey .. ":" .. originKey
		else
			info.locationKey = "loc:" .. originKey
		end
	end

	return info
end

local function BuildRouteFromDedicatedRecord(rec)
	if type(rec) ~= "table" then
		return nil
	end
	local origin = NormalizeNodeName(rec.origin)
	local dest = NormalizeNodeName(rec.dest)
	if not origin or not dest or origin == dest then
		return nil
	end
	return ns.BuildRouteFromStops({
		{ name = origin },
		{ name = dest },
	})
end

function ns.LookupDedicatedRoute(ctx)
	if not ns.db or type(ns.db.dedicatedRoutes) ~= "table" then
		return nil
	end
	local store = ns.db.dedicatedRoutes
	local info = BuildDedicatedKeyInfo(ctx)

	for i = 1, #info.specificKeys do
		local route = BuildRouteFromDedicatedRecord(store[info.specificKeys[i]])
		if route then
			return route
		end
	end

	for i = 1, #info.npcKeys do
		local rec = store[info.npcKeys[i]]
		if type(rec) == "table" then
			local optionMismatch = info.optionKey and rec.optionKey and rec.optionKey ~= info.optionKey
			if not optionMismatch then
				local route = BuildRouteFromDedicatedRecord(rec)
				if route then
					return route
				end
			end
		end
	end

	if not info.hasNpc and info.locationKey then
		local route = BuildRouteFromDedicatedRecord(store[info.locationKey])
		if route then
			return route
		end
	end

	return nil
end

function ns.SaveDedicatedRoute(ctx, originName, destName)
	if not ns.db or type(ctx) ~= "table" then
		return false
	end
	local origin = NormalizeNodeName(originName)
	local dest = NormalizeNodeName(destName)
	if not origin or not dest or origin == dest then
		return false
	end

	if type(ns.db.dedicatedRoutes) ~= "table" then
		ns.db.dedicatedRoutes = {}
	end
	local store = ns.db.dedicatedRoutes
	local info = BuildDedicatedKeyInfo(ctx)
	local savedAny = false

	local function WriteRecord(key)
		store[key] = {
			origin = origin,
			dest = dest,
			optionKey = info.optionKey,
		}
		savedAny = true
	end

	for i = 1, #info.specificKeys do
		WriteRecord(info.specificKeys[i])
	end

	if info.hasNpc and (not info.isMultiOption or not info.optionKey) then
		for i = 1, #info.npcKeys do
			WriteRecord(info.npcKeys[i])
		end
	end

	if not info.hasNpc and info.locationKey then
		WriteRecord(info.locationKey)
	end

	return savedAny
end

function ns.ClearLearnedRoutes()
	if not ns.db then
		return
	end
	ns.db.legs = {}
	ns.db.routes = {}
	ns.db.dedicatedRoutes = {}
	if ns.RefreshOptions then
		ns.RefreshOptions()
	end
end
