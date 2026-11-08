# What to bone up on

The technologies TF3 modding actually uses, and how much of each matters here. Ordered by how much it will bite if you skip it.

## The big conceptual one: entity component system

`api.engine` is an ECS, and if the pattern is unfamiliar it will cost more time than the language will.

There are no vehicle objects with methods. There is an integer entity id, and separate component tables attached to it -- `TransportVehicle`, `MaintenanceCost`, `MovePath`, `CarriageList`. You ask the engine for a component by entity and type. A train is not a thing, it is a set of rows that share an id.

Two consequences that shape everything in this mod:

- **Nothing is where you expect it.** A vehicle's speed is in `MovePath.dyn`, its condition is in a part record, its cost is a separate component. Finding a value means knowing which component owns it.
- **Entity ids are reused and reassigned.** Replacing a vehicle keeps the id and swaps the consist, which is exactly how per-vehicle state silently attaches to the wrong vehicle.

Worth an hour of reading if you have not worked in one. The pattern is common in game engines and the general articles transfer -- nothing TF3-specific to learn first.

## Lua, specifically 5.2

The scripting language. The version matters more than the language does.

**TF3 runs Lua 5.2.2.** The game binary carries `$LuaVersion: Lua 5.2.2  Copyright (C) 1994-2013` (`strings TransportFever3`), with `bit32`, `rawlen` and `upvaluejoin` present and the 5.3 names `tointeger`, `maxinteger` and `isyieldable` absent. Not 5.1, not 5.4, not 5.5. The embedded Teal compiler targets 5.1 output for it (`base.zip!base/tl.lua:13406`). If you learn from current Lua material you will pick up syntax the game rejects. The differences that actually bite:

- Integer division and the `//` operator -- 5.3 and later only
- Bitwise operators `&`, `|`, `~` -- 5.3 and later only. On 5.2 use the `bit32` library
- Integer subtype and `math.tointeger` -- 5.3 and later. On 5.2 every number is a float
- `goto`, labels and `table.unpack` -- fine, 5.2 has them
- `setfenv` and `getfenv` -- gone in 5.2, use `_ENV`

`luajit` is the closest local interpreter: it accepts 5.2's `goto` but has no `bit32`, so code using `bit32` passes in game and fails under local `luajit`.

If you already write Lua, the main adjustment is remembering what you cannot use.

If you do not: it is a small language and a day gets you productive. Tables are the only data structure, `nil` is distinct from `false`, arrays are 1-indexed, and there is no class system -- `setmetatable` is how inheritance is faked.

## Teal -- the actual mod language

A statically typed dialect of Lua. This is what TF3 mods are written in, and what the shipped API declarations are written against.

Think TypeScript's relationship to JavaScript. Same runtime, same semantics, types erased at compile time. The syntax additions are small:

```
local x: integer = 1
local function f(a: string): boolean
local record Point
	x: number
	y: number
end
local t: {string:integer} = {}
```

The payoff here is large because **TF3 ships 316 files of typed declarations**. With `tl` pointed at them, an editor tells you a component field does not exist before the game does. That is the difference between a two-second error and a reload cycle.

The compiler ships inside the game, so `.tl` loads with no build step. Worth reading: the Teal book at <https://teal-language.org/book/latest/index.html>.

## React-style UI, if the mod grows a panel

TF3's interface uses a React-like component system -- components, state providers, plugins registered by order, and a stylesheet layer.

Not needed for the arithmetic. Needed the moment you want a custom window or to extend a vanilla dialog. Three escalating mechanisms exist, from named extension points through outright replacement of a base window to monkey-patching cached module tables.

Stylesheet selectors use `!class`, not `.class`. The wrong one parses without error and silently loses the filter, leaking styling into unrelated interfaces.

## The command pattern

Writes go through `api.cmd` as commands, never by mutating a component. Roughly sixty `make*Cmd` builders.

This is almost certainly because the simulation has to stay deterministic across save, load and multiplayer. Treat it as a hard boundary rather than an inconvenience -- there is no supported way around it, and the read surface is explicitly documented as read-only.

## Tooling now installed

| Tool | Version | For |
|---|---|---|
| `luajit` | 2.1 | The closest local interpreter to the game's Lua 5.2.2. Runs 5.2's `goto`, lacks its `bit32` |
| `tl` | 0.24.8 | Teal compiler. `tl check` type-checks, `tl run` executes, `tl gen` emits Lua |
| `cyan` | 0.4.1 | Teal build system and project manager, if the project grows past loose files |
| `busted` | 2.3.0 | Lua test framework. Works on LuaJIT, which is what the pure-module tests need |
| `luarocks` | 3.13.0 | Package manager for the above |
| `lua-language-server` | 3.19.2 | Editor intelligence for plain Lua |
| `uv` | 0.13.1 | Runs the Python support tools from the repo's `.venv` |

All the luarocks packages are installed into the **5.1 tree**, not the default 5.5 one, so tests run on the same interpreter as the game. Their binaries live in `~/.luarocks/bin`, which needs to be on PATH.

Homebrew packages ride `hyperi-update`. The luarocks packages do not, and are refreshed by hand rather than by extending the update flow:

```bash
for rock in tl cyan busted; do luarocks --lua-version 5.1 install "$rock"; done
```

`install` on an already-present rock upgrades it, so that line is both the install and the update.

`luarocks-build-cyan` exists but has been untouched since early 2024. Avoid it. Invoke `cyan build` directly instead.

The Python support tools need nothing installed globally. `uv sync` builds a repo-local `.venv` from `pyproject.toml` and `uv.lock`, on the interpreter `.python-version` names, and `uv run tools/<name>.py` runs one inside it.

## Formats you will touch

- **JSON** -- `mod.json`, `_metadata/modinfo.json`, `strings.json`. Note `strings.json` replaced TF2's `strings.lua`, so a Lua-table translation file is a TF2 pattern
- **DDS textures** -- TF3 requires these. TF2's `.tga` no longer works
- **`.mdl`, `.mu.lua`, `.snd.lua`, `.eco`, `.con`** -- the resource file types, each with its own loader hook

## Worth skipping

- **TF2 material as an ANSWER.** It is fine as a candidate generator -- TF3 grew out of TF2, so a TF2 mechanism is a good hint that something similar exists and a good guide to the shape of the problem. It is never evidence. This is not a normal version upgrade where v3 supports v2: `mod.lua` became `mod.json`, Lua became Teal, the game-script function names changed, the GUI system is new, and weights moved from tonnes to kilograms. Confirm every TF2-derived claim in `api/tealdef/`, `base/tealdef/` or the base Lua before acting on it
- **General Lua performance tuning.** The hot path here is a sweep over a few hundred vehicles a couple of times a second. Clarity wins
- **OOP patterns in Lua.** The pure layer is plain functions over tables and the API is ECS, so classes have nowhere to go

## The highest-leverage thing

Point an editor at the shipped declarations and let the types work. `api/tealdef/` and `base/tealdef/` describe the entire surface, and the Teal language server will autocomplete component fields and catch a wrong field name before a reload cycle does. That is worth more than any amount of reading about the API.
