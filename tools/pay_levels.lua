-- Prints each base cargo's pay level at several pivot shelf lives, from the mod's own fare.payLevel and config, and the
-- mean level over the base cargo set. Run from the repo root: luajit tools/pay_levels.lua [power]
package.path = "mod/content/?.lua;" .. package.path
local fare = require("speed_matters.fare")
local config = require("speed_matters.config")

-- Shelf lives from reference/tf3/payment.md "Per-cargo parameters".
local CARGOS = {
	{ 900, "meat" },
	{ 1125, "vegetables, fish, beverages", 3 },
	{ 1286, "grain" },
	{ 1500, "wool, clothes, plastic, tires, fabric, fertilizer", 6 },
	{ 1800, "books, paper, furniture, tinned food, chemicals, rubber", 6 },
	{ 2250, "cement, glass, fuel, machines, tools, vehicles, dyes, sawdust", 8 },
	{ 3000, "bricks, clay, coal, logs, planks, crude oil, sheet metal", 7 },
	{ 4500, "iron ore, sand, steel, stone", 4 },
}
local PIVOTS = { 1500, 1800, 2250, 3000 }

local cfg = {}
for k, v in pairs(config.delivery.cargo.payLevel) do
	cfg[k] = v
end
cfg.power = tonumber(arg[1]) or cfg.power

io.write(("power %.2f, floor %.2f, cap %.2f\n\nshelf s"):format(cfg.power, cfg.floor, cfg.cap))
for _, p in ipairs(PIVOTS) do
	io.write(("\tpivot %d"):format(p))
end
io.write("\tcargo\n")
local sums, count = {}, 0
for _, c in ipairs(CARGOS) do
	local n = c[3] or 1
	count = count + n
	io.write(c[1])
	for i, p in ipairs(PIVOTS) do
		cfg.pivotSeconds = p
		local l = fare.payLevel(c[1], cfg)
		sums[i] = (sums[i] or 0) + n * l
		io.write(("\t%.2f"):format(l))
	end
	io.write("\t", c[2], "\n")
end
io.write("mean")
for i in ipairs(PIVOTS) do
	io.write(("\t%.2f"):format(sums[i] / count))
end
io.write(("\tover all %d base cargos\n"):format(count))
