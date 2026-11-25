-- Speed Matters defaults. The dials worth tuning are also mod options, grouped the same way. Times are game seconds.
return {
	delivery = {
		enabled = true,
		-- The multiplier is raised to this power: 0 is the base game, 1 as designed, above 1 sharper.
		strength = 1,
		-- Crow-flies distance over route length, on top of the base game's average-speed curve.
		-- Starting guess, to be tuned in play.
		realism = 0.75,
		-- Each carrier's realism over the road and rail figure: planes fly near straight, ships go round coasts.
		-- Starting guesses, to be tuned in play.
		carrierRealism = { AIR = 1.25, WATER = 0.8 },
		-- Accepted time for intermediate stops, in game seconds: about perStopSeconds each, topping out at
		-- perStopSeconds * saturationStops. Road and tram sit near the measured median bus dwell, 14.4 s.
		-- Rail, water and air are starting guesses. Air allows for a hub on the way.
		stops = {
			perStopSeconds = { ROAD = 15, TRAM = 15, RAIL = 45, WATER = 90, AIR = 600 },
			saturationStops = { ROAD = 6, TRAM = 8, RAIL = 5, WATER = 2, AIR = 2 },
		},
		cargo = {
			-- For a modded cargo that declares no timeToDeliverInSeconds.
			defaultToleranceSeconds = 1800,
			-- Cargo elapsed already counts from loading, so no extra stops.
			endStops = 0,
			-- Accepted time for each change of carrier on the way, such as train to truck: unloading, and the wait for
			-- the next vehicle. A change between vehicles of one carrier gets none. Starting guess, game seconds.
			handlingSeconds = 120,
			-- Expected time never runs past the cargo's shelf life (timeToDeliverInSeconds) times this, so a slow carrier
			-- loses perishables over a long haul. 0 turns the cap off.
			shelfLifeCap = 1,
			-- Pay by shelf life: a cargo lasting pivotSeconds gets the base pay, shorter-lived more. Power 0.43 pays meat
			-- (900 s) twice iron ore (4500 s). tools/pay_levels.lua prints the levels.
			-- With followDifficulty the floor comes from the base game's vehicle purchase cost setting, 50% to 150%:
			-- Easy and Normal never pay below base, Hard cuts bulk to 0.85, Very Hard pays the full spread.
			-- `floor` is the fallback when the setting can't be read.
			payLevel = {
				enabled = true, pivotSeconds = 2250, power = 0.43, floor = 1, cap = 1.5,
				followDifficulty = true, floorByDifficulty = { 1, 1, 1, 0.85, 0.5 },
			},
			-- Income per metre, to back the paid distance out of the fare. The base game's constantFn gives
			-- 4 + (3.2 - 4) * 0.25 for every base cargo (economy/cargotype.script.lua).
			incomePerMetre = 3.8,
			cap = 1.5,
			floor = 0.25,
			widthAtReference = 0.5,
			referenceToleranceSeconds = 1800,
			tolerancePower = 1,
		},
		passengers = {
			-- Passengers declare no timeToDeliverInSeconds (cargos/passengers.zip), so it's set here.
			toleranceSeconds = 1800,
			-- passengersFn, 62.5 * 0.001 * 35 * 1.5 * 1.1 (economy/cargotype.script.lua). The game also multiplies by
			-- 0.5 + the vehicle's priceFactor.
			incomePerMetre = 3.609375,
			-- Stops' worth of allowance on top of the stops passed, for pulling away and braking at the ends of a ride.
			endStops = 1,
			cap = 2.0,
			floor = 0.3,
			widthAtReference = 0.5,
			referenceToleranceSeconds = 1800,
			tolerancePower = 1,
		},
	},

	-- Each delivery's score toward its town's Delivery rating, in place of the game's on-time-or-late flag.
	town = {
		enabled = true,
		cap = 1.2,
		floor = 0,
		widthAtReference = 0.25,
		referenceToleranceSeconds = 1800,
		tolerancePower = 0.5,
		windowYears = 0.5,
		minimumDeliveries = 10,
	},

	expectation = {
		-- Years a new model takes to become the norm, a logistic in its launch year fitted to reference/docs/fleet-turnover.md.
		rampYears = {
			ROAD = { early = 20, late = 16, mid = 1930, width = 10 },
			TRAM = { early = 20, late = 30, mid = 1930, width = 10 },
			RAIL = { early = 30, late = 28, mid = 1915, width = 10 },
			WATER = { early = 40, late = 25, mid = 1915, width = 20 },
			AIR = { early = 5, late = 25, mid = 1963, width = 8 },
		},
		-- Multiplies every carrier's ramp.
		rampScale = 1,
		percentile = 0.75,
		band = 0.15,
		floorWeight = 1,
		historyStepYears = 0.25,
		-- Just below the slowest base vehicle on each carrier (16, 20, 50, 20 and 135 km/h), so the earliest one is on
		-- time and a thin early market doesn't make every service early.
		floorKmh = {
			ROAD = 14,
			TRAM = 18,
			RAIL = 45,
			WATER = 18,
			AIR = 120,
		},
	},

	inflation = {
		-- 0 leaves the base game alone, 1 cancels it in full. Applied as multipliers, so other mods keep their share.
		flattenInfrastructureIndex = 1,
		removeRankCut = 1,
		erosion = {
			enabled = true,
			-- "flat", "historic" or "random".
			mode = "historic",
			-- The flat rate, and the mean the random mode wanders around.
			ratePerYear = 0.02,
			intervalDays = 30,
			random = { amplitude = 0.015, wavelengthYears = 8, seed = 1 },
			-- Minneapolis Fed US CPI, annual average, 2025 = 967.5. reference/data in Fleet Manager has the source.
			historic = {
				cpi = { { 1850, 25.0 }, { 1900, 25.0 }, { 1950, 72.3 }, { 2000, 517.5 }, { 2025, 967.5 } },
			},
		},
		-- New loan offers charge inflation at the offer plus a real rate a year, fixed for the loan's life, on the
		-- balance still owed. Bigger loans draw from a higher { low, high } band, half the base game's labels. Debt then
		-- erodes with inflation like cash. Needs erosion on, since the rate follows its curve.
		loans = {
			enabled = true,
			scale = 1,
			realRate = {
				Small = { 0.015, 0.025 },
				Medium = { 0.025, 0.04 },
				Large = { 0.04, 0.05 },
				ExtraLarge = { 0.05, 0.06 },
			},
		},
	},

	-- The speed bonus and late penalty written to vehicle, line and world logbooks for the in-game cards, every
	-- flushDays of game time.
	display = { enabled = true, flushDays = 7 },

	-- How much the game scripts log: every one of the first logFirst, then one in every logEvery.
	-- cashNoticeAfter counts failed monthly bookings, so 3 is a quarter of a year.
	diagnostics = { logFirst = 20, logEvery = 200, cashNoticeAfter = 3 },

	-- The base game's income difficulty factors by setting index (base/difficulty_util.tl:38).
	difficultyIncomeScale = { 0.5, 0.75, 1.0, 1.25, 1.5 },

	modOptions = {
		-- The index the game passes for an option's first choice. Measured: JSON defaultIndex + 1.
		firstIndex = 1,
	},

	vehicleCosts = {
		enabled = true,
		-- 0 flattens every authored price and running scale to the formula, 1 keeps them as shipped.
		authoredScaleWeight = 0.3,
		universalPremium = 0.15,
		eraRate = 0,
		eraBaseYear = 1900,
		-- [model file name] = { price = multiplier, runningCosts = multiplier }
		exceptions = {},
		-- The base game's own cost formula, base/model_metadata_util.lua:449-551.
		base = {
			c = 675.25,
			capacityDivisor = 4,
			priceYears = 6,
			railShare = 0.5,
			tractionFactor = 12.5,
			waterFactor = 0.65,
			road = { power = 0.78, offset = 4 },
			rail = { power = 0.86, offset = 10 },
			air = { a = -0.0000203, b = 0.17, c = 28.36, maxKmh = 4000 },
		},
	},
}
