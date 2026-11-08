package.path = "mod/content/?.lua;" .. package.path
local delivery = require("speed_matters.delivery")
local costFormula = require("speed_matters.cost_formula")
local config = require("speed_matters.config")

local base = config.vehicleCosts.base
local d = config.delivery

describe("expected time", function()
	it("puts a vehicle at the reference speed on time in every era", function()
		for _, kmh in ipairs({ 20, 60, 120 }) do
			local top = kmh / 3.6
			local distance = 10000
			local routeTime = distance / (d.realism * costFormula.averageSpeed("ROAD", top, base))
			local m = delivery.multiplier(routeTime, distance, "ROAD", top, 1800, d.cargo, d, base)
			assert.are.near(1, m, 1e-9)
		end
	end)

	it("pays a vehicle twice the reference speed more, in a modern era as much as an early one", function()
		local function fasterPays(kmh)
			local top = kmh / 3.6
			local distance = 10000
			local elapsed = distance / (d.realism * costFormula.averageSpeed("ROAD", 2 * top, base))
			return delivery.multiplier(elapsed, distance, "ROAD", top, 1800, d.cargo, d, base)
		end
		assert.is_true(fasterPays(20) > 1)
		assert.is_true(fasterPays(60) > 1)
	end)

	it("scales with strength, from the base game at 0 to sharper above 1, and never below zero", function()
		local function at(strength, elapsed)
			local cfg = {}
			for k, v in pairs(d) do
				cfg[k] = v
			end
			cfg.strength = strength
			return delivery.multiplier(elapsed, 10000, "ROAD", 20, 1800, d.cargo, cfg, base)
		end
		assert.are.equal(1, at(0, 100))
		assert.is_true(at(1.5, 100) > at(1, 100))
		assert.is_true(at(1.5, 1e7) > 0 and at(1.5, 1e7) < at(1, 1e7))
	end)

	it("is neutral when it can't work out an expected time", function()
		assert.are.equal(1, delivery.multiplier(100, 10000, "ROAD", 0, 1800, d.cargo, d, base))
	end)
end)

describe("stop allowance", function()
	it("gives nearly the full allowance for the first stops and tops out for many", function()
		local first = delivery.stopAllowance(1, 20, 6)
		assert.is_true(first > 18 and first < 20)
		assert.is_true(delivery.stopAllowance(30, 20, 6) < 20 * 6)
		assert.is_true(delivery.stopAllowance(30, 20, 6) > delivery.stopAllowance(10, 20, 6))
	end)

	it("is zero with no stops or no allowance", function()
		assert.are.equal(0, delivery.stopAllowance(0, 20, 6))
		assert.are.equal(0, delivery.stopAllowance(3, 0, 6))
	end)
end)

describe("trip expected time", function()
	local rail, road = 80 / 3.6, 60 / 3.6

	it("gives a one-leg trip the same answer as a single carrier", function()
		local legs = { { carrier = "RAIL", referenceTopSpeed = rail, share = 1 } }
		assert.are.near(delivery.expectedTime(2000, "RAIL", rail, d, base), delivery.expectedTrip(2000, legs, d, base, 120), 1e-9)
	end)

	for _, case in ipairs({
		{ "adds the handling allowance once for a change of carrier", { "RAIL", "ROAD" }, 120 },
		{ "adds nothing for a change between vehicles of one carrier", { "ROAD", "ROAD" }, 0 },
		{ "adds it at each change", { "ROAD", "RAIL", "ROAD" }, 240 },
	}) do
		it(case[1], function()
			local speeds = { RAIL = rail, ROAD = road }
			local legs, travel = {}, 0
			for k, carrier in ipairs(case[2]) do
				legs[k] = { carrier = carrier, referenceTopSpeed = speeds[carrier], share = 1 / #case[2] }
				travel = travel + delivery.expectedTime(3000 / #case[2], carrier, speeds[carrier], d, base)
			end
			assert.are.near(travel + case[3], delivery.expectedTrip(3000, legs, d, base, 120), 1e-9)
		end)
	end

	it("prices on the paid distance, so a roundabout route buys no time", function()
		local legs = { { carrier = "RAIL", referenceTopSpeed = rail, share = 0.5 }, { carrier = "RAIL", referenceTopSpeed = rail, share = 0.5 } }
		assert.are.near(delivery.expectedTime(1000, "RAIL", rail, d, base), delivery.expectedTrip(1000, legs, d, base, 120), 1e-9)
	end)

	it("is unknown when a leg has no reference speed", function()
		assert.is_nil(delivery.expectedTrip(1000, { { carrier = "RAIL", share = 1 } }, d, base, 120))
		assert.is_nil(delivery.expectedTrip(1000, {}, d, base, 120))
	end)

	it("lets a plane fly straighter and a ship sail further than the road figure", function()
		local air = delivery.expectedTime(10000, "AIR", 300 / 3.6, d, base)
		local strict = 10000 / (d.realism * costFormula.averageSpeed("AIR", 300 / 3.6, base))
		assert.is_true(air < strict)
		assert.is_true(delivery.expectedTime(10000, "WATER", 30 / 3.6, d, base) > 10000 / (d.realism * costFormula.averageSpeed("WATER", 30 / 3.6, base)))
	end)
end)

describe("leg shares", function()
	for _, case in ipairs({
		{ "splits by each leg's straight-line length", { { 0, 0 }, { 300, 0 }, { 300, 100 } }, 2, { 0.75, 0.25 } },
		{ "is equal when the points are missing", nil, 3, { 1 / 3, 1 / 3, 1 / 3 } },
		{ "is equal when every point is in one place", { { 5, 5 }, { 5, 5 }, { 5, 5 } }, 2, { 0.5, 0.5 } },
	}) do
		it(case[1], function()
			local shares = delivery.legShares(case[2], case[3])
			for k, want in ipairs(case[4]) do
				assert.are.near(want, shares[k], 1e-12)
			end
		end)
	end
end)

describe("trip fare multiplier", function()
	local legs = { { carrier = "WATER", referenceTopSpeed = 20 / 3.6, share = 1 } }

	it("caps expected time at the shelf life, so a slow ship loses perishables on a long haul", function()
		local slow = delivery.expectedTrip(50000, legs, d, base, 120)
		local m, r = delivery.tripMultiplier(slow, 50000, legs, 1125, d, base, 0)
		assert.is_true(slow > 1125)
		assert.are.near(slow / 1125, r, 1e-9)
		assert.is_true(m < 1)
	end)

	it("leaves a trip inside its shelf life alone", function()
		local short = delivery.expectedTrip(2000, legs, d, base, 120)
		local m, r = delivery.tripMultiplier(short, 2000, legs, 4500, d, base, 0)
		assert.are.near(1, r, 1e-9)
		assert.are.near(1, m, 1e-9)
	end)

	it("turns the cap off at 0", function()
		local off = {}
		for k, v in pairs(d) do
			off[k] = v
		end
		off.cargo = setmetatable({ shelfLifeCap = 0 }, { __index = d.cargo })
		local slow = delivery.expectedTrip(50000, legs, d, base, 120)
		local _, r = delivery.tripMultiplier(slow, 50000, legs, 1125, off, base, 0)
		assert.are.near(1, r, 1e-9)
	end)

	it("is neutral without an elapsed time or legs", function()
		assert.are.equal(1, (delivery.tripMultiplier(nil, 2000, legs, 4500, d, base, 0)))
		assert.are.equal(1, (delivery.tripMultiplier(100, 2000, {}, 4500, d, base, 0)))
	end)
end)
