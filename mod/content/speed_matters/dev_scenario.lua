-- Dev scenario probe. dev_autoload.lua hands over when a `catinspace_scenario__<name>` marker exists: this starts a
-- new game from the main menu, then runs the build steps in order, each waiting for its build callback, logs every
-- result and quits.
local TAG = "[SpeedMatters] scenario: "
local TIMEOUT_FRAMES = 60 * 60 * 8
local STEP_GAP_FRAMES = 60

local scenario = {}

local function say(s)
	pcall(function() log.message(TAG .. s) end)
end

local function node(entity)
	local n = api.engine.getComponent(entity, api.type.ComponentType.BASE_NODE)
	return n and n.position
end

local function height(x, y)
	return api.engine.terrain.getHeightAt(api.type.Vec2f.new(x, y))
end

local function send(proposal, done, ignoreErrors)
	api.cmd.sendCommand(api.cmd.makeWorldBuildProposalCmd(proposal, nil, ignoreErrors == true, false), function(res, success, entities)
		local ok, err = pcall(done, res, success, entities)
		if not ok then
			say("callback failed: " .. tostring(err))
		end
	end)
end

-- One straight track between two points, either of which may be an existing node entity, laid out like the shipped
-- track builder (mission.zip mission/tasks/auto_builder/track_builder.tl:7-74).
local function track(from, to, done)
	local proposal = api.type.SimpleProposal.new()
	local adds = {}
	local function endPoint(p, id)
		if type(p) == "number" then
			return p, node(p)
		end
		local n = api.type.NodeAndEntity.new()
		n.entity = id
		n.comp.position = api.type.Vec3f.new(p[1], p[2], height(p[1], p[2]))
		adds[#adds + 1] = n
		return id, n.comp.position
	end
	local e0, p0 = endPoint(from, -3)
	local e1, p1 = endPoint(to, -4)
	local edge = api.type.SegmentAndEntity.new()
	edge.entity = -1
	edge.comp.node0 = e0
	edge.comp.node1 = e1
	local t = api.type.Vec3f.new(p1.x - p0.x, p1.y - p0.y, p1.z - p0.z)
	edge.comp.tangent0 = t
	edge.comp.tangent1 = t
	edge.comp.type = api.type["enum"].BaseEdgeType.NORMAL
	edge.comp.typeIndex = 1
	edge.comp.position0 = p0
	edge.comp.position1 = p1
	edge.type = 1
	local templateName = "::/infrastructure/track/simple/simple_catenary.street_template"
	local template = api.res.streetTemplateRep.get(api.res.streetTemplateRep.find(templateName))
	edge.comp.laneConfigs = template.laneConfigs
	edge.comp.roadTemplate = templateName
	edge.comp.roadStyle = template.streetStyle
	edge.comp.roadType = api.type["enum"].RoadType.TRACK
	proposal.streetProposal.nodesToAdd = adds
	proposal.streetProposal.edgesToAdd = { edge }
	send(proposal, function(res, success)
		if not success then
			pcall(function()
				local es = res.resultProposalData.errorState
				local msgs = {}
				for _, m in ipairs(es.messages or {}) do msgs[#msgs + 1] = tostring(m) end
				say(("  track error critical=%s [%s]"):format(tostring(es.critical), table.concat(msgs, "; ")))
			end)
		end
		done(success)
	end, true)
	return ("%.0f,%.0f -> %.0f,%.0f"):format(p0.x, p0.y, p1.x, p1.y)
end

-- A construction at (x, y), the form of the shipped mission helper
-- (mission.zip mission/mission_framework/mission_framework_util_entity.tl:98-120). Calls done(entity) with the new
-- construction entity, or nil.
local function construction(fileName, x, y, done, extra, autoFill, strict)
	local proposal = api.type.SimpleProposal.new()
	local c = api.type.SimpleProposal.ConstructionEntity.new()
	c.fileName = fileName
	-- A depot builds unowned, as the shipped mission helper does. A station is owned by the player.
	c.playerEntity = strict and api.engine.util.getPlayer() or -1
	c.name = fileName:match("([^/]+)%.con$")
	c.transf = api.type.Mat4f.new(
		api.type.Vec4f.new(1, 0, 0, 0), api.type.Vec4f.new(0, 1, 0, 0),
		api.type.Vec4f.new(0, 0, 1, 0), api.type.Vec4f.new(x, y, height(x, y), 1))
	c.params = { seed = math.floor(7 * x + 3 * y) }
	for k, v in pairs(extra or {}) do
		c.params[k] = v
	end
	if autoFill then
		c.autoFillSlots = true
	end
	-- The list is native, so it is set whole, as the shipped helper does.
	proposal.constructionsToAdd = { c }
	local okData, data = pcall(api.engine.util.proposal.makeProposalData, proposal, nil)
	if okData and data then
		pcall(function()
			local es = data.errorState
			local msgs = {}
			for _, m in ipairs(es.messages or {}) do msgs[#msgs + 1] = tostring(m) end
			say(("  proposal data %s critical=%s messages=[%s]"):format(fileName, tostring(es.critical), table.concat(msgs, "; ")))
		end)
	else
		say("  proposal data failed: " .. tostring(data))
	end
	send(proposal, function(res, success, entities)
		local entity, seen, err = nil, {}, "none"
		pcall(function()
			for _, pair in pairs(entities or res.resultEntities or {}) do
				local e = type(pair) == "table" and pair[1] or pair
				seen[#seen + 1] = tostring(e)
				if type(e) == "number" and api.engine.getComponent(e, api.type.ComponentType.CONSTRUCTION) ~= nil then
					entity = e
				end
			end
		end)
		pcall(function()
			local es = res.resultProposalData.errorState
			err = tostring(es.critical) .. " " .. tostring(es.messages and es.messages[1])
		end)
		-- resultEntities comes back empty in this state, so find the construction by file and nearest frozen node.
		if success and entity == nil then
			entity = scenario.findConstruction(fileName, x, y)
		end
		say(("  %s success=%s entities=[%s] error=%s found=%s"):format(fileName, tostring(success), table.concat(seen, ","), err, tostring(entity)))
		done(success and entity or nil)
	end, not strict)
	return ("%s at %.0f,%.0f"):format(fileName, x, y)
end

-- The construction built from `fileName` whose frozen nodes sit nearest (x, y), within 300 m.
function scenario.findConstruction(fileName, x, y)
	local best, bestDistance
	api.engine.forEachEntityWithComponent(function(e)
		local c = api.engine.getComponent(e, api.type.ComponentType.CONSTRUCTION)
		if c and (tostring(c.fileName) == fileName or tostring(c.fileName) == fileName:gsub("@%d+$", "")) then
			for _, n in ipairs(c.frozenNodes) do
				local p = node(n)
				if p then
					local d = math.sqrt((p.x - x) ^ 2 + (p.y - y) ^ 2)
					if d < 300 and (bestDistance == nil or d < bestDistance) then
						best, bestDistance = e, d
					end
				end
			end
		end
	end, api.type.ComponentType.CONSTRUCTION)
	return best
end

-- A construction's frozen nodes as id@x,y, the two ends along its longer axis, and that axis ("x" or "y").
local function ends(entity)
	local c = api.engine.getComponent(entity, api.type.ComponentType.CONSTRUCTION)
	local list, pts = {}, {}
	for _, n in ipairs(c.frozenNodes) do
		local p = node(n)
		if p then
			list[#list + 1] = ("%d@%.0f,%.0f"):format(n, p.x, p.y)
			pts[#pts + 1] = { n, p.x, p.y }
		end
	end
	local function spread(i)
		local lo, hi = math.huge, -math.huge
		for _, q in ipairs(pts) do
			lo, hi = math.min(lo, q[i]), math.max(hi, q[i])
		end
		return hi - lo
	end
	local axis = spread(2) >= spread(3) and 2 or 3
	local first, last
	for _, q in ipairs(pts) do
		if first == nil or q[axis] < first[axis] then first = q end
		if last == nil or q[axis] > last[axis] then last = q end
	end
	local info = ("nodes=%d [%s] stations=%d depots=%d axis=%s"):format(#list, table.concat(list, " "), #c.stations,
		#c.depots, axis == 2 and "x" or "y")
	return first and first[1], last and last[1], info, axis == 2 and "x" or "y"
end

-- A construction's free track ends: nodes in exactly one of its frozen track edges, with that edge's outward
-- direction, sorted along `axis`. A station's other frozen nodes belong to platforms and lanes.
local function trackEnds(entity)
	local c = api.engine.getComponent(entity, api.type.ComponentType.CONSTRUCTION)
	local degree, dir = {}, {}
	for _, e in ipairs(c.frozenEdges) do
		local edge = api.engine.getComponent(e, api.type.ComponentType.BASE_EDGE)
		-- TF3 has no track edge component, only BASE_EDGE_STREET, so an edge without it is track.
		local street = api.engine.getComponent(e, api.type.ComponentType.BASE_EDGE_STREET)
		if edge and street == nil then
			for _, side in ipairs({ { edge.node0, edge.node1 }, { edge.node1, edge.node0 } }) do
				degree[side[1]] = (degree[side[1]] or 0) + 1
				local a, b = node(side[1]), node(side[2])
				if a and b then
					dir[side[1]] = { a.x - b.x, a.y - b.y }
				end
			end
		end
	end
	local ends = {}
	for n, d in pairs(degree) do
		if d == 1 and dir[n] then
			local p = node(n)
			ends[#ends + 1] = { n = n, x = p.x, y = p.y, dx = dir[n][1], dy = dir[n][2] }
		end
	end
	return ends
end

-- A train part for `modelId`, laid out like the shipped vehicle_util.makePart (gui.zip
-- gui/line_vehicle_mgmt/vehicle_util.tl:8-28).
local function makePart(modelId)
	local part = api.type.TransportVehiclePart.new()
	part.part.modelId = modelId
	local tv = api.res.modelRep.get(modelId).metadata.transportVehicle
	local loads = {}
	for _ in ipairs(tv.compartments) do
		local lc = api.type.LoadConfig.new()
		lc.loadConfigIndex = 0
		loads[#loads + 1] = lc
	end
	part.part.reversed = false
	part.part.compartment2loadConfig = loads
	return part
end

-- Rail models on sale this year: powered ones that carry passengers, powered ones that carry nothing, and
-- unpowered passenger cars.
local function railModels(year)
	local unit, loco, car
	for id in pairs(api.res.modelRep.getAll()) do
		pcall(function()
			local md = api.res.modelRep.get(id).metadata
			local tv, rail = md.transportVehicle, md.railVehicle
			if not (tv and rail) or md.availability.yearFrom > year or (md.availability.yearTo ~= 0 and md.availability.yearTo < year) then
				return
			end
			local passengers = false
			for i = 1, #tv.compartments do
				for j = 1, #tv.compartments[i].loadConfigs do
					local inc = tv.compartments[i].loadConfigs[j].cargoEntry.cargoTypeSet.cargoClassesIncluded
					for k = 1, #inc do
						if tostring(inc[k]) == "PASSENGERS" then passengers = true end
					end
				end
			end
			local powered = #rail.engines > 0
			if powered and passengers then unit = unit or id
			elseif powered then loco = loco or id
			elseif passengers then car = car or id end
		end)
	end
	return unit, loco, car
end

-- Modules for a modular rail station from the station's own template script, the call the build menu makes
-- (stations/rail.zip rail/modular_station/modular_station.script.lua createTemplateFn). The script defines a global
-- data(), so the harness's is put back after.
local function stationModules(year)
	local saved = data
	local ok, result = pcall(function()
		require("/stations/rail/modular_station/modular_station.script.lua")
		local fns = data()
		return fns.createTemplateFn({}, { templateIndex = 0, year = year, tracks = 0, length = 2, trackType = 1, catenary = 1 })
	end)
	data = saved
	if not ok then
		say("station template failed: " .. tostring(result))
		return nil
	end
	local modules, n, sample = {}, 0, ""
	for id, m in pairs(result) do
		n = n + 1
		-- A saved station stores { variant, name } with a "::" prefix, which the template's names lack.
		local name = type(m) == "string" and m or m.name
		if name:sub(1, 2) ~= "::" then
			name = "::" .. name
		end
		modules[id] = { name = name, variant = 0 }
		if n == 1 then sample = tostring(id) .. "=" .. tostring(type(m) == "string" and m or m.name) end
	end
	say("station template modules=" .. n .. " first " .. sample)
	return modules
end

function scenario.start(name)
	local stage, frames, stageAt, busy = "menu", 0, 0, false
	local found = {}
	local runner = {}
	say("start " .. name)

	local STATION = "::/stations/rail/modular_station/modular_station.con"
	local DEPOT = "::/depots/rail/rail_depot.con"
	local function template(year)
		return { templateIndex = 0, year = year, tracks = 1, length = 3, trackType = 1, catenary = 1, specialization = 1 }
	end
	local function keep(key, e)
		found[key] = e
		if e then
			found[key .. "First"], found[key .. "Last"], found[key .. "Info"], found[key .. "Axis"] = ends(e)
		end
		say(key .. " entity=" .. tostring(e) .. " " .. tostring(found[key .. "Info"]))
	end

	-- A station is built as a depot, then replaced by the station (a station built straight from its file makes no
	-- proposal data). Calls done(stationConstruction) or done(nil).
	local function placeStation(x, y, done)
		return construction(DEPOT, x, y, function(depot)
			if not depot then
				done(nil)
				return
			end
			local year = api.engine.util.getYear()
			local params = template(year)
			params.modules = stationModules(year)
			params.seed = 1
			local proposal = api.engine.util.proposal.createProposalReplaceConstruction(depot, params, STATION)
			send(proposal, function(_res, success, entities)
				local station
				for _, pair in pairs(entities or {}) do
					local e = type(pair) == "table" and pair[1] or pair
					local okC, c = pcall(function()
						return type(e) == "number" and api.engine.getComponent(e, api.type.ComponentType.CONSTRUCTION)
					end)
					if okC and c and tostring(c.fileName) == STATION and station == nil then
						station = e
					end
				end
				done(success and station or nil)
			end, false)
		end)
	end

	local function endAlong(entity, sign)
		local best
		for _, e in ipairs(trackEnds(entity)) do
			if best == nil or sign * e.y > sign * best.y then
				best = e
			end
		end
		return best
	end

	local steps = {
		{ "station A", function(next)
			return placeStation(-500, -500, function(e) keep("a", e) next() end)
		end },
		{ "station B", function(next)
			return placeStation(-500, 700, function(e) keep("b", e) next() end)
		end },
		{ "track A to B", function(next)
			local from, to = found.a and endAlong(found.a, 1), found.b and endAlong(found.b, -1)
			if not (from and to) then
				return "skipped, no station ends"
			end
			return track(from.n, to.n, function(success)
				say("track A to B built=" .. tostring(success))
				next()
			end)
		end },
		{ "depot south of A", function(next)
			return construction(DEPOT, -500, -1100, function(e) keep("depot", e) next() end)
		end },
		{ "track depot to A", function(next)
			local from, to = found.depot and endAlong(found.depot, 1), found.a and endAlong(found.a, -1)
			if not (from and to) then
				return "skipped, no depot or station end"
			end
			return track(from.n, to.n, function(success)
				say("track depot to A built=" .. tostring(success))
				next()
			end)
		end },
		{ "line A-B", function(next)
			local ca = found.a and api.engine.getComponent(found.a, api.type.ComponentType.CONSTRUCTION)
			local cb = found.b and api.engine.getComponent(found.b, api.type.ComponentType.CONSTRUCTION)
			if not (ca and cb and ca.stations[1] and cb.stations[1]) then
				return "skipped, no stations"
			end
			local line = api.type.Line.new()
			local stops = {}
			for _, station in ipairs({ ca.stations[1], cb.stations[1] }) do
				local stop = api.type.Line.Stop.new()
				stop.stationGroup = api.engine.system.stationGroupSystem.getStationGroup(station)
				stop.station = 0
				stop.terminal = 0
				stops[#stops + 1] = stop
			end
			line.stops = stops
			api.cmd.sendCommand(api.cmd.makeLineCreateCmd("Scenario line", api.type.Vec3f.new(1, 0.5, 0),
				api.engine.util.getPlayer(), line), function(_res, success, entities)
				found.line = entities and entities[1] and entities[1][1]
				say(("line built=%s entity=%s"):format(tostring(success), tostring(found.line)))
				next()
			end)
			return "sent"
		end },
		{ "train", function(next)
			local depotComp = found.depot and api.engine.getComponent(found.depot, api.type.ComponentType.CONSTRUCTION)
			local depot = depotComp and depotComp.depots[1]
			if not (depot and found.line) then
				return "skipped, no depot or line"
			end
			local unit, loco, car = railModels(api.engine.util.getYear())
			local parts = unit and { makePart(unit) } or (loco and car and { makePart(loco), makePart(car) }) or nil
			if parts == nil then
				return ("skipped, no rail models unit=%s loco=%s car=%s"):format(tostring(unit), tostring(loco), tostring(car))
			end
			local cfg = api.type.TransportVehicleConfig.new()
			cfg.vehicles = parts
			cfg.vehicleGroups = { #parts }
			api.cmd.sendCommand(api.cmd.makeVehicleBuyCmd(api.engine.util.getPlayer(), depot, cfg), function(res, success)
				found.train = success and res.resultVehicleEntity or nil
				say(("train bought=%s entity=%s parts=%d"):format(tostring(success), tostring(found.train), #parts))
				if found.train then
					api.cmd.sendCommand(api.cmd.makeVehicleSetLineCmd(found.train, found.line, 0), function(_r, ok)
						say("train set on line=" .. tostring(ok))
						next()
					end)
				else
					next()
				end
			end)
			return ("sent unit=%s loco=%s car=%s"):format(tostring(unit), tostring(loco), tostring(car))
		end },
		{ "check train", function(next)
			local tv = found.train and api.engine.getComponent(found.train, api.type.ComponentType.TRANSPORT_VEHICLE)
			say(("train line=%s state=%s"):format(tostring(tv and tv.line), tostring(tv and tv.state)))
			next()
			return "checked"
		end },
	}
	local step = 0

	local function setStage(s)
		stage, stageAt = s, frames
		say("stage " .. s)
	end

	local function runStep()
		step = step + 1
		local s = steps[step]
		if s == nil then
			setStage("finished")
			return
		end
		busy = true
		local ok, result = pcall(s[2], function() busy = false end)
		say(("%s %s %s"):format(s[1], ok and "sent" or "failed", tostring(result)))
		if not ok or tostring(result):match("^skipped") then
			busy = false
		end
		stageAt = frames
	end

	function runner.update()
		frames = frames + 1
		if frames > TIMEOUT_FRAMES then
			say("timeout in stage " .. stage .. " step " .. step .. ", quitting")
			pcall(app.quit, true)
			return
		end
		if stage == "menu" then
			local ok, err = pcall(function()
				local params = api.type.StartGameParams.new()
				params.seed = "speedmatters"
				params.generateTowns = false
				params.generateIndustries = false
				params.generateAssets = false
				app.startGame(params)
			end)
			say("startGame " .. (ok and "called" or ("failed " .. tostring(err))))
			setStage("starting")
		elseif stage == "starting" then
			if (frames - stageAt) % 120 == 0 then
				local okW, waiting = pcall(app.isWaitForStartReadyGame)
				if okW and waiting then
					pcall(app.startReadyGame)
				end
			end
		elseif stage == "ingame" then
			if not busy and frames - stageAt >= STEP_GAP_FRAMES then
				runStep()
			end
		elseif stage == "finished" and frames - stageAt == 300 then
			say("done " .. name)
			pcall(app.quit, true)
		end
	end

	function runner.handleEvent(_id, evName, _param)
		if evName == "ready" and stage == "starting" then
			setStage("ingame")
		end
	end

	return runner
end

return scenario
