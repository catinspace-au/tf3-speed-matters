package.path = "mod/content/?.lua;" .. package.path
local erosion = require("speed_matters.erosion")
local config = require("speed_matters.config")

local function with(mode)
	local cfg = {}
	for k, v in pairs(config.inflation.erosion) do
		cfg[k] = v
	end
	cfg.mode = mode
	return cfg
end

describe("erosion charge", function()
	it("takes the flat rate from idle cash", function()
		local charge = erosion.charge(1000000, 1950, 1, with("flat"))
		assert.are.near(1000000 * (1 - math.exp(-0.02)), charge, 1e-6)
	end)

	it("leaves debt alone while loans keep base game rates", function()
		assert.are.equal(0, erosion.position(-500000, 0, false))
		assert.are.equal(1000000, erosion.position(1000000, 4000000, false))
	end)

	it("gives an overdraft no credit, only loan debt", function()
		assert.are.equal(0, erosion.position(-500000, 0, true))
		assert.are.equal(-2000000, erosion.position(-500000, 2000000, true))
	end)

	it("erodes net debt as a credit while loans follow inflation", function()
		local position = erosion.position(1000000, 4000000, true)
		assert.are.equal(-3000000, position)
		assert.are.near(-3000000 * (1 - math.exp(-0.02)), erosion.charge(position, 1950, 1, with("flat")), 1e-6)
	end)

	it("charges in proportion to the interval", function()
		local month = erosion.charge(1000000, 1950, 1 / 12, with("flat"))
		local year = erosion.charge(1000000, 1950, 1, with("flat"))
		assert.is_true(math.abs(month * 12 - year) / year < 0.02)
	end)
end)

describe("historic rate", function()
	local cpi = config.inflation.erosion.historic.cpi

	it("is flat where prices were flat", function()
		assert.are.near(0, erosion.historicRate(1875, cpi), 1e-12)
	end)

	it("lands on the index at every knot, so the rate integrates to the real change", function()
		local integral, step = 0, 0.01
		for year = 1950 + step / 2, 2000, step do
			integral = integral + erosion.historicRate(year, cpi) * step
		end
		assert.are.near(math.log(517.5 / 72.3), integral, 1e-3)
	end)

	it("moves without jumps", function()
		local previous = erosion.historicRate(1850, cpi)
		for year = 1850.1, 2050, 0.1 do
			local r = erosion.historicRate(year, cpi)
			assert.is_true(math.abs(r - previous) < 0.002, ("step %.4f at %.1f"):format(r - previous, year))
			previous = r
		end
	end)
end)

describe("random rate", function()
	it("wanders within the amplitude around the mean", function()
		local cfg = with("random")
		for year = 1850, 2050, 0.5 do
			local r = erosion.rate(year, cfg)
			assert.is_true(math.abs(r - cfg.ratePerYear) <= cfg.random.amplitude + 1e-12)
		end
	end)

	it("gives the same history for the same seed", function()
		assert.are.equal(erosion.rate(1923.4, with("random")), erosion.rate(1923.4, with("random")))
	end)

	it("moves without jumps", function()
		local cfg = with("random")
		local previous = erosion.rate(1850, cfg)
		for year = 1850.05, 2050, 0.05 do
			local r = erosion.rate(year, cfg)
			assert.is_true(math.abs(r - previous) < 0.001, ("step %.4f at %.2f"):format(r - previous, year))
			previous = r
		end
	end)
end)

describe("a short CPI series", function()
	it("gives no historic rate rather than failing", function()
		assert.are.equal(0, erosion.historicRate(1950, { { 1900, 25 } }))
		assert.are.equal(0, erosion.historicRate(1950, {}))
	end)
end)
