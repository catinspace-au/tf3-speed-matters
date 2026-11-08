# Testing

I've built two test loop harnesses. Unit tests for the maths, and the real game for everything else. Both fully automated so I can test the economics and cross-line xfers etc autoamtically using a set of base saves on repeat.

How the engine behaves under a test run, and the traps, is in `reference/tf3/testing.md`. This page is just how to run it.

## Unit tests

The pure modules have busted specs in `tests/unit`. They run under LuaJIT, the closest local interpreter to the game's Lua 5.2.2. From the repo root:

```
~/.luarocks/bin/busted tests/unit
```

CI runs the same specs on every push, after `tools/check`.

## One-time setup

The mod goes in the staging area as a symlink named for the mod id, `catinspace_speed_matters_1`, pointing at this repo's `mod/`. The staging area is `~/Library/Application Support/Steam/userdata/<steam id>/3493540/local/staging_area/`.

Then in Steam, Transport Fever 3, Properties, General, Launch Options:

```
--script catinspace_speed_matters_1::/speed_matters/dev_autoload.lua
```

That runs the dev harness, `mod/content/speed_matters/dev_autoload.lua`, every time the game starts. Players never set it, so it never runs for them.

It has to be the first argument, and the path is inside the game's own file system, mod id then `::`. A plain `/Volumes/...` path crashes the game at startup.

Only one `--script` runs. Fleet Manager carries the same harness with the same markers, so either copy serves both repos. I use this one. The mod it names has to stay in the staging area.

## Base saves

A test runs against a save you made. Save it by hand in game, with a name you'll reuse as a prefix, for example `TestMod`.

`tools/relaunch TestMod` loads the newest manual save whose name starts with `TestMod`. Autosaves, crash saves and exit saves never count, so the game can't swap your fixture for whatever it wrote last.

## The test loop

1. Edit.
2. `tools/relaunch <save prefix>`. It quits the running game through the harness, runs `tools/stage`, leaves the harness a marker naming the save, and starts TF3 through Steam. At the main menu the harness loads the save and runs it at top speed, or as fast as the machine keeps up with.
3. `hyperi-ai wait --cmd tools/loaded --timeout 30m`, in the background. `tools/loaded` exits 0 once the game log shows the build `tools/stage` just stamped.
4. `tools/modlog` reads this mod's lines from the latest run. `-f` follows live, `-e` shows warnings and errors from anywhere.

The quit doesn't save. It's Return to Desktop, so the next run starts from the same save. That's on purpose.

The markers are empty files in the `mod_presets` userdata folder, `catinspace_load__<save>.lua` and `catinspace_quit.lua`. The harness deletes each one as it acts on it. No marker, no effect, so a normal launch with the option still set just opens the menu.

If the game isn't running, `tools/relaunch` skips the quit. If the harness hasn't quit it after 60 seconds, `tools/relaunch` gives up and asks whether the launch option is set.

## Other machines

Every path comes from `tools/tf3.conf`. It assumes the macOS Steam layout and picks the one Steam account with TF3 installed. Override anything in `tools/tf3.local.conf`, which is gitignored. `STEAM_USER_ID` is the usual one, when more than one account has the game.

macOS only for now. `tools/relaunch` starts the game with `open steam://rungameid/3493540` and finds it with `pgrep`.
