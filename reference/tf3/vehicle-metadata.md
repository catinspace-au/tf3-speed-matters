# Vehicle model metadata -- what each vehicle declares

What a TF3 vehicle model carries about itself, read from the base game's vehicle archives. A mod reaches these fields at load through `addModifier("loadModel", fn)` and at runtime through `api.res.modelRep.get(modelId).metadata`, so anything derived from them works for vehicles from other mods too.

Regenerate the survey table after a game patch:

```bash
python3 -I tools/model_metadata.py "<install>/base/content/vehicle" > model-metadata.tsv
```

## Where the models are

`base/content/vehicle/<kind>/<model>.zip`, one archive per vehicle, each holding a `<model>/<model>.mdl`. Kinds are `bus`, `car`, `helicopter`, `plane`, `ship`, `train`, `tram`, `truck`, `waggon`, `zeppelin`. The base game ships 306 models with a `transportVehicle` block.

## The fields that matter

From `train/emd_sd40.zip`, `emd_sd40/emd_sd40.mdl`:

| Field | Example | Unit |
|---|---|---|
| `availability.yearFrom`, `.yearTo` | 1972, 2010 | calendar year, `yearTo = 0` means still on sale |
| `landVehicle.topSpeed` | 29.167 | metres per second (105 km/h) |
| `landVehicle.engines[i].power` | 3000 | kW |
| `landVehicle.engines[i].tractiveEffort` | 410 | kN |
| `landVehicle.engines[i].type` | `DIESEL` | one of `HORSE`, `STEAM`, `ELECTRIC`, `DIESEL` |
| `landVehicle.weightEmpty` | 167000 | kg |
| `maintenance.lifespan` | 36525 | game seconds, see below |
| `maintenance.runningCosts` | -1 | -1 means the game derives it |
| `cost.price` | -1 | -1 means the game derives it |
| `transportVehicle.carrier` | `RAIL` | `ROAD`, `RAIL`, `TRAM`, `OTHER`, `AIR`, `WATER` |
| `transportVehicle.compartments[].loadConfigs[].cargoEntry.capacity` | 4 | units of the load |
| `...cargoEntry.cargoTypeSet.cargoClassesIncluded` | `{ "PASSENGERS", }` | what the vehicle carries |

## Lifespan is game time, not years

`vehicle_util.getLifespan` returns `maintenance.lifespan * 1000`, compared against game time in milliseconds (`gui.zip`, `gui/line_vehicle_mgmt/vehicle_util.tl:31-33`). How many calendar years that is depends on the calendar speed: `api.util.getYearDuration(millisPerDay)` gives a year in milliseconds (`api/tealdef/api/util.d.tl:106-108`), and `millisPerDay` is on the game-speed component (`api/tealdef/api/engine.d.tl:421`). The default `millisPerDay` is UNVERIFIED.

Every base lifespan is a whole number of years at 730.5 s a year, which is 2 s a game day: 10958 = 15, 14610 = 20, 18262 = 25, 21915 = 30, 25568 = 35, 29220 = 40, 36525 = 50, 42369 = 58. So the models were authored for a 2000 ms day. Convert with `getYearDuration` anyway, since the player can change calendar speed.

Lifespan is set per model, and road vehicles turn over fastest:

| Kind | Most common lifespans |
|---|---|
| bus | 21915 (20 of 24 models) |
| truck | 29220, 25568 |
| tram | 36525, 21915 |
| train | 36525, 29220 |
| waggon | 36525 |
| ship | 36525 (all 27) |
| plane | 36525, 42369 |
| helicopter | 36525, 42369 |

## What a vehicle carries -- passenger or cargo

**A locomotive declares no load of its own.** Every pure locomotive carries `capacity = 4` with empty cargo sets, so the passenger or cargo split cannot come from the loco.

**What carries the load declares it.** Wagons, multiple units, buses and trucks name their load in `cargoClassesIncluded`. The waggon classes are `PASSENGERS`, `BULK`, `GOODS`, `LIQUID`, `FLATBED` and `UNIVERSAL` (`waggon/bay_05.zip`, `bay_05/bay_05.mdl:803`).

A cargo declares its classes too. Books carry `cargoClasses = { "UNIVERSAL", "GOODS" }` (`cargos/books.zip`), and the six class tags are defined in `cargos/classes.zip`. So a vehicle can carry a cargo when its `cargoClassesIncluded` shares a tag with the cargo's `cargoClasses`, and a `UNIVERSAL` truck needs no special case.

So the passenger and cargo split, and a split by cargo class, both derive from the load-carrying vehicles with no list kept by the mod. A consist's speed is capped by its slowest part, so a rail expectation is the load carrier's speed limited by the locomotives on sale.

## Freight wagons -- top speed by era

From the base waggons, ordered by `yearFrom`:

| From | Freight top speed | Passenger top speed |
|---|---|---|
| 1880s-1890s | 50 km/h | 50-60 km/h |
| 1910s | 80 km/h | 100-120 km/h |
| 1926-1945 | 100 km/h | 160 km/h (1935) |
| 1950s | 120 km/h | 120 km/h |
| 1960-1972 | 140-150 km/h | 140 km/h |
| 1982-2001 | 160-180 km/h | 200 km/h (1981) |
| 2005 | 200 km/h, LIQUID only | 200 km/h |

No GOODS, BULK, FLATBED or UNIVERSAL wagon passes 180 km/h, which matches the HoneyBadger finding that only the oil wagon reaches 200.

## Locomotive traction against top speed

Tractive effort per km/h of top speed roughly separates freight and passenger locomotives, for the rare case it is needed:

| Loco | Top speed | Tractive effort | kN per km/h |
|---|---|---|---|
| Big Boy | 130 | 602 | 4.6 |
| China HXD3B | 120 | 506 | 4.2 |
| EMD SD40 | 105 | 410 | 3.9 |
| Eurodual | 160 | 500 | 3.1 |
| PRR GG1 | 160 | 291 | 1.8 |
| EL 18 | 200 | 275 | 1.4 |
| LNER A4 | 145 | 158 | 1.1 |
| ICE 1 power car | 280 | 200 | 0.7 |

A heuristic, not a declaration. Prefer the load carrier's `cargoClassesIncluded` wherever a consist is known.

*Source: the base game's `base/content/vehicle/` archives and `gui.zip`, surveyed with `tools/model_metadata.py`, 2026-10-20.*
