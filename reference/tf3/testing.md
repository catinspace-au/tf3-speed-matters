# Testing a Transport Fever 3 mod locally

How to get a fast, mostly-automated loop against the Steam install, and where manual play is unavoidable.

The governing fact: **most of this mod is pure arithmetic over curves.** Fuel price at a year, a DMSMS multiplier from a production-end year, a standardisation discount from a fleet count, a refit outcome from a seed. None of that needs the game running. Push as much as possible into that layer and the game becomes a thin integration check rather than the test harness.

## Four layers, cheapest first

| Layer | Needs the game? | Speed | Covers |
|---|---|---|---|
| 1. Pure module tests | no | milliseconds | Curve evaluation, wedge arithmetic, DMSMS tiers, discount curves, classification, refit distributions |
| 2. Fixture tests against the real API structure | no | seconds | Data loaded from `reference/data/`, table layouts, year coverage, no gaps where a curve is expected |
| 3. In-game harness mod | yes, scripted | a minute | Hook firing, command acceptance, state persistence, per-vehicle reads |
| 4. Manual play | yes, by hand | slow | Balance, feel, anything visual |

Aim for layers 1 and 2 to carry the bulk. Layer 3 answers the questions only the running engine can. Layer 4 is for judgement, not for correctness.

## Verified paths

Steam user `53473736`, app `3493540`. The per-app tree exists once the game has been launched at least once.

```
~/Library/Application Support/Steam/userdata/53473736/3493540/local/
  staging_area/        a mod in development, loaded as a development mod
  mods/                local non-staging mods
  crash_dump/          stdout.txt -- the log
  save/                savegames
  save_maps/
  heightmaps/          one of the three writable folders
  biomes/
  shader_cache/
  profile.lua
  settings.lua         the debug and verbose toggles
  settings_keys_v3.lua input action bindings
```

`mod_presets` exists. `towns_industries`, the third writable folder, appears once something creates it.

## Turning debug and verbose logging on

`settings.lua` carries four switches, all shipping `false`:

| Key | Effect |
|---|---|
| `debugMode` | the general debug mode |
| `debugInfoShowFps` | frame-rate overlay |
| `modHubVerboseLogging` | verbose mod-hub logging |
| `rendererDebugMode` | renderer debug |

`showMissingResourcesDialog` ships `true` and is worth keeping on for mod work -- it surfaces a missing resource as a dialog rather than a silent failure.

It is a flat Lua table, so flipping a switch is a scripted edit. **Edit it with the game CLOSED** -- the game reads the file at startup and writes it back on exit, so a change made while it runs is discarded.

That makes debug a per-run choice: turn it on for a test pass, off for normal play.

## The log

```
~/Library/Application Support/Steam/userdata/53473736/3493540/local/crash_dump/stdout.txt
```

Every line is structured, which makes it far better to parse than a bare tag:

```
[2026-10-16 01:52:58Z - MESSAGE  - Main             - Main           ]  Application startup. Hello!
 timestamp (UTC)        level      channel            subchannel         message
```

Level, channel and subchannel are all fixed-width padded fields, then two spaces, then the message. So a harness can filter by LEVEL (`MESSAGE`, `WARNING`, and presumably `ERROR` and `FATAL`), filter by channel to separate mod output from engine chatter, and use the timestamp to read only lines newer than a marker rather than re-parsing the whole file.

`log.warning()` and `log.error()` land at their own levels, so a test failure can be emitted as `WARNING` or `ERROR` and found by level alone.

## Debug input actions -- nineteen of them, in the retail build

`settings_keys_v3.lua` binds a set of debug actions that need no mod at all. Three are directly useful:

| Action | Use |
|---|---|
| `IA_DEBUG_OUTPUT_COMPONENT_UNDER_CURSOR` | Dump the ECS components of whatever is under the cursor. This is the cheapest way to read a real vehicle's `maintenanceState`, `purchaseTime` and `modifiers` without writing anything |
| `IA_GAME_DEBUG_CYCLE_SHOW_TIMINGS` | Frame timings, for measuring what a per-vehicle sweep actually costs |
| `IA_DEBUG_RELOAD_DEFINITIONS` | Reload definitions in place, faster than a main-menu round trip |

The rest: `IA_DEBUG_OUTPUT_FOCUSED_COMPONENT`, `IA_DEBUG_RELOAD_REACT_COMPONENT`, `IA_DEBUG_RELOAD_STATE_PROVIDER`, `IA_DEBUG_RELOAD_SHADERS`, `IA_DEBUG_CONSTRUCTION_MENU`, `IA_DEBUG_TOGGLE_FORCED_INPUT_MODE`, `IA_DEBUG_INCREASE_FONT_SCALE`, `IA_DEBUG_DECREASE_FONT_SCALE`, `IA_GAME_DEBUG_TOGGLE_DEBUG_WINDOW`, `IA_GAME_DEBUG_GUI_TOGGLE_VISIBILITY`, `IA_GAME_DEBUG_SHOW_BOUNDING_BOXES`, `IA_GAME_DEBUG_SHOW_LANES`, `IA_GAME_DEBUG_DEVELOP_TOWN`, `IA_GAME_DEBUG_DEVELOP_NEW_TOWN_BUILDINGS`, `IA_GAME_DEBUG_ENV_AUDIO_EMITTER_TOGGLE_DEBUG_RENDER`, and `IA_INSPECTOR`.

Their presence in a retail build is circumstantial evidence that debug functionality is reachable, which bears on whether `api.cmd.debug.*` is callable. It is not proof -- an input binding and a Lua command are different surfaces.

The game exposes no logging or debug command-line flags. A `strings` scan of the binary for `--log`, `--verbose`, `--debug` and `--console` forms returns nothing, so configuration is through `settings.lua` only.

## Layer 1 -- pure modules under the closest local interpreter

**The game runs Lua 5.2.2** (`tech-stack.md`). Syntax checks use `luajit -bl file.lua`, the closest interpreter installed, never `luac` 5.4 and never a modern `lua` binary. `luajit` has no `bit32`, so code using it passes in game and fails locally. Homebrew's `lua` is 5.5, which will accept syntax the game rejects and reject syntax it accepts, so it is the wrong tool here.

Structure the mod so the arithmetic lives in modules that take plain tables and numbers and return plain tables and numbers, with no `api.*` call anywhere inside them. Those modules load under a bare interpreter with no game present.

```
src/
  curves/fuel.lua        -- price_per_gj(engine, carrier, year) -> number
  curves/ageing.lua      -- multipliers(vehicle_type, engine, life_fraction) -> table
  curves/dmsms.lua       -- parts_multiplier(years_since_production_end) -> number
  curves/standardisation.lua
  classify.lua           -- model metadata -> engine type, carrier
tests/
  unit/                  -- runs under luajit, no game
```

This is the pattern two shipped TF3 mods already use -- a pure rate model with standalone tests beside a thin game-facing layer.

**What belongs here:** every number in `reference/data/`. A test that asserts the 1979 crude trend, the measured 1980 shock ratios per carrier, the DMSMS ladder rungs, and the standardisation curve at N=1, 4, 16 and 64 is checking the implementation against the reference documents, which is exactly what those documents are for.

**No mocks.** These functions have no dependencies to mock -- they take numbers. Where a function needs game state, that is the signal it belongs in the game-facing layer instead.

## Layer 2 -- fixture tests on the data itself

Separate from testing the curve code, test the DATA:

- Every year in the playable span resolves to a price for every live fuel, with no holes.
- Every engine-type and vehicle-type pair either has a curve or is explicitly marked as a gap. A silent nil is a defect, an explicit gap is a decision.
- Piecewise breakpoint lists are monotonic in year and have no duplicate x values.
- Every value labelled SOURCED traces to a source row.

These run in the same harness as layer 1 and catch the class of error that only shows up in the year nobody playtested.

## Layer 3 -- the in-game harness

These make the game scriptable enough to be useful.

**The staging area loads a mod as a development mod**, so there is no packaging step between an edit and a run:

```
~/Library/Application Support/Steam/userdata/53473736/3493540/local/staging_area/
```

The tree exists -- the game has been launched.

**An edit needs a restart.** Returning to the main menu and reloading a savegame mixes old and new code. Entry scripts like `mod.script.lua` are read again, but every file they `require` stays cached for the app session. Measured 2026-10-20: after a restage, a reload logged `runFn`'s new message format beside the old `tools/stage` build stamp, which is a `require`d file. Quit TF3, relaunch, then load the save. The build stamp in the log is how to tell which code is running, and a stale stamp means a stale app session. The same `stdout.txt` carrying on from the last session is the other tell, since a fresh start rewrites it.

**An edit can reach a game that is still running.** Sim Pool Lua states are recreated during play, and each new one runs `runFn` from `mod.script.lua` read fresh off disk, with `require`d files still cached. With the mod symlinked, an edit to an entry script goes live mid-session. Measured 2026-10-22: new Sim Pool states at 02:25, 02:28 and 02:31 logged a restaged `runFn` message beside the old build stamp. Game scripts (`.gs`) were not re-read, since they load once per save. Edit entry scripts between runs, or expect mixed code in the next new state.

**The app runs a startup script from the command line**, which makes quit, relaunch and load scriptable end to end. Details below in "Scripting the app with --script".

**Output is a file you can watch from outside.** `log.message()`, `log.warning()` and `log.error()` land in:

```
~/Library/Application Support/Steam/userdata/53473736/3493540/local/crash_dump/stdout.txt
```

Lua errors also surface as a red in-game screen with a copy-to-clipboard button.

### Scripting the app with --script

`--script <modId>::/<path>` on the game's command line runs that Lua file once at app start, in the main menu Lua state. Measured 2026-10-22 with `--script catinspace_speed_matters_1::/speed_matters/dev_autoload.lua` in Steam's Launch Options.

| Fact | Evidence |
|---|---|
| It must be the first argument | measured 2026-10-22 |
| The path is in the game's virtual filesystem, mod id then `::`. A host path such as `/Volumes/...` crashes the app at startup with "File was not cached in filesystem" | measured 2026-10-22 |
| Only one `--script` file runs | measured 2026-10-22 |
| A mod loaded from a staging-area symlink resolves in the path | measured 2026-10-22 |
| Steam URL arguments (`steam://run/<appid>//<args>`) show a confirm dialog first and cut the argument at the first `/`, so a VFS path never arrives whole. Launch Options are the way in | measured 2026-10-22 |

The file defines a global `data()` that returns a table. `update` and `handleEvent` in it are called by the app:

- `update()` runs every frame, at the main menu and in game.
- `handleEvent(id, name, param)` gets app events. `"mainMenuReady"` fires at the menu, `"ready"` once a loaded save is up.

`app.*` is there. What the dev harness uses, all measured working 2026-10-22:

| Call | Use | Declared |
|---|---|---|
| `app.getAllUserdata(dir)`, `app.removeUserdata(dir, name)` | Read and delete marker files an outside tool drops in a userdata folder such as `mod_presets` | `api/tealdef/app.d.tl:152-157` |
| `app.loadGame(id, false, nil)` | Load a save from the menu. `id` is `api.type.SavegameId.new()` with `path = ""`, `saveGameName` the file stem, `saveGameNamespace = app.SaveGameNamespace.getSavegame()` | `app.d.tl:75` |
| `app.isWaitForStartReadyGame()`, `app.startReadyGame()` | The load stops on the progress page. Poll until `app.getProgressMonitor():getProgress() >= 1`, then start it | `app.d.tl:181-184` |
| `app.quit(true)` | Quit to desktop at once, no save | `app.d.tl:38` |
| `api.cmd.sendCommand(api.cmd.makeGameSetSpeedCmd(4))` | A loaded save opens paused. 4 is the game bar's top speed | `api/tealdef/api/cmd.d.tl:708` |

The game bar re-clamps any speed from 2 to 4 that is above `api.gui.game.getEstimatedMaximumGameSpeed()` on every step, so a direct `makeGameSetSpeedCmd(4)` ends up at what the machine sustains (`base/content/gui.zip!gui/main/game.tl:632-638, 678-689`). Read from the code, not measured.

The working example is `mod/content/speed_matters/dev_autoload.lua` in Speed Matters (and `fleet_manager/dev_autoload.lua` in Fleet Manager), driven by `tools/relaunch`.

### The pattern: assert in-game, parse from outside

A harness mod runs assertions inside the game and prints structured, greppable lines. An outside script tails the log and turns them into a pass or fail. The in-game half looks like:

```lua
local function check(name, got, want)
	local ok = got == want
	log.message(("[TEST] %s | %s | got=%s want=%s"):format(ok and "PASS" or "FAIL", name, tostring(got), tostring(want)))
end
```

The outside half greps `[TEST]` out of `stdout.txt` and exits non-zero on any `FAIL`. That gives a real pass/fail signal from a running game without a human reading anything.

Prefix every line with the mod name so the harness output is separable from the game's own chatter.

### Commands that make a test deterministic

Two commands remove most of the waiting:

- `makeGameSetDateCmd(date)` sets the calendar date. **This is the single most valuable testing affordance for this mod**, because almost everything here is a function of the year -- fuel price, vehicle age, production-end distance, availability windows. Jumping to 1890, 1935, 1979 and 2040 and asserting the numbers at each is a complete curve test inside one session.
- `makeGameSetSpeedCmd(speedup)` and `makeGameSetCalendarSpeedCmd(millisPerDay)` control how fast time passes.

`api.cmd.debug.makeGamePerformSimulationStepsCmd(amount)` advances the simulation a fixed number of steps, and it works in a normal game: 200 game ms a step for both 100 and 1000 steps (measured 2026-11-08). That is slower than the speed setting, which runs linear up to 64x, 15.76 game days a real second at 54 fps, and a 3-month 4x run matches a 64x one within the A/A noise. Run long tests at 64x and keep the steps command for exact accrual.

### Savegame fixtures

A savegame with a known fleet, loaded repeatedly, is the equivalent of a test fixture. Build one with a deliberate spread -- a new vehicle, a mid-life one, an ageing one, one of a type still in production and one of a type long discontinued, across several carriers -- and every ageing and DMSMS assertion has something real to run against.

The base game keeps savegames under `base/savegames/`, and individual mods ship their own `savegames/` directories, so a mod carrying its own test fixture is an established pattern.

Commit the fixture savegame if it is small, so nobody rebuilds it by hand before each test run.

## What cannot be automated

What a harness cannot cover, so nobody builds one for it.

- **The game is not headless.** There is no documented way to run it without a window, so layer 3 always needs a real session on a real desktop. It can be scripted, but not run on a remote box or in CI.
- **Anything visual.** Whether the age gauge reads clearly at normal zoom, whether the tombstone is legible, whether a colour ramp is distinguishable -- these need eyes. Screenshot comparison would be brittle against a 3D scene with a moving camera.
- **Balance and feel.** Whether a cost curve makes a decision interesting or tedious cannot be asserted.
- **Performance under real load.** A frame-time budget can be measured in-game and logged, so this is semi-automatable -- log the sweep duration every cycle and assert a ceiling -- but the load itself has to be a real large save.

## The loop, end to end

1. Edit a pure module. Run layer 1 and 2 under `luajit`. Seconds.
2. If it touches the game-facing layer, the staging copy is already live. Quit TF3, relaunch, and load the fixture save. A `--script` harness does all three with no click.
3. Tail `stdout.txt` for `[TEST]` lines.
4. Play only when the question is about feel.

All of steps 1 to 3 are scriptable.

## Toolchain needed

| Tool | For |
|---|---|
| `luajit` 2.1 | Layers 1 and 2, plus `luajit -bl` syntax checks |
| `tl` | Type-checking `.tl` against the shipped declarations |
| `cyan` | Project-level Teal builds, if the mod uses a build step |
| `busted` | The unit runner, on LuaJIT |

All installed, the luarocks three into the **5.1 tree** with binaries in `~/.luarocks/bin`. Homebrew's `lua` is 5.5 and is the wrong interpreter -- it accepts and rejects different syntax from the game.

The game ships its own Teal compiler at `base/content/base.zip!base/tl.lua`, so `.tl` files load without a build step. A local `tl` is for editor type-checking and pre-flight validation, not for producing shippable output.

## Things that will bite

| Trap | Consequence |
|---|---|
| Testing curve code under Lua 5.5 instead of `luajit`, the closest local match to the game's 5.2.2 | Syntax that passes locally fails in the game, and the reverse |
| Asserting against elapsed real time rather than game date | Non-deterministic, and slow. Use `makeGameSetDateCmd` |
| A harness mod left in the staging area during normal play | Its assertions run against a real game and spam the log |
| Reading `stdout.txt` while the game is writing it | Partial lines. Grep for a complete terminator rather than assuming a line is whole |

*Sources: the game's own `api/tealdef/` declarations and `mods/release/` content, plus published TF3 mod repositories and their documentation. Paths measured on this host.*

## Building a test map from script

Measured 2026-11-08 with `mod/content/speed_matters/dev_scenario.lua`, driven by a `catinspace_scenario__<name>` marker:

| Step | Result |
|---|---|
| `app.startGame(StartGameParams)` from the `--script` main-menu state | works, no `setWaitForStartReadyGame` needed. Set `seed`, and `generateTowns`, `generateIndustries`, `generateAssets` to false for an empty repeatable map. With no params every run is a new random map, so build sites collide |
| Straight track | works: `SimpleProposal` street proposal laid out like `mission.zip` `auto_builder/track_builder.tl`, `makeWorldBuildProposalCmd`. Nodes come back in `addedSegments` |
| Rail depot | works: `ConstructionEntity` with `fileName = "::/depots/rail/rail_depot.con"`, `params = { seed = ... }`, `playerEntity = -1`, the list set whole (`proposal.constructionsToAdd = { c }`), ignoreErrors true. Its 6 frozen nodes run along y. Placed at (x, y) facing north, its free track end is at (x + 6, y + 50) |
| Start year | `params.startDate = api.type.Date.new(1900, 1, 1)`. With no date the game starts in 1990. The year-only `Date.new(1900)` kills the game on entry: boost `bad_year`, "Year is out of valid range: 1400..9999" |
| Main menu error on a scripted start | `app.startGame` moves the menu to its progress page during a render, the menu's mod-download warning then calls `getApi()` there (`gui/menu/main_menu.tl:655`, from `:952`), which the UI forbids. In debugMode it shows an error panel (Reload UI, Close Game) and the game carries on. Harmless to the run |
| Rail models | `metadata.railVehicle` marks a rail model, but its engines are on `metadata.landVehicle.engines` (`vehicle-metadata.md`). `railVehicle.engines` is nil on every model |
| Track joined to a depot's end | KILLS THE GAME (probes 23-25): fatal assertion `AreAllNodesEmpty(tpNetData, entity, ...)` in `TransportNetworkSystem.cpp:635` `EntityToBeRemoved`, on the depot's end node, the moment the track proposal is sent, with or without ignoreErrors. Track joined to a station's end is fine. Measured routes, all fatal: unowned depot (probes 23-25), depot owned by the player (35), depot replaced by itself with `createProposalReplaceConstruction` (36). A depot placed with its end on a track end builds but does NOT join: two nodes, one track edge each (`streetSystem.getNode2TrackEdgeMap()`, probe 34), so a train bought there can't be set on a line. No scripted route to a joined rail depot is known |
| Which end to join | A construction's frozen edges leave several nodes that look free (in one frozen edge each). Only the one farthest from the placement point is the real entrance. Joining track or street to a nearer one, inside the building, kills the game with `AreAllNodesEmpty` (road8: terminal end at y-15 of y-15/y-30). Joined at the farthest end, terminals and road depots work (road9). The rail depot crashes above all joined its y+50 end. Its farthest node is at y-65, not yet tried |
| Bus terminal | WORKS (road9): build a road depot, then `createProposalReplaceConstruction(depot, params, "::/stations/street/modular_street_station/modular_terminal.con")`, params `{ templateIndex = 0, platforms = 1, specialization = 1, year, seed }` plus `modules` from the terminal script's `createTemplateFn`, names prefixed `::/stations/street/modular_street_station/`. Street ends at (x, y-15) and (x, y-30), the entrance is y-30 |
| Vehicles onto a scripted line | NOT SOLVED: two scripted terminals joined by a straight street give `LineProblem.NO_PATH` (4), so `makeVehicleSetLineCmd` returns false (road12-16). In a played save each terminal and road depot has ONE frozen node carrying the player's street (inspect arm, TestMod2), and a replaced terminal keeps a two-node stub. A terminal built straight from its file makes no proposal data (road16). A road depot turned -90 fails to build (road15-16). `pathfinding.findPathNodeToNode` rejects plain node ids |
| Street stops | DON'T SCRIPT: a stop as an edge object in a street proposal (`edgeObjectsToAdd`, `comp.objects`) makes no proposal data and builds nothing, even sent strict, while reporting success under ignoreErrors (road2-6). The stop's `.con` placed alone is "Empty Construction; Collision" (road7). Use terminals |
| Line entity | `makeLineCreateCmd`'s new line is `res.resultEntity` in the callback, not the first entry of the changed-entities list |
| Road depot | WORKS (road1): `::/depots/road/road_depot/road_depot.con`, owned by the player, then a street (`::/infrastructure/street/country/country_old_small.street_template`, `edge.type = 0`, `RoadType.STREET`) to its nearer street end. Placed at (x, y) its street ends are at (x, y - 35) and (x, y - 20). The joined end node carries 2 street edges, no crash. The rail failure is depot-specific to rail |
| Modular rail station | WORKS by replacing a construction: build the rail depot, then `api.engine.util.proposal.createProposalReplaceConstruction(depot, params, "::/stations/rail/modular_station/modular_station.con")` with `params` from the station's own `createTemplateFn` (modules as `{ name = "::" .. name, variant = 0 }`) plus `templateIndex, year, tracks, length, trackType, catenary, specialization, seed`, sent with `makeWorldBuildProposalCmd`. 52 entities, `stations=1`, 17 frozen nodes along the station axis (probes 16-19). Built directly, the same station makes no proposal data (`makeProposalData` returns nil) and builds nothing |
| Track into a station | WORKS: the station's free track ends are the nodes in exactly one of its frozen edges that lack `BASE_EDGE_STREET` (TF3 has no track edge component), two per track, facing out along the axis. A straight track from one, sent with ignoreErrors true, builds (probe 21). With ignoreErrors false it fails on a non-critical error with no message |
| Two stations and a line | WORKS (probe 22): two depot-replaced stations 1200 m apart, track from A's outward end to B's facing end, then `makeLineCreateCmd(name, colour, player, line)` with `api.type.Line.Stop` per station, `stationGroup = api.engine.system.stationGroupSystem.getStationGroup(station)`, `station = 0`, `terminal = 0`. The new line is `entities[1][1]` in the callback |

Traps:
- Resource names are `::/` plus the content folder and zip path: `::/stations/rail/...`, `::/depots/rail/...`, not `station/rail/...`. A wrong name asserts `ResTypeRep.h:233` index -1, which reaches Lua as `std::exception`.
- `proposal.constructionsToAdd[1] = c` edits a copy of a native list: the proposal goes out empty and "succeeds". Set the list whole.
- The build callback is `(result, success, resultEntities)`. `result.resultEntities` is empty, the third argument holds the new entities.
- `rawget`/`rawset` are nil in the script state.
- Nested native records copy too: `cfg.vehicles[1].part.modelId = x` changes nothing. Read each level into a local, change it, set it back, then set the list whole (`cfg.vehicles = { vehicle }`).
- `makeVehicleReplaceCmd` reports success but only applies when the vehicle next visits a depot, which a vehicle on a line may never do. To modernise at once, buy at the line's depot (`api.engine.util.vehicle.findBestLineAndDepotForVehicle` gives `{line, depot}`), `makeVehicleSetLineCmd` the new vehicle onto the line, and `makeVehicleSellCmd` the old one, as `gui/line_vehicle_mgmt/vehicle_react_util.tl:345-392` does. Measured 2026-11-08: nine trucks swapped on TestMod2 in one month.
- `api.cmd.makeGameSetDateCmd(api.type.Date.new(year, 1, 1))` moves the calendar, which moves vehicle availability and the mod's expected norm.

