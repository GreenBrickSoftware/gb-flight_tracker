# GB Flight Tracker (`gb-flight_tracker`)

> [!NOTE]
> **AI Assistance Disclosure:** Portions of this project—including boilerplate generation, debugging, and documentation—were developed with the assistance of AI tools. All code has been reviewed, tested, and validated by a human maintainer.

A lightweight, library-free World of Warcraft addon that tracks flight path progress, per-stop markers, time to next stop, total remaining flight time, and early landing while in flight. Supports **Retail**, **Classic Forever (`_forever_`)**, and **Classic Era (`_classic_era_`)**.

## Features

- **In-flight only visibility**: Automatically appears only when riding a flight path (`UnitOnTaxi("player")`) and hides immediately upon landing (with an optional unlocked preview mode for positioning).
- **Next stop & total remaining timers**: Displays both remaining time to the next stop and total remaining flight time, updating smoothly in real time.
- **Multi-hop stop markers**: Places interactive markers along the progress bar for each intermediate stop with status coloring (passed, next, upcoming, early-landing target, skipped) and hover tooltips showing stop names and ETAs.
- **Flight map hover travel times**: Hovering any destination node on the Flight Map (`TaxiFrame` in Classic Forever/Era and `FlightMapFrame` in Retail) appends known travel times to `GameTooltip` (e.g., `Est. Flight Time: 2m 15s (2 stops)` or `Known Flight Time: 1m 10s+ (1 unknown leg)` for partially known routes) without showing bogus `0s` times for unknown routes.
- **Automatic route learning & built-in seed fallback**: Checks your personal `SavedVariables` (`GBFlightTrackerDB`) first and falls back to pre-recorded seed timings in `DefaultRoutes.lua` (`ns.DefaultRoutes`) when a route has not yet been flown. First-time unseeded routes show elapsed time and `"Learning..."`, and all routes continue learning and refining automatically in `SavedVariables` when flown.
- **Flight speed perk normalization & dynamic scaling**: All timings stored in `DefaultRoutes.lua`, `GBFlightTrackerDB`, and `/gbft export` are canonical base unbuffed (`1.00x`) durations. Observed flights are normalized (`base = observed × multiplier`) on landing, while live ETAs, stop markers, and flight map hover tooltips scale dynamically (`effective = base ÷ multiplier`) via auto-detection (**Frequent Flier** `+20%`, **Ride Like the Wind** `+25%`, **Khaz Algar Flight Master** `+25%`) or a manual Settings/`/gbft speed` override.
- **In-game route export**: Run `/gbft export` (or click **Export Learned Routes** in Settings) to open a scrollable copyable modal with your learned base `1.00x` timings formatted as deterministic, ready-to-paste `DefaultRoutes.lua` entries (`["From -> To"] = 123,`).
- **"Request Stop" button**: Prominent in-flight button calling `TaxiRequestEarlyLanding()` to land at the next flight master, cleanly transitioning to `"Stopping at next..."` once active (and staying synchronized if early landing is triggered via Blizzard UI or macro).
- **Native Blizzard Settings panel & slash commands**: Pure Lua with zero external libraries (no Ace3 or LibStub); groups under **Options → AddOns → GreenBrickSoftware → GB Flight Tracker** using the modern `Settings` API with legacy `InterfaceOptions` fallback.

## Usage

### Blizzard Settings Panel
Open **Game Menu (Esc) → Options → AddOns → GreenBrickSoftware → GB Flight Tracker** (or run `/gbft` / `/gbft options` / `/flighttracker`):

- **Enable GB Flight Tracker while in flight**: Toggle automatic display while on a flight path.
- **Lock tracker frame** / **Unlock / Preview**: Toggle between in-flight-only mode and the draggable multi-hop preview frame.
- **Show stop markers on multi-hop progress bar**: Show or hide intermediate stop markers along the timeline.
- **Show "Request Stop" button on tracker frame**: Show or hide the early-landing button (frame resizes cleanly when hidden).
- **Frame Scale**: Adjust tracker scale from `70%` to `150%`.
- **Flight Speed Perk / Multiplier**: Choose `Auto (Detect)`, `1.00x (Base)`, `1.20x (Frequent Flier)`, or `1.25x (Ride Like the Wind)` (with live active speed readout).
- **Reset Position**: Restore the default position (`TOP (0, -140)`) and `100%` scale.
- **Export Learned Routes**: Open the scrollable copyable popup with your learned routes formatted for `DefaultRoutes.lua` (`Select All` / `Close`).
- **Clear Learned Routes**: Wipe all stored flight durations from `GBFlightTrackerDB`.

While unlocked:
- **Left-drag** the tracker frame to move it anywhere on screen.
- **Hover** over the preview stop markers to inspect stop tooltips.
- **Click "Request Stop"** in preview mode to preview the active `"Stopping at next..."` state without invoking WoW's taxi API.
- **Right-click** the tracker frame to lock and hide it.

### Slash Commands

| Command | Action |
| --- | --- |
| `/gbft` or `/flighttracker` | Open the Blizzard Settings panel |
| `/gbft unlock` or `/gbft preview` | Unlock and show the draggable preview frame |
| `/gbft lock` | Lock the frame (shows only while in flight) |
| `/gbft toggle` | Toggle frame lock state |
| `/gbft reset` | Reset frame position and scale to defaults |
| `/gbft scale <0.7-1.5>` | Set tracker frame scale (e.g. `/gbft scale 1.15`) |
| `/gbft speed <auto\|1.0\|1.2\|1.25>` | Set flight speed perk multiplier (or `auto` to detect) |
| `/gbft stop` | Request early landing at the next flight stop |
| `/gbft export` | Open the copyable export popup for learned routes (`DefaultRoutes.lua` format) |
| `/gbft clear` | Clear learned flight route timings |
| `/gbft help` | Print available commands |

## License

This project is licensed under the [MIT License](LICENSE).
