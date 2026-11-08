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

-- Crow-flies over route length for a carrier: `realism`, times the carrier's own factor where it flies straighter
-- or sails further round than a road or a railway.
local function realismFor(carrier, cfg)
	local k = cfg.carrierRealism and cfg.carrierRealism[carrier] or 1
	return cfg.realism * k
end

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
	return distance / (realismFor(carrier, cfg) * average)
end

-- Each leg's share of a trip, from points { x, y } at each pickup and the drop, so the shares add to 1. Equal shares
-- when the points are missing or all in one place.
function delivery.legShares(points, legCount)
	local lengths, total = {}, 0
	for k = 1, legCount do
		local a, b = points and points[k], points and points[k + 1]
		lengths[k] = (a and b) and math.sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2) or 0
		total = total + lengths[k]
	end
	local shares = {}
	for k = 1, legCount do
		shares[k] = total > 0 and lengths[k] / total or 1 / legCount
	end
	return shares
end

-- Expected time for a trip of `legs` { carrier, referenceTopSpeed, share } over the paid crow-flies `distance`. The
-- legs set the mix of carriers, never the distance, so a roundabout route buys no time. Each change of carrier
-- adds `handlingSeconds`, and a change between vehicles of one carrier adds nothing.
function delivery.expectedTrip(distance, legs, cfg, base, handlingSeconds)
	if legs == nil or #legs == 0 then
		return nil
	end
	local expected = 0
	for k, leg in ipairs(legs) do
		local t = delivery.expectedTime(distance * leg.share, leg.carrier, leg.referenceTopSpeed, cfg, base)
		if t == nil then
			return nil
		end
		expected = expected + t
		if k > 1 and leg.carrier ~= legs[k - 1].carrier then
			expected = expected + (handlingSeconds or 0)
		end
	end
	return expected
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

-- A cargo trip's fare multiplier and r. Expected time is the per-carrier trip time plus the stop allowance on the
-- last leg's carrier, never more than the cargo's shelf life times `shelfLifeCap`, so slow carriers lose perishables.
function delivery.tripMultiplier(elapsed, distance, legs, tolerance, cfg, base, stops)
	local group = cfg.cargo
	local expected = delivery.expectedTrip(distance, legs, cfg, base, group.handlingSeconds)
	if expected == nil or expected <= 0 or elapsed == nil then
		return 1, nil
	end
	local s, last = cfg.stops, legs[#legs].carrier
	if s ~= nil then
		expected = expected + delivery.stopAllowance(stops, s.perStopSeconds[last], s.saturationStops[last])
	end
	if (group.shelfLifeCap or 0) > 0 and tolerance and tolerance > 0 then
		expected = math.min(expected, tolerance * group.shelfLifeCap)
	end
	local r = elapsed / expected
	return curve.multiplier(r, curve.paramsFor(tolerance, group)) ^ cfg.strength, r
end

return delivery
