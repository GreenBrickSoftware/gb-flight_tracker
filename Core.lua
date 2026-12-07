local addonName, ns = ...

ns.ADDON_NAME = addonName
ns.TITLE = "GB Flight Tracker"

ns.SCALE_MIN = 0.7
ns.SCALE_MAX = 1.5
ns.SCALE_STEP = 0.05

ns.SPEED_MIN = 0.5
ns.SPEED_MAX = 3.0

ns.DEFAULTS = {
	enabled = true,
	locked = true,
	scale = 1.0,
	flightSpeedMode = "auto",
	showStopMarkers = true,
	showRequestStop = true,
	position = {
		point = "TOP",
		relativePoint = "TOP",
		x = 0,
		y = -140,
	},
	legs = {},
	routes = {},
	dedicatedRoutes = {},
	activeFlight = nil,
}

local function CopyDefaults(dst, src)
	if type(dst) ~= "table" then
		dst = {}
	end
	for key, value in pairs(src) do
		if type(value) == "table" then
			dst[key] = CopyDefaults(dst[key], value)
		elseif dst[key] == nil then
			dst[key] = value
		end
	end
	return dst
end

function ns.Round(num)
	if type(num) ~= "number" then
		return 0
	end
	return math.floor(num + 0.5)
end

function ns.Clamp(value, minVal, maxVal)
	if type(value) ~= "number" then
		return minVal
	end
	if value < minVal then
		return minVal
	end
	if value > maxVal then
		return maxVal
	end
	return value
end

function ns.FormatTime(seconds)
	if type(seconds) ~= "number" or seconds ~= seconds then
		return "--:--"
	end
	if seconds < 0 then
		seconds = 0
	end
	local total = math.floor(seconds + 0.5)
	local hours = math.floor(total / 3600)
	local mins = math.floor((total % 3600) / 60)
	local secs = total % 60
	if hours > 0 then
		return string.format("%d:%02d:%02d", hours, mins, secs)
	end
	return string.format("%d:%02d", mins, secs)
end

function ns.FormatDurationWords(seconds)
	if type(seconds) ~= "number" or seconds ~= seconds or seconds <= 0 then
		return nil
	end
	local total = math.floor(seconds + 0.5)
	if total <= 0 then
		return nil
	end
	local hours = math.floor(total / 3600)
	local mins = math.floor((total % 3600) / 60)
	local secs = total % 60
	if hours > 0 then
		if secs > 0 then
			return string.format("%dh %dm %ds", hours, mins, secs)
		elseif mins > 0 then
			return string.format("%dh %dm", hours, mins)
		end
		return string.format("%dh", hours)
	elseif mins > 0 then
		if secs > 0 then
			return string.format("%dm %ds", mins, secs)
		end
		return string.format("%dm", mins)
	end
	return string.format("%ds", secs)
end

function ns.Print(msg)
	print("|cff33cc66" .. ns.TITLE .. ":|r " .. tostring(msg))
end

local function PrintSlashHelp()
	ns.Print("Commands:")
	print("  /gbft or /flighttracker - Open settings panel")
	print("  /gbft unlock (or preview) - Unlock and show the draggable preview frame")
	print("  /gbft lock - Lock the frame (shows only while in flight)")
	print("  /gbft toggle - Toggle frame lock state")
	print("  /gbft reset - Reset frame position and scale to defaults")
	print("  /gbft scale <0.7-1.5> - Set frame scale (e.g. /gbft scale 1.1)")
	print("  /gbft speed <auto|1.0|1.2|1.25> - Set flight speed perk multiplier")
	print("  /gbft stop - Request early landing at the next flight stop")
	print("  /gbft export - Open copyable export popup for learned flight routes")
	print("  /gbft clear - Clear learned flight route timings")
end

local function HandleSlashCommand(input)
	local trimmed = (input or ""):match("^%s*(.-)%s*$")
	local command, arg = trimmed:match("^(%S*)%s*(.*)$")
	command = (command or ""):lower()

	if command == "" or command == "options" or command == "settings" or command == "config" then
		if ns.OpenOptions then
			ns.OpenOptions()
		end
	elseif command == "lock" then
		if ns.SetLocked then
			ns.SetLocked(true)
		end
		ns.Print("Flight tracker locked. It will appear automatically while in flight.")
	elseif command == "unlock" or command == "preview" then
		if ns.SetLocked then
			ns.SetLocked(false)
		end
		ns.Print("Flight tracker unlocked (preview mode). Drag to move, or right-click to lock.")
	elseif command == "toggle" then
		local nowLocked = not (ns.db and ns.db.locked)
		if ns.SetLocked then
			ns.SetLocked(nowLocked)
		end
		ns.Print(nowLocked and "Flight tracker locked." or "Flight tracker unlocked (preview mode).")
	elseif command == "reset" then
		if ns.ResetFramePosition then
			ns.ResetFramePosition()
		end
		if ns.SetScale then
			ns.SetScale(ns.DEFAULTS.scale)
		end
		ns.Print("Flight tracker position and scale reset to default.")
	elseif command == "scale" then
		local value = tonumber(arg)
		if not value then
			ns.Print(string.format("Current scale: %.2f (usage: /gbft scale %.1f-%.1f)", (ns.db and ns.db.scale) or 1.0, ns.SCALE_MIN, ns.SCALE_MAX))
			return
		end
		if ns.SetScale then
			local applied = ns.SetScale(value)
			ns.Print(string.format("Frame scale set to %.0f%%.", applied * 100))
		end
	elseif command == "speed" then
		local speedArg = (arg or ""):match("^%s*(.-)%s*$"):lower()
		if speedArg == "" then
			local mult, source = 1.0, "Base"
			if ns.GetFlightSpeedMultiplier then
				mult, source = ns.GetFlightSpeedMultiplier()
			end
			local modeLabel = (ns.db and ns.db.flightSpeedMode == "auto") and "Auto" or "Manual"
			ns.Print(string.format("Flight speed: %s -> Active %.2fx (%s). Usage: /gbft speed <auto|1.0|1.2|1.25>", modeLabel, mult, source or "Base"))
			return
		end
		if speedArg == "auto" then
			if ns.SetFlightSpeedMode then
				ns.SetFlightSpeedMode("auto")
			end
			local mult, source = 1.0, "Base"
			if ns.GetFlightSpeedMultiplier then
				mult, source = ns.GetFlightSpeedMultiplier()
			end
			ns.Print(string.format("Flight speed set to Auto (Active: %.2fx, %s).", mult, source or "Base"))
			return
		end
		local parsed = nil
		if speedArg:sub(-1) == "%" then
			local pct = tonumber(speedArg:sub(1, -2))
			if pct then
				parsed = pct / 100
			end
		elseif speedArg:sub(-1) == "x" then
			parsed = tonumber(speedArg:sub(1, -2))
		else
			parsed = tonumber(speedArg)
		end
		if not parsed then
			ns.Print("Invalid flight speed. Usage: /gbft speed <auto|1.0|1.2|1.25>")
			return
		end
		if ns.SetFlightSpeedMode then
			local applied = ns.SetFlightSpeedMode(parsed)
			ns.Print(string.format("Flight speed override set to %.2fx.", applied))
		end
	elseif command == "stop" then
		if ns.RequestEarlyLanding then
			ns.RequestEarlyLanding()
		end
	elseif command == "export" then
		if ns.ShowExportPopup then
			ns.ShowExportPopup()
		end
	elseif command == "clear" then
		if ns.ClearLearnedRoutes then
			ns.ClearLearnedRoutes()
			ns.Print("Cleared all learned flight durations.")
		end
	else
		PrintSlashHelp()
	end
end

local function RegisterSlashCommands()
	SLASH_GBFT1 = "/gbft"
	SLASH_GBFT2 = "/flighttracker"
	SlashCmdList["GBFT"] = HandleSlashCommand
end

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:SetScript("OnEvent", function(self, event, loadedAddon)
	if event ~= "ADDON_LOADED" or loadedAddon ~= addonName then
		return
	end

	GBFlightTrackerDB = CopyDefaults(GBFlightTrackerDB, ns.DEFAULTS)
	ns.db = GBFlightTrackerDB
	ns.db.scale = ns.Clamp(ns.db.scale, ns.SCALE_MIN, ns.SCALE_MAX)

	if ns.InitUI then
		ns.InitUI()
	end
	if ns.InitTracker then
		ns.InitTracker()
	end
	if ns.InitOptions then
		ns.InitOptions()
	end

	RegisterSlashCommands()
	self:UnregisterEvent("ADDON_LOADED")
end)
