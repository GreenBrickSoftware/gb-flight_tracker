local _, ns = ...

-- Built-in seed flight durations (in seconds).
-- Player-observed durations saved in GBFlightTrackerDB always take precedence
-- and continue learning/refining automatically when flown.
--
-- Supported entry formats:
--   ["Origin Node -> Destination Node"] = 78,
--   ["Origin -> Stop 1 -> Destination"] = 190,
--
-- Run `/gbft export` in-game to copy your recorded flights in this exact format.
ns.DefaultRoutes = {
	-- Paste entries exported via `/gbft export` below:
}
