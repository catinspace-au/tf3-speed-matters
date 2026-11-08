-- The game bar readout: speed bonus less late penalty across the whole company, last 12 months.
local cards = ug_require "catinspace_speed_matters_1::/speed_matters/gui/fare_cards.lua"
local builtin = ug_require "::/gui/main/builtin.lua"
local engine_react_util = ug_require "::/gui/main/engine_react_util.tl"
local game_bar_widgets = ug_require "::/gui/game_bar/game_bar_widgets.tl"
local lang_util = ug_require "::/scripts/lang_util.tl"
local react = ug_require "::/gui/main/react.lua"

local function readWorld()
	local ok, world = pcall(api.engine.util.getWorld)
	if not ok then
		return nil
	end
	return cards.readYear(world)
end

local SpeedMattersGameBarPlugin = cards.registerPlugin(game_bar_widgets.GameBarInfoDisplayExtension, "SpeedMattersGameBarPlugin", function()
	local isMapEditorRef = react.useRefLazy(function()
		return api.gui.game.isMapEditor()
	end)
	local year = engine_react_util.useStepStateTimer(readWorld)

	local y = year:old()
	if isMapEditorRef:get() or y == nil then
		return nil
	end

	local net = y.bonus - y.penalty
	return builtin.BoxLayout{
		orientation = builtin.type.Orientation.Horizontal,
		children = {
			builtin.Component{
				meta = {
					tooltip = lang_util.format(_("Last 12 months: speed bonus {bonus}, late penalty {penalty}"), {
						bonus = api.util.formatMoney(y.bonus),
						penalty = api.util.formatMoney(y.penalty),
					}),
				},
				layout = builtin.BoxLayout{
					orientation = builtin.type.Orientation.Horizontal,
					children = {
						builtin.TextView{
							meta = { class = "font-scale-headline" },
							text = _("Speed"),
						},
						builtin.TextView{
							meta = { class = "font-scale-headline, " .. (net >= 0 and "positive" or "negative") },
							text = api.util.formatMoney(net),
						},
					},
				},
			},
		},
	}
end)

-- A plain Lua script hands its table to the game through data(), like every shipped .script.lua.
function data()
	return { SpeedMattersGameBarPlugin = SpeedMattersGameBarPlugin }
end
