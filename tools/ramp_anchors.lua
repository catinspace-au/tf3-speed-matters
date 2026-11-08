-- Researched ramp years by launch year, from reference/docs/fleet-turnover.md. config.lua's rampYears is fitted to these.
-- `false` is an era with no data.
return {
	years = { 1850, 1900, 1930, 1960, 1990, 2020, 2050 },
	ROAD = { 20, 20, 18, 16, 16, 16, 16 },
	TRAM = { 20, 20, 25, 30, 30, 30, 30 },
	RAIL = { 30, 30, 28, 22, 28, 28, 28 },
	WATER = { 40, 35, 30, 18, 25, 25, 25 },
	AIR = { false, false, 5, 12, 25, 25, 25 },
}
