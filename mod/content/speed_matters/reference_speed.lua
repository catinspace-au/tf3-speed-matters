-- The expected norm this year, from the models on sale. The maths is in docs/architecture.md.
-- The caller picks the models that can carry the cargo. Everything else comes from config.
local referenceSpeed = {}

-- 0 to 1 with no corners, so a model eases in rather than switching on.
function referenceSpeed.smoothstep(t)
	if t <= 0 then
		return 0
	elseif t >= 1 then
		return 1
	end
	return t * t * (3 - 2 * t)
end

-- Years a model launched in `yearFrom` takes to become the norm, a logistic in launch year per carrier.
-- An unknown carrier ramps like ROAD.
function referenceSpeed.rampYears(carrier, yearFrom, cfg)
	local p = cfg.rampYears[carrier] or cfg.rampYears.ROAD
	local years = p.early + (p.late - p.early) / (1 + math.exp(-(yearFrom - p.mid) / p.width))
	return (cfg.rampScale or 1) * years
end

-- How much one model counts this year. Eases in from launch, and eases out after production ends,
-- because fleets don't vanish the day the factory stops.
function referenceSpeed.weight(model, year, rampYears)
	local easeIn = referenceSpeed.smoothstep((year - model.yearFrom) / rampYears)
	if model.yearTo == nil or model.yearTo == 0 or year <= model.yearTo then
		return easeIn
	end
	return easeIn * (1 - referenceSpeed.smoothstep((year - model.yearTo) / rampYears))
end

-- Mean speed across the `from` to `to` share of the market, slowest first. A plain percentile jumps
-- whenever a weight crosses zero, this only slides.
function referenceSpeed.bandMean(samples, from, to)
	table.sort(samples, function(a, b) return a.value < b.value end)
	local total = 0
	for _, s in ipairs(samples) do
		total = total + s.weight
	end
	if total <= 0 or to <= from then
		return nil
	end
	local sum, position = 0, 0
	for _, s in ipairs(samples) do
		local share = s.weight / total
		local overlap = math.min(position + share, to) - math.max(position, from)
		if overlap > 0 then
			sum = sum + s.value * overlap
		end
		position = position + share
	end
	return sum / (to - from)
end

-- `models` carry carrier, topSpeed, yearFrom, yearTo.
-- `cfg` carries rampYears, rampScale, percentile, band, floorSpeed, floorWeight.
function referenceSpeed.at(models, year, cfg)
	-- The floor always counts as one model, so a thin market leans on it and an empty one sits on it.
	local samples = { { value = cfg.floorSpeed, weight = cfg.floorWeight } }
	for _, m in ipairs(models) do
		local w = referenceSpeed.weight(m, year, referenceSpeed.rampYears(m.carrier, m.yearFrom, cfg))
		if w > 0 and m.topSpeed > 0 then
			samples[#samples + 1] = { value = m.topSpeed, weight = w }
		end
	end
	local from = math.max(0, cfg.percentile - cfg.band)
	local to = math.min(1, cfg.percentile + cfg.band)
	return referenceSpeed.bandMean(samples, from, to) or cfg.floorSpeed
end

-- The highest `at` has been up to `year`, sampled every `cfg.historyStepYears`. A slow new model
-- or a fast one going out of production never lowers what customers expect.
function referenceSpeed.rising(models, year, cfg)
	local best = referenceSpeed.at(models, year, cfg)
	local start = year
	for _, m in ipairs(models) do
		-- yearFrom 0 means always on sale, which would walk history from year 0.
		if m.yearFrom > 0 then
			start = math.min(start, m.yearFrom)
		end
	end
	for y = start, year, cfg.historyStepYears do
		best = math.max(best, referenceSpeed.at(models, y, cfg))
	end
	return best
end

return referenceSpeed
