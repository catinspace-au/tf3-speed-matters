package.path = "mod/content/?.lua;" .. package.path
local curve = require("speed_matters.curve")

-- The worked example in docs/architecture.md.
local example = { cap = 1.5, floor = 0.25, earlyWidth = 0.5, lateWidth = 0.75 }

local function near(actual, expected, tolerance)
	assert.is_true(math.abs(actual - expected) <= tolerance,
		("expected %.4f within %.4f, got %.4f"):format(expected, tolerance, actual))
end

describe("curve.multiplier", function()
	it("pays exactly the base fare on time", function()
		assert.are.equal(1, curve.multiplier(1, example))
	end)

	it("matches the documented worked example", function()
		local cases = { [0.5] = 1.44, [0.8] = 1.21, [1.25] = 0.78, [2] = 0.45, [4] = 0.29 }
		for ratio, want in pairs(cases) do
			near(curve.multiplier(ratio, example), want, 0.005)
		end
	end)

	it("never passes the cap or the floor however extreme the ratio", function()
		for _, ratio in ipairs({ 1e-9, 1e-3, 0.01, 100, 1e3, 1e9 }) do
			local m = curve.multiplier(ratio, example)
			assert.is_true(m <= example.cap and m >= example.floor, "ratio " .. ratio .. " gave " .. m)
		end
	end)

	it("falls monotonically as the delivery takes longer", function()
		local previous = math.huge
		for step = -400, 400 do
			local m = curve.multiplier(math.exp(step / 100), example)
			assert.is_true(m <= previous, "not monotonic at step " .. step)
			previous = m
		end
	end)

	it("has no kink at on-time when the widths are slope-matched", function()
		local h = 1e-6
		local earlySlope = (curve.multiplier(1, example) - curve.multiplier(math.exp(-h), example)) / h
		local lateSlope = (curve.multiplier(math.exp(h), example) - curve.multiplier(1, example)) / h
		near(earlySlope, lateSlope, 1e-3)
	end)

	it("treats an instant delivery as the cap", function()
		assert.are.equal(example.cap, curve.multiplier(0, example))
	end)

	it("stays neutral on input it cannot read", function()
		assert.are.equal(1, curve.multiplier(nil, example))
		assert.are.equal(1, curve.multiplier(0 / 0, example))
	end)
end)

describe("curve.paramsFor", function()
	local shape = { cap = 1.5, floor = 0.25, widthAtReference = 0.5, referenceToleranceSeconds = 1800, tolerancePower = 1 }

	it("uses the reference width at the reference tolerance", function()
		local p = curve.paramsFor(1800, shape)
		near(p.earlyWidth, 0.5, 1e-12)
		near(p.lateWidth, 0.75, 1e-12)
	end)

	it("gives perishables a sharper curve than bulk goods", function()
		local meat = curve.paramsFor(900, shape)
		local ore = curve.paramsFor(4500, shape)
		assert.is_true(meat.earlyWidth < ore.earlyWidth)
		assert.is_true(curve.multiplier(2, meat) < curve.multiplier(2, ore))
	end)
end)

describe("degenerate config", function()
	it("stays finite with a floor of 1 or a cap of 1, and on time is still 1", function()
		for _, shape in ipairs({
			{ cap = 1.5, floor = 1, widthAtReference = 0.5, referenceToleranceSeconds = 1800, tolerancePower = 1 },
			{ cap = 1, floor = 0.25, widthAtReference = 0.5, referenceToleranceSeconds = 1800, tolerancePower = 1 },
		}) do
			local p = curve.paramsFor(1800, shape)
			for _, r in ipairs({ 0.5, 1, 2 }) do
				local m = curve.multiplier(r, p)
				assert.is_true(m == m and m >= 0 and m < math.huge, ("bad m %s at r %s"):format(tostring(m), r))
			end
			assert.are.equal(1, curve.multiplier(1, p))
		end
	end)
end)
