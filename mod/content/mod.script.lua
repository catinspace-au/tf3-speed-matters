local TAG = "[SpeedMatters] "

local function say(line)
	log.message(TAG .. line)
end

-- Written by tools/stage. Proves which build the game loaded, so a
-- change that did not survive a reload shows up as a stale stamp.
local function buildId()
	local ok, stamp = pcall(require, "catinspace_speed_matters_1::/speed_matters/build.lua")
	return ok and tostring(stamp) or "UNSTAMPED"
end

local MOD_ID = "catinspace_speed_matters_1"

local function load(name)
	return require(MOD_ID .. "::/speed_matters/" .. name .. ".lua")
end

-- Multiplies whatever construction cost year index is there, by the player's option.
local function flattenYearIndex(allModParams, baseConfig)
	local config, options, settings, yearIndex = load("config"), load("options"), load("settings"), load("year_index")
	local cfg = settings.apply(config, options, allModParams and allModParams[MOD_ID], config.modOptions.firstIndex)
	local strength = cfg.inflation.flattenInfrastructureIndex
	baseConfig.treeCostYearMultipliers = yearIndex.flatten(baseConfig.treeCostYearMultipliers, strength)
	local index = baseConfig.treeCostYearMultipliers
	say(("construction cost year index at strength %s: 1900 %s, 2020 %s"):format(tostring(strength),
		tostring(index and index[1900]), tostring(index and index[2020])))
end

function data()
	return {
		preRunFn = function(_captureParams, _configDict, allModParams, baseConfig)
			local okIndex, errIndex = pcall(flattenYearIndex, allModParams, baseConfig)
			if not okIndex then
				say("year index not flattened, the base curve stands: " .. tostring(errIndex))
			end
		end,

		-- Fires once per loader thread, not once per load (reference/tf3/mod-api.md, Traps).
		runFn = function(_captureParams, _runSettings)
			say("runFn fired, version " .. buildId())
			-- Logs whether this Lua state has the GUI and can load town_util, which the town window needs.
			local gui = type(api) == "table" and type(api.gui) or "nil"
			local townUtil = "skipped"
			if gui == "table" then
				local ok, mod = pcall(function() return ug_require("/game_mechanics/towns/town_util.tl") end)
				townUtil = ok and type(mod) or ("error " .. tostring(mod))
			end
			say(("runFn state: api.gui=%s ug_require=%s town_util=%s"):format(gui, type(ug_require), townUtil))
		end,
	}
end
