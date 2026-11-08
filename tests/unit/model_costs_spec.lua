package.path = "mod/content/?.lua;" .. package.path
local modelCosts = require("speed_matters.model_costs")
local costFormula = require("speed_matters.cost_formula")
local config = require("speed_matters.config")

-- The fields model_metadata_util.lua reads, as an .mdl declares them, for the base game's AMO F15 tank truck.
local function truck(price, runningCosts)
	return {
		metadata = {
			transportVehicle = {
				carrier = "ROAD",
				compartments = { { loadConfigs = { { cargoEntry = { capacity = 48, cargoTypeSet = { cargoClassesIncluded = { "LIQUID" } } } } } } },
			},
			landVehicle = { topSpeed = 40 / 3.6, engines = { { power = 40 } } },
			availability = { yearFrom = 1924 },
			cost = { price = price, priceScale = 1.5 },
			maintenance = { runningCosts = runningCosts, runningCostScale = 1.25 },
		},
	}
end

describe("model costs at load", function()
	it("scales the authored scales while the price is still to be derived", function()
		local data = truck(-1, -1)
		assert.is_true(modelCosts.apply("vehicle/truck/amo_f15_tank.mdl", data, config.vehicleCosts))
		assert.are.near(1.5 ^ 0.3, data.metadata.cost.priceScale, 1e-9)
		assert.are.near(1.25 ^ 0.3, data.metadata.maintenance.runningCostScale, 1e-9)
	end)

	it("lands on the same cost when the base formula has already run", function()
		local derived = truck(-1, -1)
		local m = modelCosts.describe("amo_f15_tank.mdl", derived.metadata)
		local shipped = costFormula.balanced(m, { authoredScaleWeight = 1, universalPremium = 0, eraRate = 0,
			eraBaseYear = 1900, exceptions = {}, base = config.vehicleCosts.base })
		local data = truck(shipped.price, shipped.runningCosts)
		modelCosts.apply("amo_f15_tank.mdl", data, config.vehicleCosts)
		local balanced = costFormula.balanced(m, config.vehicleCosts)
		assert.are.near(balanced.price, data.metadata.cost.price, 0.5)
		assert.are.near(balanced.runningCosts, data.metadata.maintenance.runningCosts, 0.5)
	end)

	it("leaves everything alone when switched off or not a vehicle", function()
		local cfg = {}
		for k, v in pairs(config.vehicleCosts) do
			cfg[k] = v
		end
		cfg.enabled = false
		assert.is_false(modelCosts.apply("x.mdl", truck(-1, -1), cfg))
		assert.is_false(modelCosts.apply("tree.mdl", { metadata = {} }, config.vehicleCosts))
	end)
end)

describe("model costs at the edges, like the base game", function()
	it("leaves a free vehicle free and a zero running cost alone", function()
		local data = truck(0, 0)
		modelCosts.apply("free.mdl", data, config.vehicleCosts)
		assert.are.equal(0, data.metadata.cost.price)
		assert.are.equal(1.5, data.metadata.cost.priceScale)
		assert.are.equal(0, data.metadata.maintenance.runningCosts)
		assert.are.equal(1.25, data.metadata.maintenance.runningCostScale)
	end)
end)
