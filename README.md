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

## Installation

Copy (or symlink) this repository into your WoW `Interface/AddOns` directory as `gb-flight_tracker` (the folder name must match `gb-flight_tracker.toc`):

- **Retail**: `<WoW>/_retail_/Interface/AddOns/gb-flight_tracker`
- **Classic Forever**: `<WoW>/_forever_/Interface/AddOns/gb-flight_tracker`
- **Classic Era**: `<WoW>/_classic_era_/Interface/AddOns/gb-flight_tracker`

Example symlink on Windows (PowerShell):

```powershell
New-Item -ItemType SymbolicLink -Path "C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\gb-flight_tracker" -Target "<path-to-repo>"
```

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

## Verification Checklist

Test in **Retail** and **Classic Forever / Classic Era**:

1. **Addon Load**: Log in and confirm **GB Flight Tracker** is enabled in the AddOns list with no Lua errors (`/console scriptErrors 1`) and remains **hidden** while on the ground.
2. **Unlock, Scale & Drag**: Run `/gbft unlock`, confirm the multi-hop preview frame appears with stop markers and tooltips, drag it to a new position, adjust scale in Settings, then right-click (or run `/gbft lock`) and verify it hides immediately.
3. **First-Time Flight Learning**: Take an unrecorded flight path and confirm the tracker appears on takeoff, displays `"Learning..."` with elapsed time and stop markers on multi-hop routes, and hides on landing while saving the duration to `GBFlightTrackerDB`.
4. **Repeat Flight, Hover Tooltips & Stop Markers**: Open the flight map and hover over known single-hop, multi-hop, partially known, and unknown destinations to verify `GameTooltip` shows accurate travel times (and omits unknown `0s` times). Take the flight path again and verify both **Next Stop** remaining time and **Total** remaining time count down accurately, with intermediate stop markers updating from upcoming → next → passed.
5. **Request Stop (Early Landing)**: On a multi-hop flight, click **Request Stop** and confirm the button updates to `"Stopping at next..."` (disabled), the target stop highlights amber, total remaining adjusts to that stop, and the player lands at the next flight master without corrupting the full-route timing.
6. **Reload Recovery, Export & Settings**: Run `/reload` mid-flight to verify the tracker restores seamlessly; on the ground, run `/gbft export` (and click **Export Learned Routes** in **Esc → Options → AddOns → GreenBrickSoftware → GB Flight Tracker**) to confirm the scrollable popup opens with ready-to-paste `DefaultRoutes.lua` entries, and verify all toggles, scale slider, Reset Position, and Clear Learned Routes stay in sync.

## Project Structure

- `gb-flight_tracker.toc` — Addon metadata, multi-version `Interface` list (Retail, Classic Forever, and Classic Era), and `SavedVariables` declaration (`GBFlightTrackerDB`).
- `Core.lua` — Shared addon namespace (`ns`), `SavedVariables` defaults/initialization, time formatting, and slash command registration (`/gbft`, `/flighttracker`).
- `DefaultRoutes.lua` — Built-in seed database (`ns.DefaultRoutes`) for pre-recorded flight leg and route durations used as a fallback before personal `SavedVariables` timings are recorded.
- `RouteDB.lua` — Taxi map route/hop extraction (`TaxiGetNodeSlot` with `TaxiGetSrcX/Y` & `TaxiGetDestX/Y` fallback), stop marker math, `SavedVariables` → `DefaultRoutes` lookup precedence, duration learning, and export formatting.
- `Tracker.lua` — In-flight lifecycle detection (`UnitOnTaxi`, taxi events, `TakeTaxiNode` / `TaxiRequestEarlyLanding` hooks), live ETA calculation, and `/reload` recovery.
- `UI.lua` — Draggable in-flight HUD frame, progress bar with dynamic stop markers and hover tooltips, "Request Stop" button, preview mode, and scrollable route export popup.
- `Options.lua` — Native Blizzard Settings panel (modern `Settings` API with legacy `InterfaceOptions` fallback).

## License

This project is licensed under the [MIT License](LICENSE).
