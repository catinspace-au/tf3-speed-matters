# How TF3 pays for a delivery

How the game prices each delivered unit of cargo and each passenger fare, what a mod can read at that moment, and the routes to change the price. Every claim carries the file it came from.

Notation: `$TF3` is the install directory. `zip!path:line` is a file inside one of the install's archives, for example `economy.zip!economy/cargo_income.script.lua:3` is in `$TF3/base/content/economy.zip`. `bin@N` is byte offset N of a string in the `TransportFever3` binary, from `strings -t d`.

## The formula

Distance (`economy.zip!economy/cargo_income.script.lua:3-7`) is crow-flies in 3D, plus eight times any climb:

```lua
travelDistance = sqrt(dx^2 + dy^2 + dz^2) + 8 * max(dz, 0)
```

Cargo (`cargo_income.script.lua:10-13`):

```lua
income = incomeFactor * captureParams.difficultyFactor * travelDistance
```

Passengers (`cargo_income.script.lua:14-17`):

```lua
income = incomeFactor * difficultyFactor * travelDistance * (0.5 + (vehiclePriceFactor or 0.5))
```

- `incomeFactor` comes from the cargo type's own `scriptRef`, bound once per type at load (`BindIncomeFactorFnToCargoType`, CargoTypeRep.cpp, bin@68968159). The Lua side is `fn(captureParams, timeInMs)` (`economy.zip!economy/cargotype.script.lua:7-56`).
- All 36 cargo types bind `constantFn`, which ignores time and returns `4 + (3.2 - 4) * 0.25` = **3.8 per metre** (`cargotype.script.lua:7-13`). Passengers bind `passengersFn`, `62.5 * 0.001 * 35 * 1.5 * 1.1` = **3.609 per metre** (`cargotype.script.lua:50-53`). `base.zip!base/model_metadata_util.lua:499` agrees: `averageCargoIncomePerKm = 3700 -- passengers 3600, cargo 3800`.
- `difficultyFactor` is `{0.5, 0.75, 1.0, 1.25, 1.5}` from the difficulty menu, set in the base mod's `preRunFn` (`base.zip!base/mod.script.tl:207-219`, `base.zip!base/difficulty_util.tl:37,61-62`).
- No shipped vehicle authors `transportVehicle.priceFactor`, and every authored `comfortFactor` is 0 or above, so the carrier defaults in `base.zip!base/base_mod.lua:46-62` never fire on base vehicles. Measured 2026-10-21: `vehiclePriceFactor` is the model's `transportVehicle.priceFactor` (0.5 on a base bus), and the passenger `travelDistance` is crow 3D between the boarding and alighting stops. Crow 296 m between two bus stops, `basePrice / crow` = 3.609, exactly `passengersFn * (0.5 + 0.5)`.

**The game was built for pay that decays with delivery time and then switched it off.** `logisticDecayFn`, `stoneFn` and `constructionMaterialsFn` sit in `cargotype.script.lua:14-49`, and decay parameters are still authored on every cargo, but nothing binds them.

## The per-delivery hook -- `OnCalcTicketPrice`

After the formula, the engine fires `OnCalcTicketPrice` to every game script with a batch of per-item params (`$TF3/base/tealdef/scripts/gamescript.d.tl:3-18`):

```lua
CalcTicketPriceEvent      { vehicleEntity, lineEntity, simEntity, basePrice, distance }
CalcTicketPriceCargoEvent { vehicleEntity, lineEntity, simEntity, stockListEntity, basePrice, distance }
```

Cargo events arrive with `id == "TransportVehicleSystem"`, passenger events with `id == "SimEntityAtVehicleSystem"`.

A handler returns a table of multipliers:

- `multipliers[0] = m` applies to every item in the batch -- the base game's own comment reads `-- multipliers[0] is used for all` (`game_mechanics.zip!game_mechanics/company/company_growth.script.tl:167-169`)
- `multipliers[i] = m` applies to the i-th param (`game_mechanics/subventions/deliver_cargo/deliver_cargo.script.tl:467`)
- Values below 1 are shipped (the company cut, 0.5 to 1) and above 1 (the subsidy reward, 2)

The shipped subscribers, all in `game_mechanics.zip`:

| Script | Returns | Does |
|---|---|---|
| `company/company_growth.script.tl:159-170` | `[0]` = company multiplier | the per-level revenue cut |
| `subventions/deliver_cargo/deliver_cargo.script.tl:456-484` | `[i] = 2` | subsidy reward, also counts deliveries |
| `subventions/deliver_cargo_town/deliver_cargo_town.script.tl:548-586` | `[i] = 2` | subsidy reward |
| `subventions/deliver_passengers/deliver_passengers.script.tl:284-302` | `[i] = 2` | subsidy reward |
| `towns/towns.script.tl:401-431` | nothing | feeds the town on-time rating from `isGoodQuality` |
| `towns/town_growth.script.tl:620-645` | nothing | town experience per delivered item |

Company growth and subventions are separate game scripts, so the engine already merges returns from two scripts on one event. **How it merges them is UNVERIFIED** -- it is in the C++ (`CalcPrice`, bin@68866918). Within the subventions script the last non-nil return wins (`subventions.script.tl:570-583`), so two overlapping subsidies do not stack.

Cargo events fire at unload into a stock. Some carry `stockListEntity = -1`, which the base handlers skip (`towns.script.tl:406`, `town_growth.script.tl:626`). What those are is open: a transfer between carriers goes through a warehouse, which owns a stock list (`engine.d.tl:1577-1584`, `warehouse.script.lua:296-331`), so a transfer leg most likely carries the warehouse's stock list, not -1. None appeared in a run with a train -> warehouse -> truck chain (2026-10-22).

## What a mod can read at delivery

| Source | Field | Declared at |
|---|---|---|
| `SimCargo` on the item's `simEntity` | `startTime` "when the cargo item was produced", `pickupTime`, `deliveryExtensionDuration` "extra time to deliver", `speed`, `cargoType`, `sourceEntity`, `pickupPoints {vehicle, line, position, carrier}` | `$TF3/api/tealdef/api/engine.d.tl:947-981` |
| `SimPerson` | `pickupTime`, `happiness`, `travelTimes` | `engine.d.tl:1086-1115` |
| `SimEntityMoving`, `SimPersonAtVehicle` | `expectedArrivalTime` | `engine.d.tl:1058,1082` |
| `GameTime` | `gameTime` in sim milliseconds | `engine.d.tl:425-438` |
| `api.engine.util.cargo.isGoodQuality(entity)` | on time, or a happy person | `$TF3/api/tealdef/api/engine/util.d.tl:710-714` |
| `api.engine.util.stock.getAdjustedDeliveryTime(cargoTypeId)` | the expected delivery time in seconds, year-adjusted, per type, with no distance term | `util.d.tl:132-135` |

The base game reads `SimCargo` inside its own `OnCalcTicketPrice` handler (`towns.script.tl:421`), so the component is alive at that moment. Elapsed delivery time is readable per item -- the "pathfinding travel times are not accessible" note in `mod-api.md` does not extend to it.

## Per-cargo parameters

From the 37 shipped `*.cargo.lua` files:

| Field | Values | Pay reads it |
|---|---|---|
| `scriptRef.fileName` | `constantFn` x36, `passengersFn` x1 | YES, becomes `incomeFactor` |
| `scriptRef.params.initialPrice` / `finalPrice` | 4 / 3.2 on every cargo | YES, through `constantFn` |
| `scriptRef.params.decayRate` / `decayMod` / `decayStart` | vary, vegetables 0.015/0.1/50, coal 0.005/1/200 | NO, only the unbound decay functions read them |
| `timeToDeliverInSeconds` "Lifetime of cargo in seconds" (`api/tealdef/api/type.d.tl:5270-5272`) | see below | NO, it feeds the on-time check, which feeds towns |
| `loadSpeedFactor`, `weightFactor`, `cargoClasses`, `category` | | NO |

`timeToDeliverInSeconds` by cargo:

| Seconds | Cargo |
|---|---|
| 900 | meat |
| 1125 | vegetables, fish, beverages |
| 1286 | grain |
| 1500 | wool, clothes, plastic, tires, fabric, fertilizer |
| 1800 | books, paper, furniture, tinned food, chemicals, rubber |
| 2250 | cement, glass, fuel, machines, tools, vehicles, dyes, sawdust |
| 3000 | bricks, clay, coal, logs, planks, crude oil, sheet metal |
| 4500 | iron ore, sand, steel, stone |

Passengers declare none. `passengers/passengers.cargo.lua` has no `timeToDeliverInSeconds`, so a passenger tolerance has to come from the mod's own config.

In distance terms, at crow-flies with no waiting:

| Seconds | km at 50 km/h | km at 100 km/h |
|---|---|---|
| 900 | 12.5 | 25 |
| 1125 | 15.6 | 31.3 |
| 1800 | 25 | 50 |
| 3000 | 41.7 | 83.3 |
| 4500 | 62.5 | 125 |

## What yellow and red are

There is no per-item yellow or red. Per item the state is one boolean, `isGoodQuality`. The colours are fractions over a group in a stock, vehicle or station: `Normal` none late, `Inferior` some late, `Poor` more than half late (`gui.zip!gui/main/cargo_react_util.tl:159-164`, `gui.zip!gui/main/hud_icon_toolbox.tl:64-68`). The game's own text says lateness costs town rating and says nothing about pay (`game_mechanics.zip!game_mechanics/finance/finances_cargo_lifetime.tl:340`, `$TF3/base/strings/en/LC_MESSAGES/base.mo`).

## What lateness does to a town

Lateness reaches a town through its "Delivery" rating, `town_util.getRatingCargoDelivery` (`game_mechanics.zip!game_mechanics/towns/town_util.tl:505-519`):

```
late, total   = api.engine.util.town.getTownDeliveriesStats(town, half a game year)
onTime        = 1 - late / max(10, total)
low           = 1 - exp(-0.35667 * s)
high          = -1.2 * min(s, 1)^2 + 2.2 * min(s, 1)
rating        = clamp((onTime - low) / (high - low), 0, 1)
```

`s` is the cargo-delivery sensitivity, a difficulty option (`townConfig.sensitivityCargoDelivery`, default index 4 in `town_ratings_sensitivity.res.lua`), overridable per town. At `s <= 0` the rating is a flat 1.0, so lateness stops counting. The engine does the late counting, from the same `isGoodQuality` boolean.

Then `floor(rating * 6)` bins it into six levels, VeryPoor to Excellent (`town_util.tl:983-985`). Growth reads those levels, never the raw value.

`towns.script.tl:401-430` also handles `OnCalcTicketPrice` and keeps a per-town running average, `eventFactors.onTimeItemDelivery`, over max(50, recent volume) items. Nothing in the shipped scripts reads it, and the per-item reputation hit beside it is commented out (`town_util.tl:927-952`). Dead weight as of 2026-10.

The towns script takes three events a mod can send (`towns.script.tl:45-53`, `296-375`):

| Event | Params | Effect |
|---|---|---|
| `setTownRatingSensitivity` | `townEntity`, `rating`, `sensitivity` | per-town sensitivity for one rating, 0 switches it off |
| `resetTownRatingSensitivity` | `townEntity` | back to the difficulty default |
| `decreaseReputation` | `townEntity`, `amount`, `reason` | negative `amount` is a penalty under `reason`, positive recovers |

`reason` must be one of `Unknown`, `Trees`, `Rocks`, `TerrainModification`, `SeveredConnection`, `FailedSubsidy`, `DemolishedTownBuilding` (`towns.d.tl:18-26`). There is no lateness reason, so a mod's own delivery penalty shows as `Unknown` in the town's breakdown.

## The company-level revenue cut

It is an `OnCalcTicketPrice` multiplier: `1 + (level - 1) * (m - 1) / 14` (`game_mechanics.zip!game_mechanics/company/company_progression_util.tl:25-39`), with `m = 0.5` in `company/company_growth_config.res.lua:6` overridden by the difficulty's `inflationFactor`, `{1, 0.9, 0.75, 0.6, 0.5}` (`base.zip!base/difficulty_util.tl:47`, `base/mod.script.tl:694-697`). It keys on `potentialLevel` (`company_growth.script.tl:47-48`), so it lands as the population grows, before the player applies the rank. Vehicle running costs were pre-halved to allow for it (`base.zip!base/model_metadata_util.lua:507`).

## Routes to change pay

| Route | Rung | Status | Sees delivery time | Verdict |
|---|---|---|---|---|
| A. Own `.gs.lua` game script returning per-item multipliers from `OnCalcTicketPrice` | 1 + 5 | PROVEN pattern: two base scripts return multipliers, first-party mods ship `.gs.lua` files (`mods/release/urbangames_campaign_mission_08/content/mission.zip!mission/rocket/rocket.gs.lua`) | YES, per item | **Use this** |
| B. `preRunFn` sets `baseConfig.economy.cargoIncomeScript` | 2 | PROVEN writable (`base/mod.script.tl:174-175`) | NO | Global rate only. One slot, last writer wins |
| C. `addModifier("loadCargoType", fn)` retargets each cargo's `scriptRef` | 3 | DECLARED, no shipped user | Only if `timeInMs` is the item's elapsed time, UNVERIFIED | Fallback |
| D. Book an `INCOME` journal entry per delivery | 1 | DECLARED | depends | Wrong attribution, a command per delivery |
| E. Shadow the base pay scripts | -- | -- | -- | Forbidden |

## Open questions

| # | Question | Probe |
|---|---|---|
| P1 | How returns from several scripts combine | Return `{[0] = 2}` with a high-level company. Compare one delivery's income with and without the mod's script. A product means multiplicative |
| P2 | Whether `basePrice` already includes difficulty but not the company cut | Log the param, compare `basePrice` with `3.8 * difficultyFactor * distance` |
| P4 | The on-time rule | Log `startTime`, `pickupTime`, `deliveryExtensionDuration`, `gameTime`, `isGoodQuality`, `getAdjustedDeliveryTime` and fit the rule |
| P5 | What `timeInMs` is | A `loadCargoType` modifier pointing one cargo at a logging function |
| P6 | How `getAdjustedDeliveryTime` moves with year | Read it for vegetables after `makeGameSetDateCmd` to 1900, 1950, 2000 |
| P7 | The passenger `priceFactor` default | Read it from `modelRep` for a bus, tram, train, plane, ship |
| P10 | Mid-save install | Subscribe in `update` when `not state:hasEventSubscriptions()` (the `subventions.script.tl` pattern), load an existing save |
| P12 | Whether multiplied income lands on the vehicle and line balance | After P1, read `calculateBalance({vehicle}, ...)` |
| P13 | What `SimCargo.speed` holds | Log it beside distance over elapsed time |

## Measured in game

A probe game script, laid out like the shipped mission 01 `init.zip!init/init.gs.lua`, subscribed to `OnCalcTicketPrice` in `update` and logged each priced item: `basePrice`, `distance`, the `SimCargo` timestamps, `gameTime`, `isGoodQuality` and `getAdjustedDeliveryTime`. It was removed once these answers were in. To probe again, copy `fare.gs.lua`: its `data()` names `<script>@update` and `<script>@handleEvent`, and the script's `data()` returns those two functions.

Measured 2026-10-20, a logs train and a bus line:

| Probe | Answer |
|---|---|
| P4, elapsed from production or pickup | pickup. `SimCargo.startTime` was 0 on every item, `pickupTime` set (613000-713000 ms against delivery at 800200-844200) |
| P13, what `SimCargo.speed` holds | nothing: 0 on every item. Realism has to come from elapsed time against distance |
| Event `distance` | nil at runtime, for cargo and passengers alike, though declared. `basePrice` already carries it (4602.77 per log on one line). Crow distance comes from `SimCargo.sourceEntity` and `targetOrPickupEntity`, or from `basePrice` |
| Crow distance from positions | not via `getConstructionEntityForSubconstruction` plus `CONSTRUCTION.transf`: both ends came back nil for a logs line (source 16551, target 27336). Back it out of the fare instead: `basePrice / (incomeFactor * difficultyFactor)`, 4602.77 / 3.8 = 1211 m there, the distance the game pays on |
| Passenger trip time | `now - TRANSPORT_VEHICLE.lineStopDepartures[SIM_ENTITY_AT_VEHICLE.lineStop0 + 1]`, dwell at intermediate stops included. Checked against `sectionTimes`: one section 67.6 s against 65 s, two sections 160 s against 56 + 95 s. A 0 entry means not yet seen since load |
| `sectionTimes[k]` | travel time from line stop k-1 to stop k (1-based), leaving to arriving, dwell excluded. Passengers get off 2-3 s after arrival |
| Dwell at a stop | the gap between two departures less the travel time of the section between them |
| `StartedLineUsage` in a game script | nothing arrived in minutes of bus traffic. The base scripts subscribe to `"OnStartedLineUsage"` (`town_growth.script.tl:569`, `celebrations.script.tl:129`), so the probe's name may have been wrong. Not needed: the trip start comes from `lineStopDepartures` |
| Town rating patch | works: `ug_require "/game_mechanics/towns/town_util.tl"` from a game script returns the module the towns script uses, and a replaced `getRatingCargoDelivery` gets called by it |
| Difficulty income | `allModParams[""]["advancedOptions.cargoIncome"]` and `passengerIncome` index `{0.5, 0.75, 1.0, 1.25, 1.5}` (`difficulty_util.tl:38`). Medium is index 3, factor 1.0, so a Medium save can't show whether `basePrice` includes it |
| Passenger events | `SimEntityAtVehicleSystem`, `basePrice` set, no `SimCargo`, and no trip start time anywhere on the person, so the mod times the ride from the vehicle's `lineStopDepartures` at the boarding stop |
| P3, multi-leg cargo | paid ONCE, at the final drop, on the whole trip's crow distance. Measured 2026-11-08 on a train -> truck route: 12 items, no event at the transfer, paid 989-1091 m against 1132 m pickup-to-drop crow and 1179 m for the truck leg alone. `pickupTime` is the FIRST pickup, so elapsed spans every leg and the transfer wait |
| `SimCargo.pickupPoints[k].position` | world metres, one per leg, with that leg's `vehicle`, `line` and `carrier`. A train's reads sit up to a train length from the station (rail 923 m against 1211 m paid on one line). `api.engine.util.vehicle.getPosition(lastLeg.vehicle)` at the fare event gives the drop |

Load-step probes, same dates:

| Question | Answer |
|---|---|
| P6, how `allModParams` indexes an option | `delivery.strength=3` against a JSON `defaultIndex` of 2, so indices count from 1. The table carries `""` for the base game and each DLC pack, so a loaded partner mod shows by its id |
| `api.res.modelRep` in `postRunFn` | readable by declared field name only, since metadata is userdata that `pairs` and `ipairs` can't walk. Walk arrays with `for i = 1, #arr`. 326 transport vehicles with both DLC packs. `transportVehicle.carrier` is a number, mapped through `api.type.enum.Carrier` |
| `town_util` from a game script | `ug_require` returns the module the towns script uses, so a wrapped `getRatingCargoDelivery` is called by it |

Day length disagrees between scripts: `cargotype.script.lua:3` uses `millisPerDay = 2000`, `base.zip!base/model_metadata_util.lua:503` uses `secondsPerDay = 4`.

*Sources: the install's own archives and declarations, read 2026-10-20.*
