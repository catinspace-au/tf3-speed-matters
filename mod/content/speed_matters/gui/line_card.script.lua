-- The Delivery Speed card in the line window. line_card.res.lua places it and limits it to the player's lines.
local cards = ug_require "catinspace_speed_matters_1::/speed_matters/gui/fare_cards.lua"
local line_eow = ug_require "::/gui/entity_window/line/line_eow.script.tl"

local SpeedMattersLinePlugin = cards.registerPlugin(line_eow.LineEowExtensionPoint, "SpeedMattersLinePlugin", function(params)
	return cards.makeCard(params, "speedMattersLineFares", "town-window-chart-size")
end)

-- A plain Lua script hands its table to the game through data(), like every shipped .script.lua.
function data()
	return { SpeedMattersLinePlugin = SpeedMattersLinePlugin }
end
