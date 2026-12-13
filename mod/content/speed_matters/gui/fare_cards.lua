-- Recipes shared by the vehicle, line and game bar cards. They read only the logbooks fare.script writes.
local builtin = ug_require "::/gui/main/builtin.lua"
local color_util = ug_require "::/gui/main/color_util.tl"
local content_card = ug_require "::/gui/main/content_card.tl"
local engine_react_util = ug_require "::/gui/main/engine_react_util.tl"
local entity_window_util = ug_require "::/gui/entity_window/entity_window_util.tl"
local gui_react_util = ug_require "::/gui/main/gui_react_util.tl"
local mathutil = ug_require "::/scripts/mathutil.lua"
local react = ug_require "::/gui/main/react.lua"

local cards = {}

-- Must match fare.script.lua. Renaming one orphans what saves already hold.
cards.BONUS_LOG = "catinspace_speed_matters_bonus"
cards.PENALTY_LOG = "catinspace_speed_matters_penalty"

-- The base line window's chart span (line_eow.script.tl:19-20).
local YEARS_SHOWN, MIN_YEARS_SHOWN = 16, 11

local defaultColors = api.gui.genericRep.findAndGet("::/gui/main/default_colors.gres").data

-- A missing extension point falls back to a plain recipe, which is what RegisterPluginRecipe makes anyway.
function cards.registerPlugin(point, name, fn)
	if point then
		return react.RegisterPluginRecipe(point, name, fn)
	end
	log.warning("[SpeedMatters] extension point missing for " .. name)
	return react.RegisterRecipe(name, fn)
end

-- Bonus and penalty over the last 12 months, or nil when the logbook can't be read.
function cards.readYear(entity)
	local ok, bonus, penalty = pcall(function()
		if not api.engine.entityExists(entity) then
			return nil
		end
		local logbook = api.engine.util.logbook
		return logbook.getLogValuePerYear(entity, cards.BONUS_LOG), logbook.getLogValuePerYear(entity, cards.PENALTY_LOG)
	end)
	-- The logbook reads 0 before its first flush, so 0 and 0 counts as nothing recorded.
	if not ok or type(bonus) ~= "number" or type(penalty) ~= "number" or (bonus == 0 and penalty == 0) then
		return nil
	end
	return { bonus = bonus, penalty = penalty }
end

-- The base diagram widget calls getChartDiff unguarded, so the same call is tried here first.
local function chartReadable(entity)
	return (pcall(function()
		local config = api.type.ChartConfig.new()
		config.count = YEARS_SHOWN
		config.minCount = MIN_YEARS_SHOWN
		api.engine.util.logbook.getChartDiff(entity, { cards.BONUS_LOG, cards.PENALTY_LOG }, config)
	end))
end

local function noData()
	return builtin.TextView{
		meta = { class = "font-scale-body" },
		text = _("No delivery times recorded yet."),
	}
end

local function moneyRow(label, amount, class)
	return builtin.BoxLayout{
		orientation = builtin.type.Orientation.Horizontal,
		children = {
			builtin.TextView{
				meta = { class = "font-scale-body" },
				text = label,
			},
			gui_react_util.makeHorizontalSpacer(),
			builtin.TextView{
				meta = { class = "font-scale-body" .. (class and (", " .. class) or "") },
				text = api.util.formatMoney(amount),
			},
		},
	}
end

cards.FareSummary = react.RegisterRecipe("SpeedMattersFareSummary", function(entityId)
	local year = engine_react_util.useStepStateTimer(function()
		return cards.readYear(entityId)
	end)
	local y = year:old()
	if y == nil then
		return noData()
	end
	return builtin.BoxLayout{
		orientation = builtin.type.Orientation.Vertical,
		children = {
			moneyRow(_("Speed bonus, last year"), y.bonus, y.bonus > 0 and "positive" or nil),
			moneyRow(_("Late penalty, last year"), y.penalty > 0 and -y.penalty or 0, y.penalty > 0 and "negative" or nil),
		},
	}
end)

-- Copied from the base LineTransportedGraph (line_eow.script.tl:356-405), focus handling included.
local FareChartView = react.RegisterRecipe("SpeedMattersFareChartView", function(params)
	local isSelectedState = react.useState(false)
	local chartRef = react.useNodeRef()

	if isSelectedState:old() then
		react.useInputAction("IA_MENU_BACK", react.iaHandler(function()
			isSelectedState:set(false)
		end))
	else
		react.useInputAction("IA_SELECT", react.iaHandler(function()
			isSelectedState:set(true)
			chartRef:get():focus()
		end))
	end

	return builtin.BoxLayout{
		child = builtin.Component{
			meta = {
				class = isSelectedState:old() and "inspect" or "",
				forceFocusable = true,
				disableFocusableRecursive = not isSelectedState:old(),
			},
			layout = builtin.BoxLayout{
				orientation = builtin.type.Orientation.Vertical,
				children = {
					entity_window_util.EntityDiagramWidget(react.ref(chartRef), {
						meta = {
							onFocusChange = function(focus)
								if not focus then
									isSelectedState:set(false)
								end
							end,
						},
						entityId = params.entityId,
						logNames = { cards.BONUS_LOG, cards.PENALTY_LOG },
						labels = { _("Speed bonus"), _("Late penalty") },
						colors = { color_util.toVec4(defaultColors.Positive), color_util.toVec4(defaultColors.Negative) },
						styleClass = params.styleClass,
						chartType = "logbookDiff",
						yAxisLabelFormatter = function(value)
							return api.util.formatMoney(mathutil.round(value))
						end,
						showTimeScaleSlider = false,
						showLegend = true,
						legendOrientation = builtin.type.Orientation.Horizontal,
						initialNumYearsToDisplay = YEARS_SHOWN,
						minNumYearsToDisplay = MIN_YEARS_SHOWN,
						yStepScale = 1.5,
					}),
				},
			},
		},
	}
end)

cards.FareChart = react.RegisterRecipe("SpeedMattersFareChart", function(params)
	local readable = engine_react_util.useStepStateTimer(function()
		return chartReadable(params.entityId)
	end, 5)
	if not readable:old() then
		return noData()
	end
	return FareChartView(params)
end)

-- The card body for an entity window plugin. `params` is the host's plugin params.
function cards.makeCard(params, key, styleClass)
	return builtin.BoxLayout{
		child = content_card.ContentCard{
			meta = { localKey = key },
			title = _("Delivery Speed"),
			initialCalloutTextPermanent = "",
			recipeAndParamPermanent = content_card.makeRecipeAndParam(cards.FareSummary, params.entityId),
			initialCalloutTextCollapsible = "",
			recipeAndParamCollapsible = content_card.makeRecipeAndParam(cards.FareChart, {
				entityId = params.entityId,
				styleClass = styleClass,
			}),
			setCollapsibleExpanded = function(v)
				params.setCollapsibleExpanded(key, v)
			end,
			collapsibleExpanded = params.getCollapsibleExpanded(key),
			gameCtx = params.gameCtx,
			showOnRightSide = params.showCalloutOnRightSide,
		},
	}
end

return cards
