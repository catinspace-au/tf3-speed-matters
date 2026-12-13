-- Prices every delivery on how long it took against the expected norm. The maths lives in fare.lua and
-- reference_speed.lua. This file only reads the game, and pays the base fare if any read fails.
local MOD_ID = "catinspace_speed_matters_1"
local TAG = "[SpeedMatters] "

local function load(name)
	return require(MOD_ID .. "::/speed_matters/" .. name .. ".lua")
end

local fare = load("fare")
local delivery = load("delivery")
local referenceSpeed = load("reference_speed")
local townRating = load("town_rating")
local ledger = load("fare_ledger")
local defaults = load("config")

-- Logbook names the vehicle, line and game bar cards read. Renaming one orphans what saves already hold.
local BONUS_LOG, PENALTY_LOG = "catinspace_speed_matters_bonus", "catinspace_speed_matters_penalty"

local function say(line)
	log.message(TAG .. line)
end

-- Each sim thread runs its own copy of this script, so these caches are per thread.
local cfg, models, speedById, carrierById, priceFactorById, carrierNames
local refCache = {}
local priced, failures, transfers = 0, 0, 0

-- postRunFn writes the player's options into settings.res. config.lua is the fallback.
local function settings()
	if cfg == nil then
		local source
		cfg, source = load("game_settings").read(defaults)
		local okRank, atMax = pcall(function()
			return api.res.genericRep.get(api.res.genericRep.find("::/game_mechanics/company/company_growth_config.res"))
				.data.ticketPriceMultiplierAtMaxLevel
		end)
		say(("fare script running, settings from %s, rank cut at the top rank %s"):format(source,
			okRank and tostring(atMax) or "unread"))
	end
	return cfg
end

-- Enum names, matched against the game's own values rather than assumed numbers.
local CARRIERS = { "ROAD", "RAIL", "TRAM", "AIR", "WATER" }

local function carrierName(value)
	if carrierNames == nil then
		carrierNames = {}
		for _, name in ipairs(CARRIERS) do
			local ok, v = pcall(function() return api.type.enum.Carrier[name] end)
			if ok and v ~= nil then
				carrierNames[v] = name
			end
		end
	end
	return carrierNames[value]
end

local function topSpeedOf(md)
	for _, key in ipairs({ "landVehicle", "airVehicle", "waterVehicle" }) do
		local v = md[key]
		if v ~= nil and type(v.topSpeed) == "number" and v.topSpeed > 0 then
			return v.topSpeed
		end
	end
	return 0
end

local function classesOf(tv)
	local set = {}
	for i = 1, #tv.compartments do
		local loadConfigs = tv.compartments[i].loadConfigs
		for j = 1, #loadConfigs do
			local typeSet = loadConfigs[j].cargoEntry and loadConfigs[j].cargoEntry.cargoTypeSet
			local included = typeSet and typeSet.cargoClassesIncluded or {}
			for k = 1, #included do
				set[included[k]] = true
			end
		end
	end
	return set
end

-- Every transport vehicle the game knows, modded ones included, read once per thread.
local function allModels()
	if models ~= nil then
		return models
	end
	models, speedById, carrierById, priceFactorById = {}, {}, {}, {}
	for id in pairs(api.res.modelRep.getAll()) do
		local ok, m = pcall(function()
			local md = api.res.modelRep.get(id).metadata
			local tv = md.transportVehicle
			if tv == nil then
				return nil
			end
			-- A model with no availability is on sale in every year.
			local on = md.availability or {}
			return {
				carrier = carrierName(tv.carrier), topSpeed = topSpeedOf(md),
				yearFrom = on.yearFrom or 0, yearTo = on.yearTo or 0,
				classes = classesOf(tv), priceFactor = tv.priceFactor,
			}
		end)
		if ok and m ~= nil then
			models[#models + 1] = m
			speedById[id], carrierById[id], priceFactorById[id] = m.topSpeed, m.carrier, m.priceFactor
		end
	end
	say(("fare script read %d transport vehicles"):format(#models))
	return models
end

-- Year with its fraction, so the expectation moves through the year rather than stepping on New Year's Day.
local function fractionalYear(gameTime)
	local ok, date = pcall(api.engine.util.getCalendarDate, gameTime)
	if not ok or date == nil then
		return api.engine.util.getYear()
	end
	return date.year + ((date.month - 1) * 30.4 + date.day - 1) / 365
end

local function overlaps(a, b)
	for k in pairs(b) do
		if a[k] then
			return true
		end
	end
	return false
end

-- Reference top speed for a carrier and the classes a load needs, cached to a tenth of a year.
local refCacheAt
local function referenceFor(carrier, wanted, at)
	local tenth = ("%.1f"):format(at)
	if tenth ~= refCacheAt then
		refCache, refCacheAt = {}, tenth
	end
	local keys = {}
	for k in pairs(wanted) do
		keys[#keys + 1] = k
	end
	table.sort(keys)
	local key = carrier .. "|" .. table.concat(keys, ",")
	if refCache[key] == nil then
		local pool = {}
		for _, m in ipairs(allModels()) do
			if m.carrier == carrier and m.topSpeed > 0 and overlaps(m.classes, wanted) then
				pool[#pool + 1] = m
			end
		end
		local e = settings().expectation
		refCache[key] = referenceSpeed.rising(pool, at, {
			rampYears = e.rampYears, rampScale = e.rampScale, percentile = e.percentile, band = e.band,
			floorWeight = e.floorWeight, floorSpeed = (e.floorKmh[carrier] or e.floorKmh.ROAD) / 3.6,
			historyStepYears = e.historyStepYears,
		})
	end
	return refCache[key]
end

-- The consist runs at its slowest part's top speed, its carrier is its parts' carrier, and its price factor is
-- its first part's, 0.5 when unread as in the game's own income formula.
local function vehicleOf(vehicleEntity)
	allModels()
	local tv = api.engine.getComponent(vehicleEntity, api.type.ComponentType.TRANSPORT_VEHICLE)
	if tv == nil then
		return nil, nil, 0.5
	end
	local parts = tv.transportVehicleConfig.vehicles
	local slowest, carrier, priceFactor
	for i = 1, #parts do
		local id = parts[i].part.modelId
		local s = speedById[id]
		carrier = carrier or carrierById[id]
		priceFactor = priceFactor or priceFactorById[id]
		if s and s > 0 and (slowest == nil or s < slowest) then
			slowest = s
		end
	end
	return slowest, carrier, (type(priceFactor) == "number" and priceFactor >= 0) and priceFactor or 0.5
end

local function gameTimeNow()
	return api.engine.getComponent(api.engine.util.getWorld(), api.type.ComponentType.GAME_TIME).gameTime
end

-- Game time in years, the same in every thread, for fading a town's record.
local function townClock(gameTime)
	return gameTime / api.util.getDefaultYearDuration()
end

-- The town a delivery lands in, found the way the base towns script finds it (towns.script.tl:401-420).
local function townOf(stockListEntity)
	if stockListEntity == nil or stockListEntity < 0 then
		return nil
	end
	local building = api.engine.getComponent(stockListEntity, api.type.ComponentType.TOWN_BUILDING)
	if building ~= nil and building.town >= 0 then
		return building.town
	end
	if api.engine.getComponent(stockListEntity, api.type.ComponentType.INDUSTRY) ~= nil then
		local connectors = api.engine.system.streetConnectorSystem
		local construction = connectors.getConstructionEntityForSubconstruction(stockListEntity)
		if construction >= 0 then
			local town = connectors.getConstructionClosestTown(construction)
			return town >= 0 and town or nil
		end
	end
	return nil
end

-- A plain copy of the town records, refreshed from the mod's own update and handleEvent. The wrapper runs inside the
-- towns script, where reading this script's state trips a fatal engine assert (GameScriptNotificationHelper).
local townRecords = {}
local townCalls, townFailures = 0, 0

local function refreshTownRecords(state)
	local data = state:get()
	local copy = {}
	if data and data.towns then
		for key, r in pairs(data.towns) do
			copy[key] = { count = r.count, score = r.score, at = r.at }
		end
	end
	townRecords = copy
end

-- The base on-time share, worked out the way getRatingCargoDelivery does (town_util.tl:510-513).
local function baseOnTimeShare(entity)
	local round = math.round or function(x) return math.floor(x + 0.5) end
	local window = round(api.util.getDefaultYearDuration() / 2)
	local stats = api.engine.util.town.getTownDeliveriesStats(entity, window, false, false)
	local all = stats[-1] and stats[-1][-1]
	return 1 - (all and all[1] or 0) / math.max(10, all and all[2] or 0)
end

-- Set once the patch can't be made, or the mod's copy of the base rating stops reproducing it. The base rating stands
-- from then on, and the player gets a notice.
local townBroken = false

-- The Delivery rating from the mod's per-town record, or nil to leave `base` standing. The mod's share replaces the
-- base one only while the mod's copy of the base calculation still gives the base answer.
local function modTownRating(townUtil, entity, townState, base)
	local c = settings()
	if not c.town.enabled then
		return nil
	end
	local sensitivity = townUtil.getRatingSensitivity(townState, "cargo_delivery")
	local copy = townRating.rating(baseOnTimeShare(entity), sensitivity)
	if math.abs(copy - base) > 1e-6 then
		townBroken = true
		say(("town rating patch stood down, the base game changed: base %.6f, the mod's copy %.6f"):format(base, copy))
		return nil
	end
	local record = townRecords[tostring(entity)]
	if record == nil then
		return nil
	end
	local faded = { count = record.count, score = record.score, at = record.at }
	local share = townRating.share(faded, townClock(gameTimeNow()), c.town)
	return townRating.rating(share, sensitivity), share
end

-- This script's half of the patch: the mod's rating, or `base` on any failure.
local function townHook(townUtil, entity, townState, base)
	if townBroken or type(base) ~= "number" then
		return base
	end
	local okMod, ours, share = pcall(modTownRating, townUtil, entity, townState, base)
	if not okMod then
		townBroken = true
		say("town rating patch stood down, keeping the base rating: " .. tostring(ours))
		return base
	end
	if ours == nil then
		return base
	end
	townCalls = townCalls + 1
	local log = settings().diagnostics
	if townCalls <= log.logFirst or townCalls % log.logEvery == 0 then
		say(("town %s delivery rating base=%.3f mod=%.3f share=%.3f"):format(tostring(entity), base, ours, share))
	end
	return ours
end

-- Swaps only the on-time share inside the base Delivery rating. Each Lua state gets its own town_util, so this runs
-- once per state, and any failure leaves the base rating standing. town_util can outlive this script across a save
-- load, so the wrapper goes in once and calls whichever hook the latest load of this script set.
local function patchTowns()
	local okUg, ugRequire = pcall(function() return ug_require end)
	local ok, townUtil = false, nil
	if okUg and type(ugRequire) == "function" then
		ok, townUtil = pcall(ugRequire, "/game_mechanics/towns/town_util.tl")
	end
	if not ok or type(townUtil) ~= "table" or type(townUtil.getRatingCargoDelivery) ~= "function"
		or type(townUtil.getRatingSensitivity) ~= "function" then
		townBroken = true
		say("town rating not patched, town_util or its rating functions are missing")
		return
	end
	townUtil.speedMattersHook = townHook
	if not townUtil.speedMattersTown then
		townUtil.speedMattersTown = true
		local original = townUtil.getRatingCargoDelivery
		townUtil.getRatingCargoDelivery = function(entity, townState)
			local base = original(entity, townState)
			local ok, rating = pcall(townUtil.speedMattersHook, townUtil, entity, townState, base)
			return (ok and type(rating) == "number") and rating or base
		end
	end
	say("town rating patched")
end

-- Adds each delivery's town score to that town's record, and each fare's change to the ledger, in one state write.
local function recordBatch(state, deliveries, credits, windowYears)
	local data = state:get() or {}
	data.towns = data.towns or {}
	for _, d in ipairs(deliveries) do
		local key = tostring(d.town)
		data.towns[key] = townRating.add(data.towns[key] or townRating.new(), d.g, d.at, windowYears)
	end
	data.ledger = data.ledger or {}
	for _, credit in ipairs(credits) do
		ledger.add(data.ledger, credit.keys, credit.extra)
	end
	state:set(data)
end

-- Writes the ledger to each vehicle's, line's and the world's logbook every `flushDays`, the way the base
-- town_growth script logs town experience (town_growth.script.tl:314-336).
local flushes = 0
local function flushLedger(state, c)
	local data = state:get() or {}
	local book = data.ledger
	if book == nil then
		return
	end
	local gameTime = gameTimeNow()
	local interval = c.display.flushDays / 365 * api.util.getDefaultYearDuration()
	if book.at == nil or gameTime < book.at then
		book.at = gameTime
		state:set(data)
		return
	end
	if gameTime - book.at < interval then
		return
	end
	local logbook = api.engine.util.logbook
	if flushes < c.diagnostics.logFirst and book.probe ~= nil then
		local e = tonumber(book.probe)
		say(("ledger read back for %s: bonus most recent %s, last year %s"):format(book.probe,
			tostring(logbook.getLogValueMostRecent(e, BONUS_LOG)), tostring(logbook.getLogValuePerYear(e, BONUS_LOG))))
	end
	local rows = ledger.drain(book)
	book.at = gameTime
	book.probe = nil
	local written = 0
	for _, row in ipairs(rows) do
		local entity = tonumber(row.key)
		if entity ~= nil and api.engine.entityExists(entity) then
			api.cmd.sendCommand(api.cmd.makeJournalLogEntryCmd(entity,
				{ { BONUS_LOG, row.bonus, true }, { PENALTY_LOG, row.penalty, true } }))
			written = written + 1
			book.probe = book.probe or (row.bonus > 0 and row.key or nil)
		end
	end
	state:set(data)
	flushes = flushes + 1
	if flushes <= c.diagnostics.logFirst then
		say(("ledger written to %d logbooks"):format(written))
	end
end

-- Each leg's pickup position and the last leg's vehicle position at the drop, in metres, with the straight-line
-- distance of each leg, to settle what distance a multi-leg delivery is paid on. Logged lines only.
-- Each leg the cargo rode as { carrier, referenceTopSpeed, share }, its share from the pickup positions and the
-- last vehicle's position at the drop. nil when a leg's carrier is unknown, so the caller prices on the last leg.
local function tripLegs(cargo, wanted, at)
	local points = {}
	for k, leg in ipairs(cargo.pickupPoints) do
		points[k] = { leg.position.x, leg.position.y }
	end
	local okDrop, drop = pcall(api.engine.util.vehicle.getPosition, cargo.pickupPoints[#cargo.pickupPoints].vehicle)
	if okDrop and drop then
		points[#points + 1] = { drop.x, drop.y }
	end
	local shares = delivery.legShares(#points == #cargo.pickupPoints + 1 and points or nil, #cargo.pickupPoints)
	local legs = {}
	for k, leg in ipairs(cargo.pickupPoints) do
		local carrier = carrierName(leg.carrier)
		if carrier == nil then
			return nil
		end
		legs[k] = { carrier = carrier, referenceTopSpeed = referenceFor(carrier, wanted, at), share = shares[k] }
	end
	return legs
end

local function legPositions(cargo)
	local ok, text = pcall(function()
		local points, parts = {}, {}
		for k, leg in ipairs(cargo.pickupPoints or {}) do
			points[k] = { leg.position.x, leg.position.y }
		end
		local last = cargo.pickupPoints[#cargo.pickupPoints]
		local drop = last and api.engine.util.vehicle.getPosition(last.vehicle)
		if drop then
			points[#points + 1] = { drop.x, drop.y }
		end
		for k, pt in ipairs(points) do
			parts[k] = ("%.0f,%.0f"):format(pt[1], pt[2])
		end
		local legs = {}
		for k = 2, #points do
			legs[k - 1] = ("%.0f"):format(math.sqrt((points[k][1] - points[k - 1][1]) ^ 2 + (points[k][2] - points[k - 1][2]) ^ 2))
		end
		local whole = #points > 1 and math.sqrt((points[#points][1] - points[1][1]) ^ 2 + (points[#points][2] - points[1][2]) ^ 2) or 0
		return (" pts=%s leg_m=%s crow_m=%.0f"):format(table.concat(parts, ";"), table.concat(legs, ","), whole)
	end)
	return ok and text or (" pts=? " .. tostring(text))
end

-- Timing fields for a logged cargo line, to settle how a delivery through a warehouse is clocked. Logged lines only.
local function cargoProbe(p)
	local ct = api.type.ComponentType
	local cargo = api.engine.getComponent(p.simEntity, ct.SIM_CARGO)
	if cargo == nil then
		return " probe=nocargo"
	end
	local kinds = {}
	for _, name in ipairs({ "WAREHOUSE", "INDUSTRY", "TOWN_BUILDING" }) do
		if (p.stockListEntity or -1) >= 0 and api.engine.getComponent(p.stockListEntity, ct[name]) ~= nil then
			kinds[#kinds + 1] = name
		end
	end
	local ride = "nil"
	local seav = api.engine.getComponent(p.simEntity, ct.SIM_ENTITY_AT_VEHICLE)
	if seav ~= nil then
		local tv = api.engine.getComponent(seav.vehicle, ct.TRANSPORT_VEHICLE)
		local departed = tv ~= nil and tv.lineStopDepartures[seav.lineStop0 + 1] or nil
		ride = ("%s/%s:%s"):format(tostring(seav.lineStop0), tostring(seav.lineStop1),
			departed and departed > 0 and ("%.0fs"):format((gameTimeNow() - departed) / 1000) or "nodep")
	end
	local okGood, good = pcall(api.engine.util.cargo.isGoodQuality, p.simEntity)
	return (" sim=%s pickup=%s now=%s ext=%s good=%s adj=%s base=%.0f stock=%s:%s ride=%s%s"):format(
		tostring(p.simEntity), tostring(cargo.pickupTime), tostring(gameTimeNow()),
		tostring(cargo.deliveryExtensionDuration), okGood and tostring(good) or "?",
		tostring(api.engine.util.stock.getAdjustedDeliveryTime(cargo.cargoType)), p.basePrice or 0,
		tostring(p.stockListEntity), table.concat(kinds, "+"), ride, legPositions(cargo))
end

local function priceItem(id, p, c)
	local gameTime = gameTimeNow()
	local at = fractionalYear(gameTime)
	if id == "TransportVehicleSystem" then
		local cargo = api.engine.getComponent(p.simEntity, api.type.ComponentType.SIM_CARGO)
		if cargo == nil or cargo.pickupTime <= 0 then
			return 1, "no pickup time"
		end
		-- A cargo event's vehicleEntity can be a wagon with no TRANSPORT_VEHICLE, so the carrier comes from the
		-- cargo's own record of its last leg.
		local legs = cargo.pickupPoints
		local carrier = legs ~= nil and #legs > 0 and carrierName(legs[#legs].carrier) or select(2, vehicleOf(p.vehicleEntity))
		if carrier == nil then
			return 1, "no carrier"
		end
		local ct = api.res.cargoTypeRep.get(cargo.cargoType)
		local wanted = {}
		for k = 1, #ct.cargoClasses do
			wanted[ct.cargoClasses[k]] = true
		end
		local tolerance = ct.timeToDeliverInSeconds
		local item = {
			basePrice = p.basePrice, incomePerMetre = c.delivery.cargo.incomePerMetre, difficulty = c.cargoIncomeFactor or 1,
			elapsedSeconds = (gameTime - cargo.pickupTime) / 1000, carrier = carrier,
			referenceTopSpeed = referenceFor(carrier, wanted, at),
			toleranceSeconds = (tolerance and tolerance > 0) and tolerance or c.delivery.cargo.defaultToleranceSeconds,
		}
		if legs ~= nil and #legs > 1 then
			local okLegs, trip = pcall(tripLegs, cargo, wanted, at)
			item.legs = okLegs and trip or nil
		end
		local m, r = fare.cargo(item, c.delivery, c.vehicleCosts.base)
		local level = fare.payLevel(tolerance, c.delivery.cargo.payLevel)
		local delivered, townNote = nil, ""
		if c.town.enabled and r ~= nil then
			local town = townOf(p.stockListEntity)
			if town ~= nil then
				delivered = { town = town, g = townRating.score(r, item.toleranceSeconds, c.town), at = townClock(gameTime) }
				townNote = (" town=%s g=%.3f"):format(tostring(town), delivered.g)
			end
		end
		-- stockListEntity -1 is likely a transfer leg (reference/tf3/payment.md), whose elapsed may span every leg.
		local leg = (p.stockListEntity or 0) < 0 and " stock=-1" or ""
		-- The event's vehicleEntity can be a wagon, so the ledger credits the vehicle the cargo's last leg rode.
		local vehicle = legs ~= nil and #legs > 0 and legs[#legs].vehicle or p.vehicleEntity
		local carriers = {}
		for k = 1, legs ~= nil and #legs or 0 do
			carriers[k] = carrierName(legs[k].carrier) or "?"
		end
		return m * level, ("cargo elapsed=%.0fs ref=%.0fkm/h r=%.3f m=%.3f level=%.3f%s%s legs=%s vehicle=%s event=%s"):format(
			item.elapsedSeconds, item.referenceTopSpeed * 3.6, r or 0, m, level, townNote, leg, table.concat(carriers, ">"),
			tostring(vehicle), tostring(p.vehicleEntity)), delivered, vehicle, level
	end
	local vehicleSpeed, carrier, priceFactor = vehicleOf(p.vehicleEntity)
	if carrier == nil then
		return 1, "no carrier"
	end
	local rate = c.delivery.passengers.incomePerMetre * (0.5 + priceFactor)
	local item = {
		carrier = carrier, vehicleTopSpeed = vehicleSpeed,
		referenceTopSpeed = referenceFor(carrier, { PASSENGERS = true }, at),
		basePrice = p.basePrice, incomePerMetre = rate, difficulty = c.passengerIncomeFactor or 1,
	}
	-- The ride runs from the vehicle leaving the boarding stop, so dwell at stops on the way counts. A 0 departure
	-- means the vehicle hasn't left that stop since the game loaded, and the speed ratio prices it instead.
	local ride = api.engine.getComponent(p.simEntity, api.type.ComponentType.SIM_ENTITY_AT_VEHICLE)
	local tv = api.engine.getComponent(p.vehicleEntity, api.type.ComponentType.TRANSPORT_VEHICLE)
	if ride ~= nil and tv ~= nil then
		local departures = tv.lineStopDepartures
		local departed = departures[ride.lineStop0 + 1]
		if departed ~= nil and departed > 0 and gameTime > departed then
			item.elapsedSeconds = (gameTime - departed) / 1000
		end
		item.stops = fare.stopsPassed(ride.lineStop0, ride.lineStop1, #departures)
	end
	local m = fare.passenger(item, c.delivery, c.vehicleCosts.base)
	local timed = item.elapsedSeconds and ("elapsed=%.0fs"):format(item.elapsedSeconds) or "untimed"
	local metres = fare.paidDistance(p.basePrice, rate, item.difficulty) or 0
	return m, ("passenger %s %.0fm stops=%s ref=%.0fkm/h vehicle=%.0fkm/h m=%.3f"):format(timed, metres,
		tostring(item.stops), item.referenceTopSpeed * 3.6, (vehicleSpeed or 0) * 3.6, m), nil, p.vehicleEntity
end

local patched, noticed = false, {}

local function notice(state, feature)
	if noticed[feature] then
		return
	end
	noticed[feature] = true
	local ok, err = pcall(load("compat").notice, state, feature)
	if not ok then
		say("compatibility notice failed: " .. tostring(err))
	end
end

-- Every Lua state running this script patches its own town_util, the first time it runs.
local function setUp(state)
	local okRecords, errRecords = pcall(refreshTownRecords, state)
	if not okRecords and townFailures <= settings().diagnostics.logFirst then
		townFailures = townFailures + 1
		say("town records not read: " .. tostring(errRecords))
	end
	if not patched then
		patched = true
		local ok, err = pcall(patchTowns)
		if not ok then
			townBroken = true
			say("town rating not patched, keeping the base rating: " .. tostring(err))
		end
	end
	if townBroken and settings().town.enabled then
		notice(state, "towns")
	end
end

local ledgerFailures = 0

local function update(_userParams, state, _dt)
	setUp(state)
	-- Subscribe on the first tick, so it also works on a save the mod was added to part way through.
	if not state:hasEventSubscriptions() then
		state:subscribeToEvent("OnCalcTicketPrice")
		settings()
	end
	local c = settings()
	if c.display.enabled then
		local ok, err = pcall(flushLedger, state, c)
		if not ok then
			ledgerFailures = ledgerFailures + 1
			if ledgerFailures <= c.diagnostics.logFirst then
				say("ledger not written: " .. tostring(err))
			end
		end
	end
end

local function handleEvent(_userParams, state, _src, id, name, param)
	if name ~= "OnCalcTicketPrice" then
		return
	end
	if id ~= "TransportVehicleSystem" and id ~= "SimEntityAtVehicleSystem" then
		return
	end
	setUp(state)
	local c = settings()
	if not c.delivery.enabled then
		return
	end
	local log = c.diagnostics
	local multipliers, deliveries, credits = {}, {}, {}
	local world = c.display.enabled and tostring(api.engine.util.getWorld()) or nil
	for i = 1, #param do
		local ok, m, note, delivered, vehicle, level = pcall(priceItem, id, param[i], c)
		if ok then
			multipliers[i] = m
			deliveries[#deliveries + 1] = delivered
			-- The cards show the speed bonus or late penalty on the re-levelled fare, not the level itself.
			level = level or 1
			if world ~= nil and m ~= level then
				local keys = { world, tostring(param[i].lineEntity) }
				if vehicle ~= nil and vehicle >= 0 then
					keys[#keys + 1] = tostring(vehicle)
				end
				credits[#credits + 1] = { keys = keys, extra = param[i].basePrice * (m - level) }
			end
			priced = priced + 1
			-- Transfer legs, into a warehouse or with no stock list, and cargo that rode more than one vehicle, get their own
			-- count so they still show once the first fares have used up logFirst.
			local cargoItem = id == "TransportVehicleSystem"
			local stock = param[i].stockListEntity or -1
			local simCargo = cargoItem and api.engine.getComponent(param[i].simEntity, api.type.ComponentType.SIM_CARGO)
			local transfer = cargoItem and (stock < 0
				or api.engine.getComponent(stock, api.type.ComponentType.WAREHOUSE) ~= nil
				or (simCargo ~= nil and simCargo.pickupPoints ~= nil and #simCargo.pickupPoints > 1))
			transfers = transfers + (transfer and 1 or 0)
			if priced <= log.logFirst or priced % log.logEvery == 0 or (transfer and transfers <= log.logFirst) then
				local okProbe, probe = true, ""
				if cargoItem then
					okProbe, probe = pcall(cargoProbe, param[i])
				end
				say(("fare #%d %s%s"):format(priced, tostring(note), okProbe and probe or (" probe failed: " .. tostring(probe))))
			end
		else
			multipliers[i] = 1
			failures = failures + 1
			if failures <= log.logFirst then
				say("fare item failed, paying the base fare: " .. tostring(m))
			end
		end
	end
	-- Nothing priced and failing from the start means the game changed under the fare script.
	if priced == 0 and failures >= log.logFirst then
		notice(state, "fares")
	end
	if #deliveries > 0 or #credits > 0 then
		local ok, err = pcall(recordBatch, state, deliveries, credits, c.town.windowYears)
		if not ok then
			townFailures = townFailures + 1
			if townFailures <= log.logFirst then
				say("town record failed: " .. tostring(err))
			end
		end
	end
	return multipliers
end

-- A plain Lua game script hands its table to the game through data(), like every shipped .script.lua.
function data()
	return { update = update, handleEvent = handleEvent }
end
