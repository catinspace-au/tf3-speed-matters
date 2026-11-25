package.path = "mod/content/?.lua;" .. package.path
local fare = require("speed_matters.fare")
local costFormula = require("speed_matters.cost_formula")
local delivery = require("speed_matters.delivery")
local config = require("speed_matters.config")

local d, base = config.delivery, config.vehicleCosts.base

describe("paid distance", function()
	it("backs the distance out of the fare, as measured on a logs line", function()
		assert.are.near(1211.26, fare.paidDistance(4602.7739257812, 3.8, 1.0), 0.01)
	end)

	it("is unknown without a usable fare or rate", function()
		assert.is_nil(fare.paidDistance(nil, 3.8, 1))
		assert.is_nil(fare.paidDistance(4602, 0, 1))
	end)
end)

describe("cargo fare", function()
	local function item(elapsedSeconds, refKmh)
		return {
			basePrice = 4602.77, incomePerMetre = 3.8, difficulty = 1, elapsedSeconds = elapsedSeconds,
			carrier = "RAIL", referenceTopSpeed = refKmh / 3.6, toleranceSeconds = 3000,
		}
	end

	it("is 1 exactly on time", function()
		local distance = fare.paidDistance(4602.77, 3.8, 1)
		local onTime = distance / (d.realism * costFormula.averageSpeed("RAIL", 80 / 3.6, base))
		assert.are.near(1, fare.cargo(item(onTime, 80), d, base), 1e-9)
	end)

	it("pays more early and less late", function()
		assert.is_true(fare.cargo(item(60, 80), d, base) > 1)
		assert.is_true(fare.cargo(item(6000, 80), d, base) < 1)
	end)

	it("is neutral without an elapsed time", function()
		assert.are.equal(1, fare.cargo(item(nil, 80), d, base))
	end)
end)

describe("cargo pay level", function()
	local function level(seconds, over)
		local cfg = {}
		for k, v in pairs(d.cargo.payLevel) do
			cfg[k] = v
		end
		for k, v in pairs(over or {}) do
			cfg[k] = v
		end
		return fare.payLevel(seconds, cfg)
	end

	it("is the base pay at the pivot shelf life", function()
		assert.are.near(1, level(d.cargo.payLevel.pivotSeconds), 1e-12)
	end)

	it("pays short-lived cargo more and long-lived less, with no steps", function()
		local last = math.huge
		for seconds = 600, 6000, 25 do
			local l = level(seconds, { floor = 0.5 })
			assert.is_true(l <= last, tostring(seconds))
			last = l
		end
		assert.is_true(level(900) > 1 and level(4500, { floor = 0.5 }) < 1)
		assert.are.equal(1, level(4500))
	end)

	it("spreads meat and iron ore by the configured power", function()
		assert.are.near(5 ^ 0.43, level(900, { power = 0.43, floor = 0, cap = 10 }) / level(4500, { power = 0.43, floor = 0, cap = 10 }), 1e-9)
	end)

	for _, case in ipairs({
		{ "holds at the floor", 1e6, { floor = 0.6 }, 0.6 },
		{ "holds at the cap", 1, { cap = 1.4 }, 1.4 },
		{ "is the base pay when switched off", 900, { enabled = false }, 1 },
		{ "is the base pay at power 0", 900, { power = 0 }, 1 },
		{ "is the base pay with no shelf life", nil, nil, 1 },
		{ "is the base pay for a zero shelf life", 0, nil, 1 },
	}) do
		it(case[1], function()
			assert.are.near(case[4], level(case[2], case[3]), 1e-12)
		end)
	end

	local follow = { followDifficulty = true, floor = 1, floorByDifficulty = { 1, 1, 1, 0.85, 0.5 } }
	for _, case in ipairs({
		{ "Easy never cuts", follow, 1, 1 },
		{ "Normal never cuts", follow, 3, 1 },
		{ "Hard cuts to 0.85", follow, 4, 0.85 },
		{ "Very Hard pays the full spread", follow, 5, 0.5 },
		{ "an unknown setting falls back to the floor", follow, 9, 1 },
		{ "an unread setting falls back to the floor", follow, nil, 1 },
		{ "a manual floor ignores difficulty", { followDifficulty = false, floor = 0.85, floorByDifficulty = follow.floorByDifficulty }, 5, 0.85 },
	}) do
		it("floor: " .. case[1], function()
			assert.are.equal(case[4], fare.payLevelFloor(case[2], case[3]))
		end)
	end
end)

describe("passenger fare", function()
	local function bus(vehicleKmh, refKmh)
		return { carrier = "ROAD", vehicleTopSpeed = vehicleKmh / 3.6, referenceTopSpeed = refKmh / 3.6 }
	end

	it("is 1 for a vehicle at exactly the reference speed", function()
		assert.are.near(1, fare.passenger(bus(80, 80), d, base), 1e-9)
	end)

	it("pays a faster bus more and a slower one less", function()
		assert.is_true(fare.passenger(bus(120, 80), d, base) > 1)
		assert.is_true(fare.passenger(bus(40, 80), d, base) < 1)
	end)

	it("is neutral when a speed is missing", function()
		assert.are.equal(1, fare.passenger(bus(0, 80), d, base))
	end)

	it("prices on measured time when the game has it, stops allowed for", function()
		local ride = bus(20, 20)
		ride.basePrice, ride.incomePerMetre, ride.difficulty = 3609.375, 3.609375, 1
		local run = 1000 / (d.realism * costFormula.averageSpeed("ROAD", 20 / 3.6, base))
		-- Two stops passed, plus one for the ends of the ride.
		local twoStops = run + delivery.stopAllowance(3, d.stops.perStopSeconds.ROAD, d.stops.saturationStops.ROAD)
		ride.elapsedSeconds, ride.stops = twoStops, 2
		assert.are.near(1, fare.passenger(ride, d, base), 1e-9)
		ride.stops = 0
		assert.is_true(fare.passenger(ride, d, base) < 1)
	end)

	it("doesn't pay a short hop as late for pulling away and braking", function()
		local ride = bus(19, 19)
		ride.basePrice, ride.incomePerMetre, ride.difficulty, ride.stops = 755.46, 3.609375, 1, 0
		ride.elapsedSeconds = 77
		assert.is_true(fare.passenger(ride, d, base) > 1)
	end)
end)

describe("stops passed", function()
	it("counts the stops between boarding and getting off, round the end of the line", function()
		assert.are.equal(0, fare.stopsPassed(0, 1, 4))
		assert.are.equal(1, fare.stopsPassed(0, 2, 4))
		assert.are.equal(0, fare.stopsPassed(3, 0, 4))
		assert.are.equal(1, fare.stopsPassed(3, 1, 4))
		assert.are.equal(0, fare.stopsPassed(1, 0, 2))
	end)

	it("is unknown without a line", function()
		assert.is_nil(fare.stopsPassed(0, 1, 0))
	end)
end)
