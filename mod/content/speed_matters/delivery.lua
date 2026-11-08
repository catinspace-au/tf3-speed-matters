-- One delivery's fare multiplier, from its distance, how long it took and the expected norm.
-- The maths is in docs/architecture.md, every coefficient comes in from config.
-- In game, require only resolves a mod-prefixed .lua path. Outside it, busted loads by module name.
local function load(name)
	local ok, module = pcall(require, "catinspace_speed_matters_1::/speed_matters/" .. name .. ".lua")
	if ok and type(module) == "table" then
		return module
	end
	return require("speed_matters." .. name)
end

local curve = load("curve")
local costFormula = load("cost_formula")

local delivery = {}

-- Expected time on the base game's own average-speed curve, so a vehicle at the reference top speed is
-- on time in every era. `realism` covers what the curve doesn't: the route is longer than crow-flies.
function delivery.expectedTime(distance, carrier, referenceTopSpeed, cfg, base)
	if referenceTopSpeed == nil or referenceTopSpeed <= 0 then
		return nil
	end
	local average = costFormula.averageSpeed(carrier, referenceTopSpeed, base)
	if average <= 0 then
		return nil
	end
	return distance / (cfg.realism * average)
end

-- Accepted time for `n` stops passed: close to `perStop` each for the first few, topping out at perStop * saturation,
-- so a normal stopping service is on time and a stop-heavy one still pays for it.
function delivery.stopAllowance(n, perStop, saturation)
	if not (n and n > 0 and perStop and perStop > 0 and saturation and saturation > 0) then
		return 0
	end
	return perStop * saturation * (1 - math.exp(-n / saturation))
end

-- r, elapsed over expected, with the allowance for `stops` passed on the way (nil when unknown). nil when there's
-- no expected time.
function delivery.ratio(elapsed, distance, carrier, referenceTopSpeed, cfg, base, stops)
	local expected = delivery.expectedTime(distance, carrier, referenceTopSpeed, cfg, base)
	if expected == nil or expected <= 0 or elapsed == nil then
		return nil
	end
	local s = cfg.stops
	if s ~= nil then
		expected = expected + delivery.stopAllowance(stops, s.perStopSeconds[carrier], s.saturationStops[carrier])
	end
	return elapsed / expected
end

-- The fare multiplier and the r behind it. `group` is config.delivery.cargo or .passengers, `tolerance` the cargo's
-- timeToDeliverInSeconds.
function delivery.multiplier(elapsed, distance, carrier, referenceTopSpeed, tolerance, group, cfg, base, stops)
	local r = delivery.ratio(elapsed, distance, carrier, referenceTopSpeed, cfg, base, stops)
	if r == nil then
		return 1, nil
	end
	return curve.multiplier(r, curve.paramsFor(tolerance, group)) ^ cfg.strength, r
end

return delivery
