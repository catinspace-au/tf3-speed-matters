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

-- One track between two points, laid out like the shipped track builder
-- (mission.zip mission/tasks/auto_builder/track_builder.tl:7-74). An end is a node entity, a free track end from
-- trackEnds (the edge leaves along its outward direction, so ends a little out of line meet in an S-curve, not a kink),
-- or an { x, y } point.
local STREET_TEMPLATE = "::/infrastructure/street/country/country_old_small.street_template"
local TRACK_TEMPLATE = "::/infrastructure/track/simple/simple_catenary.street_template"

local function track(from, to, done, street)
	local proposal = api.type.SimpleProposal.new()
	local adds = {}
	local function endPoint(p, id)
		if type(p) == "number" then
			return p, node(p)
		elseif p.n then
			return p.n, node(p.n)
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
	local cx, cy, cz = p1.x - p0.x, p1.y - p0.y, p1.z - p0.z
	local length = math.sqrt(cx * cx + cy * cy)
	local function along(dx, dy, sign)
		local d = math.sqrt(dx * dx + dy * dy)
		return api.type.Vec3f.new(sign * dx / d * length, sign * dy / d * length, cz)
	end
	local chord = api.type.Vec3f.new(cx, cy, cz)
	edge.comp.tangent0 = type(from) == "table" and from.dx and along(from.dx, from.dy, 1) or chord
	edge.comp.tangent1 = type(to) == "table" and to.dx and along(to.dx, to.dy, -1) or chord
	edge.comp.type = api.type["enum"].BaseEdgeType.NORMAL
	edge.comp.typeIndex = 1
	edge.comp.position0 = p0
	edge.comp.position1 = p1
	edge.type = street and 0 or 1
	local templateName = street and STREET_TEMPLATE or TRACK_TEMPLATE
	local template = api.res.streetTemplateRep.get(api.res.streetTemplateRep.find(templateName))
	edge.comp.laneConfigs = template.laneConfigs
	edge.comp.roadTemplate = templateName
	edge.comp.roadStyle = template.streetStyle
	edge.comp.roadType = street and api.type["enum"].RoadType.STREET or api.type["enum"].RoadType.TRACK
	proposal.streetProposal.nodesToAdd = adds
	proposal.streetProposal.edgesToAdd = { edge }
	send(proposal, function(res, success, entities)
		-- ignoreErrors can report success for a proposal that built nothing, so a street's errors always show.
		if not success or street then
			pcall(function()
				local es = res.resultProposalData.errorState
				local msgs = {}
				for _, m in ipairs(es.messages or {}) do msgs[#msgs + 1] = tostring(m) end
				say(("  track error critical=%s [%s]"):format(tostring(es.critical), table.concat(msgs, "; ")))
			end)
		end
		done(success, entities)
	end, true)
	return ("%.0f,%.0f -> %.0f,%.0f"):format(p0.x, p0.y, p1.x, p1.y)
end

-- A construction at (x, y), the form of the shipped mission helper
-- (mission.zip mission/mission_framework/mission_framework_util_entity.tl:98-120). Calls done(entity) with the new
-- construction entity, or nil.
local function construction(fileName, x, y, done, extra, autoFill, strict, degrees)
	local proposal = api.type.SimpleProposal.new()
	local c = api.type.SimpleProposal.ConstructionEntity.new()
	c.fileName = fileName
	-- A depot builds unowned, as the shipped mission helper does. A station is owned by the player.
	c.playerEntity = strict and api.engine.util.getPlayer() or -1
	c.name = fileName:match("([^/]+)%.con$")
	-- Turned `degrees` anticlockwise about its placement point. At 0 a depot or terminal entrance faces -y.
	local a = math.rad(degrees or 0)
	local cs, sn = math.floor(math.cos(a) * 1e6 + 0.5) / 1e6, math.floor(math.sin(a) * 1e6 + 0.5) / 1e6
	c.transf = api.type.Mat4f.new(
		api.type.Vec4f.new(cs, sn, 0, 0), api.type.Vec4f.new(-sn, cs, 0, 0),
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
local function trackEnds(entity, streets)
	local c = api.engine.getComponent(entity, api.type.ComponentType.CONSTRUCTION)
	local degree, dir = {}, {}
	for _, e in ipairs(c.frozenEdges) do
		local edge = api.engine.getComponent(e, api.type.ComponentType.BASE_EDGE)
		-- TF3 has no track edge component, only BASE_EDGE_STREET, so an edge without it is track.
		local street = api.engine.getComponent(e, api.type.ComponentType.BASE_EDGE_STREET)
		if edge and (street ~= nil) == (streets == true) then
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
	local rails, failures, firstError = 0, 0, nil
	for id in pairs(api.res.modelRep.getAll()) do
		local ok, err = pcall(function()
			local md = api.res.modelRep.get(id).metadata
			local tv, rail = md.transportVehicle, md.railVehicle
			if not (tv and rail) then
				return
			end
			rails = rails + 1
			if md.availability.yearFrom > year or (md.availability.yearTo ~= 0 and md.availability.yearTo < year) then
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
			-- Engines sit on landVehicle (reference/tf3/vehicle-metadata.md). Wagons have none.
			local land = md.landVehicle
			local powered = land ~= nil and land.engines ~= nil and #land.engines > 0
			if powered and passengers then unit = unit or id
			elseif powered then loco = loco or id
			elseif passengers then car = car or id end
		end)
		if not ok then
			failures = failures + 1
			firstError = firstError or tostring(err)
		end
	end
	say(("rail models year=%s rail=%d failed=%d first error=%s"):format(tostring(year), rails, failures, tostring(firstError)))
	return unit, loco, car
end

-- A road model on sale this year that carries passengers, or nil.
local function busModel(year)
	for id in pairs(api.res.modelRep.getAll()) do
		local ok, found = pcall(function()
			local md = api.res.modelRep.get(id).metadata
			local tv = md.transportVehicle
			if not (tv and md.roadVehicle) or md.availability.yearFrom > year
				or (md.availability.yearTo ~= 0 and md.availability.yearTo < year) then
				return false
			end
			for i = 1, #tv.compartments do
				for j = 1, #tv.compartments[i].loadConfigs do
					local inc = tv.compartments[i].loadConfigs[j].cargoEntry.cargoTypeSet.cargoClassesIncluded
					for k = 1, #inc do
						if tostring(inc[k]) == "PASSENGERS" then return true end
					end
				end
			end
			return false
		end)
		if ok and found then
			return id
		end
	end
end

-- Modules for a modular rail station from the station's own template script, the call the build menu makes
-- (stations/rail.zip rail/modular_station/modular_station.script.lua createTemplateFn). The script defines a global
-- data(), so the harness's is put back after.
local function stationModules(year, script, params, prefix)
	local saved = data
	local ok, result = pcall(function()
		require(script or "/stations/rail/modular_station/modular_station.script.lua")
		local fns = data()
		return fns.createTemplateFn({}, params
			or { templateIndex = 0, year = year, tracks = 0, length = 2, trackType = 1, catenary = 1 })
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
		if prefix and name:sub(1, 1) ~= "/" and name:sub(1, 2) ~= "::" then
			name = prefix .. name
		elseif name:sub(1, 2) ~= "::" then
			name = "::" .. name
		end
		modules[id] = { name = name, variant = 0 }
		if n == 1 then sample = tostring(id) .. "=" .. tostring(type(m) == "string" and m or m.name) end
	end
	say("station template modules=" .. n .. " first " .. sample)
	return modules
end

-- Picks each stop's station and terminal the way the line window does (gui.zip line_util.tl:222-243), falling back
-- to 0 and 0. Returns a note of what was picked.
local function assignTerminals(line)
	local picks = {}
	local ok, best = pcall(api.engine.system.lineSystem.getBestLineAssignment, -1, line, true)
	local stops = line.stops
	for k = 1, #stops do
		local v = ok and best[k]
		if v and v.station >= 0 and v.terminal >= 0 then
			stops[k].station = v.station
			stops[k].terminal = v.terminal
		end
		picks[#picks + 1] = ("%d/%d"):format(stops[k].station, stops[k].terminal)
	end
	line.stops = stops
	return (ok and "" or "no assignment ") .. table.concat(picks, " ")
end

-- The line's problem code from the line system, NOTHING when it has none.
local function lineProblem(lineEntity)
	local ok, problems = pcall(api.engine.system.lineSystem.getProblemLines, api.engine.util.getPlayer())
	if not ok then
		return "?"
	end
	for _, pair in ipairs(problems) do
		if pair[1] == lineEntity then
			for name, code in pairs(api.type["enum"].LineProblem) do
				if code == pair[2] then
					return name
				end
			end
			return tostring(pair[2])
		end
	end
	return "NOTHING"
end

-- The track node within 2 m of (x, y), from the street system's node map (forEachEntityWithComponent can't loop
-- over BASE_NODE).
local function edgeMap(streets)
	local system = api.engine.system.streetSystem
	return streets and system.getNode2StreetEdgeMap() or system.getNode2TrackEdgeMap()
end

local function nodeNear(x, y, streets)
	for n in pairs(edgeMap(streets)) do
		local p = node(n)
		if p and math.abs(p.x - x) < 2 and math.abs(p.y - y) < 2 then
			return n
		end
	end
	return nil
end

local function trackEdgeCount(n, streets)
	local list = edgeMap(streets)[n]
	return list and #list or 0
end

function scenario.start(name)
	local stage, frames, stageAt, busy = "menu", 0, 0, false
	local found = { placedAt = {} }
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
		-- A scripted new game opens with a balance of 0, so the company is funded the way the mod's cash script books
		-- money (cash.script.lua book()).
		{ "fund", function(next)
			local entry = api.type.JournalEntry.new()
			entry.amount = 20000000
			entry.time = -1
			entry.category.type = api.type.JournalEntry.Type.OTHER
			api.cmd.sendCommand(api.cmd.makeJournalBookAssetCmd(api.engine.util.getPlayer(), entry), function(_res, success)
				local balance = api.engine.getComponent(api.engine.util.getPlayer(), api.type.ComponentType.ACCOUNT).balance
				say(("funded=%s balance %s"):format(tostring(success), tostring(balance)))
				next()
			end)
			return "sent"
		end },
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
			return track(from, to, function(success)
				say("track A to B built=" .. tostring(success))
				next()
			end)
		end },
		-- Track joined to a depot's end kills the game (engine assertion AreAllNodesEmpty, TransportNetworkSystem.cpp:635,
		-- as the depot is rebuilt). So the spur is laid first and the depot placed with its end on the spur's end, the
		-- way a player builds one.
		{ "spur south of A", function(next)
			local from = found.a and endAlong(found.a, -1)
			if not from then
				return "skipped, no station end"
			end
			found.spur = { from.x, from.y - 440 }
			return track(from, found.spur, function(success)
				say("spur south of A built=" .. tostring(success))
				next()
			end)
		end },
		{ "depot on the spur", function(next)
			if not found.spur then
				return "skipped, no spur"
			end
			-- A rail depot placed at (x, y) facing north has its track end at (x + 6, y + 50). Placing it on the spur's end
			-- leaves two unjoined nodes, so it stops 50 m short, owned by the player, and the next step joins the gap.
			-- Every construction that survived a track join was made by replace (the stations). A depot built straight from
			-- constructionsToAdd kills the game when track joins it, owned or not. So the depot is replaced by itself first.
			return construction(DEPOT, found.spur[1] - 6, found.spur[2] - 100, function(placeholder)
				if not placeholder then
					keep("depot", nil)
					next()
					return
				end
				local params = { seed = 1, year = api.engine.util.getYear() }
				local proposal = api.engine.util.proposal.createProposalReplaceConstruction(placeholder, params, DEPOT)
				send(proposal, function(_res, success, entities)
					local depot
					for _, pair in pairs(entities or {}) do
						local e = type(pair) == "table" and pair[1] or pair
						local okC, c = pcall(function()
							return type(e) == "number" and api.engine.getComponent(e, api.type.ComponentType.CONSTRUCTION)
						end)
						if okC and c and tostring(c.fileName) == DEPOT and depot == nil then
							depot = e
						end
					end
					say(("depot replaced=%s"):format(tostring(success)))
					keep("depot", success and depot or nil)
					next()
				end, false)
			end)
		end },
		{ "track spur to depot", function(next)
			local to = found.depot and endAlong(found.depot, 1)
			local from = found.spur and nodeNear(found.spur[1], found.spur[2])
			if not (from and to) then
				return ("skipped, spur node %s depot end %s"):format(tostring(from), tostring(to and to.n))
			end
			return track(from, to, function(success)
				-- Joined means one node at the depot end carrying both the gap track and the depot track.
				say(("track spur to depot built=%s, depot end node %d has %d track edges"):format(tostring(success), to.n,
					trackEdgeCount(to.n)))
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
			say("line terminals " .. assignTerminals(line))
			api.cmd.sendCommand(api.cmd.makeLineCreateCmd("Scenario line", api.type.Vec3f.new(1, 0.5, 0),
				api.engine.util.getPlayer(), line), function(res, success)
				-- The new line is the command's resultEntity. The first changed entity is something else.
				found.line = success and res.resultEntity or nil
				say("line problem " .. (found.line and lineProblem(found.line) or "no line"))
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
			-- Filled in the way the vehicle store and its buy step do (gui.zip vehicle_store_window.tl:3966-3970,
			-- vehicle_react_util.tl:330-340).
			local now = api.engine.getComponent(api.engine.util.getWorld(), api.type.ComponentType.GAME_TIME).gameTime
			local price = 0
			for i, part in ipairs(parts) do
				part.purchaseTime = math.max(1, math.floor(now))
				local autoLoad = {}
				for k = 1, #part.part.compartment2loadConfig do
					autoLoad[k] = true
				end
				part.autoLoadConfig = autoLoad
				parts[i] = part
				local cost = api.res.modelRep.get(part.part.modelId).metadata.cost
				price = price + (cost and cost.price or 0)
			end
			local cfg = api.type.TransportVehicleConfig.new()
			cfg.vehicles = parts
			cfg.vehicleGroups = { #parts }
			cfg.muFileNames = {}
			local okMoney, money = pcall(function()
				return api.engine.getComponent(api.engine.util.getPlayer(), api.type.ComponentType.ACCOUNT).balance
			end)
			say(("train price %.0f balance %s"):format(price, okMoney and tostring(money) or "?"))
			api.cmd.sendCommand(api.cmd.makeVehicleBuyCmd(api.engine.util.getPlayer(), depot, cfg), function(res, success)
				found.train = success and res.resultVehicleEntity or nil
				say(("train bought=%s entity=%s parts=%d depot=%s"):format(tostring(success), tostring(found.train), #parts,
					tostring(depot)))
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
	-- Road: two bus terminals, a road depot, all joined by streets at a junction X, a line between the terminals and a
	-- bus on it. Road depots join (road1). Street stops don't script: an edge object in a street proposal builds
	-- nothing (road2-6) and the stop's .con alone is "Empty Construction" (road7). So the stops are modular terminals,
	-- built as a road depot replaced by the terminal, the way the rail station builds.
	local ROAD_DEPOT = "::/depots/road/road_depot/road_depot.con"
	local TERMINAL = "::/stations/street/modular_street_station/modular_terminal.con"
	-- Built straight from its file a terminal makes no proposal data (road16), so it replaces a road depot. That leaves a
	-- two-node street stub where a played save's terminal has one frozen node, and a line between two of them has no
	-- path (road9-16).
	local function terminal(key, x, y, degrees)
		return function(next)
			return construction(ROAD_DEPOT, x, y, function(placeholder)
				if not placeholder then
					keep(key, nil)
					next()
					return
				end
				local year = api.engine.util.getYear()
				local params = { templateIndex = 0, platforms = 1, specialization = 1, year = year, seed = 1 }
				params.modules = stationModules(year, "/stations/street/modular_street_station/modular_terminal.script.lua",
					params, "::/stations/street/modular_street_station/")
				local proposal = api.engine.util.proposal.createProposalReplaceConstruction(placeholder, params, TERMINAL)
				send(proposal, function(_res, success, entities)
					local station
					for _, pair in pairs(entities or {}) do
						local e = type(pair) == "table" and pair[1] or pair
						local okC, c = pcall(function()
							return type(e) == "number" and api.engine.getComponent(e, api.type.ComponentType.CONSTRUCTION)
						end)
						if okC and c and tostring(c.fileName) == TERMINAL and station == nil then
							station = e
						end
					end
					found[key] = success and station or nil
					if found[key] then
						found.placedAt[found[key]] = { x, y }
					end
					local list = {}
					for _, q in ipairs(found[key] and trackEnds(found[key], true) or {}) do
						list[#list + 1] = ("%d@%.1f,%.1f"):format(q.n, q.x, q.y)
					end
					say(("%s terminal=%s street ends [%s]"):format(key, tostring(found[key]), table.concat(list, " ")))
					next()
				end, false)
			end, nil, nil, true, degrees)
		end
	end
	-- A construction's real street entrance: of the nodes free within its own frozen edges, the one farthest from where
	-- it was placed. A nearer one is inside the building, and a street joined there kills the game (AreAllNodesEmpty,
	-- road8, and probably the rail depot crashes too).
	local function streetEndNear(entity, _x, _y)
		local at = entity and found.placedAt and found.placedAt[entity]
		local best
		for _, q in ipairs(entity and trackEnds(entity, true) or {}) do
			q.d = at and ((q.x - at[1]) ^ 2 + (q.y - at[2]) ^ 2) or 0
			if best == nil or q.d > best.d then
				best = q
			end
		end
		return best
	end
	-- Every street runs straight out of an entrance and meets the others square on: a junction turned back past about
	-- 90 degrees gets no lane connection, so the line had no path (road12-14). A faces south, B is turned to face north
	-- on the same line, and the depot is turned to face west into a T at X.
	local X = { 0, -200 }
	local DEPOT_AT = { 135, -200 }
	local roadSteps = {
		steps[1],
		{ "terminal A", terminal("stopA", 0, 200, 0) },
		{ "terminal B", terminal("stopB", 0, -600, 180) },
		{ "street A to X", function(next)
			local from = streetEndNear(found.stopA, X[1], X[2])
			if not from then
				return "skipped, no terminal A end"
			end
			return track(from, X, function(success, entities)
				say(("street A to X built=%s entities=%d"):format(tostring(success), #(entities or {})))
				next()
			end, true)
		end },
		{ "street X to B", function(next)
			local from, to = nodeNear(X[1], X[2], true), streetEndNear(found.stopB, X[1], X[2])
			if not (from and to) then
				return ("skipped, X %s B end %s"):format(tostring(from), tostring(to and to.n))
			end
			return track(from, to, function(success)
				say("street X to B built=" .. tostring(success))
				next()
			end, true)
		end },
		{ "road depot", function(next)
			-- A road depot at (x, y) has its entrance 35 m out along the way it faces, here west to (x - 35, y).
			found.street = X
			return construction(ROAD_DEPOT, DEPOT_AT[1], DEPOT_AT[2], function(e)
				found.rdepot = e
				if e then
					found.placedAt[e] = DEPOT_AT
				end
				local ends = e and trackEnds(e, true) or {}
				local list = {}
				for _, q in ipairs(ends) do
					list[#list + 1] = ("%d@%.1f,%.1f dir %.1f,%.1f"):format(q.n, q.x, q.y, q.dx, q.dy)
				end
				say(("road depot entity=%s street ends [%s]"):format(tostring(e), table.concat(list, " ")))
				next()
			end, nil, nil, true, -90)
		end },
		{ "street to depot", function(next)
			local from = nodeNear(found.street[1], found.street[2], true)
			local to = streetEndNear(found.rdepot, found.street[1], found.street[2])
			if not (from and to) then
				return ("skipped, street node %s depot end %s"):format(tostring(from), tostring(to and to.n))
			end
			return track(from, to, function(success)
				say(("street to depot built=%s, depot end node %d has %d street edges"):format(tostring(success), to.n,
					trackEdgeCount(to.n, true)))
				next()
			end, true)
		end },
		{ "bus line", function(next)
			-- Edges on a bus path between two entrances, 0 when no path.
			local function busPath(a, b)
				if not (a and b) then
					return "?"
				end
				local ok, path = pcall(api.engine.util.pathfinding.findPathNodeToNode, { a.n }, { b.n },
					{ api.type["enum"].TransportMode.BUS })
				if ok then
					return tostring(#path)
				end
				local fields = {}
				if type(path) == "table" then
					for k, v in pairs(path) do
						fields[#fields + 1] = tostring(k) .. "=" .. tostring(v)
					end
				end
				return "failed {" .. (type(path) == "table" and table.concat(fields, ", ") or tostring(path)) .. "}"
			end
			local enum = api.type["enum"].LineProblem
			say(("LineProblem NOTHING=%s ZERO_OR_ONE=%s DOUBLE=%s INCOMPATIBLE=%s NO_PATH=%s BAD_ALT=%s"):format(
				tostring(enum.NOTHING), tostring(enum.ZERO_OR_ONE_STATION), tostring(enum.DOUBLE_STATIONS),
				tostring(enum.INCOMPATIBLE_STATIONS), tostring(enum.NO_PATH), tostring(enum.BAD_ALTERNATIVE_TERMINAL)))
			local a, b = streetEndNear(found.stopA), streetEndNear(found.stopB)
			say(("bus path A to B %s, depot to A %s"):format(busPath(a, b), busPath(streetEndNear(found.rdepot), a)))
			local stations = {}
			api.engine.forEachEntityWithComponent(function(e)
				stations[#stations + 1] = e
			end, api.type.ComponentType.STATION)
			say(("stations found %d [%s]"):format(#stations, table.concat(stations, ",")))
			if #stations < 2 then
				return "skipped, fewer than 2 stations"
			end
			local line = api.type.Line.new()
			local stops = {}
			for i = 1, 2 do
				local stop = api.type.Line.Stop.new()
				stop.stationGroup = api.engine.system.stationGroupSystem.getStationGroup(stations[i])
				stop.station = 0
				stop.terminal = 0
				stops[#stops + 1] = stop
			end
			line.stops = stops
			say("line terminals " .. assignTerminals(line))
			api.cmd.sendCommand(api.cmd.makeLineCreateCmd("Scenario bus", api.type.Vec3f.new(0.2, 0.6, 1),
				api.engine.util.getPlayer(), line), function(res, success)
				-- The new line is the command's resultEntity. The first changed entity is something else.
				found.line = success and res.resultEntity or nil
				say("line problem " .. (found.line and lineProblem(found.line) or "no line"))
				say(("bus line built=%s entity=%s"):format(tostring(success), tostring(found.line)))
				next()
			end)
			return "sent"
		end },
		{ "bus", function(next)
			local depotComp = found.rdepot and api.engine.getComponent(found.rdepot, api.type.ComponentType.CONSTRUCTION)
			local depot = depotComp and depotComp.depots[1]
			local model = busModel(api.engine.util.getYear())
			if not (depot and found.line and model) then
				return ("skipped, depot %s line %s bus model %s"):format(tostring(depot), tostring(found.line), tostring(model))
			end
			local part = makePart(model)
			local now = api.engine.getComponent(api.engine.util.getWorld(), api.type.ComponentType.GAME_TIME).gameTime
			part.purchaseTime = math.max(1, math.floor(now))
			local autoLoad = {}
			for k = 1, #part.part.compartment2loadConfig do
				autoLoad[k] = true
			end
			part.autoLoadConfig = autoLoad
			local cfg = api.type.TransportVehicleConfig.new()
			cfg.vehicles = { part }
			cfg.vehicleGroups = { 1 }
			cfg.muFileNames = {}
			api.cmd.sendCommand(api.cmd.makeVehicleBuyCmd(api.engine.util.getPlayer(), depot, cfg), function(res, success)
				found.train = success and res.resultVehicleEntity or nil
				local okName, modelName = pcall(api.res.modelRep.getName, model)
				local lineComp = api.engine.getComponent(found.line, api.type.ComponentType.LINE)
				say(("bus bought=%s entity=%s model=%d %s line stops=%s"):format(tostring(success), tostring(found.train),
					model, okName and tostring(modelName) or "?", lineComp and tostring(#lineComp.stops) or "no LINE"))
				if found.train then
					api.cmd.sendCommand(api.cmd.makeVehicleSetLineCmd(found.train, found.line, 0), function(_r, ok)
						say("bus set on line=" .. tostring(ok))
						next()
					end)
				else
					next()
				end
			end)
			return "sent"
		end },
		{ "bus set line again", function(next)
			if not (found.train and found.line) then
				return "skipped, no bus or line"
			end
			api.cmd.sendCommand(api.cmd.makeVehicleSetLineCmd(found.train, found.line, 0), function(_r, ok)
				say("bus set on line, one step later=" .. tostring(ok))
				next()
			end)
			return "sent"
		end },
		steps[#steps],
	}
	if name:match("^road") then
		steps = roadSteps
	end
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
				-- With no date the game starts in 1990. The year-only Date.new crashes game entry (year out of 1400..9999).
				params.startDate = api.type.Date.new(1900, 1, 1)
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
