local _, ns = ...

-- Built-in seed flight durations in base unbuffed (1.0x) seconds.
-- Player-observed durations saved in GBFlightTrackerDB are also normalized to
-- base 1.0x seconds, take precedence over seeds, and are scaled dynamically at
-- runtime by the active flight speed multiplier (e.g., 1.20x Frequent Flier,
-- 1.25x Ride Like the Wind).
--
-- Supported entry formats:
--   ["Origin Node -> Destination Node"] = 78,
--   ["Origin -> Stop 1 -> Destination"] = 190,
--
-- Run `/gbft export` in-game to copy your recorded flights in this exact format.
ns.DefaultRoutes = {
	-- Paste entries exported via `/gbft export` below:
}
