# Transport Fever 3 mod API -- capability reference

What the TF3 mod API permits, read off the typed declarations shipped inside the game rather than from forum posts or TF2 memory. Every claim here points at a file in the install.

The install is the authoritative source:

```
~/Library/Application Support/Steam/steamapps/common/Transport Fever 3
```

Steam appid 3493540. Native macOS, Apple Silicon only, Vulkan through MoltenVK. Paths below are relative to that directory.

The community-built reference at <https://tf3-docs.transportfever.net/en/> is generated from the same declarations and is easier to browse than the official wiki, whose Game Scripts and User Interface chapters are placeholders. The official modding manual is <https://wiki.transportfever3.com/doku.php?id=modding:start>.

## Capability verdict

What this mod needs, against what the API provides. **Proven** means a shipped mod does it or a typed declaration guarantees it. **Blocked** means the surface does not exist. **Unknown** means it needs a probe in a running game, not more reading.

### Proven

| Need | Mechanism |
|---|---|
| Charge the player per vehicle at runtime | `makeJournalBookAssetCmd` with a `JournalEntry` under `MAINTENANCE` / `VEHICLE_MAINTENANCE` and a carrier. Production API, lands on the game's own finance line |
| Read back what was charged | `UtilLogbook.calculateBalance`, `getLogValuePerYear`, `getChart` |
| Tell a moving vehicle from a stopped one | `TransportVehicleState` is `IN_DEPOT` / `EN_ROUTE` / `AT_TERMINAL`, plus `MovePath.dyn.speed` and `dyn.timeStanding` |
| Read per-vehicle condition | `getVehicleMaintenanceState`, `getAvgMaintenanceState`. 0..1, five display bands |
| Read per-CARRIAGE age and condition | `TransportVehiclePart.purchaseTime`, `maintenanceChange`, `maintenanceState` |
| Read age as a fraction of design life | `agePercent`, self-scaling by model, uncapped above 100 |
| Know when a model left production | `ModelMetadata.Availability.yearTo`, with `0` meaning still in production |
| Scale top speed, noise, pollution and comfort per vehicle instance | The `ChangeModifier` scripting event with the mod's own source id. **NOT `makeVehicleSetModifiersCmd`** -- see below |
| **Rebuild a vehicle, keeping its age, without paying the purchase price** | `makeVehicleReplaceCmd(entity, config)`, whose command data carries `applyPurchaseCost`. The config holds every part's `purchaseTime` and `maintenanceState`, so what survives a rebuild is what the mod puts in it |
| Alter a model's own fields at load, reaching third-party vehicles | `addModifier("loadModel")`. A shipped first-party mod uses this hook |
| Draw a multi-series chart | `builtin.Chart` with `builtin.Series` children -- LINE, LINE_STEP, STACKED_LINE, BAR or STACKED_BAR |
| Add the mod's own UI beside the game's own | 16 `react-plugin` extension points, including the vehicle window and the game bar |
| Grey out a base-game button | `api.gui.byId.setEnabled` by id or tag |
| In-game config UI | `ScriptParam` with `Slider`, `CheckBox`, `ComboBox`, `Button`, `IconButton` |
| Persist mod state across save and load | `CustomState.state` or `GameScript<T>.state` |
| Relabel base-game text | `loadLanguage` plus `strings.json` |
| Raise a notification to the player | an `add` event to the `Notifications` script, with a mod-owned `notification` res and type script. See "Telling the player" |
| Iterate the fleet at scale | `UtilVehicle.getVehicles`, `getVehiclesByCarrier`, `TransportVehicleSystem.getVehiclesWithState` |
| Add cargo and industry types | `cargoTypeRep.add` / `addAsTable`, `constructionRep`. A third-party mod ships seven cargo and nine industry types |
| Write town growth | `makeTownSetInitialLandUseCapacitiesCmd`, `makeTownUpdateSizeCmd` and siblings |
| Read cargo delivered per year | `UtilStock.getCargoDeliveredPerYear` |
| Set the game date, for testing | `makeGameSetDateCmd` |

### Blocked

| Want | Why not |
|---|---|
| **Isolate the fuel cost inside maintenance** | **There is no fuel in Transport Fever 3.** Zero matches for `fuel` across 13,862 lines of API declaration, and the binary's two fuel tokens are the cargo resource. Running cost is ONE scalar per vehicle per year derived from `speed * capacity` with no energy or engine-type term (`ex/base/model_metadata_util.lua:488-551`), and all 321 shipped vehicles author `runningCosts = -1`, leaving the game to derive it. Nothing to strip. Fuel must be invented and booked as its own line |
| **Model breakdowns or unavailability** | No such concept. `VehicleProblem` is five ROUTING states, with no repair event and no out-of-service. The game says it itself in `en.po:4636` -- "Maintenance? That is possible. Repairs? Not so much." The only primitive is `userStopped`, which is the player's own stop button and will fight them |
| Scale a vehicle's POWER or tractive effort per instance | `Modifiers` exposes exactly four fields -- `topSpeedScale`, `noiseScale`, `pollutionScale`, `comfortScale`. No power, no torque. Scaling power through `loadModel` hits the TYPE, so every unit of that model ages identically, which is not ageing |
| Scale maintenance COST per instance | Not in `Modifiers`. The only direct write is in the debug record |
| Set town or person happiness | `getTownHappinessStats` reads it. The only write, `makeSimPersonSetHappiness`, is in the debug record. Anything affecting happiness must work through growth, capacity or reputation |
| Per-vehicle acceleration | A global `base_config` modifier only, confirmed by a modder who tried |
| Read individual historical journal entries | They can be written or summed, not enumerated |
| Use pathfinding travel times | Not accessible to mods |
| Value infrastructure, land or buildings | Not exposed. Vehicle depreciation is, through `getDepreciatedValue` |
| Reference another mod's assets by path | Worked in TF2, does not resolve in TF3 |
| Write arbitrary files | Whitelisted to three userdata folders, and that whitelist has already changed in a patch |

### Unknown -- needs a probe

| Question | Blocks |
|---|---|
| Can a model be registered at RUNTIME and survive save and load? | Every developed vehicle variant. `ModelRep` inherits `add` and `addAsTable`, but the interface warns resources are "generally static", and `modelRep` is the one repository whose doc line omits "and from dynamically generated" |
| Can the vehicle store window be opened with a prepared cart? | Reaching a rebuild in one click rather than several |
| Does a persistent on-vehicle overlay hold up over a large fleet? | The age badge. `spawnEphemeralHudImage` is ephemeral, so a persistent one needs re-spawning or the `world2Screen` route, and no shipped mod does either |
| Can a shipped UI card be hidden? | Replacing the Balance card rather than duplicating it. `getPlugins` collects every descriptor unconditionally, so the plugin system offers no suppression |
| What separates `Maintenance.VEHICLE` from `VEHICLE_MAINTENANCE`? | Which category a booked cost belongs in |

**Fuel is the hardest of these.** It does not exist, so the whole of it is invention rather than adjustment -- a cost to compute, a line to book, and a number to surface, with nothing in the game to lean on. Availability is the second: without a breakdown concept, old vehicles stopping more often has no primitive behind it.

## Things that LOOK usable and are not

| | Why |
|---|---|
| `makeVehicleSetModifiersCmd` | `vehicle_modifier.script.tl` is a save-persisted STACKING bus over the four `Modifiers` fields. Calling the command directly CLOBBERS every other source, including other mods. Send a `ChangeModifier` scripting event with the mod's own source id instead |
| `Modifiers.idle`, `.speed`, `.power` | Only `score` (0 to 100) is ever authored. The other three are DERIVED at load by a per-carrier remap, and setting `score = -1` wakes a regression predictor. Author `score`, never the three |
| `maintenanceScale` | Declared, authored by nothing, read by nothing |
| `VehicleUtil.MaintenanceLevels` | Declared and never defined. `ConditionLevels` is the real one |
| `topSpeedMaintenanceFactorPenaltyPerLevel` | Appears in NO shipped `.mdl`, so condition may not slow base vehicles at all today |
| `loadEconomy` for vehicle cost | It carries cargo chains, not vehicle cost. Cost reaches a mod through `loadModel` or `postRunFn` with `api.res.modelRep` |

## Structure

Mods are written in **Teal**, the statically-typed dialect of Lua. The compiler ships inside the game at `base/content/base.zip!base/tl.lua` (Teal 0.24.1 plus a small patch), so a `.tl` file loads with no build step. The runtime is Lua 5.2.2 (`tech-stack.md`, `teal.md`). Syntax checks use `luajit -bl` as the closest local interpreter, never `luac` 5.4.

The API splits in two:

| Surface | Access | What it is |
|---|---|---|
| `api.engine` | **read only** | The entire entity-component-system. Every vehicle, line, town and industry as components you can read |
| `api.cmd` | **write** | The `make*Cmd` functions. The only sanctioned way to change game state |

Anything that changes the world goes through a command. There is no writing to a component directly.


## Mod entry points

`mod.json` declares up to three script hooks, each as `modid::/mod.script@functionName`:

| Hook | Fires | Receives |
|---|---|---|
| `preRunScript` | before resource load | `captureParams, configDict, allModParams, baseConfig` |
| `runScript` | during load | `captureParams, settings` |
| `postRunScript` | after resource load | `captureParams, configDict, allModParams` |

**`captureParams` comes FIRST, ahead of what the wiki documents.** The wiki lists `preRunFn(configDict, allModParams, baseConfig)`. The shipped first-party mod at `mods/release/urbangames_no_costs/content/mod.script.tl` has `captureParams` before those, and a second shipped mod confirms the same signature on `postRunFn`. Trust the shipped code.

`mod.json` also carries `params`, `options`, `dependencies`, `incompatibilities`, `revision`, `severityAdd` and `severityRemove`.

### The two hooks that matter, each proven by a shipped mod

**Global economy config, through `preRunFn`.** `urbangames_no_costs` is four lines:

```lua
mod.preRunFn = function(captureParams, configDict, allModParams, baseConfig)
	baseConfig.noCosts = true
end
```

**Every model load, through `addModifier`.** `urbangames_vehicles_no_end_year` intercepts the loader rather than a named file, so it reaches third-party vehicle mods it has never seen:

```lua
addModifier("loadModel", function (fileName, data)
		if data.metadata.transportVehicle and data.metadata.availability then
			data.metadata.availability.yearTo = 0
		end
		return data
	end)
```

This is the mechanism for anything that must apply to vehicles from other mods. The global is `addModifier : function<T>(fileName : string, data : T) : T`.

The hook family, read from the binary's string table: `loadModel`, `loadEconomy`, `loadCargoType`, `loadCargoClass`, `loadLanguage`, `loadConstruction`, `loadMultipleUnit`, `loadTransformator`, `loadGameScript`, `loadScript`, `loadMission`, `loadStreet`, `loadStreetTemplate`, `loadBridge`, `loadTunnel`, `loadClimate`, `loadEnvironment`, `loadTrafficLight`, `loadRailroadCrossing`, `loadSoundSet`, `loadTerrainMaterial`, `loadGroundTex`, `loadModule`, `loadMetaConstruction`, `loadNameList`, `loadPlaylist`, and roughly twenty more. The base mod itself registers `loadModel` (about thirty times), `loadStreetTemplate`, `loadStreet`, `loadGroundTex`, `loadConstruction`, `loadBridge`, `loadTunnel`, `loadRailroadCrossing` and `loadEnvironment` (`base.zip!base/base_mod.lua:17-252`). The rest are unexercised in shipped content.

The base game runs its own `loadModel` modifiers, and they are worth reading as patterns: `base/tealdef/base/model_metadata_util.d.tl` declares `addCostMetadata`, `newLoadSpeedsAndMaintenanceFactor`, `addTransportVehicleTransportModes`, `addFilterTags` and others, all with the signature `function(fileName : string, data : table) : table`.

## Vehicle maintenance and condition already exist

TF3 ships a working vehicle condition system. Anything built here extends it rather than replacing it.

The player-facing switch is a difficulty setting. `BaseConfig.AdvancedOptions` (`api/tealdef/api/type.d.tl`) carries:

- `vehicleMaintenanceRunningCostsEffect`
- `vehicleMaintenancePerformanceEffect`
- `vehicleMaintenanceEmissionsEffect`
- `missionVehicleMaintenanceDisableRepair`

Per-model metadata carries the inputs. `ModelMetadata.Maintenance`:

| Field | Meaning |
|---|---|
| `lifespan` | the model's design life |
| `runningCosts` | base running cost |
| `runningCostScale` | a scale on it |
| `maintenanceScale` | a scale on maintenance |
| `topSpeedMaintenanceFactorPenaltyPerLevel` | top-speed penalty per condition level |

And there are four penalty functions plus a per-vehicle state reader in `api/tealdef/api/engine/util.d.tl`:

```
getMaintenanceEmissionPenalty    : function(maintenanceState : number) : number
getMaintenanceComfortPenalty     : function(maintenanceState : number) : number
getMaintenanceTopSpeedPenalty    : function(topSpeedMaintenanceFactorPenaltyPerLevel : number, maintenanceState : number) : number
getMaintenanceRunningCostPenalty : function(maintenanceState : number) : number
getVehicleMaintenanceState       : function(vehicleEntity : Engine.Entity) : number
```

**There is NO power penalty function.** The official wiki says the maintenance effect decreases "top speed, power and comfort", but only emission, comfort, top speed and running cost have exposed getters. Treat the power claim as unbacked until something demonstrates otherwise.

### Age and condition are tracked per PART, not just per vehicle

`TransportVehiclePart` (`api/tealdef/api/type.d.tl`) carries:

```
part            : VehiclePart
purchaseTime    : integer     -- game time when this part was purchased
maintenanceChange : number
maintenanceState  : number
autoLoadConfig  : { boolean }
```

So an individual carriage has its own age and its own condition. Per-carriage ageing needs no invention.

The GUI layer already computes what a player sees. `base/tealdef/gui/line_vehicle_mgmt/vehicle_util.d.tl`:

```
record AgeInfo
	age : string
	purchaseTime : integer
	agePercent : number
	timeRemaining : string | nil
end

getAge                       : function(Engine.Entity) : AgeInfo
getLifespan                  : function(integer) : integer
getMinPurchaseTimeAndLifespan : function(Engine.Component.TransportVehicle) : {integer, integer}
getAvgMaintenanceState       : function(Engine.Entity) : number, number
ConditionLevels              : {string}
getConditionText             : function(number) : string
getConditionIcon             : function(number) : string
MaintenanceLevels            : {string}
getRanges                    : function(carrier : Carrier, onlyPassengers : boolean, year : integer) : Ranges
```

`agePercent` and a condition ICON are already there. The `VehicleType` enum is `Train`, `Tram`, `Bus`, `Truck`, `Ship`, `Airplane`, `Helicopter`.

Maintenance is also a shipped mechanic in the world: `TransportVehicle.maintenanceStation` points at the station maintaining a vehicle, and `VehicleDepot` carries `maintenancePool`, `maxPoolUsage`, `averagePoolUsage`. Maintenance is radius-based rather than destination-based, so a vehicle is repaired while inside a maintenance building's catchment rather than by visiting a depot.

## Engine types

`VehicleEngineType` ships exactly four values:

```
HORSE
STEAM
ELECTRIC
DIESEL
```

There is no petrol or gas type. `VehicleEngine` carries `power`, `tractiveEffort` and `type`.

`Carrier` is `ROAD`, `RAIL`, `TRAM`, `OTHER`, `AIR`, `WATER`.

## Reading vehicles

Components on `api.engine`, from `api/tealdef/api/engine.d.tl`:

| Component | Carries |
|---|---|
| `TransportVehicle` | `carrier`, `transportVehicleConfig`, `state`, `userStopped`, `depot`, `line`, `stopIndex`, `modifiers`, `maintenanceStation`, `daysInDepot`, `daysAtTerminal`, `doorsTime`, `sectionTimes`, `closestTown`, `visitedStops` |
| `MaintenanceCost` | `maintenanceCost`, `accumulatedCost` keyed by carrier pair |
| `CarriageList` | `carriages : {Engine.Entity}` |
| `Carriage` | `reversed` |
| `MovePath` | `path`, `state`, plus `dyn.speed`, `dyn.timeStanding`, `dyn.accel`, `dyn.approachingStation` |
| `EmissionEmitter` | `position`, `radius`, `noisePower`, `pollutionPower` |
| `GameTime` | `gameTime`, `dates`, `tickCount`, `updateCount` |
| `TickEpoch` | `time`, `commandIndex`, `subIndex` |
| `CustomState` | `state : table` -- arbitrary mod state, persisted in the savegame |
| `GameScript<T>` | `state : T`, `eventSubscriptions`, `addedToExistingSavegame` |
| `LogBook` | `name2log`, `refEntity2name2log` |
| `BuildCost` | `buildCost`, `bulldozeCost`, `noCostAtAll` |

`TransportVehicleState` is `IN_DEPOT`, `EN_ROUTE`, `AT_TERMINAL`, so detecting whether a vehicle is moving needs no inference.

Helpers in `api/tealdef/api/engine/util.d.tl`:

```
UtilVehicle.getRunningCost        : function(vehicleEntity) : number
UtilVehicle.getDepreciatedValue   : function(vehicleEntity) : integer
UtilVehicle.getSpeed              : function(vehicleEntity) : number
UtilVehicle.getPosition           : function(vehicleEntity) : Vec3f
UtilVehicle.getVehicles           : function() : {Engine.Entity}
UtilVehicle.getVehiclesByCarrier  : function(carrier) : {Engine.Entity}
UtilVehicle.getPartPrice          : function(part : TransportVehiclePart) : integer
UtilVehicle.getVehicleProblems    : function() : {{{Engine.Entity}, VehicleProblem}}
```

Depreciation already exists as a game concept. `TransportVehicleSystem.getVehiclesWithState(state)` gives an efficient fleet sweep by state.

## Writing: the command surface

`api.cmd`, from `api/tealdef/api/cmd.d.tl`. The ones that matter here:

```
makeVehicleSetModifiersCmd : function(vehicleEntity, modifiers : Engine.Component.TransportVehicle.Modifiers) : Command
makeVehicleReplaceCmd      : function(vehicleEntity, tvc : TransportVehicleConfig) : Command
makeVehicleBuyCmd          : function(playerEntity, depotEntity, tvc) : Command
makeVehicleSellCmd         : function(vehicleEntities : {Engine.Entity}) : Command
makeVehicleSendToDepotCmd  : function(vehicleEntity, sellOnArrival : boolean, jumpToDepoEntity?) : Command
makeEntitySetEmissionsCmd  : function(entity, ...) : Command
makeJournalBookAssetCmd    : function(player : Engine.Entity, entry : JournalEntry, position? : Vec3f) : Command
makeJournalLogEntryCmd     : function(entity, logNamesAndValues : {{string, integer, boolean}}) : Command
makeScriptingSendEventCmd  : function(src : string, id : string, name : string, param : any) : Command
```

### Per-instance modifiers expose exactly four scales

`Engine.Component.TransportVehicle.Modifiers`:

```
topSpeedScale  : number
noiseScale     : number
pollutionScale : number
comfortScale   : number
```

No power scale, no torque scale, no maintenance-cost scale, no fuel-consumption scale. This is the ceiling on per-instance vehicle modification, and it bounds what any ageing model can do directly.

`VehicleReplaceCommandData` carries `applyPurchaseCost : boolean`, so a mod can replace a vehicle's configuration while controlling whether the player is charged. That is the mechanism for a refit.

### Charging money

`JournalEntry` (`base/tealdef/scripts/journal.d.tl`) is how money is booked:

```
record JournalEntry
	time : number
	amount : number
	category : Category
end
```

`Category` carries `type`, plus one subcategory field depending on the type:

- `Type`: `LOAN`, `INTEREST`, `CONSTRUCTION`, `ACQUISITION`, `MAINTENANCE`, `INCOME`, `OTHER`, `SUBSIDY`
- `Maintenance`: `VEHICLE`, `INFRASTRUCTURE`, `OTHER`, `VEHICLE_MAINTENANCE`
- `Carrier`: `ROAD`, `RAIL`, `TRAM`, `OTHER`, `AIR`, `WATER`
- `Construction`: `STREET`, `TRACK`, `SIGNAL`, `STATION`, `DEPOT`, `BULLDOZER`, `WAREHOUSE`, `OTHER`

So a mod books an arbitrary amount under `MAINTENANCE` with `VEHICLE_MAINTENANCE` and a carrier, and it lands on the game's own finance line. `VEHICLE` and `VEHICLE_MAINTENANCE` are distinct categories -- what separates them is not established here.

Reading it back: `UtilLogbook.calculateBalance(entities, startTime, endTime, maintenanceIncomeOnly, maintenanceType?) : integer`, plus `getLogValuePerYear`, `getLogValueMostRecent`, `getChart` and `getChartDiff`.

The base game books its own one-off charges as `OTHER` the same way, from GUI and game scripts alike (`gui/game_bar/game_bar.tl:229-234`, `gui/construction/tools/marketing_campaign_tool.script.tl:98-102`): `JournalEntry.new()`, a negative `amount`, `time = -1`, `category.type = api.type.JournalEntry.Type.OTHER`, then `api.cmd.sendCommand(api.cmd.makeJournalBookAssetCmd(api.engine.util.getPlayer(), entry))`. The balance is `api.engine.util.finance.getPlayersBalance(player)`, nil meaning infinite money.

### Telling the player

A game script raises a notification with a script event, the way the company scripts do (`game_mechanics/company/company_growth.script.tl:98-105`):

```lua
api.cmd.sendCommand(api.cmd.makeScriptingSendEventCmd("", "Notifications", "add", {
	type = "<mod_id>::/<path>/my_notice.script",
	params = { ... },
	autoDismissDuration = 60000,   -- notification_util.defaultAutoDismissDurationMs
}))
```

The type needs two mod files side by side. `my_notice.res.lua` returns `{ type = "notification", data = { guiType = "Caution", label = "...", initiallyIgnoredType = false } }`, and the game finds it by swapping `.script` for `.res` (`notification_util.tl:12-27`). `guiType` is one of `Info`, `Caution`, `Problem`, `Opportunity`, `Achievement`. `my_notice.script.lua` gives the GUI `useDataState(params)`, returning `{ title, description, icon }` plus optional `onClick` and `soundOnMount`. The GUI calls it as `type .. "@useDataState"` (`notification_popups.tl:62`). The `Notifications` script drops every `add` while notifications are paused. UNTESTED in game: the plain `.lua` type script's `function data()` form, which follows the game scripts.

**`api.cmd.debug.makeMaintenanceCostUpdateCmd(maintenanceCostEntity, amount, resetAccumulatedCost)` exists but sits inside a `Debug` record**, alongside `makeSimPersonSetStateCmd`, `makeSimPersonSetHappiness`, `makeComponentExchangeCmd`, `makeStockSetCargoAmountCmd`, `makeGamePerformSimulationStepsCmd` and `makeClearLogbooksCmd`. `makeGamePerformSimulationStepsCmd` from the debug record works in a normal game (measured 2026-11-08), so the record is callable, though each command needs its own check. Booking a journal entry is the production route and needs no such gamble.

## Mod configuration UI

`ScriptParamType` gives `Button`, `Slider`, `ComboBox`, `IconButton`, `CheckBox`.

`ScriptParam` carries `key`, `name`, `group`, `tooltip`, `values`, `numbers`, `tooltips`, `images`, `defaultIndex`, `uiType`, `location`, `displayMode`, `tags`, `yearFrom`, `yearTo`, and three callback hooks: `checkEnabledScript`, `stepValueScript`, `formatValueScript`.

A mod's own settings page uses only four of them. `gui/menu/mod_manager_react_util.tl:5827-5873` draws `modDesc.params` as one flat list under a "Settings" title, in declared order, passing `uiType`, `name`, `values` and `defaultIndex` to `buildScriptParamCompSimple`. `group` and `tooltip` are dropped, so a mod groups its options by name prefix and order. The construction menu is the one that honours `group`.

**`defaultIndex` is zero-based while Lua arrays are one-based.** Convert option indices where required, and never globally add one to every number.

## World-space overlays

A floating icon can be anchored to a vehicle. `api/tealdef/api/gui.d.tl`:

```
spawnEphemeralHudImage : function(iconPath : FilePath, entity : Engine.Entity, color? : Vec4f,
                                  position? : Vec3f, overrideDuration? : number,
                                  fadeIn? : boolean, fadeOut? : boolean, rev0? : integer)
```

It takes an **entity**, so the icon follows the vehicle. The `color` parameter is documented as applying to a grayscale icon, which is what makes a tinted gauge possible -- one grayscale dial asset tinted along a colour ramp.

It is EPHEMERAL. A persistent overlay needs either re-spawning on a timer or the projection route:

```
Camera.world2Screen : function(Vec3f) : Vec2i
Camera.screen2World : function(Vec3f) : Vec3f
Camera.getSize      : function() : Vec2i
Camera.getEye       : function() : Vec3f
Camera.traceToTerrain : function(worldPos, farPos, zOffset, numSteps) : Vec3f | nil
```

`spawnEphemeralHudImageOnPath` also exists, for an icon that travels between two points.

No shipped TF3 mod draws a persistent world-space overlay on a vehicle, so this path is unexercised even though the API supports it.

## Extending the interface

Three escalating mechanisms, in order of preference.

### 1. Extension points -- the designed path

A host recipe declares a point, and any mod contributes children to it. The loader is `gui/main/react.lua:72-110`.

Registering one, for a point of your own:

```lua
react.RegisterExtensionPoint(getOwningModId(), "Name")   -- becomes modId::Name
react.RegisterExtensionPoint0(getOwningModId(), "Name")  -- zero-parameter variant
```

Consuming one takes two files. A resource descriptor:

```lua
function data()
	return {
		type = "react-plugin ::GameBarInfoDisplayExtension",
		data = {
			filePath = "::/path/to/my.script@MyPluginRecipe",
			priority = -2,  -- negative sorts left of the default 0
		}
	}
end
```

and the recipe it names:

```lua
local MyPluginRecipe = react.RegisterPluginRecipe(host.TheExtensionPoint, "MyPluginRecipe", function() : TreeNodeId
	-- ...
end)
```

The host then calls `gui_react_util.usePlugins(point)` and renders what comes back. Lookup is `api.res.genericRep.getAllOfType("react-plugin " .. point.id)`, so a point nothing registers yields nothing. `::Name` is the base game's namespace, an empty modId.

The points the base game registers:

| Point | Host |
|---|---|
| `VehicleEowExtensionPoint` | Vehicle window |
| `LineEowExtensionPoint` | Line window |
| `IndustryEowExtensionPoint` | Industry window |
| `TownEowExtensionPoint`, `TownEowEditorExtensionPoint` | Town window |
| `TownBuildingEowExtensionPoint` | Town building window. No shipped consumer |
| `StationGroupEowExtensionPoint` | Station group window. No shipped consumer |
| `WarehouseEowExtensionPoint` | Warehouse window |
| `MaintenanceStationEowExtensionPoint` | Maintenance station window |
| `PerkEowExtensionPoint` | Perk window |
| `SimPersonEowExtensionPoint` | Person window |
| `AnimalEowExtensionPoint` | Animal window |
| `FunElementsEowExtensionPoint` | Fun elements window |
| `EmptyConstructionEowExtensionPoint` | Empty construction window |
| `GameBarInfoDisplayExtension` | The game bar readout strip |
| `MainModButtonAreaExtension` | The main radial menu's mod area |
| `ModEntryPointExtension` | Mod entry point |

`GameBarInfoDisplay`'s children come ENTIRELY from plugins, inside a horizontally scrolling ScrollArea (`gui/game_bar/game_bar_widgets.tl:70-88`). Earnings and transported are themselves plugins with no privilege a mod lacks, so adding to that strip cannot break its layout.

The **vehicle entity window body is plugin-composed the same way**. The base game registers four of its own against `VehicleEowExtensionPoint` -- `NotificationPlugin`, `VehicleBasicsPlugin`, `VehicleConditionPlugin`, `VehicleBalancePlugin` (`base/tealdef/gui/entity_window/vehicle/vehicle_eow.d.tl:17-29`). A mod's plugin is a peer of those, not a bolt-on.

`VehicleConditionPlugin` is the template worth copying (`gui/entity_window/vehicle/vehicle_eow.script.tl:1071`): a `content_card.ContentCard` wrapping `entity_window_util.RatingBar`, state kept live by `engine_react_util.useStepState`. Both recipes are declared in `base/tealdef/`, so the surface is typed. Plugin params arrive as `VehicleWidgetPluginParams` carrying `entityId`, `ownershipState` and `state`, with an `isPlayerOwned` helper beside them.

The window's ACTION BAR is NOT plugin-driven. Clone, Replace, Reverse, Stop and Send to Line are a fixed list built in `gui/entity_window/vehicle/vehicle.tl:395-470`. A mod adds cards to the body, never a button to that row, without dropping to mechanism 2 or 3.

## Age and condition are different quantities, and only one is banded

| | Condition | Age |
|---|---|---|
| Field | `maintenanceState`, per part | `agePercent`, per vehicle |
| Range | 0..1 | 0 to over 100 |
| Banded? | YES, five bands | NO banding anywhere |
| Restored by maintenance | yes | never |

Condition bands are `math.min(5, math.max(1, math.ceil(condition * 5)))`, labelled Very Bad, Bad, Mediocre, Good, Very Good (`gui/line_vehicle_mgmt/vehicle_util.tl:158-183`), with five icons at `::/gui/line_vehicle_mgmt/icons/condition_*.tga`. Clamped both ends, so there is no overflow band and **no end-of-life concept in them at all**. A vehicle well past its design life reads Good if it has been maintained.

Age is the other axis:

```lua
agePercent = math.max(0, mathutil.round((currentGameTime - purchaseTime) / lifetime * 100))
```

`gui/line_vehicle_mgmt/vehicle_util.tl:297-314`. Two properties matter. It is **self-scaling** -- `lifetime` is that model's own, from `getMinPurchaseTimeAndLifespan`, so a truck and a locomotive both read 50 at half their design life. And it is **clamped only below**, so values over 100 are past design life.

`getAge` also returns `timeRemaining`, which is nil once the vehicle is past its lifespan -- a second ready-made signal for the same thing.

**Neither `agePercent` nor `timeRemaining` is displayed anywhere in the base game.** The sole consumer is the statistics table's `VehicleAgeCell`, which renders the formatted `age` string and ignores both (`gui/statistics/statistic_vehicles.tl:234-252`). The game computes age against design life and never shows it.

## Naming -- use the game's own terms

The dialog where a train is built or edited has no single obvious name, and guessing one makes everything downstream harder to search.

| Thing | The game's term | Where |
|---|---|---|
| The dialog itself | **vehicle store window** | `VehicleStoreWindow`, `gui/line_vehicle_mgmt/vehicle_store_window.tl` |
| Editing an EXISTING train in it | **Modify mode** | `VehicleStoreMode = "Modify"`. The confirm button reads "Modify {count} Vehicles for {cost}" |
| Buying new, replacing whole units | **Buy mode**, **Replace mode** | Same enum |
| The train being assembled | the **cart** | `vehicleCartInfoState`, `cartEntry` |
| The assembled train | the **consist** | CSS classes `cart-row`, `consist-delete` |
| One locomotive or carriage in it | a **vehicle part** | `TransportVehiclePart`, grouped into `vehiclePartsLists` |
| The subsystem all of this lives in | **line and vehicle management**, LVM | `gui/line_vehicle_mgmt/`, `LVMMode` |

"Vehicle assembly dialog" and "assembler" are not the game's words. **Vehicle store window, in Modify mode** is.

## Money in the vehicle store window

Everything needed to itemise a transaction is computed, and only the net is ever shown.

```lua
FundsState = { funds, refund }
funds  = api.engine.util.finance.getPlayersBalance(api.engine.util.getPlayer())  -- NIL if infinite
refund = sum of api.engine.util.vehicle.getDepreciatedValue(entity)
         over cart entries whose vehicleEntity >= 0, i.e. ones that already exist
```

Built at `gui/line_vehicle_mgmt/vehicle_store_window.tl:3529-3548`. `totalPrice` accumulates separately (`:3758-3768`), charging an incoming part full `metadata.cost.price` and crediting an existing one `getPartPrice(part)`.

The two are merged at the last moment, in the confirm button's label: `formatMoney(totalPrice - fundsState.refund)` (`:4265-4278`). **That button is the only place money appears in the whole dialog.** There is no itemised cost, no per-part trade-in figure, and no running subtotal anywhere else, so a player learns what a removal was worth only after committing.

Note the namespace: balance is `api.engine.util.finance.getPlayersBalance`, and the base game's own comment flags `-- nil if infinite!`.

## The vehicle store has three modes, and none of them swaps a part

`VehicleStoreMode` is `Buy`, `Replace` or `Modify`.

- **Buy** adds new vehicles.
- **Replace** swaps WHOLE vehicles -- it multiplies the unit price by the count in `toReplace` (`gui/line_vehicle_mgmt/vehicle_store_window.tl:3904-3907`).
- **Modify** edits an existing consist. Its per-part operations are `remove`, `reverse`, `moveUp` and `moveDown` (`:3199-3230`). **There is no replace or swap for an individual part.** Changing one locomotive in a train means removing it and adding another.

Modify mode's PRICING is what misleads: an incoming part with `purchaseTime == 0` is charged full `metadata.cost.price`, while an existing part is credited `api.engine.util.vehicle.getPartPrice(part)`, its depreciated value (`:3758-3768`). The dialog therefore nets a delete-and-add out to roughly a swap price, which reads like an in-place swap in the ledger while remaining a delete-and-add in the interface. Do not infer the interaction from the arithmetic.

A new part lands with `purchaseTime = 0`, so a replaced unit is BRAND NEW and its accumulated age is gone.

`MainModButtonAreaExtension` is the one built FOR mods. The radial menu takes `modAreaEnabled = #mainModButtonAreaPlugins > 0` (`gui/main/game.tl:378-387`), so the mod area appears only when a mod fills it.

**The game bar's circular icon row is closed.** No extension point reaches it, and `GameBar.GameBarParam.Setup` is a fixed record of booleans (`hasPerksMenu`, `hasLineVehicleManager`, `hasInfrastructures`, `hasTracksMenu`). A button there needs mechanism 2 or 3.

### 2. Replacement

A resource of type `react-replacement-config` with a `doReplaceFn` replaces a base-game window outright. Collected at `gui/main/bootstrap_game.tl:13`.

### 3. Monkey-patching

Module tables are cached, so wrapping their fields affects the base scripts. Last resort. `RegisterWrapperExtensionPoint` (`react.lua:79-90`) is the sanctioned middle ground -- it wraps an existing recipe rather than replacing it.

### Enabling and disabling base-game widgets

`api.gui.byId` resolves a component **by id or by TAG** and can show, hide, enable, disable or highlight it (`api/tealdef/api/gui.d.tl:379-395`, reached via `byId` at `:1025`):

```lua
api.gui.byId.setEnabled(idOrTag, enabled, idOnly)      -- nil re-enables and drops the rule
api.gui.byId.setVisibilityByClass(idOrTag, visible, idOnly)
```

This matters for the ACTION BAR specifically, because `ActionBarButton` is a data record with no enabled flag -- only `isSpacer`, `icon`, `description`, `onClick`, `tag`, `customItem`, `sound`, `toggleButton`, `onValueChange`, `value` (`base/tealdef/gui/entity_window/entity_window_util.d.tl:44-62`). `description` is the hover text. Base buttons ship tags, the vehicle window's Clone being `entityWindow.vehicle.clone`, so tags are the handle there.

**A `builtin.Button` you build yourself needs none of that** -- it takes `meta.enabled` directly. The shipped disabled-and-unaffordable pattern is the vehicle store's Buy button (`gui/line_vehicle_mgmt/vehicle_store_window.tl:4280-4315`):

```lua
local disable = notEnoughMoney or (missionError and true)
builtin.Button(ref, {
	meta = {
		class = "primary, buy-now" .. (disable and ", error" or ""),
		enabled = not disable and viable,
		tooltip = (notEnoughMoney and _("Not Enough Money")) or ...,
	},
	content = ... builtin.TextView{
		meta = { class = "font-scale-body" .. (notEnoughMoney and ", error-font" or "") },
	},
})
```

`error` on the button and `error-font` on its label are the shipped classes for the unaffordable state. `hasEnoughMoney(fundsState, cost)` is at `:2995`. Copy this rather than invent a styling.

### Gotchas

Stylesheet selectors use `!class`, not `.class`. A selector written `Window.example-window` may parse without error and silently lose its class filter, becoming plain `Window`, after which sizing and alignment leak into other interfaces. Class names match `[%a%d%-]` -- letters, digits and hyphens, no underscores.

`as React` is a type annotation, not a runtime global. Treating it as one produces a nil.

**Ordering is `order`, not `priority`.** The loader reads `desc.order` and sorts `(l.order or 0) < (r.order or 0)` (`gui/main/react.lua:109-117`). The two game bar descriptors write `priority` -- the earnings plugin sets `priority = -2` with a comment about sorting left of the default -- and nothing reads that field, so they sort at 0. Copying them gives a plugin no ordering at all. The entity window descriptors write `order` correctly, the vehicle Balance card being 70 (`vehicle_eow_balance.res.lua:7`).

Showing a script's numbers in a window: write them to the entity's logbook from the script's `update` with `api.cmd.makeJournalLogEntryCmd(entity, {{name, integerValue, incremental}})`, and read them in the GUI with the logbook helpers. The base `town_growth.script.tl:314-336` does this for towns and `industries.script.tl:180-186` for the world entity. Vehicles and lines carry a `LOG_BOOK` too. GUI code can also read a game script's state the base way, `getComponent(api.engine.system.gameScriptSystem.getEntityForGameScript(name), GAME_SCRIPT).state` (`gui/entity_window/industry/industry.tl:56-66`). That is a component read, not the captured-handle `state:get()` that crashed (Traps).

A plugin descriptor may also carry **`condition`**, a `ScriptRef` resolved alongside the recipe (`react.lua:107`). That is the supported way to render a plugin only in some situations.

There is **no way to suppress another mod's or the base game's plugin** through the resource system -- `getPlugins` collects every registered descriptor unconditionally. Hiding a shipped card means `api.gui.byId.setVisibilityByClass` against an id or tag it exposes, or dropping to mechanism 2 or 3.

## Vehicle appearance -- instance attributes

The renderer reserves per-instance attribute slots, declared in `base/tealdef/scripts/transformator_util.d.tl:210-221` with values set at `scripts/transformator_util.tl:545-546`:

| Attribute | Slot | Note |
|---|---|---|
| `colorAttributePostition` | 0 | A single colour |
| `ageAttributePostition` | 1 | An AGE attribute, per instance |
| `color0..3AttributePostition` | -- | Four colours of the `cblend` blend, the livery system |

Spelling is the game's: `Postition`, not `Position`.

Two consequences. Colour is the cheap way to distinguish vehicles visually -- a flat colour plus a four-way blend, both per instance, so two units of one model can differ. `vehicle_react_util` carries `cblendFileName : string` and `color : Vec3f`.

And the renderer already has an **age slot**. Whether anything reads it is UNVERIFIED -- the extracted base content only declares the constant, it never sets or consumes it. If it does drive weathering, visual ageing is free. Worth a probe before building anything that duplicates it.

## Registering resources at runtime

`ResTypeRep` (`api/tealdef/api/res.d.tl:13-72`) carries `add`, `addAsTable`, `setVisible` and `setAsTable`, and **every repository inherits them, `modelRep` included** (`:75`).

Two warnings sit against using them mid-game:

- The interface header says resources are "generally static (initialized when the game starts and don't change)" (`:9-10`).
- In the `Res` listing, most repositories are documented as holding data "from the X files **and from dynamically generated** X" -- bridges, constructions, multiple units, street templates, modules, railroad crossings, street styles. `modelRep` is the one that omits that clause, reading only "containing all the game models and metadata" (`:143` against `:122-139`).

That omission may be an oversight or may be the truth. Nothing on disk settles it, so it needs a probe: register a model at runtime, buy it, save, reload, and see whether it survives.

## Cargo, strings and economy

| Repository | Reaches |
|---|---|
| `cargoTypeRep` | cargo types, with `add`, `addAsTable`, `find`, `getAll`, `forEachCargoType` |
| `cargoClassRep` | cargo classes |
| `economyRep` | the `.eco` economy resources |
| `modelRep` | all models, plus `forEachModelWithMetadata(metadata, callback)` |
| `constructionRep`, `metaConstructionRep` | constructions and custom resources |

Every repository carries `getAsTable` and `setAsTable`, so a resource can be read and written as a plain Lua table.

Adding cargo and industry types works -- a third-party mod ships seven new cargo types and nine new industry types.

Strings live in `strings.json` at the mod root (TF2's `strings.lua` is gone), with `loadLanguage` as the modifier hook and `base/strings/` as the base game's own. The editor strips non-ASCII characters from strings.

`DistanceSpeedUnit` is `Metric` or `Imperial`, and `PowerUnit` is `KW` or `HP`, so unit presentation is already a game concept.

## Towns and industries

`Town` carries `initialLandUseCapacities`, `capacityScalingFactor`, `levelToCapacityDistributionWeights`, `sizeFactors`, `cargoNeeds`, `developmentActive`, `noise`, `pollution`.

Town growth is writable through production commands: `makeTownSetInitialLandUseCapacitiesCmd`, `makeTownUpdateSizeCmd`, `makeTownUpdateCargoNeedsCmd`, `makeTownCustomDistributionWeightsCmd`, `makeTownSetDevelopmentActiveCmd`, `makeTownDevelopAtCmd`.

Town happiness is **readable only in practice**. `UtilTown.getTownHappinessStats(townEntity, numTopLines) : TownHappinessStats` reads it, but the only write is `makeSimPersonSetHappiness`, which sits in the debug record. Anything wanting to affect happiness has to work indirectly through growth, capacity or the reputation system.

`UtilStock.getCargoDeliveredPerYear(stockListEntity, cargoTypeId)` and `getCargoTypeDeliveredPerYear` read delivered volume per year.

## State persistence

Two routes, both inside the savegame:

- `CustomState.state : table` on an entity
- `GameScript<T>.state` plus `state_native`, with `addedToExistingSavegame` to detect a mid-save install

**Writing files is whitelisted to three userdata folders**: `heightmaps`, `mod_presets`, `towns_industries`. Anything else is refused. That whitelist lives in the game binary and has already changed once in a patch, breaking every mod relying on it. Savegame state is the safe home.

`app.saveUserdata` serialises and writes the whole table in the calling frame.

## Save compatibility

`mod.json` declares `severityAdd` and `severityRemove`, each `0` none, `1` warning, `2` critical, controlling what the player is warned about when the mod is added to or removed from an existing save.

`cosmetic: true` keeps achievements enabled. A mod that writes per-vehicle state cannot honestly claim it.

Each game script is an entity in the save. On load the engine reconciles them with the mod's `.gs` files, measured 2026-10-22: a dropped one logs `Removing entity <id> for GameScript <mod>::/<path>.gs which is no longer available`, a new one logs `Creating entity for newly added GameScript <mod>::/<path>.gs`. So a mod can add or retire a game script between versions and old saves still load. The removed script's state goes with its entity.

## Performance

Measured ceilings from practitioners running real mods:

- Reading one or two fields per vehicle at a 1-2 second interval over roughly 400 vehicles is cheap -- about 200 calls per second, less than a single open line window costs.
- A 300 KB state table rebuilt and written every 1-2 seconds measured 4-5 ms to build and 15-19 ms to write, which is a visible stutter on a slower machine.
- The working pattern for a per-entity sweep is time-slicing to a 2 ms budget per frame, resuming next frame, so a full cycle spreads over dozens of frames instead of stalling one.
- Vehicle positions only change on simulation ticks, so sampled positions need interpolating for smooth display.

## Traps

| Trap | What happens |
|---|---|
| **`runFn` runs once per loader thread, not once per load** | One load fired it 14 times across the Main, Load Game Pool, Sim Pool and StreamingModel threads, each with its own Lua state. `postRunFn` fired once per load. State built in `runFn` is per thread, so a counter there counts one thread's share and a side effect there happens 14 times (measured in `crash_dump/stdout.txt`, 2026-10-16). A later load counted 46, adding Simulation Thread, Main Pool 1-6, ConstructionBuilder and the GUI's React Worker Pool states, which spawn lazily when a window first needs them (2026-10-22) |
| `require` of a `.tl` file from `runFn` needs the mod id and the extension | `runFn` has an empty require stack, so a bare `fleet_manager/teal_probe` resolves to `::/` with no mod and fails with "module not found". `catinspace_fleet_manager_1::/fleet_manager/teal_probe.tl` loads and runs Teal with no build step (`base/init.lua:97-104`, probe verified in game) |
| **Replacing a vehicle keeps the entity id but swaps the consist** | Per-instance state keyed on entity id silently belongs to a different vehicle. Fingerprint `transportVehicleConfig.vehicles[i].part.modelId` and reset when it changes |
| `getComponent` returns plain Lua tables, not C++ vectors | `ipairs_native` calls `:at` and fails silently on them |
| `captureParams` is the first argument | The wiki's documented argument lists omit it |
| A plain `.lua` game script ending in `return { update = ..., handleEvent = ... }` | Fails with `function data() not defined` on every tick. A `.lua` script must define a global `function data()` returning the table, like every shipped `.script.lua`. A Teal `.script.tl` may `return` the table instead (measured in game, 2026-10-20) |
| Walking model metadata with `pairs` | In `postRunFn`, `api.res.modelRep.get(id).metadata` and everything under it is typed userdata. `pairs` fails, so read each field by its declared name (`api/tealdef/api/type.d.tl`, `ModelMetadata`). In a `loadModel` modifier the same data is a plain table (measured, 2026-10-20) |
| Game script environment | Measured 2026-10-20 in a game script: `require` of the mod's own `.lua` works, `api.res.modelRep.getAll()` works (4438 models), and `rawget` is NOT defined. The script loads in several Lua states, so module-level variables are per-state copies. Anything that must persist goes in the script's own `state`. Which state runs what, measured 2026-10-22: `handleEvent` for `OnCalcTicketPrice` ran only on the Simulation Thread (180 of 180 fares), and `update` ran on a rotating Sim Pool thread |
| A script's `state` outside its own callbacks | CRASHES THE GAME. Measured 2026-10-21: a `town_util` wrapper, called by the towns script's `calcAuthorityScore`, ran the fare script's `state:get()`. `GameScriptNotificationHelper.cpp:10 GetStateTable` threw `std::exception`. `pcall` caught it, then the engine hit a fatal assert (`newIndex == stateTables.size()`) and crashed. Touch `state` only inside the script's own `update` / `handleEvent`, and hand anything else a plain copy |
| Patching a shared module from a game script reaches the GUI | It doesn't. The GUI has its own Lua state with its own `ug_require` cache. The town window's `TownRatingStatus` calls `town_util.GetRatings()` there (`game_mechanics/towns/town_react_util.tl:642-647`), so a game-script patch changes town growth but not what the window shows |
| A wrapper installed once into a cached module | The module can outlive the script that patched it across a save load, so a "patched already" flag leaves the old script's upvalues in charge. Install the wrapper once and have it call a hook field every load of the script overwrites |
| Fractional year from `getYear()` and elapsed time | Each Lua state starts its own count, so states disagree after a mid-year load. `api.engine.util.getCalendarDate(gameTime)` returns year, month and day (`api/engine/util.d.tl:1027-1030`) |
| Reading model metadata by name | Works: `transportVehicle.carrier` is a number (match it against `api.type.enum.Carrier`, declared ROAD, RAIL, TRAM, AIR, WATER, and AIR measured as 3), `compartments[i].loadConfigs[j].cargoEntry.capacity` and `.cargoTypeSet.cargoClassesIncluded` index from 1 with `#`, and the classes come back as strings. Take the largest `loadConfigs` capacity per compartment, as the base formula does: the Citaro G1's first config holds 28 against a base-formula total of 112. Its running cost read in `postRunFn` was 181232, exactly the base formula's figure, so either that save's difficulty scale was 1 or difficulty applies after this point -- not yet told apart (measured 2026-10-20) |
| `vehicleEntity` on a cargo `OnCalcTicketPrice` item | On a train it has no `TRANSPORT_VEHICLE` component, so reading the consist from it fails. Take the carrier from `SimCargo.pickupPoints[#pickupPoints].carrier`. Passenger items' `vehicleEntity` does carry the component (measured 2026-10-20) |
| Mod option indices | `allModParams[modId][key]` is the JSON `defaultIndex` plus 1, so the first choice arrives as 1. `allModParams` also holds `""` for the base game and every DLC pack as its own mod id (measured, 2026-10-20) |
| `defaultIndex` is zero-based | Lua arrays are one-based |
| Stylesheet `.class` instead of `!class` | Parses without error, loses the class filter, leaks styling into other interfaces |
| `.res.lua` and `.gs.lua` return through `data()` | Ordinary modules return the table directly. Do not wrap every file in `data()` |
| Journal enums are integers behind userdata | `pairs` gives nothing and `tostring` gives an address. `FinanceData:unfoldKey(k)` returns the parts |
| A mod cannot reference another mod's assets by path | Worked in TF2, does not resolve in TF3 |
| The file-write whitelist changed in a patch | It broke every consumer. Do not depend on it |

Mod-vs-mod conflict on the interface resolves by load order -- the mod earlier in the list wins that part, and the other mod's version of that part is left out while everything else from both survives. This is reported by one author for the GUI replacement mechanism and should not be generalised to resource overrides without testing.

## Developing and testing

A mod in development goes in the staging area, where the game loads it as a development mod:

```
~/Library/Application Support/Steam/userdata/<steam-id>/3493540/local/staging_area/
```

Verified on this Mac: a symlink in `staging_area/` named for the mod id, pointing at the repo's `mod/` directory, loads as a development mod, so an edit in the repo is live with no copy step. Fleet Manager has run this way since 2026-10-16 (`staging_area/catinspace_fleet_manager_1 -> /Volumes/projects/tf3-fleet-manager/mod`).

Returning to the main menu and reloading a savegame mixes old and new code, so an edit needs a quit and relaunch (`testing.md`, "An edit needs a restart"). The game auto-reloads mod scripts and gives up after three consecutive failures.

Errors surface as a red in-game screen with a copy-to-clipboard button, and in `.../3493540/local/crash_dump/stdout.txt`. Log with `log.message()`, `log.warning()` and `log.error()`, prefixed with the mod name. `debugPrint(table)` prints a table's structure.

The Mod Hub download folder is managed by the game. Do not write into it.

## Publishing

Mod anatomy: a directory named for the mod id, containing `mod.json`, `_metadata/modinfo.json`, `_content.json`, `strings.json` and `content/`.

Upload through the Mod Hub in the main menu, signed in with a Paradox account that fronts mod.io. A staging-area mod opens a dialog that reads its name, tags, author, description and preview from `_metadata/modinfo.json` and `_metadata/0.png`, with a pencil to edit them. Below sit a Set Public box, Update Metadata (greyed on a first upload), a changelog field, Validation with a Re-Validate button, read-only PC and Console ticks showing which platforms the package validated for (the player cannot untick one), and "A new mod will be created on mod.io" before the first Upload. A first upload waits as pending approval before it is listed. **Bump `revision` in `mod.json` before every upload** -- a package byte-identical to one already uploaded is rejected. The game writes `_metadata/mod.io_fileid.txt` and `.cooked_*` files into the staging copy, both of which belong in `.gitignore`.

Platforms belong to the FILE rather than the mod, and are fixed at upload. Mod size limit is 500 MB. Mods are free and non-commercial only. Game files may be used, but the source must be stated.

There is no Steam Workshop, by design -- mod.io is the single cross-platform destination so that Epic, GOG and console players are not excluded.

## Open questions

Settling any of these needs a test probe in the game, not more reading.

| Question | Why it matters |
|---|---|
| Is `api.cmd.debug.*` callable in a normal game? | Only alternative route to direct maintenance-cost writes. Not needed if journal booking works |
| What distinguishes `Maintenance.VEHICLE` from `Maintenance.VEHICLE_MAINTENANCE`? | Decides which category a booked cost belongs in |
| Is the `app.saveUserdata` three-folder whitelist the only file-write path? | Everything about persisting outside the savegame depends on it |
| Does a persistent world-space overlay perform acceptably over a large fleet? | No shipped mod does this, so there is no precedent to measure against |
| Does load order govern resource overrides as well as interface replacement? | Compatibility with other vehicle mods |

*Sources: the game's own `api/tealdef/` and `base/tealdef/` declarations and shipped `mods/release/` content. Practitioner measurements and traps from published TF3 mod repositories and their documentation.*
