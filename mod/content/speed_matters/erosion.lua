-- What inflation takes from idle cash. The maths is in docs/architecture.md, every coefficient comes in from config.
local erosion = {}

-- Monotone cubic (Fritsch-Carlson) tangents, so the curve never overshoots between knots.
local function tangents(xs, ys)
	local n = #xs
	local d, m = {}, {}
	for k = 1, n - 1 do
		d[k] = (ys[k + 1] - ys[k]) / (xs[k + 1] - xs[k])
	end
	m[1], m[n] = d[1], d[n - 1]
	for k = 2, n - 1 do
		m[k] = (d[k - 1] * d[k] <= 0) and 0 or (d[k - 1] + d[k]) / 2
	end
	for k = 1, n - 1 do
		if d[k] == 0 then
			m[k], m[k + 1] = 0, 0
		else
			local a, b = m[k] / d[k], m[k + 1] / d[k]
			local s = a * a + b * b
			if s > 9 then
				local t = 3 / math.sqrt(s)
				m[k], m[k + 1] = t * a * d[k], t * b * d[k]
			end
		end
	end
	return m
end

-- Inflation rate a year from a CPI series of { year, index } pairs: the slope of ln(CPI) on a monotone cubic.
function erosion.historicRate(year, cpi)
	if type(cpi) ~= "table" or #cpi < 2 then
		return 0
	end
	local xs, ys = {}, {}
	for i, p in ipairs(cpi) do
		xs[i], ys[i] = p[1], math.log(p[2])
	end
	local m = tangents(xs, ys)
	if year <= xs[1] then
		return m[1]
	elseif year >= xs[#xs] then
		return m[#xs]
	end
	local k = 1
	while year > xs[k + 1] do
		k = k + 1
	end
	local h = xs[k + 1] - xs[k]
	local t = (year - xs[k]) / h
	local dh00, dh10 = 6 * t * t - 6 * t, 3 * t * t - 4 * t + 1
	local dh01, dh11 = -6 * t * t + 6 * t, 3 * t * t - 2 * t
	return (dh00 * ys[k] + dh01 * ys[k + 1]) / h + dh10 * m[k] + dh11 * m[k + 1]
end

-- Seeded value in [-1, 1] for whole number k. Same seed, same sequence, so a save reloads the same history.
local function hash(k, seed)
	local x = math.sin(k * 12.9898 + seed * 78.233) * 43758.5453
	return 2 * (x - math.floor(x)) - 1
end

-- A smooth wander: seeded values every wavelength, eased between with the cosine, so no corners and no jumps.
function erosion.wander(year, seed, wavelengthYears)
	local u = year / wavelengthYears
	local k = math.floor(u)
	local t = (1 - math.cos(math.pi * (u - k))) / 2
	return hash(k, seed) * (1 - t) + hash(k + 1, seed) * t
end

-- Yearly rate for the configured mode.
function erosion.rate(year, cfg)
	if cfg.mode == "historic" then
		return erosion.historicRate(year, cfg.historic.cpi)
	elseif cfg.mode == "random" then
		local r = cfg.random
		return cfg.ratePerYear + r.amplitude * erosion.wander(year, r.seed, r.wavelengthYears)
	end
	return cfg.ratePerYear
end

-- What inflation acts on. Debt only erodes while loans pay an inflation-linked rate, or borrowing would pay.
function erosion.position(balance, debt, loansFollowInflation)
	if loansFollowInflation then
		-- An overdraft carries no interest in the base game, so only loan debt earns the credit.
		return math.max(0, balance) - (debt or 0)
	end
	return math.max(0, balance)
end

-- What a stretch of `intervalYears` ending in `year` takes from a position. Negative for net debt, a credit.
function erosion.charge(position, year, intervalYears, cfg)
	local rate = erosion.rate(year - intervalYears / 2, cfg)
	return position * (1 - math.exp(-rate * intervalYears))
end

return erosion
