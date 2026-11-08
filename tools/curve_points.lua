-- Prints the design-doc chart data as TSV (chart, series, x, y), computed by the mod's own modules and config.
-- Run from the repo root: luajit tools/curve_points.lua [model-metadata.tsv [vehicle-costs.tsv]]
package.path = "mod/content/?.lua;" .. package.path
local curve = require("speed_matters.curve")
local rs = require("speed_matters.reference_speed")
local config = require("speed_matters.config")

-- Every base-game lifespan is a whole number of years at 730.5 s, which is 2 s per game day.
local SECONDS_PER_YEAR = 730.5

local function emit(chart, series, x, y)
	io.write(chart, "\t", series, "\t", ("%.6g"):format(x), "\t", ("%.6g"):format(y), "\n")
end

local function fare()
	local cargos = {
		{ name = "meat (900 s)", tolerance = 900, shape = config.delivery.cargo },
		{ name = "books (1800 s)", tolerance = 1800, shape = config.delivery.cargo },
		{ name = "iron ore (4500 s)", tolerance = 4500, shape = config.delivery.cargo },
		{ name = "passengers (1800 s)", tolerance = 1800, shape = config.delivery.passengers },
	}
	for _, c in ipairs(cargos) do
		local params = curve.paramsFor(c.tolerance, c.shape)
		for i = 0, 400 do
			local r = 0.2 * 25 ^ (i / 400)
			emit("fare", c.name, r, curve.multiplier(r, params))
		end
	end
	for _, group in ipairs({ "cargo", "passengers" }) do
		emit("meta", group .. ".cap", 0, config.delivery[group].cap)
		emit("meta", group .. ".floor", 0, config.delivery[group].floor)
	end
end

-- The game's Delivery rating from an on-time share, game_mechanics/towns/town_util.tl:505-519.
local function deliveryRating(onTime, sensitivity)
	local low = 1 - math.exp(-0.35667 * sensitivity)
	local s = math.min(math.max(sensitivity, 0), 1)
	local high = -1.2 * s * s + 2.2 * s
	return math.min(math.max((onTime - low) / (high - low), 0), 1)
end

-- Mean score when ln r is normal around ln(median) with spread sigma, capped at 1 like an on-time share.
local function meanScore(score, median, sigma)
	if sigma == 0 then
		return math.min(score(median), 1)
	end
	local sum, weights = 0, 0
	for i = -400, 400 do
		local z = i / 100
		local w = math.exp(-z * z / 2)
		sum = sum + w * score(median * math.exp(sigma * z))
		weights = weights + w
	end
	return math.min(sum / weights, 1)
end

local function town()
	local townParams = curve.paramsFor(1800, config.town)
	local fareParams = curve.paramsFor(1800, config.delivery.cargo)
	local townScore = function(r) return curve.multiplier(r, townParams) end
	local step = function(r) return r <= 1 and 1 or 0 end
	for i = 0, 400 do
		local r = 0.2 * 25 ^ (i / 400)
		emit("townItem", "town score g", r, townScore(r))
		emit("townItem", "fare multiplier m (books)", r, curve.multiplier(r, fareParams))
		emit("townItem", "base game: on time or late", r, step(r))
	end
	local medium = 1
	for i = 0, 400 do
		local median = 0.5 * 8 ^ (i / 400)
		for _, sigma in ipairs({ 0, 0.25, 0.5 }) do
			emit("townRating", ("mod controlled, spread %.2f"):format(sigma), median,
				deliveryRating(meanScore(townScore, median, sigma), medium))
		end
		for _, sigma in ipairs({ 0, 0.25 }) do
			emit("townRating", ("base game, spread %.2f"):format(sigma), median,
				deliveryRating(meanScore(step, median, sigma), medium))
		end
	end
end

local erosion = require("speed_matters.erosion")

local function inflation()
	local base = config.inflation.erosion
	for _, mode in ipairs({ "flat", "historic", "random" }) do
		local cfg = {}
		for k, v in pairs(base) do
			cfg[k] = v
		end
		cfg.mode = mode
		for i = 0, 800 do
			local year = 1850 + i * 0.25
			emit("inflation", mode, year, 100 * erosion.rate(year, cfg))
		end
	end
	for _, p in ipairs(base.historic.cpi) do
		emit("meta", "cpi." .. p[1], 0, p[2])
	end
end

local function weight()
	local truck = { carrier = "ROAD", yearFrom = 1980, yearTo = 2020 }
	local ramp = rs.rampYears(truck.carrier, truck.yearFrom, config.expectation)
	for i = 0, 1100 do
		local year = 1975 + i * 0.05
		emit("weight", "truck", year, rs.weight(truck, year, ramp))
	end
	emit("meta", "weight.rampYears", 0, ramp)
end

-- Ramp years against launch year per carrier, the fitted curve and the research anchors behind it.
local anchors = dofile("tools/ramp_anchors.lua")

local function ramp()
	for carrier in pairs(config.expectation.rampYears) do
		for year = 1850, 2050 do
			emit("ramp", carrier .. "::fit", year, rs.rampYears(carrier, year, config.expectation))
		end
		for i, year in ipairs(anchors.years) do
			local anchor = anchors[carrier][i]
			if anchor then
				emit("ramp", carrier .. "::anchor", year, anchor)
			end
		end
	end
end

local function readModels(path)
	local file = assert(io.open(path, "r"))
	local column, models = nil, {}
	for line in file:lines() do
		local fields = {}
		for f in (line .. "\t"):gmatch("([^\t]*)\t") do
			fields[#fields + 1] = f
		end
		if column == nil then
			column = {}
			for i, name in ipairs(fields) do
				column[name] = i
			end
		else
			local classes = {}
			for tag in fields[column.classes_included]:gmatch("[%u_]+") do
				classes[tag] = true
			end
			models[#models + 1] = {
				carrier = fields[column.carrier],
				topSpeed = tonumber(fields[column.topSpeed_kmh]) or 0,
				yearFrom = tonumber(fields[column.yearFrom]) or 0,
				yearTo = tonumber(fields[column.yearTo]) or 0,
				lifespanYears = (tonumber(fields[column.lifespan]) or 0) / SECONDS_PER_YEAR,
				classes = classes,
			}
		end
	end
	file:close()
	return models
end

local function canCarry(model, cargoClasses)
	for _, tag in ipairs(cargoClasses) do
		if model.classes[tag] then
			return true
		end
	end
	return false
end

local function fastestOnSale(models, year)
	local fastest = nil
	for _, m in ipairs(models) do
		local onSale = m.yearFrom <= year and (m.yearTo == 0 or year <= m.yearTo)
		if onSale and (fastest == nil or m.topSpeed > fastest) then
			fastest = m.topSpeed
		end
	end
	return fastest
end

local costFormula = require("speed_matters.cost_formula")

local function readTsv(path)
	local file = assert(io.open(path, "r"))
	local header, rows = nil, {}
	for line in file:lines() do
		local fields = {}
		for f in (line .. "\t"):gmatch("([^\t]*)\t") do
			fields[#fields + 1] = f
		end
		if header == nil then
			header = fields
		else
			local row = {}
			for i, name in ipairs(header) do
				row[name] = fields[i]
			end
			rows[#rows + 1] = row
		end
	end
	file:close()
	return rows
end

-- Yearly cost per unit of carrying capability, as shipped and balanced, for every base vehicle that carries a load
-- under its own power. Unpowered wagons and trailers only make sense as part of a consist, so they're left out.
local function costs(metadataPath, costPath)
	local kindOf, classesOf = {}, {}
	for _, row in ipairs(readTsv(metadataPath)) do
		kindOf[row.model] = row.kind
		local set = {}
		for tag in row.classes_included:gmatch("[%u_]+") do
			set[tag] = true
		end
		classesOf[row.model] = set
	end
	local cfg = config.vehicleCosts
	local asShipped = {}
	for k, v in pairs(cfg) do
		asShipped[k] = v
	end
	asShipped.authoredScaleWeight, asShipped.universalPremium = 1, 0
	for _, row in ipairs(readTsv(costPath)) do
		local name = row.file:gsub("%.mdl$", "")
		local capacity = tonumber(row.capacity) or 0
		local lifeYears = (tonumber(row.lifespan) or 0) / SECONDS_PER_YEAR
		local trailer = (row.carrier == "RAIL" or row.carrier == "TRAM") and (tonumber(row.powerKw) or 0) <= 0
		if kindOf[name] and capacity > 0 and lifeYears > 0 and not trailer then
			local m = {
				name = name, carrier = row.carrier, topSpeed = tonumber(row.topKmh) / 3.6,
				powerKw = tonumber(row.powerKw) or 0, capacity = capacity,
				priceScale = tonumber(row.priceScale), runningCostScale = tonumber(row.runningCostScale),
				classes = classesOf[name], yearFrom = tonumber(row.yearFrom),
			}
			local capability = capacity * costFormula.averageSpeed(m.carrier, m.topSpeed, cfg.base)
			for _, which in ipairs({ { "base game", asShipped }, { "mod controlled", cfg } }) do
				local c = costFormula.balanced(m, which[2])
				emit("cost:" .. kindOf[name], which[1] .. "::" .. name, m.yearFrom, (c.runningCosts + c.price / lifeYears) / capability)
			end
		end
	end
end

local delivery = require("speed_matters.delivery")

-- Projection assumptions: a 10 km crow-flies line, 60 s stopped per leg, back empty.
local LINE_METRES, STOP_SECONDS = 10000, 60

-- Earning power (income over yearly cost) of each road vehicle that can carry `spec`'s load across its life,
-- base game against mod controlled. One model per family, the `spec.prefer` variant where there is one.
local function modernise(metadataPath, costPath, spec)
	local classesOf = {}
	for _, row in ipairs(readTsv(metadataPath)) do
		local set = {}
		for tag in row.classes_included:gmatch("[%u_]+") do
			set[tag] = true
		end
		classesOf[row.model] = set
	end
	local trucks, byFamily = {}, {}
	for _, row in ipairs(readTsv(costPath)) do
		local name = row.file:gsub("%.mdl$", "")
		local classes = classesOf[name]
		if row.carrier == "ROAD" and classes and spec.carries(classes) and (tonumber(row.capacity) or 0) > 0 then
			local m = {
				name = name, carrier = "ROAD", topSpeed = tonumber(row.topKmh) / 3.6,
				powerKw = tonumber(row.powerKw) or 0, capacity = tonumber(row.capacity),
				priceScale = tonumber(row.priceScale), runningCostScale = tonumber(row.runningCostScale),
				classes = classes, yearFrom = tonumber(row.yearFrom), yearTo = tonumber(row.yearTo),
				lifespanYears = (tonumber(row.lifespan) or 0) / SECONDS_PER_YEAR,
			}
			trucks[#trucks + 1] = m
			local family = name
			for _, suffix in ipairs({ "_box", "_bulk", "_stake", "_tank", "_univ" }) do
				family = family:gsub(suffix .. "$", "")
			end
			if byFamily[family] == nil or (spec.prefer and classes[spec.prefer]) then
				byFamily[family] = m
			end
		end
	end

	local e, d, base = config.expectation, config.delivery, config.vehicleCosts.base
	local refCfg = {
		rampYears = e.rampYears, rampScale = e.rampScale, percentile = e.percentile, band = e.band,
		floorWeight = e.floorWeight, floorSpeed = e.floorKmh.ROAD / 3.6, historyStepYears = e.historyStepYears,
	}
	local asShipped = {}
	for k, v in pairs(config.vehicleCosts) do
		asShipped[k] = v
	end
	asShipped.authoredScaleWeight, asShipped.universalPremium = 1, 0
	local refCache = {}
	local function referenceAt(year)
		refCache[year] = refCache[year] or rs.rising(trucks, year, refCfg)
		return refCache[year]
	end

	for family, m in pairs(byFamily) do
		local v = costFormula.averageSpeed("ROAD", m.topSpeed, base)
		local legSeconds = LINE_METRES / d.realism / v + STOP_SECONDS
		local income = m.capacity * LINE_METRES / (2 * legSeconds)
		local shipped = costFormula.balanced(m, asShipped)
		local balanced = costFormula.balanced(m, config.vehicleCosts)
		local shippedCost = shipped.runningCosts + shipped.price / m.lifespanYears
		local balancedCost = balanced.runningCosts + balanced.price / m.lifespanYears
		local label = ("%s (%d, %d km/h)"):format(family, m.yearFrom, math.floor(m.topSpeed * 3.6 + 0.5))
		for i = 0, math.floor(m.lifespanYears * 2) do
			local year = m.yearFrom + i / 2
			local multiplier = delivery.multiplier(legSeconds, LINE_METRES, "ROAD", referenceAt(year), 1800, spec.group, d, base)
			emit(spec.chart, "base game::" .. label, year, income / shippedCost)
			emit(spec.chart, "mod controlled::" .. label, year, income * multiplier / balancedCost)
		end
	end
end

-- Speeds stay in km/h end to end, the band mean doesn't care about units.
local function reference(path)
	local all = readModels(path)
	local e = config.expectation
	local cfg = {
		rampYears = e.rampYears,
		rampScale = e.rampScale,
		percentile = e.percentile,
		band = e.band,
		floorSpeed = e.floorKmh.ROAD,
		floorWeight = e.floorWeight,
		historyStepYears = e.historyStepYears,
	}
	local cargos = {
		{ name = "books", classes = { "UNIVERSAL", "GOODS" } },
		{ name = "passengers", classes = { "PASSENGERS" } },
	}
	for _, c in ipairs(cargos) do
		local models = {}
		for _, m in ipairs(all) do
			if m.carrier == "ROAD" and m.lifespanYears > 0 and m.topSpeed > 0 and canCarry(m, c.classes) then
				models[#models + 1] = m
			end
		end
		for i = 0, 680 do
			local year = 1880 + i * 0.25
			emit("reference", c.name .. ": expected", year, rs.rising(models, year, cfg))
			local fastest = fastestOnSale(models, year)
			if fastest then
				emit("reference", c.name .. ": fastest on sale", year, fastest)
			end
		end
	end
end

fare()
town()
inflation()
weight()
ramp()
if arg[1] then
	reference(arg[1])
end
if arg[1] and arg[2] then
	costs(arg[1], arg[2])
	modernise(arg[1], arg[2], {
		chart = "modernise", prefer = "GOODS", group = config.delivery.cargo,
		carries = function(classes) return classes.GOODS or classes.UNIVERSAL end,
	})
	modernise(arg[1], arg[2], {
		chart = "moderniseBus", group = config.delivery.passengers,
		carries = function(classes) return classes.PASSENGERS end,
	})
end
