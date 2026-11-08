# Teal in TF3

What the embedded Teal compiler accepts, and how to check a mod against it before a reload. Toolchain install is in `tech-stack.md`.

Unprefixed paths are inside `base/content/<first segment>.zip`. Read one with `unzip -p "<install>/base/content/gui.zip" gui/menu/settings_page.tl`.

## The compiler and the runtime

| Fact | Evidence |
|---|---|
| Teal **0.24.1+dev** | `base/tl.lua:1` |
| Upstream v0.24.1 plus a 42-line Urban Games patch, nothing more | `diff` against `raw.githubusercontent.com/teal-language/tl/v0.24.1/tl.lua`, retrieved 2026-10-20 |
| The patch disables Teal's module search and comments out the `compat53` and `bit32` loaders | `base/tl.lua:6908-6956`, `:7030`, `:7039-7040` |
| The runtime is PUC **Lua 5.2.2**, not 5.1 | `strings` on the `TransportFever3` binary: `$LuaVersion: Lua 5.2.2`, plus 5.2's `bit32`, `rawlen`, `upvaluejoin`. `base/init.lua:94` uses the 5.2 name `package.searchers` |
| Codegen targets Lua 5.1 | `target_from_lua_version` maps `"Lua 5.2"` to `"5.1"` (`base/tl.lua:13406-13419`) |

**Type errors do not block a load -- CONCLUDED.** `tl.load` rejects type errors only in mode `"c"` (`base/tl.lua:13561`). Upstream 0.24.1 reports 139 type errors in 33 of the 458 shipped `.tl` files, `gui/construction/construction.tl` among them, and the game uses those files. Syntax and codegen errors stay fatal. So `tl check` is a mod's only type gate. A mod with a deliberate type error failing to load would disprove this.

## Version lag

0.24.1 is dated 2024-10-25, the local 0.24.8 2025-10-13. Changes that can make them disagree, from `CHANGELOG.md` at github.com/teal-language/tl, commit `c6b986e`, retrieved 2026-10-20:

| Release | Change |
|---|---|
| 0.24.2 | `record` nested in `interface` rejected. Unread-variable warnings added |
| 0.24.5 | `?` and `...` in one argument list rejected |
| 0.24.6 | `or` inference reworked. 5.1-target string-escape codegen fixed (#977) |
| 0.24.8 | `__len` can override `#` through `macroexp`. Standard library definitions tightened |

None adds syntax a mod needs. Write to 0.24.1. On the 458 shipped files the two report 139 and 138 errors.

## Constructs the base game uses

| Construct | Example | Where |
|---|---|---|
| Module record with nested record, enum and union field | `global record VehicleUtil`, `record AgeInfo`, `enum VehicleType`, `timeRemaining : string \| nil` | `base/tealdef/gui/line_vehicle_mgmt/vehicle_util.d.tl:3-26` |
| Local record | `local record SpawnPoint` | `gui/hud/greenification_display.script.tl:3` |
| Local enum | `local enum CargoFilterMode` with `"View"`, `"Edit"` | `gui/line_vehicle_mgmt/cargofilter_window.tl:16-19` |
| Interface, and a record implementing it | `local interface IState` ... `local record WeatherState is IState` | `game_mechanics/game_time/game_time.script.tl:44-48` |
| Generic record | `local record ToolEventInternal<TP, DP>` | `gui/main/tool_react_util.tl:93` |
| Constrained generics, optional argument | `registerToolWithWindow<TP is ToolReactUtil.IToolParam, ...>(..., getDebugString? : ...)` | `gui/main/tool_react_util.tl:83` |
| `local type`, function type | `local type GetTaskDataFn = function(taskKey : string) : MissionTaskUtil.StaticTaskInfo` | `mission/mission_boot_util.tl:6` |
| `is` narrowing, the only two in shipped code | `if initialValue is number and ...` | `gui/menu/settings_page.tl:1903`, `:1965` |
| `as` cast | `model.metadata["transportVehicle"] as ModelMetadata.TransportVehicle` | `gui/line_vehicle_mgmt/vehicle_util.tl:15` |
| Type-only global | `global toString : function(any) : string` | `mission/tasks/auto_builder/track_builder.tl:5` |
| `<const>` | `local debugShowButtonPanel <const> = false` | `gui/main/game.tl:32` |
| `<total>`, a value for every key (`base/tl.lua:11096`) | `local difficultyPresets <total>: {GameDifficulty:{string:integer}} = {` | `base/difficulty_util.tl:90` |
| Bitwise operator | `local dim = 1 << levels` | `gui/menu/new_game_or_map_settings_page.tl:85` |

No shipped `.tl` uses `<close>`, `//`, `goto`, `where` or `macroexp`.

## The module pattern

One shape, used by 2,121 `ug_require` calls in 389 files against 2 plain `require`s:

```lua
-- base/tealdef/gui/line_vehicle_mgmt/vehicle_util.d.tl:3 -- declaration
global record VehicleUtil
	makePart : function(modelId : integer, forward : boolean, color : Vec3f) : TransportVehiclePart
end

-- gui/line_vehicle_mgmt/vehicle_util.tl:6 -- implementation, typed against it
local vehicle_util : VehicleUtil = {}

-- game_mechanics/subventions/subvention_util.tl:9 -- consumer
local vehicle_util = ug_require "/gui/line_vehicle_mgmt/vehicle_util.tl" as VehicleUtil
```

`ug_require` returns `any` (`api/tealdef/main.d.tl:6`), so the unchecked `as` is all that types the module. `as React` is the same case (`mod-api.md`, Gotchas).

| Path form | Resolves to | Example |
|---|---|---|
| `"::/scripts/table_util.tl"` | base game | `mods/release/urbangames_campaign_mission_05/content/mod.script.tl:2` |
| `"/mission/mission_params_05.tl"` | current mod's content, archives included | same file `:1`, target only in its `content/mission.zip` |
| `"layer_react_util.tl"` | current file's directory | `gui/layers/layer_traffic.tl:6` |
| `"<modid>::/path/file.tl"` | a named mod, needed from `runFn` | `mod-api.md`, traps table |

## Type-checking a mod locally

`vscode-template/tlconfig.lua` with the placeholder filled in, plus `gen_target`:

```lua
return {
	include_dir = {
		"<install>/api/tealdef",
		"<install>/base/tealdef",
		-- "<mod>/tealdef",  -- only if the mod ships its own .d.tl
	},
	global_env_def = "all_def",
	gen_target = "5.1",  -- what the game generates
}
```

Copy `vscode-template/all_def.tl` beside it and run from that directory:

```bash
~/.luarocks/bin/tl check content/mod.script.tl
```

Measured on `urbangames_no_costs/content/mod.script.tl`: `0 errors`, 3 unused-argument warnings, exit 0. A misspelt `baseConfig.noCostz` gives `invalid key 'noCostz' in record 'baseConfig' of type BaseConfig`, exit 1.

From a subdirectory `tl` finds the config but fails with `could not predefine module 'all_def'`.

A mod with its own declarations adds its `tealdef/` to `include_dir` and `require "<modid>_def"` to `all_def.tl`. Mission 05's script fails with `unknown type MissionParams05` without both, and passes with them.

## Traps

| Trap | Evidence |
|---|---|
| **5.3+ library calls type-check, then are nil in game.** The stdlib declares `math.tointeger`, `math.maxinteger`, `table.move`, `utf8`, `coroutine.isyieldable`, and nothing loads `compat53` | `base/tl.lua:61-362`. The binary has no `tointeger`, `maxinteger`, `isyieldable` or `charpattern` string, and no bare `move` |
| **Local runs hide that.** The luarocks 5.1 tree has `compat53`. Generated `math.tointeger(3.0)` prints `3` with it on the path, and fails `attempt to call field 'tointeger' (a nil value)` without | measured with `luajit`. `--gen-compat off` does not flag it |
| **`<close>` is fatal** -- a type error on a 5.1 target, and codegen refuses it | `base/tl.lua:11366`, `:5204` |
| **`//` and bitwise operators become** `math.floor(a / b)` and `bit32.*`. The game has `bit32`, local `luajit` does not, so tests fail with `attempt to index local 'bit32' (a nil value)` | `base/tl.lua:12634`, `:12642`, measured |
| **`tl gen` defaults to target 5.3**, emitting `a // b` and `1 << b` verbatim, which Lua 5.2 rejects | measured. Set `gen_target = "5.1"`, or ship `.tl` |
| **`integer` exists only at check time.** Lua 5.2 numbers are doubles. `n / 2` is `number` and will not assign to `integer` | measured `got number, expected integer`. `math.floor` returns `integer` (`base/tl.lua:178`) |
| **`global x = v` creates a real global**, which the `_G` guard logs as `Global variable in mod` and raises for `urbangames_` ids. `global x : T` emits nothing | `base/init.lua:237-256`, measured |
| **`is` cannot split two record types.** No shipped record has a `where` clause, so `VehicleUtil.AgeInfo \| TransportVehiclePart` fails `cannot discriminate a union between multiple table types` | measured under 0.24.1 |
| **Plain `require` of a path fails the check** with `module not found`. Use `ug_require ... as T` | `climates/tropical/tropical.script.tl:1` |

## Which files are Teal

| Shipped base content | `.tl` | `.lua` |
|---|---|---|
| Code modules, no type suffix | 317 | 141 |
| `.script` | 126 | 13 |
| `.metacon` | 15 | 0 |
| `.d.tl` declarations | 306 | -- |
| Resource descriptors -- `.res`, `.css`, `.gres`, `.con`, `.lang`, `.env`, `.gs` and the rest | 0 | all |

Whether the loader accepts a resource descriptor written as `.tl` is UNVERIFIED.

The two `.script` forms differ in shape:

- `.script.lua` wraps its table in `function data() ... end` -- all 13, e.g. `mods/release/urbangames_vehicles_no_end_year/content/mod.script.lua:1`
- `.script.tl` returns the table at module scope -- none of 126 defines `data()`, e.g. `mods/release/urbangames_no_costs/content/mod.script.tl:2-8`

Mods that ship declarations use `tealdef/<modid>_def.d.tl` requiring the rest (`mods/release/urbangames_campaign_mission_03/tealdef/urbangames_campaign_mission_03_def.d.tl:1-2`). 326 of the 332 shipped `.d.tl` open with `recordDef = true`, the flag `base/init.lua:244` reads to skip the global guard. Copy it. Why a declaration file needs it is UNVERIFIED.

*Sources: the install's `base/content/*.zip`, `api/tealdef/`, `base/tealdef/`, `mods/release/`, `vscode-template/` and game binary, read 2026-10-20. Teal v0.24.1 source and `CHANGELOG.md` from github.com/teal-language/tl, retrieved 2026-10-20.*
