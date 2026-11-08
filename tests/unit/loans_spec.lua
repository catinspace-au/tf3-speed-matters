package.path = "mod/content/?.lua;" .. package.path
local loans = require("speed_matters.loans")
local config = require("speed_matters.config")

local function erosionWith(mode)
	local cfg = {}
	for k, v in pairs(config.inflation.erosion) do
		cfg[k] = v
	end
	cfg.mode = mode
	return cfg
end

local small = { 0.01, 0.01 }

describe("loan annual rate", function()
	for _, case in ipairs({
		{ "is the real rate where prices were flat", "historic", 1875, 0.01 },
		{ "adds flat inflation", "flat", 1950, 0.03 },
	}) do
		it(case[1], function()
			assert.are.near(case[4], loans.annualRate(case[3], erosionWith(case[2]), small, 1, 0.5), 1e-9)
		end)
	end

	it("never drops below the real rate on deflation", function()
		local cfg = erosionWith("flat")
		cfg.ratePerYear = -0.03
		assert.are.equal(0.01, loans.annualRate(1950, cfg, small, 1, 0))
	end)

	it("rises with historic inflation after 1900", function()
		local h = erosionWith("historic")
		assert.is_true(loans.annualRate(1975, h, small, 1, 0) > loans.annualRate(1890, h, small, 1, 0))
	end)

	it("draws across the size band and scales it", function()
		local cfg, band = erosionWith("flat"), { 0.01, 0.03 }
		assert.are.near(0.02 + 0.01, loans.annualRate(1950, cfg, band, 1, 0), 1e-12)
		assert.are.near(0.02 + 0.03, loans.annualRate(1950, cfg, band, 1, 1), 1e-12)
		assert.are.near(0.02 + 0.04, loans.annualRate(1950, cfg, band, 2, 0.5), 1e-12)
	end)

	it("charges bigger loans more, as configured", function()
		local real = config.inflation.loans.realRate
		local order = { "Small", "Medium", "Large", "ExtraLarge" }
		for i = 2, #order do
			assert.is_true(real[order[i]][1] >= real[order[i - 1]][2], order[i])
		end
	end)
end)

describe("loan interest top-up", function()
	-- Months of base charge plus top-up, against interest on the balance owed at the labelled yearly rate.
	local function charged(amount, months, pct)
		local base, topUp, owedInterest = 0, 0, 0
		for paid = 0, months - 1 do
			base = base + pct * math.floor(amount / months + 0.5)
			topUp = topUp + loans.interestTopUp(amount, months, paid, pct, 1 / 12)
			owedInterest = owedInterest + loans.outstanding(amount, months, paid) * pct / 12
		end
		return base + topUp, owedInterest
	end

	for _, case in ipairs({ { 12, 0.05 }, { 60, 0.03 }, { 288, 0.06 }, { 1, 0.02 } }) do
		it(("charges %.0f%% a year on the balance owed over %d months"):format(case[2] * 100, case[1]), function()
			local total, expected = charged(1200000, case[1], case[2])
			assert.is_true(math.abs(total - expected) < 1, ("%.2f vs %.2f"):format(total, expected))
		end)
	end

	it("refunds where the base game overcharges a short loan", function()
		assert.is_true(loans.interestTopUp(1200000, 12, 6, 0.05, 1 / 12) < 0)
	end)

	it("is nothing once repaid, or for a loan with no months", function()
		assert.are.equal(0, loans.interestTopUp(1200000, 12, 12, 0.05, 1 / 12))
		assert.are.equal(0, loans.interestTopUp(1200000, 0, 0, 0.05, 1 / 12))
	end)
end)

describe("loan pricing", function()
	for _, case in ipairs({
		{ "a base game whole percent", 0.09, false },
		{ "a base game small loan", 0.03, false },
		{ "a mod rate", 0.03785, true },
		{ "a mod rate near a whole percent", 0.0501, true },
		{ "no rate", nil, false },
	}) do
		it(("reads %s as %s"):format(case[1], case[3] and "mod priced" or "base priced"), function()
			assert.are.equal(case[3], loans.modPriced(case[2]))
		end)
	end
end)

describe("loan outstanding", function()
	for _, case in ipairs({
		{ "is the whole amount before the first payment", 1200000, 12, 0, 1200000 },
		{ "falls by one part a month", 1200000, 12, 3, 900000 },
		{ "is nothing once repaid", 1200000, 12, 12, 0 },
		{ "never goes negative from rounding", 1000000, 3, 3, 0 },
		{ "is nothing for a loan with no months", 1000000, 0, 0, 0 },
	}) do
		it(case[1], function()
			assert.are.equal(case[5], loans.outstanding(case[2], case[3], case[4]))
		end)
	end
end)
