-- The delivery-time fare curve. The maths is in docs/architecture.md, every coefficient comes in from config.
local curve = {}

-- A local tanh, because math.tanh is a deprecated leftover on the game's Lua 5.2.
local function tanh(x)
	if x > 20 then
		return 1
	elseif x < -20 then
		return -1
	end
	local e2x = math.exp(2 * x)
	return (e2x - 1) / (e2x + 1)
end

-- Smallest gap from 1 a cap or floor may have, so a cap of 1 or a floor of 1 can't divide by zero.
local EDGE = 1e-6

-- Late-side width that leaves on-time at the same slope as the early side, so there's no kink.
function curve.matchedLateWidth(earlyWidth, cap, floor)
	return earlyWidth * math.max(1 - floor, EDGE) / math.max(cap - 1, EDGE)
end

-- Short shelf life, sharp curve. Long shelf life, lazy curve. Scaled smoothly, no bands.
function curve.earlyWidthFor(toleranceSeconds, widthAtReference, referenceToleranceSeconds, tolerancePower)
	return widthAtReference * (toleranceSeconds / referenceToleranceSeconds) ^ tolerancePower
end

function curve.paramsFor(toleranceSeconds, shape)
	local early = curve.earlyWidthFor(toleranceSeconds, shape.widthAtReference, shape.referenceToleranceSeconds, shape.tolerancePower)
	return {
		cap = shape.cap,
		floor = shape.floor,
		earlyWidth = early,
		lateWidth = curve.matchedLateWidth(early, shape.cap, shape.floor),
	}
end

-- 1 on time, heads for cap when early and floor when late, never past either.
function curve.multiplier(ratio, params)
	if type(ratio) ~= "number" or ratio ~= ratio then
		return 1
	end
	if ratio <= 0 then
		return params.cap
	end
	local x = math.log(ratio)
	if x == 0 then
		return 1
	elseif x < 0 then
		return 1 + (params.cap - 1) * tanh(-x / params.earlyWidth)
	end
	return 1 - (1 - params.floor) * tanh(x / params.lateWidth)
end

return curve
