-- postRunScript, declared in mod.json. Runs once after loading, so reaching it
-- proves the loading pass completed rather than failing part way.
local TAG = "[SpeedMatters] "

local function say(line)
	log.message(TAG .. line)
end

local MOD_ID = "catinspace_speed_matters_1"

local function load(name)
	return require(MOD_ID .. "::/speed_matters/" .. name .. ".lua")
end

-- Hands the game scripts the player's options laid over config.lua, plus the difficulty income factor,
-- through settings.res. The base game passes company_growth_config.res to its own scripts the same way.
local function writeSettings(allModParams)
	local config, options, settings = load("config"), load("options"), load("settings")
	local cfg = settings.apply(config, options, allModParams and allModParams[MOD_ID], config.modOptions.firstIndex)
	local base = allModParams and allModParams[""] or {}
	cfg.cargoIncomeFactor = config.difficultyIncomeScale[base["advancedOptions.cargoIncome"] or 3] or 1
	cfg.passengerIncomeFactor = config.difficultyIncomeScale[base["advancedOptions.passengerIncome"] or 3] or 1
	local payLevel = cfg.delivery.cargo.payLevel
	payLevel.floor = load("fare").payLevelFloor(payLevel, base["advancedOptions.vehiclePurchaseCostScale"] or 3)
	local res = api.res.genericRep.get(api.res.genericRep.find(MOD_ID .. "::/speed_matters/settings.res"))
	res:setData(cfg)
	local erosion = cfg.inflation.erosion
	say(("settings written: delivery.strength=%s town.enabled=%s inflation.erosion=%s/%s"
		.. " inflation.flattenInfrastructureIndex=%s inflation.removeRankCut=%s vehicleCosts=%s/%s"
		.. " cargoIncomeFactor=%s passengerIncomeFactor=%s payLevel.floor=%s"):format(
		tostring(cfg.delivery.strength), tostring(cfg.town.enabled), tostring(erosion.enabled), tostring(erosion.mode),
		tostring(cfg.inflation.flattenInfrastructureIndex), tostring(cfg.inflation.removeRankCut),
		tostring(cfg.vehicleCosts.enabled), tostring(cfg.vehicleCosts.authoredScaleWeight),
		tostring(cfg.cargoIncomeFactor), tostring(cfg.passengerIncomeFactor), tostring(payLevel.floor)))
	return cfg
end

-- Eases the company rank income cut toward none by the player's option, multiplying whatever cut is there. The cut
-- at the top rank is ticketPriceMultiplierAtMaxLevel, set from difficulty in the base postRunFn
-- (base/mod.script.tl:694-697), and every rank between scales with it.
local function easeRankCut(cfg)
	local strength = cfg.inflation.removeRankCut
	if not strength or strength <= 0 then
		return
	end
	local res = api.res.genericRep.get(api.res.genericRep.find("::/game_mechanics/company/company_growth_config.res"))
	local growth = res.data
	local atMax = growth.ticketPriceMultiplierAtMaxLevel
	if type(atMax) ~= "number" or atMax <= 0 then
		say("rank cut left alone, no ticketPriceMultiplierAtMaxLevel")
		return
	end
	growth.ticketPriceMultiplierAtMaxLevel = atMax ^ (1 - math.min(1, strength))
	res:setData(growth)
	say(("rank cut at the top rank: %s -> %s"):format(tostring(atMax), tostring(growth.ticketPriceMultiplierAtMaxLevel)))
end

-- Balances every vehicle's costs by the player's options, after the base game applies its difficulty cost scales the
-- same way (base/post_run_util.tl:54-81). Multiplying stacks with those scales and with other mods.
local function balanceCosts(cfg, allModParams)
	if not cfg.vehicleCosts.enabled then
		say("vehicle costs: off")
		return
	end
	local modelCosts = load("model_costs")
	cfg.vehicleCosts.difficulty = load("cost_formula").difficulty(allModParams and allModParams[""])
	local carriers = {}
	for _, name in ipairs({ "ROAD", "RAIL", "TRAM", "AIR", "WATER" }) do
		local ok, value = pcall(function() return api.type.enum.Carrier[name] end)
		if ok and value ~= nil then
			carriers[value] = name
		end
	end
	local changed, failed = 0, 0
	for id in pairs(api.res.modelRep.getAll()) do
		local ok, did = pcall(function()
			local model = api.res.modelRep.get(id)
			local md = model.metadata
			if md == nil or md.transportVehicle == nil then
				return false
			end
			return modelCosts.apply(api.res.modelRep.getName(id), model, cfg.vehicleCosts, carriers[md.transportVehicle.carrier])
		end)
		if ok and did then
			changed = changed + 1
		elseif not ok then
			failed = failed + 1
			if failed == 1 then
				say("vehicle cost failed, that model keeps its cost: " .. tostring(did))
			end
		end
	end
	local d = cfg.vehicleCosts.difficulty
	say(("vehicle costs balanced: %d models, %d failed, difficulty %s/%s"):format(changed, failed, d.price, d.runningCosts))
end

function data()
	return {
		postRunFn = function(_captureParams, _configDict, allModParams)
			say("postRunFn fired")
			local okWrite, cfg = pcall(writeSettings, allModParams)
			if not okWrite then
				say("settings write failed, game scripts fall back to config.lua: " .. tostring(cfg))
				cfg = load("config")
			end
			local okCosts, errCosts = pcall(balanceCosts, cfg, allModParams)
			if not okCosts then
				say("vehicle costs not balanced, base costs stand: " .. tostring(errCosts))
			end
			local okRank, errRank = pcall(easeRankCut, cfg)
			if not okRank then
				say("rank cut left as the base game has it: " .. tostring(errRank))
			end
		end,
	}
end
