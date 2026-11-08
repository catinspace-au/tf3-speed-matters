-- Prints mod.json's "params" list as JSON, built from options.lua with defaults from config.lua.
-- Run from the repo root: luajit tools/params_json.lua
package.path = "mod/content/?.lua;" .. package.path
local settings = require("speed_matters.settings")
local options = require("speed_matters.options")
local config = require("speed_matters.config")

local function encode(v)
	local t = type(v)
	if t == "string" then
		return '"' .. v:gsub('[%c"\\]', function(c)
			return ({ ['"'] = '\\"', ["\\"] = "\\\\", ["\n"] = "\\n" })[c] or ("\\u%04x"):format(c:byte())
		end) .. '"'
	elseif t == "number" or t == "boolean" then
		return tostring(v)
	elseif #v > 0 then
		local items = {}
		for _, item in ipairs(v) do
			items[#items + 1] = encode(item)
		end
		return "[" .. table.concat(items, ",") .. "]"
	end
	local keys, items = {}, {}
	for k in pairs(v) do
		keys[#keys + 1] = k
	end
	table.sort(keys)
	for _, k in ipairs(keys) do
		items[#items + 1] = encode(k) .. ":" .. encode(v[k])
	end
	return "{" .. table.concat(items, ",") .. "}"
end

local params = {}
for _, option in ipairs(options) do
	local default = assert(settings.defaultIndex(option, config), "no choice matches config for " .. settings.key(option))
	local labels = {}
	for _, choice in ipairs(settings.choices(option, config)) do
		labels[#labels + 1] = choice.label
	end
	params[#params + 1] = {
		key = settings.key(option),
		name = option.name,
		tooltip = option.tooltip or "",
		uiType = option.scale and "Slider" or "ComboBox",
		values = labels,
		defaultIndex = default - 1,
		group = option.group,
		yearFrom = 0,
		yearTo = 0,
	}
end
io.write(encode(params), "\n")
