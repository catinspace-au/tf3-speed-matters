-- Dev test harness. Run by TF3 at startup through the Steam launch option
-- `--script catinspace_speed_matters_1::/speed_matters/dev_autoload.lua`, which players never set.
-- Fleet Manager carries the same harness with the same markers, so whichever copy the launch option names serves both.
-- tools/relaunch drops a marker in the mod_presets userdata folder naming the save, `catinspace_load__<save>`.
-- At the main menu this loads that save once, starts it, and deletes the marker. No marker, no effect.
-- tools/e2e leaves `catinspace_e2e__<arm>__<months>__<save>` instead, and Speed Matters' dev_e2e.lua takes over the run.
-- `catinspace_scenario__<name>` starts a new game for Speed Matters' dev_scenario.lua instead of loading a save.
local TAG = "[SpeedMatters]"
local MARKER = "catinspace_load__"
local E2E_MARKER = "catinspace_e2e__"
local E2E_MODULE = "catinspace_speed_matters_1::/speed_matters/dev_e2e.lua"
local SCENARIO_MARKER = "catinspace_scenario__"
local SCENARIO_MODULE = "catinspace_speed_matters_1::/speed_matters/dev_scenario.lua"
local FOLDER = "mod_presets"

local function say(s)
	pcall(function() log.message(TAG .. " autoload: " .. s) end)
end

local function markedSave()
	for _, entry in ipairs(app.getAllUserdata(FOLDER)) do
		local name = entry:match("^" .. MARKER .. "(.+)$")
		if name ~= nil then
			return entry, (name:gsub("%.lua$", ""):gsub("%.preset$", ""))
		end
	end
	return nil
end

local QUIT = "catinspace_quit"

local stage = "menu"
local events = 0
local frames = 0
local e2e = nil

-- The e2e runner for a marked run, or nil when there is no e2e marker or the runner cannot start.
local function startE2e()
	for _, entry in ipairs(app.getAllUserdata(FOLDER)) do
		local arm, years, save = entry:match("^" .. E2E_MARKER .. "([^_]+)__(%d+)__(.+)$")
		if arm ~= nil then
			app.removeUserdata(FOLDER, entry)
			save = save:gsub("%.lua$", ""):gsub("%.preset$", "")
			say(("e2e %s for %s game months on %s"):format(arm, years, save))
			return require(E2E_MODULE).start(arm, tonumber(years), save)
		end
	end
	return nil
end

-- The scenario runner for a marked new game, or nil when there is no scenario marker.
local function startScenario()
	for _, entry in ipairs(app.getAllUserdata(FOLDER)) do
		local name = entry:match("^" .. SCENARIO_MARKER .. "(.+)$")
		if name ~= nil then
			app.removeUserdata(FOLDER, entry)
			name = name:gsub("%.lua$", ""):gsub("%.preset$", "")
			say("scenario " .. name)
			return require(SCENARIO_MODULE).start(name)
		end
	end
	return nil
end

-- A `catinspace_quit` marker quits to desktop with no save, like the pause menu's Return to Desktop.
local function quitIfMarked()
	for _, entry in ipairs(app.getAllUserdata(FOLDER)) do
		if entry:match("^" .. QUIT) then
			app.removeUserdata(FOLDER, entry)
			say("quitting")
			app.quit(true)
			return
		end
	end
end

local function load(save)
	local id = api.type.SavegameId.new()
	id.path = ""
	id.saveGameName = save
	id.saveGameNamespace = app.SaveGameNamespace.getSavegame()
	app.loadGame(id, false, nil)
end

local function update()
	frames = frames + 1
	if frames % 60 == 0 then
		if frames == 600 then
			say("update still running, stage " .. stage)
		end
		local okQuit, errQuit = pcall(quitIfMarked)
		if not okQuit then
			say("quit check failed: " .. tostring(errQuit))
		end
	end
	if e2e ~= nil then
		local okE2e, errE2e = pcall(e2e.update)
		if not okE2e then
			say("e2e update failed: " .. tostring(errE2e))
		end
		return
	end
	if stage == "menu" then
		stage = "checked"
		local okE2e, runner = pcall(startE2e)
		if not okE2e then
			say("e2e start failed: " .. tostring(runner))
		elseif runner ~= nil then
			e2e = runner
			return
		end
		local okScenario, scenario = pcall(startScenario)
		if not okScenario then
			say("scenario start failed: " .. tostring(scenario))
		elseif scenario ~= nil then
			e2e = scenario
			return
		end
		local ok, entry, save = pcall(markedSave)
		if not ok then
			say("marker check failed: " .. tostring(entry))
			return
		end
		if entry == nil then
			return
		end
		pcall(app.removeUserdata, FOLDER, entry)
		say("loading " .. save)
		local okLoad, err = pcall(load, save)
		if not okLoad then
			say("load failed: " .. tostring(err))
			return
		end
		stage = "loading"
	elseif stage == "loading" then
		local ok, waiting = pcall(app.isWaitForStartReadyGame)
		if ok and waiting then
			local okProgress, done = pcall(function()
				return app.getProgressMonitor():getProgress() >= 1
			end)
			if not okProgress or done then
				stage = "started"
				say("starting")
				pcall(app.startReadyGame)
			end
		end
	end
end

local function handleEvent(id, name, param)
	if e2e ~= nil then
		local okE2e, errE2e = pcall(e2e.handleEvent, id, name, param)
		if not okE2e then
			say("e2e event failed: " .. tostring(errE2e))
		end
	end
	-- A loaded save opens paused. 4 is the game bar's top speed, clamped by the game to what the machine sustains
	-- (gui/main/game.tl:632-638, 669-670).
	if name == "ready" and stage == "loading" then
		stage = "running"
		local ok, err = pcall(function()
			api.cmd.sendCommand(api.cmd.makeGameSetSpeedCmd(4))
		end)
		say(ok and "running at top speed" or ("unpause failed: " .. tostring(err)))
	end
	events = events + 1
	if events <= 5 then
		say(("event %s %s"):format(tostring(id), tostring(name)))
	end
end

function data()
	return { update = update, handleEvent = handleEvent }
end
