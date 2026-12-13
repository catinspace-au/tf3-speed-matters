-- Applies the shared cost formula to one model, as factors on whatever the model already costs.
-- `data` is a model from api.res.modelRep in postRunFn, or a plain .mdl table. Arrays are walked by index because
-- the modelRep metadata is userdata, which ipairs can't read.
-- Speed Matters and Fleet Manager carry identical copies, so it loads from whichever mod is there.
local PATHS = {
	"catinspace_speed_matters_1::/speed_matters/%s.lua",
	"catinspace_fleet_manager_1::/fleet_manager/%s.lua",
}

local function load(name)
	for _, path in ipairs(PATHS) do
		local ok, module = pcall(require, path:format(name))
		if ok and type(module) == "table" then
			return module
		end
	end
	return require("speed_matters." .. name)
end

local costFormula = load("cost_formula")

local function items(arr)
	local out = {}
	if arr ~= nil then
		for i = 1, #arr do
			out[i] = arr[i]
		end
	end
	return out
end

local function round(x)
	return math.floor(x + 0.5)
end

local modelCosts = {}

-- The base formula's inputs, read the way base/model_metadata_util.lua reads them.
function modelCosts.describe(fileName, md, carrier)
	local tv = md.transportVehicle
	local vehicle = md.landVehicle or md.airVehicle or md.waterVehicle or {}
	local capacity, classes = 0, {}
	for _, compartment in ipairs(items(tv.compartments)) do
		local best = 0
		for _, lc in ipairs(items(compartment.loadConfigs)) do
			local entry = lc.cargoEntry
			local set = entry and entry.cargoTypeSet
			if set then
				for _, c in ipairs(items(set.cargoClassesIncluded)) do
					classes[c] = true
				end
				local carries = #(set.cargoClassesIncluded or {}) > 0 or #(set.cargoTypesIncluded or {}) > 0
				if carries then
					best = math.max(best, entry.capacity or 0)
				end
			end
		end
		capacity = capacity + best
	end
	local power = 0
	for _, engine in ipairs(items(md.landVehicle and md.landVehicle.engines)) do
		power = power + (engine.power or 0)
	end
	local cost, maintenance = md.cost or {}, md.maintenance or {}
	return {
		name = (fileName or ""):match("([^/]+)%.mdl$") or fileName, carrier = carrier or tv.carrier,
		topSpeed = vehicle.topSpeed or 0, capacity = capacity, powerKw = power, classes = classes,
		yearFrom = (md.availability and md.availability.yearFrom) or 0,
		priceScale = cost.priceScale, runningCostScale = maintenance.runningCostScale,
		price = (cost.price or -1) > 0 and cost.price or nil,
		runningCosts = (maintenance.runningCosts or -1) > 0 and maintenance.runningCosts or nil,
	}
end

-- Multiplies the model's costs in place, the way base/post_run_util.tl:54-81 applies difficulty. `carrier` is the
-- carrier name when the metadata holds the engine's number. Returns true when it changed something.
function modelCosts.apply(fileName, data, cfg, carrier)
	local md = data and data.metadata
	if not (cfg.enabled and md and md.transportVehicle and md.cost and md.maintenance) then
		return false
	end
	local factors = costFormula.multipliers(modelCosts.describe(fileName, md, carrier), cfg)
	local price, running = md.cost.price or -1, md.maintenance.runningCosts or -1
	if price < 0 then
		md.cost.priceScale = (md.cost.priceScale or 1) * factors.price
	else
		md.cost.price = round(price * factors.price)
	end
	if running < 0 then
		md.maintenance.runningCostScale = (md.maintenance.runningCostScale or 1) * factors.runningCosts
	elseif running > 0 then
		md.maintenance.runningCosts = round(running * factors.runningCosts)
	end
	return true
end

return modelCosts
