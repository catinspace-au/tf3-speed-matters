-- Lays the player's mod option choices over config.lua. A missing or unknown choice keeps the config default.
local settings = {}

local function getPath(t, path)
	for part in path:gmatch("[^%.]+") do
		if type(t) ~= "table" then
			return nil
		end
		t = t[part]
	end
	return t
end

local function setPath(t, path, value)
	local parts = {}
	for part in path:gmatch("[^%.]+") do
		parts[#parts + 1] = part
	end
	for i = 1, #parts - 1 do
		t = t[parts[i]]
	end
	t[parts[#parts]] = value
end

local function copy(t)
	if type(t) ~= "table" then
		return t
	end
	local out = {}
	for k, v in pairs(t) do
		out[k] = copy(v)
	end
	return out
end

local function same(a, b)
	if type(a) == "number" and type(b) == "number" then
		return math.abs(a - b) <= 1e-9 * math.max(1, math.abs(a))
	end
	return a == b
end

function settings.key(option)
	return option.key or option.path
end

-- Each choice as { label, sets = { [path] = value } }.
function settings.choices(option, config)
	local out = {}
	if option.scale and option.paths then
		for _, s in ipairs(option.scale) do
			local sets = {}
			for _, path in ipairs(option.paths) do
				sets[path] = getPath(config, path) * s
			end
			out[#out + 1] = { label = ("%gx"):format(s), sets = sets }
		end
		return out
	end
	if option.scale then
		local default = getPath(config, option.path)
		for _, s in ipairs(option.scale) do
			local value = default * s
			out[#out + 1] = { label = ("%g"):format(value), sets = { [option.path] = value } }
		end
		return out
	end
	for _, c in ipairs(option.choices) do
		local sets = type(c[2]) == "table" and c[2] or { [option.path] = c[2] }
		out[#out + 1] = { label = c[1], sets = sets }
	end
	return out
end

-- The choice that matches config.lua, so the mod options open on the config defaults.
function settings.defaultIndex(option, config)
	for i, choice in ipairs(settings.choices(option, config)) do
		local matches = true
		for path, value in pairs(choice.sets) do
			if not same(getPath(config, path), value) then
				matches = false
			end
		end
		if matches then
			return i
		end
	end
	return nil
end

-- `chosen` is this mod's entry in allModParams, { [key] = index }, counting from `firstIndex`.
function settings.apply(config, options, chosen, firstIndex)
	local result = copy(config)
	for _, option in ipairs(options) do
		local index = chosen and chosen[settings.key(option)]
		if type(index) == "number" then
			local choice = settings.choices(option, config)[index - firstIndex + 1]
			if choice then
				for path, value in pairs(choice.sets) do
					setPath(result, path, value)
				end
			end
		end
	end
	return result
end

return settings
