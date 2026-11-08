package.path = "mod/content/?.lua;" .. package.path
local rs = require("speed_matters.reference_speed")
local config = require("speed_matters.config")
local anchors = dofile("tools/ramp_anchors.lua")

-- A flat 5-year ramp for road, 20 for rail.
local cfg = {
	rampYears = {
		ROAD = { early = 5, late = 5, mid = 1900, width = 10 },
		RAIL = { early = 20, late = 20, mid = 1900, width = 10 },
	},
	rampScale = 1, percentile = 0.75, band = 0.15, floorSpeed = 3, floorWeight = 1, historyStepYears = 0.25,
}

local function model(speed, from, to, carrier)
	return { carrier = carrier or "ROAD", topSpeed = speed, yearFrom = from, yearTo = to }
end

local function largestStep(models, fromYear, toYear, step, fn)
	fn = fn or rs.at
	local largest, previous = 0, fn(models, fromYear, cfg)
	for year = fromYear + step, toYear, step do
		local v = fn(models, year, cfg)
		largest = math.max(largest, math.abs(v - previous))
		previous = v
	end
	return largest
end

describe("smoothstep", function()
	it("runs 0 to 1 and is half way at the middle", function()
		assert.are.equal(0, rs.smoothstep(-1))
		assert.are.equal(0.5, rs.smoothstep(0.5))
		assert.are.equal(1, rs.smoothstep(2))
	end)
end)

describe("rampYears", function()
	local e = config.expectation

	it("lands within 1.5 years of every research anchor, bar the 1960 dip it smooths out", function()
		for carrier in pairs(e.rampYears) do
			for i, year in ipairs(anchors.years) do
				local anchor = anchors[carrier][i]
				local fit = rs.rampYears(carrier, year, e)
				local dip = year == 1960 and (carrier == "RAIL" or carrier == "WATER")
				if anchor and dip then
					assert.is_true(fit > anchor, ("%s %d: %.1f is not above the dip"):format(carrier, year, fit))
				elseif anchor then
					assert.is_true(math.abs(fit - anchor) <= 1.5,
						("%s %d: fit %.1f against %d"):format(carrier, year, fit, anchor))
				end
			end
		end
	end)

	it("only ever moves one way, from early toward late", function()
		for carrier, p in pairs(e.rampYears) do
			local sign = p.late > p.early and 1 or -1
			local previous = rs.rampYears(carrier, 1850, e)
			for year = 1851, 2050 do
				local v = rs.rampYears(carrier, year, e)
				assert.is_true(sign * (v - previous) >= 0, ("%s turned at %d"):format(carrier, year))
				previous = v
			end
		end
	end)

	it("scales every carrier by rampScale", function()
		local doubled = { rampYears = e.rampYears, rampScale = 2 }
		for carrier in pairs(e.rampYears) do
			assert.are.near(2 * rs.rampYears(carrier, 1975, e), rs.rampYears(carrier, 1975, doubled), 1e-9)
		end
	end)

	it("ramps an unknown carrier like road", function()
		assert.are.equal(rs.rampYears("ROAD", 1975, e), rs.rampYears("HOVERCRAFT", 1975, e))
	end)
end)

describe("weight", function()
	it("is zero before launch, full after the ramp, half way through it", function()
		local m = model(30, 1900, 0)
		assert.are.equal(0, rs.weight(m, 1899, 5))
		assert.are.equal(0.5, rs.weight(m, 1902.5, 5))
		assert.are.equal(1, rs.weight(m, 1910, 5))
	end)

	it("eases out after production ends rather than dropping", function()
		local m = model(30, 1900, 1950)
		assert.are.equal(1, rs.weight(m, 1950, 5))
		assert.are.equal(0.5, rs.weight(m, 1952.5, 5))
		assert.are.equal(0, rs.weight(m, 1960, 5))
	end)

	it("eases a truck in faster than a train on a longer ramp", function()
		local truck = model(30, 1950, 0, "ROAD")
		local train = model(30, 1950, 0, "RAIL")
		local wTruck = rs.weight(truck, 1951, rs.rampYears(truck.carrier, truck.yearFrom, cfg))
		local wTrain = rs.weight(train, 1951, rs.rampYears(train.carrier, train.yearFrom, cfg))
		assert.is_true(wTruck > wTrain)
	end)
end)

describe("bandMean", function()
	it("returns nil for nothing on sale", function()
		assert.is_nil(rs.bandMean({}, 0.6, 0.9))
	end)

	it("returns the one speed there is", function()
		assert.are.equal(20, rs.bandMean({ { value = 20, weight = 0.3 } }, 0.6, 0.9))
	end)

	it("averages across the band, weighted by share", function()
		local two = function() return { { value = 10, weight = 1 }, { value = 20, weight = 1 } } end
		assert.are.near(20, rs.bandMean(two(), 0.6, 0.9), 1e-9)
		assert.are.near(15, rs.bandMean(two(), 0.4, 0.6), 1e-9)
	end)
end)

describe("referenceSpeed.at", function()
	local fleet = {
		model(14, 1880, 1930), model(17, 1885, 1935), model(20, 1890, 1940),
		model(22, 1895, 1945), model(25, 1900, 1950),
	}

	it("sits on the floor with nothing on sale", function()
		assert.are.equal(cfg.floorSpeed, rs.at({}, 1900, cfg))
	end)

	it("eases up from an empty market rather than jumping to the first model", function()
		local first = { model(30, 1900, 0, 30) }
		assert.is_true(largestStep(first, 1899, 1905, 0.01) < 0.5)
		assert.are.equal(30, rs.at(first, 1905, cfg))
	end)

	it("never jumps when a fast model launches", function()
		local withNew = {}
		for i, m in ipairs(fleet) do
			withNew[i] = m
		end
		withNew[#withNew + 1] = model(40, 1910, 0)
		assert.is_true(largestStep(withNew, 1905, 1925, 0.05) < 0.5)
	end)

	it("never jumps when the slowest model eases out", function()
		assert.is_true(largestStep(fleet, 1925, 1940, 0.05) < 0.5)
	end)

	it("never falls when a fast model leaves and a slow one arrives", function()
		local market = { model(30, 1900, 1950), model(40, 1920, 1960), model(15, 1955, 0) }
		local previous = rs.rising(market, 1940, cfg)
		for year = 1940.25, 1980, 0.25 do
			local v = rs.rising(market, year, cfg)
			assert.is_true(v >= previous, ("fell from %.2f to %.2f at %.2f"):format(previous, v, year))
			previous = v
		end
		assert.is_true(rs.at(market, 1980, cfg) < rs.rising(market, 1980, cfg))
	end)

	it("rises without jumping -- a finer sample shrinks the largest step, which a jump never does", function()
		local market = { model(30, 1900, 1950), model(40, 1920, 1960), model(60, 1965, 0) }
		local coarse = largestStep(market, 1900, 1980, 0.05, rs.rising)
		local fine = largestStep(market, 1900, 1980, 0.01, rs.rising)
		assert.is_true(fine < 0.3 * coarse, ("%.3f at 0.01 against %.3f at 0.05"):format(fine, coarse))
	end)

	it("lets one exotic release barely move the bar", function()
		local crowd = {}
		for i = 1, 20 do
			crowd[#crowd + 1] = model(20 + i * 0.1, 1900, 0)
		end
		local before = rs.at(crowd, 1950, cfg)
		crowd[#crowd + 1] = model(200, 1900, 0)
		local after = rs.at(crowd, 1950, cfg)
		assert.is_true(after - before < 1, ("exotic moved it by %.2f"):format(after - before))
	end)
end)

describe("a modded model on a carrier config doesn't know", function()
	it("eases in over the road ramp instead of switching on", function()
		local modded = { carrier = "HOVERCRAFT", topSpeed = 30, yearFrom = 1950, yearTo = 0 }
		local largest, previous = 0, rs.at({ modded }, 1949, cfg)
		for year = 1949.01, 1956, 0.01 do
			local v = rs.at({ modded }, year, cfg)
			largest = math.max(largest, math.abs(v - previous))
			previous = v
		end
		assert.is_true(largest < 1, ("jump of %.2f"):format(largest))
	end)
end)

describe("a model always on sale (yearFrom 0)", function()
	it("doesn't send the never-falls history back to year 0", function()
		local calls, at = 0, rs.at
		rs.at = function(...) calls = calls + 1 return at(...) end
		rs.rising({ model(20, 0, 3000), model(25, 1900, 1950) }, 1910, cfg)
		rs.at = at
		assert.is_true(calls < 100, ("%d samples"):format(calls))
	end)
end)
