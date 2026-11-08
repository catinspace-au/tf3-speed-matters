-- Game script descriptor for the fare adapter, laid out like the shipped arrival_tracker.gs.lua.
function data()
	return {
		updateScript = {
			fileName = "fare.script@update",
		},
		handleEventScript = {
			fileName = "fare.script@handleEvent",
		},
	}
end
