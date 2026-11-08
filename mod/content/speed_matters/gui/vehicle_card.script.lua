-- The Delivery Speed card in the vehicle window. vehicle_card.res.lua places it and limits it to player vehicles.
local cards = ug_require "catinspace_speed_matters_1::/speed_matters/gui/fare_cards.lua"
local vehicle_eow = ug_require "::/gui/entity_window/vehicle/vehicle_eow.script.tl"

local SpeedMattersVehiclePlugin = cards.registerPlugin(vehicle_eow.VehicleEowExtensionPoint, "SpeedMattersVehiclePlugin", function(params)
	return cards.makeCard(params, "speedMattersVehicleFares", "vehicle-window-chart-size")
end)

-- A plain Lua script hands its table to the game through data(), like every shipped .script.lua.
function data()
	return { SpeedMattersVehiclePlugin = SpeedMattersVehiclePlugin }
end
