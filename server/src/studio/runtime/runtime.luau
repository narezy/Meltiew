--!nocheck
-- Meltiew runtime: the object model scripts see (game, workspace, Instance.new, events,
-- task.wait, remotes, UI...). It runs inside the sandboxed Luau VM on both the game
-- server and every client, loaded before any user script (chunk name "=runtime").
--
-- The host (Node on the server, Godot on clients) talks to it through four globals,
-- each taking and returning a JSON string:
--   __init(cfg)      build the tree from a place, set the role (server / client)
--   __start(_)       run the scripts
--   __dispatch(evs)  things that happened outside (network, input, touches...)
--   __step(t)        advance time: Heartbeat, task.wait, tweens
-- Every call returns the list of operations the host must apply (tree changes,
-- remote calls, prints). See docs/studio/runtime.md.

local compile = __compile
local clock = __clock

---------------------------------------------------------------------------
-- JSON
---------------------------------------------------------------------------
local json = {}
do
	local escapes = { ['"'] = '\\"', ["\\"] = "\\\\", ["\b"] = "\\b", ["\f"] = "\\f", ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }
	local function escapeStr(s)
		return '"' .. string.gsub(s, '[%c"\\]', function(c)
			return escapes[c] or string.format("\\u%04x", string.byte(c))
		end) .. '"'
	end
	local function isArray(t)
		local n = #t
		if n == 0 then
			return next(t) == nil and t.__array == true
		end
		for k in t do
			if type(k) ~= "number" or k < 1 or k > n or k % 1 ~= 0 then
				return false
			end
		end
		return true
	end
	local encode
	function encode(v, out)
		local tv = type(v)
		if v == nil then
			out[#out + 1] = "null"
		elseif tv == "boolean" then
			out[#out + 1] = v and "true" or "false"
		elseif tv == "number" then
			if v ~= v or v == math.huge or v == -math.huge then
				out[#out + 1] = "0"
			elseif v % 1 == 0 and math.abs(v) < 1e15 then
				out[#out + 1] = string.format("%d", v)
			else
				out[#out + 1] = string.format("%.14g", v)
			end
		elseif tv == "string" then
			out[#out + 1] = escapeStr(v)
		elseif tv == "table" then
			if isArray(v) then
				out[#out + 1] = "["
				for i = 1, #v do
					if i > 1 then
						out[#out + 1] = ","
					end
					encode(v[i], out)
				end
				out[#out + 1] = "]"
			else
				out[#out + 1] = "{"
				local first = true
				for k, val in v do
					if k ~= "__array" then
						if not first then
							out[#out + 1] = ","
						end
						first = false
						out[#out + 1] = escapeStr(tostring(k))
						out[#out + 1] = ":"
						encode(val, out)
					end
				end
				out[#out + 1] = "}"
			end
		else
			out[#out + 1] = "null"
		end
	end
	function json.encode(v)
		local out = {}
		encode(v, out)
		return table.concat(out)
	end

	local function decodeError(str, pos, msg)
		error(string.format("json: %s at %d", msg, pos), 0)
	end
	local decodeValue
	local function skip(str, pos)
		return string.find(str, "[^ \t\r\n]", pos) or #str + 1
	end
	local function decodeString(str, pos)
		local out = {}
		local i = pos + 1
		while true do
			local c = string.sub(str, i, i)
			if c == "" then
				decodeError(str, i, "unterminated string")
			elseif c == '"' then
				return table.concat(out), i + 1
			elseif c == "\\" then
				local e = string.sub(str, i + 1, i + 1)
				if e == "u" then
					local code = tonumber(string.sub(str, i + 2, i + 5), 16) or 63
					if code >= 0xD800 and code <= 0xDBFF and string.sub(str, i + 6, i + 7) == "\\u" then
						local low = tonumber(string.sub(str, i + 8, i + 11), 16) or 0
						code = 0x10000 + (code - 0xD800) * 0x400 + (low - 0xDC00)
						i = i + 6
					end
					out[#out + 1] = utf8.char(code)
					i = i + 6
				else
					local map = { b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }
					out[#out + 1] = map[e] or e
					i = i + 2
				end
			else
				local j = string.find(str, '["\\]', i) or #str + 1
				out[#out + 1] = string.sub(str, i, j - 1)
				i = j
			end
		end
	end
	function decodeValue(str, pos)
		pos = skip(str, pos)
		local c = string.sub(str, pos, pos)
		if c == "{" then
			local obj = {}
			pos = skip(str, pos + 1)
			if string.sub(str, pos, pos) == "}" then
				return obj, pos + 1
			end
			while true do
				pos = skip(str, pos)
				local key
				key, pos = decodeString(str, pos)
				pos = skip(str, pos)
				if string.sub(str, pos, pos) ~= ":" then
					decodeError(str, pos, "expected ':'")
				end
				local val
				val, pos = decodeValue(str, pos + 1)
				obj[key] = val
				pos = skip(str, pos)
				local d = string.sub(str, pos, pos)
				if d == "}" then
					return obj, pos + 1
				elseif d ~= "," then
					decodeError(str, pos, "expected ',' or '}'")
				end
				pos = pos + 1
			end
		elseif c == "[" then
			local arr = { __array = true }
			pos = skip(str, pos + 1)
			if string.sub(str, pos, pos) == "]" then
				return arr, pos + 1
			end
			local n = 0
			while true do
				local val
				val, pos = decodeValue(str, pos)
				n = n + 1
				arr[n] = val
				pos = skip(str, pos)
				local d = string.sub(str, pos, pos)
				if d == "]" then
					arr.__array = nil
					return arr, pos + 1
				elseif d ~= "," then
					decodeError(str, pos, "expected ',' or ']'")
				end
				pos = pos + 1
			end
		elseif c == '"' then
			return decodeString(str, pos)
		elseif string.sub(str, pos, pos + 3) == "true" then
			return true, pos + 4
		elseif string.sub(str, pos, pos + 4) == "false" then
			return false, pos + 5
		elseif string.sub(str, pos, pos + 3) == "null" then
			return nil, pos + 4
		else
			local num = string.match(str, "^-?%d+%.?%d*[eE]?[-+]?%d*", pos)
			if not num or num == "" then
				decodeError(str, pos, "unexpected character")
			end
			return tonumber(num), pos + #num
		end
	end
	function json.decode(str)
		local v = decodeValue(str, 1)
		return v
	end
	-- An empty array that still encodes as [].
	function json.array()
		return { __array = true }
	end
end

---------------------------------------------------------------------------
-- Data types (immutable values, same names as the scripting API)
---------------------------------------------------------------------------
local function round3(x)
	return math.floor(x * 1000 + 0.5) / 1000
end

local Vector3 = {}
local V3mt = { __type = "Vector3" }
local function v3(x, y, z)
	return setmetatable({ X = x or 0, Y = y or 0, Z = z or 0 }, V3mt)
end
local function isV3(v)
	return getmetatable(v) == V3mt
end
V3mt.__index = function(v, k)
	if k == "Magnitude" then
		return math.sqrt(v.X * v.X + v.Y * v.Y + v.Z * v.Z)
	elseif k == "Unit" then
		local m = math.sqrt(v.X * v.X + v.Y * v.Y + v.Z * v.Z)
		if m == 0 then
			return v3(0, 0, 0)
		end
		return v3(v.X / m, v.Y / m, v.Z / m)
	elseif k == "x" or k == "y" or k == "z" then
		return rawget(v, string.upper(k))
	end
	return Vector3[k]
end
V3mt.__newindex = function()
	error("Vector3 is read-only; make a new one with Vector3.new", 2)
end
V3mt.__add = function(a, b)
	return v3(a.X + b.X, a.Y + b.Y, a.Z + b.Z)
end
V3mt.__sub = function(a, b)
	return v3(a.X - b.X, a.Y - b.Y, a.Z - b.Z)
end
V3mt.__mul = function(a, b)
	if type(a) == "number" then
		return v3(a * b.X, a * b.Y, a * b.Z)
	elseif type(b) == "number" then
		return v3(a.X * b, a.Y * b, a.Z * b)
	end
	return v3(a.X * b.X, a.Y * b.Y, a.Z * b.Z)
end
V3mt.__div = function(a, b)
	if type(b) == "number" then
		return v3(a.X / b, a.Y / b, a.Z / b)
	end
	return v3(a.X / b.X, a.Y / b.Y, a.Z / b.Z)
end
V3mt.__unm = function(a)
	return v3(-a.X, -a.Y, -a.Z)
end
V3mt.__eq = function(a, b)
	return a.X == b.X and a.Y == b.Y and a.Z == b.Z
end
V3mt.__tostring = function(v)
	return string.format("%g, %g, %g", round3(v.X), round3(v.Y), round3(v.Z))
end
function Vector3.new(x, y, z)
	return v3(tonumber(x) or 0, tonumber(y) or 0, tonumber(z) or 0)
end
function Vector3.Dot(a, b)
	return a.X * b.X + a.Y * b.Y + a.Z * b.Z
end
function Vector3.Cross(a, b)
	return v3(a.Y * b.Z - a.Z * b.Y, a.Z * b.X - a.X * b.Z, a.X * b.Y - a.Y * b.X)
end
function Vector3.Lerp(a, b, t)
	return v3(a.X + (b.X - a.X) * t, a.Y + (b.Y - a.Y) * t, a.Z + (b.Z - a.Z) * t)
end
function Vector3.Distance(a, b)
	return (a - b).Magnitude
end
Vector3.zero = v3(0, 0, 0)
Vector3.one = v3(1, 1, 1)
Vector3.xAxis = v3(1, 0, 0)
Vector3.yAxis = v3(0, 1, 0)
Vector3.zAxis = v3(0, 0, 1)

local Vector2 = {}
local V2mt = { __type = "Vector2" }
local function v2(x, y)
	return setmetatable({ X = x or 0, Y = y or 0 }, V2mt)
end
V2mt.__index = function(v, k)
	if k == "Magnitude" then
		return math.sqrt(v.X * v.X + v.Y * v.Y)
	elseif k == "x" or k == "y" then
		return rawget(v, string.upper(k))
	end
	return Vector2[k]
end
V2mt.__newindex = function()
	error("Vector2 is read-only", 2)
end
V2mt.__add = function(a, b)
	return v2(a.X + b.X, a.Y + b.Y)
end
V2mt.__sub = function(a, b)
	return v2(a.X - b.X, a.Y - b.Y)
end
V2mt.__mul = function(a, b)
	if type(a) == "number" then
		return v2(a * b.X, a * b.Y)
	elseif type(b) == "number" then
		return v2(a.X * b, a.Y * b)
	end
	return v2(a.X * b.X, a.Y * b.Y)
end
V2mt.__eq = function(a, b)
	return a.X == b.X and a.Y == b.Y
end
V2mt.__tostring = function(v)
	return string.format("%g, %g", round3(v.X), round3(v.Y))
end
function Vector2.new(x, y)
	return v2(tonumber(x) or 0, tonumber(y) or 0)
end
function Vector2.Lerp(a, b, t)
	return v2(a.X + (b.X - a.X) * t, a.Y + (b.Y - a.Y) * t)
end
Vector2.zero = v2(0, 0)

local Color3 = {}
local C3mt = { __type = "Color3" }
local function c3(r, g, b)
	return setmetatable({ R = math.clamp(r, 0, 1), G = math.clamp(g, 0, 1), B = math.clamp(b, 0, 1) }, C3mt)
end
C3mt.__index = function(c, k)
	if k == "r" or k == "g" or k == "b" then
		return rawget(c, string.upper(k))
	end
	return Color3[k]
end
C3mt.__newindex = function()
	error("Color3 is read-only", 2)
end
C3mt.__eq = function(a, b)
	return a.R == b.R and a.G == b.G and a.B == b.B
end
C3mt.__tostring = function(c)
	return Color3.ToHex(c)
end
function Color3.new(r, g, b)
	return c3(tonumber(r) or 0, tonumber(g) or 0, tonumber(b) or 0)
end
function Color3.fromRGB(r, g, b)
	return c3((tonumber(r) or 0) / 255, (tonumber(g) or 0) / 255, (tonumber(b) or 0) / 255)
end
function Color3.fromHex(hex)
	hex = string.gsub(tostring(hex), "#", "")
	if #hex == 3 then
		hex = string.gsub(hex, ".", "%0%0")
	end
	local r = tonumber(string.sub(hex, 1, 2), 16) or 0
	local g = tonumber(string.sub(hex, 3, 4), 16) or 0
	local b = tonumber(string.sub(hex, 5, 6), 16) or 0
	return c3(r / 255, g / 255, b / 255)
end
function Color3.fromHSV(h, s, v)
	local i = math.floor(h * 6)
	local f = h * 6 - i
	local p, q, t = v * (1 - s), v * (1 - f * s), v * (1 - (1 - f) * s)
	local m = i % 6
	if m == 0 then
		return c3(v, t, p)
	elseif m == 1 then
		return c3(q, v, p)
	elseif m == 2 then
		return c3(p, v, t)
	elseif m == 3 then
		return c3(p, q, v)
	elseif m == 4 then
		return c3(t, p, v)
	end
	return c3(v, p, q)
end
function Color3.ToHex(c)
	return string.format("#%02x%02x%02x", math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5))
end
function Color3.Lerp(a, b, t)
	return c3(a.R + (b.R - a.R) * t, a.G + (b.G - a.G) * t, a.B + (b.B - a.B) * t)
end

local UDim = {}
local Umt = { __type = "UDim" }
local function udim(s, o)
	return setmetatable({ Scale = s or 0, Offset = o or 0 }, Umt)
end
Umt.__index = UDim
Umt.__newindex = function()
	error("UDim is read-only", 2)
end
Umt.__eq = function(a, b)
	return a.Scale == b.Scale and a.Offset == b.Offset
end
Umt.__tostring = function(u)
	return string.format("%g, %g", u.Scale, u.Offset)
end
function UDim.new(s, o)
	return udim(tonumber(s) or 0, tonumber(o) or 0)
end

local UDim2 = {}
local U2mt = { __type = "UDim2" }
local function udim2(xs, xo, ys, yo)
	return setmetatable({ X = udim(xs, xo), Y = udim(ys, yo) }, U2mt)
end
U2mt.__index = function(u, k)
	if k == "Width" then
		return rawget(u, "X")
	elseif k == "Height" then
		return rawget(u, "Y")
	end
	return UDim2[k]
end
U2mt.__newindex = function()
	error("UDim2 is read-only", 2)
end
U2mt.__eq = function(a, b)
	return a.X == b.X and a.Y == b.Y
end
U2mt.__add = function(a, b)
	return udim2(a.X.Scale + b.X.Scale, a.X.Offset + b.X.Offset, a.Y.Scale + b.Y.Scale, a.Y.Offset + b.Y.Offset)
end
U2mt.__tostring = function(u)
	return string.format("{%g, %g}, {%g, %g}", u.X.Scale, u.X.Offset, u.Y.Scale, u.Y.Offset)
end
function UDim2.new(xs, xo, ys, yo)
	return udim2(tonumber(xs) or 0, tonumber(xo) or 0, tonumber(ys) or 0, tonumber(yo) or 0)
end
function UDim2.fromScale(x, y)
	return udim2(tonumber(x) or 0, 0, tonumber(y) or 0, 0)
end
function UDim2.fromOffset(x, y)
	return udim2(0, tonumber(x) or 0, 0, tonumber(y) or 0)
end
function UDim2.Lerp(a, b, t)
	local function l(p, q)
		return p + (q - p) * t
	end
	return udim2(l(a.X.Scale, b.X.Scale), l(a.X.Offset, b.X.Offset), l(a.Y.Scale, b.Y.Scale), l(a.Y.Offset, b.Y.Offset))
end

local TweenInfo = {}
function TweenInfo.new(time, style, direction, repeatCount, reverses, delayTime)
	return table.freeze({
		Time = tonumber(time) or 1,
		EasingStyle = style or "Quad",
		EasingDirection = direction or "Out",
		RepeatCount = tonumber(repeatCount) or 0,
		Reverses = reverses == true,
		DelayTime = tonumber(delayTime) or 0,
	})
end

local function typeOf(v)
	local mt = getmetatable(v)
	if type(mt) == "table" and rawget(mt, "__type") then
		return mt.__type
	end
	return type(v)
end

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------
local role = "server" -- "server" or "client"
local schema = nil
local classes = {} -- name -> { name, base, props (with inherited), events (set), isA (set), info }
local enums = {}
local byId = {} -- id -> instance
local D = {} -- instance -> internal data
local nextId = 1
local idPrefix = ""
local simTime = 0
local started = false
local localUserId = nil
local playerLang = "en"
local stringsTable = {}
local ops = {} -- operations for the host, flushed at the end of every call
local setIndex = {} -- id -> { prop -> index in ops }
local report -- forward: prints an error with the script's name

local function emit(op)
	ops[#ops + 1] = op
end

local flushMeshes -- forward: ProceduralMesh changes go out once per call
local flushImages -- forward: DynamicImage pixels go out once per call
local meshFullOp -- forward

local function flush()
	if flushMeshes then
		flushMeshes()
	end
	if flushImages then
		flushImages()
	end
	local out = ops
	ops = {}
	setIndex = {}
	if #out == 0 then
		return "[]"
	end
	return json.encode(out)
end

---------------------------------------------------------------------------
-- Scheduler: every script, event handler and task runs in its own coroutine
---------------------------------------------------------------------------
local waiting = {} -- { co, at, started }
local deferred = {}
local threadScript = setmetatable({}, { __mode = "k" }) -- co -> script instance (for errors)
local currentScript = nil

-- Runaway scripts. One that starts tasks without end (a "fork bomb") would recurse
-- through the app's own stack until it crashed, or eat all the memory. Tasks resumed
-- from inside tasks nest at most MAX_DEPTH deep (deeper ones run a moment later), and
-- in one call from the host a script's tasks are resumed at most BUDGET times: past that
-- that script is stopped, and says so in the output. Everything else goes on.
local guard = { depth = 0, count = {}, total = 0, MAX_DEPTH = 40, BUDGET = 10000, stopped = {} }

local function resume(co, ...)
	local script = threadScript[co]
	if script and guard.stopped[script] then
		pcall(coroutine.close, co)
		return false
	end
	local key = script or "runtime"
	local n = (guard.count[key] or 0) + 1
	guard.count[key] = n
	guard.total += 1
	if n > guard.BUDGET or guard.total > guard.BUDGET * 8 then
		if script and n > guard.BUDGET then
			guard.stopped[script] = true
			report("stopped: this script started more than " .. guard.BUDGET .. " tasks at once", script)
		end
		pcall(coroutine.close, co)
		return false
	end
	if guard.depth >= guard.MAX_DEPTH then
		deferred[#deferred + 1] = { co = co, args = table.pack(...) }
		return true
	end
	guard.depth += 1
	local prev = currentScript
	currentScript = script
	local ok, err = coroutine.resume(co, ...)
	currentScript = prev
	guard.depth -= 1
	if not ok then
		report(debug.traceback(co, tostring(err)), script)
	end
	return ok
end

local function spawnFn(fn, ...)
	local co = coroutine.create(fn)
	threadScript[co] = currentScript
	resume(co, ...)
	return co
end

local task = {}
function task.wait(t)
	local co = coroutine.running()
	t = tonumber(t) or 0
	local entry = { co = co, at = simTime + math.max(t, 0), started = simTime }
	waiting[#waiting + 1] = entry
	return coroutine.yield()
end
function task.spawn(fn, ...)
	if type(fn) == "thread" then
		resume(fn, ...)
		return fn
	end
	return spawnFn(fn, ...)
end
function task.defer(fn, ...)
	local co = type(fn) == "thread" and fn or coroutine.create(fn)
	if type(fn) ~= "thread" then
		threadScript[co] = currentScript
	end
	deferred[#deferred + 1] = { co = co, args = table.pack(...) }
	return co
end
function task.delay(t, fn, ...)
	local args = table.pack(...)
	local co = coroutine.create(function()
		task.wait(t)
		fn(table.unpack(args, 1, args.n))
	end)
	threadScript[co] = currentScript
	resume(co)
	return co
end
function task.cancel(co)
	for i = #waiting, 1, -1 do
		if waiting[i].co == co then
			table.remove(waiting, i)
		end
	end
	pcall(coroutine.close, co)
end

local function runDeferred()
	local rounds = 0
	while #deferred > 0 and rounds < 20 do
		rounds += 1
		local list = deferred
		deferred = {}
		for _, d in list do
			if coroutine.status(d.co) == "suspended" then
				resume(d.co, table.unpack(d.args, 1, d.args.n))
			end
		end
	end
end

local function runWaiting()
	if #waiting == 0 then
		return
	end
	local due = {}
	local keep = {}
	for _, w in waiting do
		if w.at <= simTime then
			due[#due + 1] = w
		else
			keep[#keep + 1] = w
		end
	end
	waiting = keep
	table.sort(due, function(a, b)
		return a.at < b.at
	end)
	for _, w in due do
		if coroutine.status(w.co) == "suspended" then
			resume(w.co, simTime - w.started)
		end
	end
end

---------------------------------------------------------------------------
-- Signals (events): :Connect, :Once, :Wait
---------------------------------------------------------------------------
local Signal = {}
Signal.__index = Signal
Signal.__type = "RBXScriptSignal"
local Connection = {}
Connection.__index = Connection

function Signal.new(name)
	return setmetatable({ _handlers = {}, _waiting = {}, _name = name }, Signal)
end
function Signal:Connect(fn)
	if type(fn) ~= "function" then
		error("Connect needs a function", 2)
	end
	local c = setmetatable({ Connected = true, _signal = self, _fn = fn, _script = currentScript }, Connection)
	table.insert(self._handlers, c)
	return c
end
function Signal:Once(fn)
	local c
	c = self:Connect(function(...)
		c:Disconnect()
		fn(...)
	end)
	return c
end
function Signal:Wait()
	local co = coroutine.running()
	table.insert(self._waiting, co)
	return coroutine.yield()
end
function Signal:_fire(...)
	local handlers = table.clone(self._handlers)
	for _, c in handlers do
		if c.Connected then
			local co = coroutine.create(c._fn)
			threadScript[co] = c._script
			resume(co, ...)
		end
	end
	if #self._waiting > 0 then
		local list = self._waiting
		self._waiting = {}
		for _, co in list do
			if coroutine.status(co) == "suspended" then
				resume(co, ...)
			end
		end
	end
end
function Signal:_clear()
	for _, c in self._handlers do
		c.Connected = false
	end
	self._handlers = {}
end
function Connection:Disconnect()
	if not self.Connected then
		return
	end
	self.Connected = false
	local list = self._signal._handlers
	for i, c in list do
		if c == self then
			table.remove(list, i)
			break
		end
	end
end
Connection.disconnect = Connection.Disconnect
Signal.connect = Signal.Connect
Signal.wait = Signal.Wait

---------------------------------------------------------------------------
-- Values <-> JSON (properties, remote arguments, places)
-- Vector3 {"$v3":[x,y,z]}, Vector2 {"$v2":[x,y]}, Color3 {"$c3":"#rrggbb"},
-- UDim2 {"$u2":[xs,xo,ys,yo]}, UDim {"$u":[s,o]}, Instance {"$i":"id"}
---------------------------------------------------------------------------
local InstMT -- forward
local function isInstance(v)
	return type(v) == "table" and getmetatable(v) == InstMT
end

local function encodeValue(v, depth)
	local t = typeOf(v)
	if t == "Vector3" then
		return { ["$v3"] = { v.X, v.Y, v.Z } }
	elseif t == "Vector2" then
		return { ["$v2"] = { v.X, v.Y } }
	elseif t == "Color3" then
		return { ["$c3"] = Color3.ToHex(v) }
	elseif t == "UDim2" then
		return { ["$u2"] = { v.X.Scale, v.X.Offset, v.Y.Scale, v.Y.Offset } }
	elseif t == "UDim" then
		return { ["$u"] = { v.Scale, v.Offset } }
	elseif isInstance(v) then
		return { ["$i"] = D[v].id }
	elseif t == "table" then
		depth = (depth or 0) + 1
		if depth > 8 then
			return nil
		end
		local out = {}
		local n = 0
		for k, val in v do
			n += 1
			if n > 1000 then
				break
			end
			local kt = type(k)
			if kt == "string" or kt == "number" then
				out[k] = encodeValue(val, depth)
			end
		end
		return out
	elseif t == "number" or t == "string" or t == "boolean" or t == "nil" then
		return v
	end
	return nil
end

local function decodeValue(v, depth)
	if type(v) ~= "table" then
		return v
	end
	if v["$v3"] then
		local a = v["$v3"]
		return v3(a[1] or 0, a[2] or 0, a[3] or 0)
	elseif v["$v2"] then
		local a = v["$v2"]
		return v2(a[1] or 0, a[2] or 0)
	elseif v["$c3"] then
		local c = v["$c3"]
		if type(c) == "table" then
			return c3(c[1] or 0, c[2] or 0, c[3] or 0)
		end
		return Color3.fromHex(c)
	elseif v["$u2"] then
		local a = v["$u2"]
		return udim2(a[1] or 0, a[2] or 0, a[3] or 0, a[4] or 0)
	elseif v["$u"] then
		local a = v["$u"]
		return udim(a[1] or 0, a[2] or 0)
	elseif v["$i"] then
		return byId[v["$i"]]
	end
	depth = (depth or 0) + 1
	if depth > 8 then
		return nil
	end
	local out = {}
	for k, val in v do
		if k ~= "__array" then
			out[k] = decodeValue(val, depth)
		end
	end
	return out
end

---------------------------------------------------------------------------
-- Classes (from classes.json, shared with Studio and the renderers)
---------------------------------------------------------------------------
local Methods = {} -- class name -> { method name -> function }
local later = {}

local function buildClasses(s)
	schema = s
	enums = s.enums or {}
	local raw = s.classes
	local function build(name)
		if classes[name] then
			return classes[name]
		end
		local r = raw[name]
		if not r then
			return nil
		end
		local info = { name = name, props = {}, events = {}, isA = { [name] = true }, raw = r }
		if r.base then
			local b = build(r.base)
			for k, p in b.props do
				info.props[k] = p
			end
			for k in b.events do
				info.events[k] = true
			end
			for k in b.isA do
				info.isA[k] = true
			end
			info.base = b
		end
		for k, p in r.props or {} do
			info.props[k] = p
		end
		for _, e in r.events or {} do
			info.events[e] = true
		end
		-- Per-class defaults (SpawnLocation is bigger and mint, etc.).
		info.overrides = r.overrides or {}
		classes[name] = info
		return info
	end
	for name in raw do
		build(name)
	end
end

local function defaultOf(info, key)
	local o = info.overrides[key]
	if o ~= nil then
		return decodeValue(o)
	end
	local p = info.props[key]
	if p then
		return decodeValue(p.default)
	end
	return nil
end

-- Converts what a script assigned into the property's type, or errors with a clear message.
local function coerce(info, key, p, v)
	local t = p.type
	if t == "number" then
		local n = tonumber(v)
		if n == nil then
			error(string.format("%s.%s must be a number", info.name, key), 3)
		end
		if p.min and n < p.min then
			n = p.min
		end
		if p.max and n > p.max then
			n = p.max
		end
		return n
	elseif t == "string" or t == "source" or t == "asset" or t == "sound" or t == "accessories" or t == "animation" then
		if v == nil then
			return ""
		end
		return tostring(v)
	elseif t == "bool" then
		return v == true
	elseif t == "Instance" then
		if v ~= nil and not isInstance(v) then
			error(string.format("%s.%s must be an Instance", info.name, key), 3)
		end
		if v ~= nil and p.ref_class then
			local target = D[v]
			if not target or target.destroyed or not target.class.isA[p.ref_class] then
				error(string.format("%s.%s must be a live %s", info.name, key, p.ref_class), 3)
			end
		end
		return v
	elseif string.sub(t, 1, 5) == "enum:" then
		local list = enums[string.sub(t, 6)] or {}
		v = tostring(v)
		for _, item in list do
			if item == v then
				return v
			end
		end
		error(string.format("%s.%s must be one of: %s", info.name, key, table.concat(list, ", ")), 3)
	else
		if typeOf(v) ~= t then
			error(string.format("%s.%s must be a %s (e.g. %s.new(...)), got %s", info.name, key, t, t, typeOf(v)), 3)
		end
		return v
	end
end

---------------------------------------------------------------------------
-- Instances
---------------------------------------------------------------------------
local Instance = {}
local DataModel -- the root (id "0")
local services = {}

InstMT = { __type = "Instance" }

local function newId()
	local id = idPrefix .. tostring(nextId)
	nextId += 1
	return id
end

local function create(className, id)
	local info = classes[className]
	if not info then
		error("unknown class " .. tostring(className), 3)
	end
	local inst = setmetatable({}, InstMT)
	id = id or newId()
	D[inst] = {
		id = id,
		class = info,
		name = className,
		props = {},
		children = {},
		parent = nil,
		signals = {},
		propSignals = {},
	}
	for k, p in info.props do
		if k ~= "Name" then
			D[inst].props[k] = defaultOf(info, k)
		end
	end
	byId[id] = inst
	return inst
end

local function getSignal(inst, name)
	local d = D[inst]
	local s = d.signals[name]
	if not s then
		s = Signal.new(name)
		d.signals[name] = s
		if name == "DescendantAdded" or name == "DescendantRemoving" or name == "AncestryChanged" then
			later.hierarchyEnabled = true
		end
	end
	return s
end

local function fireEvent(inst, name, ...)
	local s = D[inst] and D[inst].signals[name]
	if s then
		s:_fire(...)
	end
end

-- Where an instance lives decides who hears about it:
-- the server replicates everything under the DataModel except server-only services
-- and Scripts; a client renders everything under its DataModel.
local serverOnly = { ServerScriptService = true, ServerStorage = true }
local function inScope(inst)
	local d = D[inst]
	if not d then
		return false
	end
	local cur = inst
	while cur do
		local cd = D[cur]
		if cur == DataModel then
			return true
		end
		if role == "server" and (cd.class.name == "Script" or (cd.parent == DataModel and serverOnly[cd.class.name])) then
			return false
		end
		cur = cd.parent
	end
	return false
end

-- Properties the renderer never needs are kept off the wire.
local function wireProps(inst)
	local d = D[inst]
	local out = {}
	for k, v in d.props do
		local p = d.class.props[k]
		if p and not (p.type == "source" and d.class.name == "Script") then
			local def = defaultOf(d.class, k)
			if v ~= def and v ~= nil and (not p.ref_class or inScope(v)) then
				out[k] = encodeValue(v)
			end
		end
	end
	return out
end

local function emitNew(inst)
	local d = D[inst]
	emit({ o = "new", id = d.id, parent = d.parent and D[d.parent].id or nil, c = d.class.name, n = d.name, p = wireProps(inst) })
	if d.mesh and #d.mesh.t > 0 then
		emit(meshFullOp(inst))
	end
	for _, ch in d.children do
		if inScope(ch) then
			emitNew(ch)
		end
	end
end

local function emitSet(inst, key, value)
	local d = D[inst]
	local idx = setIndex[d.id] and setIndex[d.id][key]
	local spec = d.class.props[key]
	local v
	if not (spec and spec.ref_class) or inScope(value) then
		v = encodeValue(value)
	end
	if idx then
		ops[idx].v = v
		return
	end
	emit({ o = "set", id = d.id, k = key, v = v })
	setIndex[d.id] = setIndex[d.id] or {}
	setIndex[d.id][key] = #ops
end

local function firePropChanged(inst, key)
	local d = D[inst]
	fireEvent(inst, "Changed", key)
	local ps = d.propSignals[key]
	if ps then
		ps:_fire()
	end
end

local propHooks = {} -- class name -> { prop -> fn(inst) }

-- Internal property write. silent = don't tell the host (used for facts the host
-- already knows, like a player's own position).
local function setProp(inst, key, value, silent)
	local d = D[inst]
	local old = d.props[key]
	if old == value then
		return
	end
	local spec = d.class.props[key]
	if spec and spec.ref_class then
		later.trackTypedRef(inst, key, old, value)
	end
	d.props[key] = value
	if (key == "Position" or key == "Rotation") and d.class.isA.BasePart then
		-- When a part last moved: the anti-cheat's own footing check knows where parts
		-- were a moment ago; for ones moving now (lifts, platforms) it asks here.
		d.movedAt = simTime
	end
	if not silent and inScope(inst) then
		emitSet(inst, key, value)
	end
	firePropChanged(inst, key)
	local hooks = propHooks[d.class.name]
	if hooks and hooks[key] then
		hooks[key](inst)
	end
end

do
	local targets, pending, awaiting = {}, {}, {}

	local function unlink(index, target, owner, key)
		local group = index[target]
		local fields = group and group[owner]
		if fields then
			fields[key] = nil
			if next(fields) == nil then
				group[owner] = nil
				if next(group) == nil then
					index[target] = nil
				end
			end
		end
	end

	local function link(index, target, owner, key)
		local group = index[target] or {}
		local fields = group[owner] or {}
		fields[key] = true
		group[owner] = fields
		index[target] = group
	end

	function later.trackTypedRef(owner, key, old, value)
		if old then
			unlink(targets, old, owner, key)
		end
		if value then
			link(targets, value, owner, key)
		end
	end

	function later.dropPendingTyped(owner, key)
		local fields = pending[owner]
		local id = fields and fields[key]
		if id then
			unlink(awaiting, id, owner, key)
			fields[key] = nil
			if next(fields) == nil then
				pending[owner] = nil
			end
		end
	end

	function later.applyWireTyped(owner, key, spec, raw, silent)
		later.dropPendingTyped(owner, key)
		local id = type(raw) == "table" and raw["$i"]
		local target = type(id) == "string" and byId[id]
		local data = target and D[target]
		if data and data.class.isA[spec.ref_class] and not data.destroyed and inScope(target) then
			setProp(owner, key, target, silent)
			return
		end
		setProp(owner, key, nil, silent)
		if type(id) == "string" and #id > 0 and #id <= 64 and not data then
			local fields = pending[owner] or {}
			fields[key] = id
			pending[owner] = fields
			link(awaiting, id, owner, key)
		end
	end

	function later.resolveWireTyped(target)
		local data = D[target]
		local group = awaiting[data.id]
		if not group then
			return
		end
		for owner, fields in table.clone(group) do
			local d = D[owner]
			for key in table.clone(fields) do
				if pending[owner] and pending[owner][key] == data.id then
					later.dropPendingTyped(owner, key)
					local spec = d and d.class.props[key]
					if spec and spec.ref_class and not d.destroyed and data.class.isA[spec.ref_class] and inScope(target) then
						setProp(owner, key, target)
					end
				end
			end
		end
	end

	function later.syncTypedSubtree(inst)
		if next(targets) == nil and next(awaiting) == nil then
			return
		end
		if inScope(inst) then
			later.resolveWireTyped(inst)
		end
		for owner, fields in targets[inst] or {} do
			if inScope(owner) then
				for key in fields do
					emitSet(owner, key, inst)
				end
			end
		end
		for _, child in table.clone(D[inst].children) do
			later.syncTypedSubtree(child)
		end
	end

	function later.clearTypedRefs(inst)
		local d = D[inst]
		for key in table.clone(pending[inst] or {}) do
			later.dropPendingTyped(inst, key)
		end
		for key, value in d.props do
			local spec = d.class.props[key]
			if spec and spec.ref_class and value then
				unlink(targets, value, inst, key)
			end
		end
		for owner, fields in table.clone(targets[inst] or {}) do
			local other = D[owner]
			for key in table.clone(fields) do
				if other and not other.destroyed and other.props[key] == inst then
					setProp(owner, key, nil)
				end
			end
		end
		targets[inst] = nil
	end
end

local startScriptsIn -- forward: runs scripts that just became runnable
local toolMouse -- forward: the client's Mouse, handed to Tool.Equipped

-- A character is a Model with a Humanoid in it; a Tool inside one is being held.
local function isCharacter(m)
	local d = m and D[m]
	if not d or d.class.name ~= "Model" then
		return false
	end
	for _, ch in d.children do
		if D[ch].class.name == "Humanoid" then
			return true
		end
	end
	return false
end

-- Random.new(seed): a random number generator of its own (the same seed, the same numbers).
-- (In a block: the runtime's top level is out of room for more locals.)
do
local Random = {}
later.Random = Random
local RandomMT = { __type = "Random" }
RandomMT.__index = RandomMT
local randomCount = 0
function Random.new(seed)
	randomCount += 1
	local s = tonumber(seed) or (math.floor(os.clock() * 1e6) + math.random(1, 1e9) + randomCount * 7919)
	s = bit32.band(math.floor(math.abs(s)), 0xffffffff)
	if s == 0 then
		s = 0x9e3779b9
	end
	return setmetatable({ _s = s }, RandomMT)
end
local function nextRandom(self)
	-- xorshift32
	local x = self._s
	x = bit32.bxor(x, bit32.lshift(x, 13))
	x = bit32.bxor(x, bit32.rshift(x, 17))
	x = bit32.bxor(x, bit32.lshift(x, 5))
	self._s = x
	return x / 4294967296
end
function RandomMT:NextNumber(a, b)
	a = tonumber(a) or 0
	b = tonumber(b) or 1
	return a + (b - a) * nextRandom(self)
end
function RandomMT:NextInteger(a, b)
	a = math.floor(tonumber(a) or 0)
	b = math.floor(tonumber(b) or a)
	if b < a then
		a, b = b, a
	end
	return a + math.floor(nextRandom(self) * (b - a + 1))
end
function RandomMT:Shuffle(t)
	for i = #t, 2, -1 do
		local j = self:NextInteger(1, i)
		t[i], t[j] = t[j], t[i]
	end
end
end


do
	function later.hierarchyTree(inst)
		local out, stack = {}, { inst }
		while #stack > 0 do
			local node = table.remove(stack)
			out[#out + 1] = node
			local children = D[node].children
			for i = #children, 1, -1 do
				stack[#stack + 1] = children[i]
			end
		end
		return out
	end

	function later.hierarchyLocked(inst)
		if not later.hierarchyLockCount or later.hierarchyLockCount == 0 then
			return false
		end
		for _, member in later.hierarchyTree(inst) do
			if D[member].parentChanging then
				return true
			end
		end
		return false
	end

	function later.hierarchyRecipients(first, other, event)
		local shared, listeners = {}, {}
		while other do
			shared[other] = true
			other = D[other].parent
		end
		while first and not shared[first] do
			local signal = D[first].signals[event]
			if signal and (#signal._handlers > 0 or #signal._waiting > 0) then
				listeners[#listeners + 1] = signal
			end
			first = D[first].parent
		end
		return listeners
	end

	function later.hierarchyFire(listeners, members)
		for _, member in members do
			if not D[member].destroyed then
				for _, signal in listeners do
					signal:_fire(member)
				end
			end
		end
	end
end

local function setParent(inst, parent)
	local d = D[inst]
	if d.destroyed then
		error("can't set the Parent of a destroyed " .. d.class.name, 3)
	end
	if parent == d.parent then
		return
	end
	if d.parentChanging then
		error("can't change ancestry during DescendantRemoving", 3)
	end
	if parent ~= nil then
		local target = D[parent]
		if not isInstance(parent) or not target or target.destroyed then
			error("Parent must be a live Instance or nil", 3)
		end
		if target.parentChanging then
			error("can't change ancestry during DescendantRemoving", 3)
		end
		local cur = parent
		while cur do
			if cur == inst then
				error("can't make an instance its own ancestor", 3)
			end
			cur = D[cur].parent
		end
	end
	local before = inScope(inst)
	local old = d.parent
	local moved
	if later.hierarchyEnabled then
		moved = later.hierarchyTree(inst)
		for _, member in moved do
			if D[member].parentChanging then
				error("can't change ancestry during DescendantRemoving", 3)
			end
		end
		local removing = later.hierarchyRecipients(old, parent, "DescendantRemoving")
		if #removing > 0 then
			for _, member in moved do
				D[member].parentChanging = true
			end
			later.hierarchyLockCount = (later.hierarchyLockCount or 0) + 1
			later.hierarchyFire(removing, moved)
			later.hierarchyLockCount -= 1
			for _, member in moved do
				D[member].parentChanging = nil
			end
			if parent and D[parent].destroyed then
				return
			end
		end
	end
	if old then
		local list = D[old].children
		for i, ch in list do
			if ch == inst then
				table.remove(list, i)
				break
			end
		end
	end
	d.parent = parent
	if parent then
		table.insert(D[parent].children, inst)
	end
	local after = inScope(inst)
	if before and not after then
		emit({ o = "del", id = d.id })
	elseif after and not before then
		emitNew(inst)
	elseif after and before then
		emit({ o = "parent", id = d.id, parent = D[parent].id })
	end
	if before ~= after then
		later.syncTypedSubtree(inst)
	end
	if old then
		fireEvent(old, "ChildRemoved", inst)
	end
	if parent then
		fireEvent(parent, "ChildAdded", inst)
	end
	if moved then
		later.hierarchyFire(later.hierarchyRecipients(parent, old, "DescendantAdded"), moved)
		for _, member in moved do
			if not D[member].destroyed then
				fireEvent(member, "AncestryChanged", inst, parent)
			end
		end
	else
		fireEvent(inst, "AncestryChanged", inst, parent)
	end
	firePropChanged(inst, "Parent")
	if parent and started then
		startScriptsIn(inst)
	end
	if d.class.name == "Explosion" and role == "server" and not d.exploded and parent then
		local cur = parent
		while cur and cur ~= services.Workspace do
			cur = D[cur].parent
		end
		if cur then
			d.exploded = true
			task.defer(later.explode, inst)
		end
	end
	if d.class.name == "Tool" and old ~= parent then
		if isCharacter(old) then
			fireEvent(inst, "Unequipped")
		end
		if isCharacter(parent) then
			fireEvent(inst, "Equipped", role == "client" and toolMouse or nil)
		end
	end
end

local function getFullName(inst)
	local parts = {}
	local cur = inst
	while cur and cur ~= DataModel do
		table.insert(parts, 1, D[cur].name)
		cur = D[cur].parent
	end
	return table.concat(parts, ".")
end

local function destroy(inst)
	local d = D[inst]
	if not d or d.destroyed or d.destroying then
		return
	end
	if d.parentChanging or (later.hierarchyEnabled and later.hierarchyLocked(inst)) then
		error("can't destroy an instance during DescendantRemoving", 3)
	end
	d.destroying = true
	fireEvent(inst, "Destroying")
	for i = #d.children, 1, -1 do
		destroy(d.children[i])
	end
	if d.parent then
		setParent(inst, nil)
	end
	d.destroyed = true
	later.clearTypedRefs(inst)
	for _, s in d.signals do
		s:_clear()
	end
	for _, s in d.attributeSignals or {} do
		s:_clear()
	end
	byId[d.id] = nil
	if d.onDestroy then
		d.onDestroy()
	end
end

local function clone(inst)
	local copies, links = {}, {}
	local function copyTree(original)
		local d = D[original]
		local copy = create(d.class.name)
		copies[original] = copy
		local cd = D[copy]
		cd.name = d.name
		cd.attributes = d.attributes and table.clone(d.attributes)
		for k, v in d.props do
			local spec = d.class.props[k]
			if spec and spec.ref_class then
				table.insert(links, { owner = copy, key = k, target = v, refClass = spec.ref_class })
			else
				cd.props[k] = v
			end
		end
		if d.mesh then
			cd.mesh = { v = table.clone(d.mesh.v), c = table.clone(d.mesh.c), t = table.clone(d.mesh.t) }
		end
		for _, ch in d.children do
			local child = copyTree(ch)
			D[child].parent = copy
			table.insert(cd.children, child)
		end
		return copy
	end
	local copy = copyTree(inst)
	for _, ref in links do
		local target = copies[ref.target] or ref.target
		local d = D[target]
		if d and not d.destroyed and d.class.isA[ref.refClass] then
			setProp(ref.owner, ref.key, target, true)
		end
	end
	return copy
end

local function findMethod(info, key)
	local cur = info
	while cur do
		local m = Methods[cur.name]
		if m and m[key] ~= nil then
			return m[key]
		end
		cur = cur.base
	end
	return nil
end

local function findChild(inst, name)
	for _, ch in D[inst].children do
		if D[ch].name == name then
			return ch
		end
	end
	return nil
end

InstMT.__index = function(inst, key)
	local d = D[inst]
	if not d then
		error("this Instance was destroyed", 2)
	end
	if key == "Name" then
		return d.name
	elseif key == "Parent" then
		return d.parent
	elseif key == "ClassName" then
		return d.class.name
	elseif key == "AssemblyLinearVelocity" and d.class.isA.BasePart then
		return later.velocityOf(inst)
	end
	local v = d.props[key]
	if v ~= nil then
		return v
	end
	if d.class.props[key] then
		return nil
	end
	if d.class.events[key] then
		return getSignal(inst, key)
	end
	local m = findMethod(d.class, key)
	if m ~= nil then
		return m
	end
	if d.extra and d.extra[key] ~= nil then
		return d.extra[key]
	end
	local ch = findChild(inst, key)
	if ch then
		return ch
	end
	error(string.format("%s is not a valid member of %s \"%s\"", tostring(key), d.class.name, getFullName(inst)), 2)
end

InstMT.__newindex = function(inst, key, value)
	local d = D[inst]
	if not d then
		error("this Instance was destroyed", 2)
	end
	if key == "Name" then
		value = tostring(value)
		if d.name ~= value then
			d.name = value
			if inScope(inst) then
				emitSet(inst, "Name", value)
			end
			firePropChanged(inst, "Name")
		end
		return
	elseif key == "Parent" then
		setParent(inst, value)
		return
	elseif key == "AssemblyLinearVelocity" and d.class.isA.BasePart then
		if not isV3(value) then
			error("AssemblyLinearVelocity needs a Vector3", 2)
		end
		later.setVelocity(inst, value)
		return
	end
	local p = d.class.props[key]
	if p then
		if p.readonly then
			error(string.format("%s.%s can't be changed by scripts", d.class.name, key), 2)
		end
		local resolved = coerce(d.class, key, p, value)
		if p.ref_class then
			later.dropPendingTyped(inst, key)
		end
		setProp(inst, key, resolved)
		return
	end
	-- Callbacks such as RemoteFunction.OnServerInvoke.
	local cb = d.class.raw.callbacks
	if cb and table.find(cb, key) then
		d.extra = d.extra or {}
		d.extra[key] = value
		return
	end
	error(string.format("%s is not a valid member of %s", tostring(key), d.class.name), 2)
end

InstMT.__tostring = function(inst)
	local d = D[inst]
	return d and d.name or "<destroyed>"
end

local function descendants(inst, out)
	for _, ch in D[inst].children do
		out[#out + 1] = ch
		descendants(ch, out)
	end
	return out
end

do
	function later.copyAttributeValue(value)
		local mt = getmetatable(value)
		if mt == V3mt then
			return v3(value.X, value.Y, value.Z)
		elseif mt == V2mt then
			return v2(value.X, value.Y)
		elseif mt == C3mt then
			return c3(value.R, value.G, value.B)
		elseif mt == Umt then
			return udim(value.Scale, value.Offset)
		elseif mt == U2mt then
			return udim2(value.X.Scale, value.X.Offset, value.Y.Scale, value.Y.Offset)
		end
		return value
	end
end

Methods.Instance = {
	FindFirstChild = function(self, name, recursive)
		if recursive then
			for _, ch in descendants(self, {}) do
				if D[ch].name == name then
					return ch
				end
			end
			return nil
		end
		return findChild(self, name)
	end,
	FindFirstChildOfClass = function(self, className)
		for _, ch in D[self].children do
			if D[ch].class.name == className then
				return ch
			end
		end
		return nil
	end,
	FindFirstChildWhichIsA = function(self, className, recursive)
		local list = recursive and descendants(self, {}) or D[self].children
		for _, ch in list do
			if D[ch].class.isA[className] then
				return ch
			end
		end
		return nil
	end,
	FindFirstAncestor = function(self, name)
		local cur = D[self].parent
		while cur do
			if D[cur].name == name then
				return cur
			end
			cur = D[cur].parent
		end
		return nil
	end,
	FindFirstAncestorOfClass = function(self, className)
		local cur = D[self].parent
		while cur do
			if D[cur].class.name == className then
				return cur
			end
			cur = D[cur].parent
		end
		return nil
	end,
	FindFirstAncestorWhichIsA = function(self, className)
		local cur = D[self].parent
		while cur do
			if D[cur].class.isA[className] then
				return cur
			end
			cur = D[cur].parent
		end
		return nil
	end,
	WaitForChild = function(self, name, timeout)
		local found = findChild(self, name)
		if found then
			return found
		end
		local limit = tonumber(timeout)
		local start = simTime
		local warned = false
		while true do
			task.wait()
			found = D[self] and findChild(self, name)
			if found then
				return found
			end
			if limit and simTime - start >= limit then
				return nil
			end
			if not limit and not warned and simTime - start > 5 then
				warned = true
				emit({ o = "print", level = "warn", msg = string.format('Still waiting for "%s" in %s', name, getFullName(self)) })
			end
		end
	end,
	GetChildren = function(self)
		return table.clone(D[self].children)
	end,
	GetDescendants = function(self)
		return descendants(self, {})
	end,
	IsA = function(self, className)
		return D[self].class.isA[className] == true
	end,
	IsDescendantOf = function(self, other)
		local cur = D[self].parent
		while cur do
			if cur == other then
				return true
			end
			cur = D[cur].parent
		end
		return false
	end,
	IsAncestorOf = function(self, other)
		return isInstance(other) and Methods.Instance.IsDescendantOf(other, self)
	end,
	GetFullName = function(self)
		return getFullName(self)
	end,
	Destroy = function(self)
		if D[self].class.raw.service or D[self].class.name == "Player" then
			error("can't destroy " .. D[self].class.name, 2)
		end
		destroy(self)
	end,
	Remove = function(self)
		setParent(self, nil)
	end,
	Clone = function(self)
		if D[self].class.raw.service or D[self].class.raw.runtime then
			error("can't clone " .. D[self].class.name, 2)
		end
		return clone(self)
	end,
	ClearAllChildren = function(self)
		for _, ch in table.clone(D[self].children) do
			if not D[ch].class.raw.service then
				destroy(ch)
			end
		end
	end,
	GetPropertyChangedSignal = function(self, prop)
		local d = D[self]
		local s = d.propSignals[prop]
		if not s then
			s = Signal.new(prop)
			d.propSignals[prop] = s
		end
		return s
	end,
	SetAttribute = function(self, name, value)
		local d = D[self]
		local key = tostring(name)
		d.attributes = d.attributes or {}
		local old = d.attributes[key]
		d.attributes[key] = later.copyAttributeValue(value)
		fireEvent(self, "Changed", key)
		if old ~= value then
			fireEvent(self, "AttributeChanged", key)
			local signal = d.attributeSignals and d.attributeSignals[key]
			if signal then
				signal:_fire()
			end
		end
	end,
	GetAttribute = function(self, name)
		local attrs = D[self].attributes
		return later.copyAttributeValue(attrs and attrs[tostring(name)])
	end,
	GetAttributes = function(self)
		local out = {}
		for key, value in D[self].attributes or {} do
			out[key] = later.copyAttributeValue(value)
		end
		return out
	end,
	GetAttributeChangedSignal = function(self, name)
		local d = D[self]
		local key = tostring(name)
		d.attributeSignals = d.attributeSignals or {}
		local signal = d.attributeSignals[key]
		if not signal then
			signal = Signal.new(key)
			d.attributeSignals[key] = signal
		end
		return signal
	end,
}

local creatable = function(name)
	local info = classes[name]
	return info and info.raw.creatable == true
end

function Instance.new(className, parent)
	if not creatable(className) then
		error(string.format("can't create a %s with Instance.new", tostring(className)), 2)
	end
	local inst = create(className)
	if parent ~= nil then
		setParent(inst, parent)
	end
	return inst
end

-- Enum.Material.Neon == "Neon": enum values are plain strings, so both work.
local Enum = setmetatable({}, {
	__index = function(_, name)
		if name == "KeyCode" then
			local t = table.clone(later.keyCodes)
			t.GetEnumItems = function()
				return table.clone(later.keyNames)
			end
			return table.freeze(t)
		end
		local list = enums[name] or later.inputEnums[name]
		if not list then
			error("no enum named " .. tostring(name), 2)
		end
		local t = {}
		for _, v in list do
			t[v] = v
		end
		t.GetEnumItems = function()
			return table.clone(list)
		end
		return table.freeze(t)
	end,
})

---------------------------------------------------------------------------
-- Services that aren't instances in the place file
---------------------------------------------------------------------------
local RunService = { Heartbeat = Signal.new("Heartbeat"), Stepped = Signal.new("Stepped") }
function RunService:IsServer()
	return role == "server"
end
function RunService:IsClient()
	return role == "client"
end
function RunService:IsStudio()
	return false
end

-- The cursor and pointer-lock settings scripts can change (LocalScripts only).
local mouseSettings = { MouseIcon = "", MouseIconEnabled = true, MouseBehavior = "Default" }
-- Where the pointer is, fed by the host: screen X/Y and what's under it in the world.
local mouseState = { x = 0, y = 0, hit = v3(0, 0, 0), target = nil, origin = v3(0, 0, 0), dir = v3(0, 0, -1) }

local UIS = {
	InputBegan = Signal.new("InputBegan"),
	InputEnded = Signal.new("InputEnded"),
	InputChanged = Signal.new("InputChanged"),
	TouchEnabled = false,
	KeyboardEnabled = false,
	MouseEnabled = false,
	_down = {},
}
function UIS:IsKeyDown(key)
	return UIS._down[tostring(key)] == true
end
function UIS:IsMouseButtonPressed(button)
	return UIS._down[tostring(button)] == true
end
function UIS:GetMouseLocation()
	return v2(mouseState.x, mouseState.y)
end

local function emitMouseSettings()
	if role == "client" then
		emit({ o = "mouse", icon = mouseSettings.MouseIcon, enabled = mouseSettings.MouseIconEnabled, behavior = mouseSettings.MouseBehavior })
	end
end

local function setMouseSetting(key, value, level)
	if key == "MouseIcon" then
		value = value == nil and "" or tostring(value)
	elseif key == "MouseIconEnabled" then
		if type(value) ~= "boolean" then
			error("MouseIconEnabled must be true or false", level)
		end
	elseif key == "MouseBehavior" then
		value = tostring(value)
		if not table.find(enums.MouseBehavior, value) then
			error('MouseBehavior must be "Default", "LockCenter" or "LockCurrentPosition"', level)
		end
	else
		error(tostring(key) .. " is not a valid member of UserInputService", level)
	end
	if mouseSettings[key] ~= value then
		mouseSettings[key] = value
		emitMouseSettings()
	end
end

local UserInputService = setmetatable({}, {
	__index = function(_, key)
		if mouseSettings[key] ~= nil then
			return mouseSettings[key]
		end
		return UIS[key]
	end,
	__newindex = function(_, key, value)
		setMouseSetting(key, value, 3)
	end,
	__tostring = function()
		return "UserInputService"
	end,
})

-- Gamepads, TV remotes and the device: UserInputService's extra members, Enum.KeyCode
-- (Roblox names; each is the same string the host sends, so `input.KeyCode == "E"` and
-- `== Enum.KeyCode.E` both work), ContextActionService and GuiService.
do
	UIS.GamepadEnabled = false
	UIS.VREnabled = false
	UIS.PreferredInput = "KeyboardAndMouse"
	UIS._platform = "Windows"
	UIS._last = "Keyboard"
	UIS._tv = false
	UIS.LastInputTypeChanged = Signal.new("LastInputTypeChanged")
	UIS.GamepadConnected = Signal.new("GamepadConnected")
	UIS.GamepadDisconnected = Signal.new("GamepadDisconnected")
	function UIS:GetPlatform()
		return UIS._platform
	end
	function UIS:GetLastInputType()
		return UIS._last
	end
	function UIS:GetConnectedGamepads()
		return UIS.GamepadEnabled and { "Gamepad1" } or {}
	end
	function UIS:GetGamepadConnected(gamepad)
		return UIS.GamepadEnabled and tostring(gamepad) == "Gamepad1"
	end
	function UIS:IsGamepadButtonDown(_gamepad, key)
		return UIS._down[tostring(key)] == true
	end
	function UIS:GetNavigationGamepads()
		return UIS:GetConnectedGamepads()
	end

	-- Roblox's KeyCode names -> the key names the host sends (Godot's).
	local keys = {
		Zero = "0", One = "1", Two = "2", Three = "3", Four = "4", Five = "5", Six = "6", Seven = "7", Eight = "8", Nine = "9",
		Space = "Space", Return = "Enter", KeypadEnter = "Kp Enter", Escape = "Escape", Tab = "Tab", Backspace = "Backspace",
		LeftShift = "Shift", RightShift = "Shift", LeftControl = "Ctrl", RightControl = "Ctrl", LeftAlt = "Alt", RightAlt = "Alt",
		LeftSuper = "Meta", RightSuper = "Meta", CapsLock = "CapsLock",
		Up = "Up", Down = "Down", Left = "Left", Right = "Right",
		Insert = "Insert", Delete = "Delete", Home = "Home", End = "End", PageUp = "PageUp", PageDown = "PageDown",
		Backquote = "QuoteLeft", Minus = "Minus", Equals = "Equal", LeftBracket = "BracketLeft", RightBracket = "BracketRight",
		BackSlash = "BackSlash", Semicolon = "Semicolon", Quote = "Apostrophe", Comma = "Comma", Period = "Period", Slash = "Slash",
		Unknown = "Unknown",
	}
	for c in string.gmatch("ABCDEFGHIJKLMNOPQRSTUVWXYZ", ".") do
		keys[c] = c
	end
	for i = 1, 12 do
		keys["F" .. i] = "F" .. i
	end
	for i = 0, 9 do
		keys["Keypad" .. ({ "Zero", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine" })[i + 1]] = "Kp " .. i
	end
	for _, b in { "ButtonA", "ButtonB", "ButtonX", "ButtonY", "ButtonL1", "ButtonR1", "ButtonL2", "ButtonR2", "ButtonL3",
		"ButtonR3", "ButtonStart", "ButtonSelect", "DPadUp", "DPadDown", "DPadLeft", "DPadRight", "Thumbstick1", "Thumbstick2" } do
		keys[b] = b
	end
	later.keyCodes = keys
	local keyNames = {}
	for k in keys do
		table.insert(keyNames, k)
	end
	table.sort(keyNames)
	later.keyNames = keyNames
	-- Enums that are plain names (Enum.X.Y == "Y"), kept here with the input code.
	later.inputEnums = {
		UserInputType = { "Keyboard", "MouseButton1", "MouseButton2", "MouseButton3", "MouseWheel", "MouseMovement", "Touch", "Gamepad1", "TextInput", "None" },
		UserInputState = { "Begin", "Change", "End", "Cancel", "None" },
		ContextActionResult = { "Sink", "Pass" },
		Platform = { "Windows", "OSX", "IOS", "Android", "AndroidTV", "Linux", "MetaOS", "None" },
		PreferredInput = { "KeyboardAndMouse", "Gamepad", "Touch" },
		UserCFrame = { "Head", "LeftHand", "RightHand", "Floor" },
		RaycastFilterType = { "Exclude", "Include" },
	}

	-- ContextActionService: a function bound to keys, gamepad buttons or input types (and on
	-- phones, an on-screen button). Bound inputs reach it before UserInputService; returning
	-- Enum.ContextActionResult.Pass lets them through. A bound key also stops the game's own
	-- use of it (jump, emotes...).
	local bound = {} -- name -> { fn, inputs = {..}, touch, title, image, position, priority, order }
	local order = 0
	local function changed()
		if role ~= "client" then
			return
		end
		local inputs, buttons = {}, {}
		for name, b in bound do
			for _, i in b.inputs do
				inputs[i] = true
			end
			if b.touch then
				table.insert(buttons, { name = name, title = b.title or "", image = b.image or "",
					position = b.position and { b.position.X.Scale, b.position.X.Offset, b.position.Y.Scale, b.position.Y.Offset } or nil })
			end
		end
		local list = {}
		for i in inputs do
			table.insert(list, i)
		end
		table.sort(list)
		table.sort(buttons, function(a, b2)
			return a.name < b2.name
		end)
		emit({ o = "cas", keys = list, buttons = buttons })
	end
	local function bind(name, fn, touch, priority, ...)
		name = tostring(name)
		if type(fn) ~= "function" then
			error("BindAction: the second argument must be a function", 3)
		end
		local inputs = {}
		for _, i in { ... } do
			table.insert(inputs, tostring(i))
		end
		order += 1
		bound[name] = { fn = fn, inputs = inputs, touch = touch == true, priority = priority, order = order }
		changed()
	end
	local CAS = {}
	function CAS:BindAction(name, fn, createTouchButton, ...)
		bind(name, fn, createTouchButton, 2000, ...)
	end
	function CAS:BindActionAtPriority(name, fn, createTouchButton, priority, ...)
		bind(name, fn, createTouchButton, tonumber(priority) or 2000, ...)
	end
	function CAS:UnbindAction(name)
		if bound[tostring(name)] then
			bound[tostring(name)] = nil
			changed()
		end
	end
	function CAS:UnbindAllActions()
		table.clear(bound)
		changed()
	end
	function CAS:GetBoundActionInfo(name)
		local b = bound[tostring(name)]
		if not b then
			return {}
		end
		return { inputTypes = table.clone(b.inputs), createTouchButton = b.touch, priorityLevel = b.priority, title = b.title, image = b.image }
	end
	function CAS:GetAllBoundActionInfo()
		local out = {}
		for name in bound do
			out[name] = CAS:GetBoundActionInfo(name)
		end
		return out
	end
	local function setter(field)
		return function(_, name, value)
			local b = bound[tostring(name)]
			if b then
				b[field] = value
				changed()
			end
		end
	end
	CAS.SetTitle = setter("title")
	CAS.SetImage = setter("image")
	CAS.SetPosition = setter("position")
	CAS.SetDescription = setter("description")
	function CAS:GetButton()
		return nil
	end
	-- Called for every input before UserInputService: true when an action sank it.
	later.casInput = function(input, state)
		local hits = {}
		for name, b in bound do
			if table.find(b.inputs, input.KeyCode) or table.find(b.inputs, input.UserInputType) then
				table.insert(hits, { name = name, b = b })
			end
		end
		table.sort(hits, function(x, y)
			if x.b.priority ~= y.b.priority then
				return x.b.priority > y.b.priority
			end
			return x.b.order > y.b.order
		end)
		for _, h in hits do
			local ok, result = pcall(h.b.fn, h.name, state, input)
			if not ok then
				report(result)
			end
			if result ~= "Pass" then
				return true
			end
		end
		return false
	end
	-- The on-screen button of an action was pressed or let go (phones).
	later.casTouch = function(name, down)
		local b = bound[tostring(name)]
		if not b then
			return
		end
		local input = table.freeze({ KeyCode = "Unknown", UserInputType = "Touch", Position = v3(0, 0, 0), Delta = v3(0, 0, 0), UserInputState = down and "Begin" or "End" })
		local ok, err = pcall(b.fn, tostring(name), down and "Begin" or "End", input)
		if not ok then
			report(err)
		end
	end
	later.ContextActionService = setmetatable(CAS, { __tostring = function()
		return "ContextActionService"
	end })

	-- GuiService: whether the game is on a TV (big text, a remote).
	local GuiService = {}
	function GuiService:IsTenFootInterface()
		return UIS._tv
	end
	later.GuiService = setmetatable(GuiService, { __tostring = function()
		return "GuiService"
	end })
end

-- Player:GetMouse(): the pointer as an object (Hit, Target, Button1Down...).
local mouseSignals = {}
for _, name in { "Button1Down", "Button1Up", "Button2Down", "Button2Up", "Move", "WheelForward", "WheelBackward" } do
	mouseSignals[name] = Signal.new(name)
end
local Mouse = setmetatable({}, {
	__index = function(_, key)
		if key == "Hit" then
			return mouseState.hit
		elseif key == "Target" then
			local t = mouseState.target
			return t and D[t] and not D[t].destroyed and t or nil
		elseif key == "X" then
			return mouseState.x
		elseif key == "Y" then
			return mouseState.y
		elseif key == "Origin" then
			return mouseState.origin
		elseif key == "UnitRay" then
			return table.freeze({ Origin = mouseState.origin, Direction = mouseState.dir })
		elseif key == "Icon" then
			return mouseSettings.MouseIcon
		elseif mouseSignals[key] then
			return mouseSignals[key]
		end
		error(tostring(key) .. " is not a valid member of Mouse", 2)
	end,
	__newindex = function(_, key, value)
		if key ~= "Icon" then
			error(tostring(key) .. " can't be set on Mouse", 2)
		end
		setMouseSetting("MouseIcon", value, 3)
	end,
	__tostring = function()
		return "Mouse"
	end,
})
toolMouse = Mouse

-- Place translations: Strings.get("coins", 5) -> "Монеты: 5" for a Russian player.
local Strings = {}
function Strings.get(key, ...)
	local entry = stringsTable[key]
	local text = key
	if type(entry) == "table" then
		text = entry[playerLang] or entry.en or entry._default or key
		for _, v in entry do
			if text == key and type(v) == "string" then
				text = v
			end
		end
	end
	local args = table.pack(...)
	for i = 1, args.n do
		text = string.gsub(text, "{" .. (i - 1) .. "}", tostring(args[i]))
	end
	return text
end
function Strings.forPlayer(player, key, ...)
	local lang = isInstance(player) and D[player].props.Language or playerLang
	local prev = playerLang
	playerLang = lang
	local text = Strings.get(key, ...)
	playerLang = prev
	return text
end
local LocalizationService = {}
function LocalizationService:GetString(key, ...)
	return Strings.get(key, ...)
end

local easing = {
	Linear = function(t)
		return t
	end,
	Quad = function(t)
		return t * t
	end,
	Cubic = function(t)
		return t * t * t
	end,
	Sine = function(t)
		return 1 - math.cos(t * math.pi / 2)
	end,
	Back = function(t)
		return t * t * (2.70158 * t - 1.70158)
	end,
	Bounce = function(t)
		t = 1 - t
		local v
		if t < 1 / 2.75 then
			v = 7.5625 * t * t
		elseif t < 2 / 2.75 then
			t -= 1.5 / 2.75
			v = 7.5625 * t * t + 0.75
		elseif t < 2.5 / 2.75 then
			t -= 2.25 / 2.75
			v = 7.5625 * t * t + 0.9375
		else
			t -= 2.625 / 2.75
			v = 7.5625 * t * t + 0.984375
		end
		return 1 - v
	end,
	Elastic = function(t)
		if t == 0 or t == 1 then
			return t
		end
		return -(2 ^ (10 * (t - 1))) * math.sin((t - 1.075) * (2 * math.pi) / 0.3)
	end,
}
local function ease(style, dir, t)
	local f = easing[style] or easing.Quad
	if dir == "In" then
		return f(t)
	elseif dir == "Out" then
		return 1 - f(1 - t)
	end
	if t < 0.5 then
		return f(t * 2) / 2
	end
	return 1 - f((1 - t) * 2) / 2
end
local function lerpValue(a, b, t)
	local ty = typeOf(a)
	if ty == "number" then
		return a + (b - a) * t
	elseif ty == "Vector3" or ty == "Vector2" or ty == "Color3" or ty == "UDim2" then
		return a:Lerp(b, t)
	end
	return t < 1 and a or b
end

local tweens = {}
local TweenService = {}
function TweenService:Create(inst, info, goals)
	if not isInstance(inst) then
		error("TweenService:Create needs an Instance", 2)
	end
	info = info or TweenInfo.new()
	local tw = { Instance = inst, TweenInfo = info, PlaybackState = "Begin", Completed = Signal.new("Completed") }
	function tw.Play(selfTw)
		selfTw._from = {}
		for k in goals do
			selfTw._from[k] = inst[k]
		end
		selfTw._t = -info.DelayTime
		selfTw._repeats = info.RepeatCount
		selfTw._back = false
		selfTw.PlaybackState = "Playing"
		tweens[selfTw] = true
	end
	function tw.Cancel(selfTw)
		tweens[selfTw] = nil
		selfTw.PlaybackState = "Cancelled"
	end
	function tw.Pause(selfTw)
		tweens[selfTw] = nil
		selfTw.PlaybackState = "Paused"
	end
	function tw._step(selfTw, dt)
		selfTw._t += dt
		if selfTw._t < 0 then
			return
		end
		local a = math.clamp(selfTw._t / math.max(info.Time, 0.001), 0, 1)
		local k = ease(info.EasingStyle, info.EasingDirection, selfTw._back and 1 - a or a)
		if not D[inst] or D[inst].destroyed then
			tweens[selfTw] = nil
			return
		end
		for key, goal in goals do
			inst[key] = lerpValue(selfTw._from[key], goal, k)
		end
		if a >= 1 then
			if info.Reverses and not selfTw._back then
				selfTw._back = true
				selfTw._t = 0
			elseif selfTw._repeats ~= 0 then
				selfTw._repeats -= 1
				selfTw._back = false
				selfTw._t = 0
			else
				tweens[selfTw] = nil
				selfTw.PlaybackState = "Completed"
				selfTw.Completed:_fire("Completed")
			end
		end
	end
	return tw
end

---------------------------------------------------------------------------
-- Class methods
---------------------------------------------------------------------------
local pendingInvokes = {} -- rid -> thread
local nextRid = 1

local function packArgs(...)
	local n = select("#", ...)
	local out = { __array = n == 0 or nil }
	for i = 1, n do
		out[i] = encodeValue((select(i, ...)))
	end
	return out
end
local function unpackArgs(list)
	local out = {}
	local n = 0
	for i, v in list or {} do
		if type(i) == "number" then
			out[i] = decodeValue(v)
			n = math.max(n, i)
		end
	end
	return table.unpack(out, 1, n)
end

local function userIdOf(player)
	if not isInstance(player) or D[player].class.name ~= "Player" then
		error("expected a Player", 3)
	end
	return D[player].props.UserId
end

Methods.RemoteEvent = {
	FireServer = function(self, ...)
		if role ~= "client" then
			error("FireServer can only be called from a LocalScript", 2)
		end
		emit({ o = "fire", id = D[self].id, args = packArgs(...) })
	end,
	FireClient = function(self, player, ...)
		if role ~= "server" then
			error("FireClient can only be called from a Script", 2)
		end
		emit({ o = "fire", id = D[self].id, to = userIdOf(player), args = packArgs(...) })
	end,
	FireAllClients = function(self, ...)
		if role ~= "server" then
			error("FireAllClients can only be called from a Script", 2)
		end
		emit({ o = "fire", id = D[self].id, to = "all", args = packArgs(...) })
	end,
}
Methods.RemoteFunction = {
	InvokeServer = function(self, ...)
		if role ~= "client" then
			error("InvokeServer can only be called from a LocalScript", 2)
		end
		local rid = nextRid
		nextRid += 1
		pendingInvokes[rid] = coroutine.running()
		emit({ o = "invoke", id = D[self].id, rid = rid, args = packArgs(...) })
		local ok, result = coroutine.yield()
		if not ok then
			error(result, 2)
		end
		return unpackArgs(result)
	end,
}
Methods.BindableEvent = {
	Fire = function(self, ...)
		fireEvent(self, "Event", ...)
	end,
}
Methods.Sound = {
	Play = function(self)
		setProp(self, "Playing", true)
		if inScope(self) then
			emit({ o = "sound", id = D[self].id })
		end
	end,
	Stop = function(self)
		setProp(self, "Playing", false)
		if inScope(self) then
			emit({ o = "sound_stop", id = D[self].id })
		end
	end,
}
Methods.Model = {
	TranslateBy = function(self, delta)
		if not isV3(delta) or not (math.abs(delta.X) < math.huge and math.abs(delta.Y) < math.huge and math.abs(delta.Z) < math.huge) then
			error("TranslateBy expects a finite Vector3", 2)
		end
		if delta.X == 0 and delta.Y == 0 and delta.Z == 0 then
			return
		end
		for _, part in descendants(self, {}) do
			local c = D[part].class
			if c.isA.BasePart or c.name == "Text3D" or c.name == "Rig" or c.name == "ProceduralMesh" then
				part.Position = D[part].props.Position + delta
			end
		end
	end,
	-- Moves every part of the model so that its center lands on `pos`.
	MoveTo = function(self, pos)
		local parts = {}
		for _, v in descendants(self, {}) do
			if D[v].class.isA.BasePart or D[v].class.name == "Text3D" then
				parts[#parts + 1] = v
			end
		end
		if #parts == 0 then
			return
		end
		local sum = v3(0, 0, 0)
		for _, p in parts do
			sum += D[p].props.Position
		end
		local delta = pos - sum / #parts
		for _, p in parts do
			p.Position = D[p].props.Position + delta
		end
	end,
	GetCenter = function(self)
		local sum, n = v3(0, 0, 0), 0
		for _, v in descendants(self, {}) do
			if D[v].class.isA.BasePart then
				sum += D[v].props.Position
				n += 1
			end
		end
		return n > 0 and sum / n or sum
	end,
}

---------------------------------------------------------------------------
-- Raycasts and area queries (plain math over the parts: same answer on server and client)
---------------------------------------------------------------------------
-- A part's rotation (degrees) as a row-major 3x3 matrix, in the renderer's Y * X * Z order.
-- Vehicles: a VehicleSeat drives the Model it's in (or only itself, out on its own).
do
	-- The Model a VehicleSeat drives (nil: the seat alone).
	function later.vehicleModel(vs)
		local cur = D[vs].parent
		while cur and D[cur] and cur ~= services.Workspace do
			if D[cur].class.name == "Model" then
				return cur
			end
			cur = D[cur].parent
		end
		return nil
	end
	-- The VehicleSeat a seat rides with: itself, or the one in the same Model.
	function later.vehicleOf(seat)
		if D[seat].class.name == "VehicleSeat" then
			return seat
		end
		local model = later.vehicleModel(seat)
		if model then
			for _, d in descendants(model, {}) do
				if D[d].class.name == "VehicleSeat" then
					return d
				end
			end
		end
		return nil
	end
	local function userOf(hum)
		local d = hum and D[hum]
		if not d or d.destroyed or not d.parent then
			return nil
		end
		local player = Methods.Players.GetPlayerFromCharacter(nil, d.parent)
		return player and D[player].props.UserId
	end
	-- Someone sat down or got up somewhere in a vehicle: the server learns who drives it
	-- (only they may move it) and who rides along (their movement is the vehicle's).
	function later.vehicleChanged(seat)
		if role ~= "server" then
			return
		end
		local vs = later.vehicleOf(seat)
		if not vs then
			return
		end
		local model = later.vehicleModel(vs)
		local riders = {}
		for _, s in model and descendants(model, {}) or { vs } do
			if D[s].class.isA.Seat then
				local uid = userOf(D[s].props.Occupant)
				if uid then
					table.insert(riders, uid)
				end
			end
		end
		local driver = userOf(D[vs].props.Occupant) or 0
		if driver == 0 then
			for _, k in { "Throttle", "Steer", "ThrottleFloat", "SteerFloat" } do
				setProp(vs, k, 0)
			end
		end
		emit({ o = "vehicle", id = D[vs].id, driver = driver, riders = riders, max = D[vs].props.MaxSpeed })
	end
end

local function rotMatrix(r)
	local x, y, z = math.rad(r.X), math.rad(r.Y), math.rad(r.Z)
	local cx, sx, cy, sy, cz, sz = math.cos(x), math.sin(x), math.cos(y), math.sin(y), math.cos(z), math.sin(z)
	local a11, a12, a13 = cy, sy * sx, sy * cx
	local a21, a22, a23 = 0, cx, -sx
	local a31, a32, a33 = -sy, cy * sx, cy * cx
	return {
		a11 * cz + a12 * sz, -a11 * sz + a12 * cz, a13,
		a21 * cz + a22 * sz, -a21 * sz + a22 * cz, a23,
		a31 * cz + a32 * sz, -a31 * sz + a32 * cz, a33,
	}
end

-- Moves a vehicle so its VehicleSeat is at `pos` turned `rot` (degrees): every part of its
-- Model goes along, keeping its place on the vehicle (quietly: the apps move it themselves).
do
	local function mul(a, b)
		local out = {}
		for r = 0, 2 do
			for c = 1, 3 do
				out[r * 3 + c] = a[r * 3 + 1] * b[c] + a[r * 3 + 2] * b[3 + c] + a[r * 3 + 3] * b[6 + c]
			end
		end
		return out
	end
	local function transposed(m)
		return { m[1], m[4], m[7], m[2], m[5], m[8], m[3], m[6], m[9] }
	end
	-- Back to degrees in the same Y * X * Z order as rotMatrix.
	local function eulerOf(m)
		local sx = math.clamp(-m[6], -1, 1)
		local x, y, z = math.asin(sx), 0, 0
		if math.abs(sx) < 0.99999 then
			y = math.atan2(m[3], m[9])
			z = math.atan2(m[4], m[5])
		else
			y = math.atan2(-m[7], m[1])
		end
		return v3(math.deg(x), math.deg(y), math.deg(z))
	end
	function later.moveVehicle(vs, pos, rot)
		local sp = D[vs].props
		local turn = mul(rotMatrix(rot), transposed(rotMatrix(sp.Rotation)))
		local from = sp.Position
		local model = later.vehicleModel(vs)
		for _, part in model and descendants(model, {}) or { vs } do
			local d = D[part]
			if d.class.isA.BasePart then
				local rel = d.props.Position - from
				local at = pos + v3(
					turn[1] * rel.X + turn[2] * rel.Y + turn[3] * rel.Z,
					turn[4] * rel.X + turn[5] * rel.Y + turn[6] * rel.Z,
					turn[7] * rel.X + turn[8] * rel.Y + turn[9] * rel.Z
				)
				setProp(part, "Position", at, true)
				setProp(part, "Rotation", part == vs and rot or eulerOf(mul(turn, rotMatrix(d.props.Rotation))), true)
			end
		end
	end
end

local RaycastParams = {}
local RPmt = { __type = "RaycastParams" }
RPmt.__index = RPmt
function RaycastParams.new()
	return setmetatable({ FilterDescendantsInstances = {}, FilterType = "Exclude", RespectCanCollide = false }, RPmt)
end
table.freeze(RaycastParams)

-- Every BasePart in the Workspace that the params let through.
local function queryParts(params)
	local out = {}
	local filter = {}
	local include = false
	if params ~= nil then
		if type(params) ~= "table" then
			error("expected RaycastParams", 3)
		end
		for _, v in params.FilterDescendantsInstances or {} do
			if isInstance(v) then
				filter[v] = true
			end
		end
		include = params.FilterType == "Include"
	end
	local respect = params and params.RespectCanCollide == true
	local function walk(inst, inFilter)
		for _, ch in D[inst].children do
			local f = inFilter or filter[ch] == true
			local cd = D[ch]
			if cd.class.isA.BasePart and (f == include) and (not respect or cd.props.CanCollide) then
				out[#out + 1] = ch
			end
			walk(ch, f)
		end
	end
	if services.Workspace then
		walk(services.Workspace, false)
	end
	return out
end

-- Where a ray (origin o, vector dir, t in 0..1) first enters a part: t and the surface normal.
local function rayPart(part, o, dir)
	local p = D[part].props
	local c, size = p.Position, p.Size
	local rx, ry, rz = o.X - c.X, o.Y - c.Y, o.Z - c.Z
	if D[part].class.name == "Part" and p.Shape == "Ball" then
		local r = math.min(size.X, size.Y, size.Z) / 2
		local a = dir.X * dir.X + dir.Y * dir.Y + dir.Z * dir.Z
		local b = 2 * (rx * dir.X + ry * dir.Y + rz * dir.Z)
		local cc = rx * rx + ry * ry + rz * rz - r * r
		local disc = b * b - 4 * a * cc
		if a == 0 or cc <= 0 or disc < 0 then
			return nil
		end
		local t = (-b - math.sqrt(disc)) / (2 * a)
		if t < 0 or t > 1 then
			return nil
		end
		return t, v3(rx + dir.X * t, ry + dir.Y * t, rz + dir.Z * t).Unit
	end
	-- Boxes (cylinders and wedges count as their box): slabs in the part's own axes.
	local m = rotMatrix(p.Rotation)
	local lo = { m[1] * rx + m[4] * ry + m[7] * rz, m[2] * rx + m[5] * ry + m[8] * rz, m[3] * rx + m[6] * ry + m[9] * rz }
	local ld = { m[1] * dir.X + m[4] * dir.Y + m[7] * dir.Z, m[2] * dir.X + m[5] * dir.Y + m[8] * dir.Z, m[3] * dir.X + m[6] * dir.Y + m[9] * dir.Z }
	local half = { size.X / 2, size.Y / 2, size.Z / 2 }
	local tmin, tmax, axis, sign = 0, 1, 0, 0
	for i = 1, 3 do
		if math.abs(ld[i]) < 1e-9 then
			if math.abs(lo[i]) > half[i] then
				return nil
			end
		else
			local t1 = (-half[i] - lo[i]) / ld[i]
			local t2 = (half[i] - lo[i]) / ld[i]
			local near, far = math.min(t1, t2), math.max(t1, t2)
			if near > tmin then
				tmin, axis, sign = near, i, ld[i] > 0 and -1 or 1
			end
			tmax = math.min(tmax, far)
			if tmin > tmax then
				return nil
			end
		end
	end
	if axis == 0 then
		return nil -- the ray starts inside this part
	end
	-- The local axis back to world space is column `axis` of the matrix.
	return tmin, v3(m[axis] * sign, m[3 + axis] * sign, m[6 + axis] * sign)
end

---------------------------------------------------------------------------
-- ProceduralMesh: shapes scripts build from triangles, drawn as one object
---------------------------------------------------------------------------
local MESH_MAX = 60000
local meshDirty = {} -- instance -> true (everything) or { [vertex] = true }

local function meshOf(inst)
	local d = D[inst]
	d.mesh = d.mesh or { v = {}, c = {}, t = {} }
	return d.mesh
end

local function markMesh(inst, vertex)
	if vertex == nil or meshDirty[inst] == true then
		meshDirty[inst] = true
		D[inst].mesh.bounds = nil
		return
	end
	local set = meshDirty[inst] or {}
	set[vertex] = true
	meshDirty[inst] = set
	D[inst].mesh.bounds = nil
end

local function r3(x)
	return math.floor(x * 1000 + 0.5) / 1000
end

function meshFullOp(inst)
	local m = D[inst].mesh
	local v = table.create(#m.v)
	for i, x in m.v do
		v[i] = r3(x)
	end
	local c = table.create(#m.c)
	for i, x in m.c do
		c[i] = r3(x)
	end
	return { o = "mesh", id = D[inst].id, v = v, c = c, t = table.clone(m.t) }
end

function flushMeshes()
	if next(meshDirty) == nil then
		return
	end
	for inst, what in meshDirty do
		local d = D[inst]
		if d and not d.destroyed and d.mesh and inScope(inst) then
			if what == true then
				emit(meshFullOp(inst))
			else
				local idx, v, c = {}, {}, {}
				for i in what do
					idx[#idx + 1] = i
					v[#v + 1] = r3(d.mesh.v[i * 3 + 1])
					v[#v + 1] = r3(d.mesh.v[i * 3 + 2])
					v[#v + 1] = r3(d.mesh.v[i * 3 + 3])
					c[#c + 1] = r3(d.mesh.c[i * 3 + 1])
					c[#c + 1] = r3(d.mesh.c[i * 3 + 2])
					c[#c + 1] = r3(d.mesh.c[i * 3 + 3])
				end
				emit({ o = "meshv", id = d.id, i = idx, v = v, c = c })
			end
		end
	end
	table.clear(meshDirty)
end

local function meshColor(self, color, level)
	if color == nil then
		return D[self].props.Color
	end
	if typeOf(color) ~= "Color3" then
		error("expected a Color3", level)
	end
	return color
end

local function expectV3(v, what, level)
	if typeOf(v) ~= "Vector3" then
		error(what .. " must be a Vector3", level)
	end
end

-- Adds a point; returns its 0-based index.
local function meshVertex(self, p, color)
	local m = meshOf(self)
	local n = #m.v // 3
	if n >= MESH_MAX then
		error("a ProceduralMesh holds at most " .. MESH_MAX .. " points", 4)
	end
	local v, c = m.v, m.c
	v[#v + 1] = p.X
	v[#v + 1] = p.Y
	v[#v + 1] = p.Z
	c[#c + 1] = color.R
	c[#c + 1] = color.G
	c[#c + 1] = color.B
	return n
end

local function meshTriangle(self, a, b, c)
	local m = meshOf(self)
	if #m.t // 3 >= MESH_MAX then
		error("a ProceduralMesh holds at most " .. MESH_MAX .. " triangles", 4)
	end
	local t = m.t
	t[#t + 1] = a
	t[#t + 1] = b
	t[#t + 1] = c
end

local function vertexIndex(self, id, level)
	local n = #meshOf(self).v // 3
	local i = tonumber(id)
	if not i or i ~= math.floor(i) or i < 1 or i > n then
		error("no point #" .. tostring(id) .. " (this mesh has " .. n .. ")", level)
	end
	return i - 1
end

-- Four corners counter-clockwise (seen from the side that faces out).
local function meshQuad(self, a, b, c, d, color)
	local ia = meshVertex(self, a, color)
	local ib = meshVertex(self, b, color)
	local ic = meshVertex(self, c, color)
	local id = meshVertex(self, d, color)
	meshTriangle(self, ia, ib, ic)
	meshTriangle(self, ia, ic, id)
	return ia
end

Methods.ProceduralMesh = {
	-- A point (studs, around Position); returns its number for AddTriangle.
	AddVertex = function(self, position, color)
		expectV3(position, "position", 3)
		local i = meshVertex(self, position, meshColor(self, color, 3))
		markMesh(self)
		return i + 1
	end,
	-- A triangle through three points (numbers from AddVertex).
	AddTriangle = function(self, a, b, c)
		meshTriangle(self, vertexIndex(self, a, 3), vertexIndex(self, b, 3), vertexIndex(self, c, 3))
		markMesh(self)
	end,
	-- A flat four-cornered face (corners in order around it).
	AddQuad = function(self, a, b, c, d, color)
		for _, p in { a, b, c, d } do
			expectV3(p, "corners", 3)
		end
		local first = meshQuad(self, a, b, c, d, meshColor(self, color, 3))
		markMesh(self)
		return first + 1
	end,
	AddBox = function(self, center, size, color)
		expectV3(center, "center", 3)
		expectV3(size, "size", 3)
		color = meshColor(self, color, 3)
		local h = size / 2
		local X, Y, Z = v3(h.X, 0, 0), v3(0, h.Y, 0), v3(0, 0, h.Z)
		-- Each face: normal n, and u, w with u x w = n.
		local first
		for _, f in { { X, Y, Z }, { -X, Z, Y }, { Y, Z, X }, { -Y, X, Z }, { Z, X, Y }, { -Z, Y, X } } do
			local n, u, w = f[1], f[2], f[3]
			local i = meshQuad(self, center + n - u - w, center + n + u - w, center + n + u + w, center + n - u + w, color)
			first = first or i
		end
		markMesh(self)
		return first + 1
	end,
	AddSphere = function(self, center, radius, color, segments)
		expectV3(center, "center", 3)
		radius = tonumber(radius) or 1
		color = meshColor(self, color, 3)
		local segs = math.clamp(math.floor(tonumber(segments) or 16), 4, 48)
		local rings = math.max(2, segs // 2)
		local first = #meshOf(self).v // 3
		for i = 0, rings do
			local phi = math.pi * i / rings
			for j = 0, segs do
				local th = 2 * math.pi * j / segs
				meshVertex(self, center + v3(math.sin(phi) * math.cos(th), math.cos(phi), math.sin(phi) * math.sin(th)) * radius, color)
			end
		end
		for i = 0, rings - 1 do
			for j = 0, segs - 1 do
				local a = first + i * (segs + 1) + j
				local b = a + segs + 1
				meshTriangle(self, a, a + 1, b)
				meshTriangle(self, a + 1, b + 1, b)
			end
		end
		markMesh(self)
		return first + 1
	end,
	AddCylinder = function(self, center, radius, height, color, segments)
		expectV3(center, "center", 3)
		radius = tonumber(radius) or 1
		height = tonumber(height) or 1
		color = meshColor(self, color, 3)
		local segs = math.clamp(math.floor(tonumber(segments) or 16), 3, 64)
		local first = #meshOf(self).v // 3
		local h = height / 2
		local top = meshVertex(self, center + v3(0, h, 0), color)
		local bottom = meshVertex(self, center - v3(0, h, 0), color)
		local ring = first + 2
		for j = 0, segs do
			local th = 2 * math.pi * j / segs
			local o = v3(math.cos(th) * radius, 0, math.sin(th) * radius)
			meshVertex(self, center + o + v3(0, h, 0), color)
			meshVertex(self, center + o - v3(0, h, 0), color)
		end
		for j = 0, segs - 1 do
			local a = ring + j * 2
			local b = a + 2
			meshTriangle(self, a, b, a + 1)
			meshTriangle(self, b, b + 1, a + 1)
			meshTriangle(self, top, b, a)
			meshTriangle(self, bottom, a + 1, b + 1)
		end
		markMesh(self)
		return first + 1
	end,
	GetVertexPosition = function(self, id)
		local i = vertexIndex(self, id, 3)
		local v = meshOf(self).v
		return v3(v[i * 3 + 1], v[i * 3 + 2], v[i * 3 + 3])
	end,
	-- Moves one point (animate waves, flags, jelly...).
	SetVertexPosition = function(self, id, position)
		expectV3(position, "position", 3)
		local i = vertexIndex(self, id, 3)
		local v = meshOf(self).v
		v[i * 3 + 1], v[i * 3 + 2], v[i * 3 + 3] = position.X, position.Y, position.Z
		markMesh(self, i)
	end,
	SetVertexColor = function(self, id, color)
		local i = vertexIndex(self, id, 3)
		color = meshColor(self, color, 3)
		local c = meshOf(self).c
		c[i * 3 + 1], c[i * 3 + 2], c[i * 3 + 3] = color.R, color.G, color.B
		markMesh(self, i)
	end,
	GetVertexCount = function(self)
		return #meshOf(self).v // 3
	end,
	GetTriangleCount = function(self)
		return #meshOf(self).t // 3
	end,
	Clear = function(self)
		local m = meshOf(self)
		table.clear(m.v)
		table.clear(m.c)
		table.clear(m.t)
		markMesh(self)
	end,
}

-- Where a ray first crosses a ProceduralMesh: t (0..1 along dir) and the normal.
local function rayMesh(inst, o, dir)
	local d = D[inst]
	local m = d.mesh
	if not m or #m.t == 0 then
		return nil
	end
	local p = d.props
	local rot = rotMatrix(p.Rotation)
	local rx, ry, rz = o.X - p.Position.X, o.Y - p.Position.Y, o.Z - p.Position.Z
	local ox = rot[1] * rx + rot[4] * ry + rot[7] * rz
	local oy = rot[2] * rx + rot[5] * ry + rot[8] * rz
	local oz = rot[3] * rx + rot[6] * ry + rot[9] * rz
	local dx = rot[1] * dir.X + rot[4] * dir.Y + rot[7] * dir.Z
	local dy = rot[2] * dir.X + rot[5] * dir.Y + rot[8] * dir.Z
	local dz = rot[3] * dir.X + rot[6] * dir.Y + rot[9] * dir.Z
	-- Bounding box first.
	if not m.bounds then
		local lo, hi = { math.huge, math.huge, math.huge }, { -math.huge, -math.huge, -math.huge }
		local v = m.v
		for i = 1, #v, 3 do
			for k = 0, 2 do
				lo[k + 1] = math.min(lo[k + 1], v[i + k])
				hi[k + 1] = math.max(hi[k + 1], v[i + k])
			end
		end
		m.bounds = { lo, hi }
	end
	local lo, hi = m.bounds[1], m.bounds[2]
	local tmin, tmax = 0, 1
	for k, oo in { ox, oy, oz } do
		local dd = ({ dx, dy, dz })[k]
		if math.abs(dd) < 1e-12 then
			if oo < lo[k] or oo > hi[k] then
				return nil
			end
		else
			local t1, t2 = (lo[k] - oo) / dd, (hi[k] - oo) / dd
			tmin = math.max(tmin, math.min(t1, t2))
			tmax = math.min(tmax, math.max(t1, t2))
			if tmin > tmax then
				return nil
			end
		end
	end
	-- Then every triangle (both sides count).
	local v, t = m.v, m.t
	local best, bn = math.huge, nil
	for i = 1, #t, 3 do
		local a, b, c = t[i] * 3, t[i + 1] * 3, t[i + 2] * 3
		local ax, ay, az = v[a + 1], v[a + 2], v[a + 3]
		local e1x, e1y, e1z = v[b + 1] - ax, v[b + 2] - ay, v[b + 3] - az
		local e2x, e2y, e2z = v[c + 1] - ax, v[c + 2] - ay, v[c + 3] - az
		local px, py, pz = dy * e2z - dz * e2y, dz * e2x - dx * e2z, dx * e2y - dy * e2x
		local det = e1x * px + e1y * py + e1z * pz
		if math.abs(det) > 1e-12 then
			local inv = 1 / det
			local sx, sy, sz = ox - ax, oy - ay, oz - az
			local u = (sx * px + sy * py + sz * pz) * inv
			if u >= 0 and u <= 1 then
				local qx, qy, qz = sy * e1z - sz * e1y, sz * e1x - sx * e1z, sx * e1y - sy * e1x
				local w = (dx * qx + dy * qy + dz * qz) * inv
				if w >= 0 and u + w <= 1 then
					local tt = (e2x * qx + e2y * qy + e2z * qz) * inv
					if tt >= 0 and tt <= 1 and tt < best then
						best = tt
						bn = { e1y * e2z - e1z * e2y, e1z * e2x - e1x * e2z, e1x * e2y - e1y * e2x }
					end
				end
			end
		end
	end
	if not bn then
		return nil
	end
	-- Normal back to world space, facing the ray.
	local nx = rot[1] * bn[1] + rot[2] * bn[2] + rot[3] * bn[3]
	local ny = rot[4] * bn[1] + rot[5] * bn[2] + rot[6] * bn[3]
	local nz = rot[7] * bn[1] + rot[8] * bn[2] + rot[9] * bn[3]
	local n = v3(nx, ny, nz).Unit
	if n:Dot(dir) > 0 then
		n = -n
	end
	return best, n
end

local function meshesIn(params)
	local out = {}
	local filter, include = {}, false
	if params ~= nil then
		for _, v in params.FilterDescendantsInstances or {} do
			if isInstance(v) then
				filter[v] = true
			end
		end
		include = params.FilterType == "Include"
	end
	local respect = params and params.RespectCanCollide == true
	local function walk(inst, inFilter)
		for _, ch in D[inst].children do
			local f = inFilter or filter[ch] == true
			local cd = D[ch]
			if cd.class.name == "ProceduralMesh" and (f == include) and (not respect or cd.props.CanCollide) then
				out[#out + 1] = ch
			end
			walk(ch, f)
		end
	end
	if services.Workspace then
		walk(services.Workspace, false)
	end
	return out
end

local function raycast(origin, direction, params)
	if typeOf(origin) ~= "Vector3" or typeOf(direction) ~= "Vector3" then
		error("Raycast needs an origin and a direction (Vector3)", 3)
	end
	if direction.Magnitude > 5000 then
		direction = direction.Unit * 5000
	end
	local best, bestT, bestN = nil, math.huge, nil
	for _, part in queryParts(params) do
		local t, n = rayPart(part, origin, direction)
		if t and t < bestT then
			best, bestT, bestN = part, t, n
		end
	end
	for _, mesh in meshesIn(params) do
		local t, n = rayMesh(mesh, origin, direction)
		if t and t < bestT then
			best, bestT, bestN = mesh, t, n
		end
	end
	if not best then
		return nil
	end
	return table.freeze({
		Instance = best,
		Position = origin + direction * bestT,
		Normal = bestN,
		Distance = direction.Magnitude * bestT,
		Material = D[best].props.Material,
	})
end

-- The camera on this device (workspace.CurrentCamera): scripts can point it, zoom
-- and turn the game's own camera, and shake it. Client only.
local function camOnly(level)
	if role ~= "client" then
		error("the camera lives on each player's device: use it from a LocalScript", level + 1)
	end
end
Methods.Camera = {
	-- Put the camera at `position` looking at `focus` (switches to Scriptable).
	LookAt = function(self, position, focus)
		camOnly(2)
		expectV3(position, "position", 3)
		expectV3(focus, "focus", 3)
		setProp(self, "CameraType", "Scriptable")
		setProp(self, "Position", position)
		setProp(self, "Focus", focus)
	end,
	-- How far the game's camera is from the character (Custom camera; 0 = first person).
	SetZoom = function(_, distance)
		camOnly(2)
		emit({ o = "camctl", k = "zoom", v = math.clamp(tonumber(distance) or 8, 0, 200) })
	end,
	-- Turns the game's camera: yaw 0 looks along -Z, 90 to the right; pitch below 0 looks down.
	SetRotation = function(_, yaw, pitch)
		camOnly(2)
		emit({ o = "camctl", k = "rot", yaw = tonumber(yaw) or 0, pitch = math.clamp(tonumber(pitch) or -15, -85, 85) })
	end,
	-- Shakes the view: strength 1 is a bump, 5 an earthquake.
	Shake = function(_, strength, seconds)
		camOnly(2)
		emit({ o = "camctl", k = "shake", v = math.clamp(tonumber(strength) or 1, 0, 10), t = math.clamp(tonumber(seconds) or 0.4, 0, 10) })
	end,
}

Methods.Workspace = {
	-- The first part a ray hits: { Instance, Position, Normal, Distance, Material } or nil.
	Raycast = function(_, origin, direction, params)
		return raycast(origin, direction, params)
	end,
	-- Parts whose bounding box comes within `radius` of `position`.
	GetPartBoundsInRadius = function(_, position, radius, params)
		if typeOf(position) ~= "Vector3" then
			error("GetPartBoundsInRadius needs a Vector3 position", 2)
		end
		radius = tonumber(radius) or 0
		local out = {}
		for _, part in queryParts(params) do
			local p = D[part].props
			local m = rotMatrix(p.Rotation)
			local h = p.Size / 2
			local d2 = 0
			for i, axis in { "X", "Y", "Z" } do
				local e = math.abs(m[i * 3 - 2]) * h.X + math.abs(m[i * 3 - 1]) * h.Y + math.abs(m[i * 3]) * h.Z
				local dist = math.max(math.abs(position[axis] - p.Position[axis]) - e, 0)
				d2 += dist * dist
			end
			if d2 <= radius * radius then
				out[#out + 1] = part
			end
		end
		return out
	end,
}

do
-- A part's world bounding box: centre and half size.
local function partBounds(part)
	local p = D[part].props
	local m = rotMatrix(p.Rotation)
	local h = p.Size / 2
	local e = {}
	for i = 1, 3 do
		e[i] = math.abs(m[i * 3 - 2]) * h.X + math.abs(m[i * 3 - 1]) * h.Y + math.abs(m[i * 3]) * h.Z
	end
	return p.Position, v3(e[1], e[2], e[3])
end

Methods.Model.GetExtentsSize = function(self)
	local minX, minY, minZ = math.huge, math.huge, math.huge
	local maxX, maxY, maxZ = -math.huge, -math.huge, -math.huge
	for _, part in descendants(self, {}) do
		if D[part].class.isA.BasePart then
			local p, h = partBounds(part)
			minX, minY, minZ = math.min(minX, p.X - h.X), math.min(minY, p.Y - h.Y), math.min(minZ, p.Z - h.Z)
			maxX, maxY, maxZ = math.max(maxX, p.X + h.X), math.max(maxY, p.Y + h.Y), math.max(maxZ, p.Z + h.Z)
		end
	end
	if minX == math.huge then
		return v3(0, 0, 0)
	end
	return v3(maxX - minX, maxY - minY, maxZ - minZ)
end

local function boxesTouch(c1, h1, c2, h2)
	return math.abs(c1.X - c2.X) <= h1.X + h2.X and math.abs(c1.Y - c2.Y) <= h1.Y + h2.Y and math.abs(c1.Z - c2.Z) <= h1.Z + h2.Z
end

-- Parts whose bounding box touches a box at `where` (a Vector3, or anything with a
-- Position) of `size`.
Methods.Workspace.GetPartBoundsInBox = function(_, where, size, params)
	local center = typeOf(where) == "Vector3" and where or (type(where) == "table" and where.Position)
	if typeOf(center) ~= "Vector3" or typeOf(size) ~= "Vector3" then
		error("GetPartBoundsInBox needs a position and a Vector3 size", 2)
	end
	local half = size / 2
	local out = {}
	for _, part in queryParts(params) do
		local c, h = partBounds(part)
		if boxesTouch(center, half, c, h) then
			out[#out + 1] = part
		end
	end
	return out
end

-- Other parts whose bounding box touches this part's.
Methods.Workspace.GetPartsInPart = function(_, part, params)
	if not isInstance(part) or not D[part].class.isA.BasePart then
		error("GetPartsInPart needs a Part", 2)
	end
	local c1, h1 = partBounds(part)
	local out = {}
	for _, other in queryParts(params) do
		if other ~= part then
			local c2, h2 = partBounds(other)
			if boxesTouch(c1, h1, c2, h2) then
				out[#out + 1] = other
			end
		end
	end
	return out
end
end

---------------------------------------------------------------------------
-- Tags (CollectionService): kept in each instance's Tags property, so they're saved
-- with the place and seen by every app.
---------------------------------------------------------------------------
local CollectionService = {}
do
local tagSignals = {} -- tag -> { added = Signal, removed = Signal }

local function tagsOf(inst)
	local out = {}
	for t in string.gmatch(tostring(D[inst].props.Tags or ""), "[^,]+") do
		t = string.match(t, "^%s*(.-)%s*$")
		if t ~= "" then
			out[#out + 1] = t
		end
	end
	return out
end

local function tagSignal(tag, which)
	tagSignals[tag] = tagSignals[tag] or { added = Signal.new("InstanceAdded"), removed = Signal.new("InstanceRemoved") }
	return tagSignals[tag][which]
end

local function checkTag(inst, tag, fn)
	if not isInstance(inst) then
		error(fn .. " needs an Instance", 3)
	end
	tag = tostring(tag or "")
	if tag == "" or string.find(tag, ",", 1, true) then
		error(fn .. ": a tag is a non-empty name without commas", 3)
	end
	return tag
end

local function addTag(inst, tag)
	tag = checkTag(inst, tag, "AddTag")
	local tags = tagsOf(inst)
	if table.find(tags, tag) then
		return
	end
	table.insert(tags, tag)
	setProp(inst, "Tags", table.concat(tags, ","))
	if tagSignals[tag] then
		tagSignals[tag].added:_fire(inst)
	end
end

local function removeTag(inst, tag)
	tag = checkTag(inst, tag, "RemoveTag")
	local tags = tagsOf(inst)
	local i = table.find(tags, tag)
	if not i then
		return
	end
	table.remove(tags, i)
	setProp(inst, "Tags", table.concat(tags, ","))
	if tagSignals[tag] then
		tagSignals[tag].removed:_fire(inst)
	end
end

Methods.Instance.AddTag = function(inst, tag)
	addTag(inst, tag)
end
Methods.Instance.RemoveTag = function(inst, tag)
	removeTag(inst, tag)
end
Methods.Instance.HasTag = function(inst, tag)
	return table.find(tagsOf(inst), tostring(tag)) ~= nil
end
Methods.Instance.GetTags = function(inst)
	return tagsOf(inst)
end

function CollectionService:AddTag(inst, tag)
	addTag(inst, tag)
end
function CollectionService:RemoveTag(inst, tag)
	removeTag(inst, tag)
end
function CollectionService:HasTag(inst, tag)
	return isInstance(inst) and table.find(tagsOf(inst), tostring(tag)) ~= nil
end
function CollectionService:GetTags(inst)
	return isInstance(inst) and tagsOf(inst) or {}
end
-- Everything in the game with this tag (not destroyed, not parentless).
function CollectionService:GetTagged(tag)
	tag = tostring(tag)
	local out = {}
	for _, inst in descendants(DataModel, {}) do
		if table.find(tagsOf(inst), tag) then
			out[#out + 1] = inst
		end
	end
	return out
end
function CollectionService:GetInstanceAddedSignal(tag)
	return tagSignal(tostring(tag), "added")
end
function CollectionService:GetInstanceRemovedSignal(tag)
	return tagSignal(tostring(tag), "removed")
end
function CollectionService:GetAllTags()
	local seen, out = {}, {}
	for _, inst in descendants(DataModel, {}) do
		for _, t in tagsOf(inst) do
			if not seen[t] then
				seen[t] = true
				out[#out + 1] = t
			end
		end
	end
	return out
end
end

---------------------------------------------------------------------------
-- Small services: Debris, HttpService (JSON), StarterGui core UI switches
---------------------------------------------------------------------------
local Debris = {}
function Debris:AddItem(inst, lifetime)
	if not isInstance(inst) then
		error("Debris:AddItem needs an Instance", 2)
	end
	task.delay(tonumber(lifetime) or 10, function()
		if D[inst] and not D[inst].destroyed then
			destroy(inst)
		end
	end)
end

local HttpService = {}
function HttpService:JSONEncode(value)
	return json.encode(value)
end
function HttpService:JSONDecode(text)
	local ok, v = pcall(json.decode, tostring(text))
	if not ok then
		error("JSONDecode: not valid JSON", 2)
	end
	return v
end
function HttpService:GenerateGUID(braces)
	local hex = "0123456789ABCDEF"
	local out = string.gsub("xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx", "[xy]", function(ch)
		local v = ch == "x" and math.random(0, 15) or math.random(8, 11)
		return string.sub(hex, v + 1, v + 1)
	end)
	return braces == false and out or "{" .. out .. "}"
end

-- Built-in parts of the game's UI a place can hide: StarterGui:SetCoreGuiEnabled("Backpack", false).
local coreGui = { Backpack = true, Health = true, Chat = true, Emotes = true }
Methods.StarterGui = {
	SetCoreGuiEnabled = function(_, kind, enabled)
		kind = tostring(kind)
		if not table.find(enums.CoreGuiType, kind) then
			error("unknown core UI " .. kind .. ' (Backpack, Health, Chat, Emotes or All)', 2)
		end
		for k in coreGui do
			if kind == "All" or k == kind then
				coreGui[k] = enabled == true
				if role == "client" then
					emit({ o = "coregui", k = k, on = coreGui[k] })
				end
			end
		end
	end,
	GetCoreGuiEnabled = function(_, kind)
		return coreGui[tostring(kind)] ~= false
	end,
}

---------------------------------------------------------------------------
-- Gamepasses (MarketplaceService) and saved data (DataStoreService)
---------------------------------------------------------------------------
local passOwners = {} -- userId -> { [passId] = true }
local passInfo = {} -- passId -> { Name, Price }

local function setPassInfo(list)
	for k, p in list or {} do
		local id = type(k) == "number" and type(p) == "table" and tonumber(p.id)
		if id then
			passInfo[id] = table.freeze({ Id = id, Name = tostring(p.name or ""), Price = tonumber(p.price) or 0 })
		end
	end
end

local function setPassOwner(userId, list)
	local set = passOwners[userId] or {}
	for k, id in list or {} do
		local n = type(k) == "number" and tonumber(id)
		if n then
			set[n] = true
		end
	end
	passOwners[userId] = set
end

local MarketplaceService = {
	PromptGamePassPurchaseFinished = Signal.new("PromptGamePassPurchaseFinished"),
}
-- Does this player own the pass? (players in this server; on a device, the LocalPlayer)
function MarketplaceService:UserOwnsGamePassAsync(userId, passId)
	local set = passOwners[tonumber(userId)]
	return set ~= nil and set[tonumber(passId)] == true
end
-- { Id, Name, Price } of one of this place's passes, or nil.
function MarketplaceService:GetGamePassInfo(passId)
	return passInfo[tonumber(passId)]
end
-- Shows the purchase dialog for a pass (Price is in pieces).
function MarketplaceService:PromptGamePassPurchase(player, passId)
	local id = tonumber(passId)
	if not id then
		error("PromptGamePassPurchase needs a gamepass id", 2)
	end
	if role == "server" then
		emit({ o = "prompt_pass", to = userIdOf(player), id = id })
	else
		if not isInstance(player) or D[player].props.UserId ~= localUserId then
			error("a LocalScript can only prompt the LocalPlayer", 2)
		end
		emit({ o = "prompt_pass", id = id })
	end
end

local pendingDs = {} -- request id -> waiting thread
local nextDsRid = 1

local function dsRequest(req)
	if role ~= "server" then
		error("DataStores work in server Scripts only (ask the server with a RemoteEvent)", 3)
	end
	local co = coroutine.running()
	local rid = nextDsRid
	nextDsRid += 1
	pendingDs[rid] = co
	req.o = "ds"
	req.rid = rid
	emit(req)
	local ok, value, err = coroutine.yield()
	if not ok then
		error("DataStore: " .. tostring(err), 3)
	end
	return decodeValue(value)
end

local function dsKey(key)
	if type(key) ~= "string" and type(key) ~= "number" then
		error("DataStore keys are strings", 3)
	end
	return tostring(key)
end

local DataStore = {}
DataStore.__index = DataStore
function DataStore:GetAsync(key)
	return dsRequest({ op = "get", store = self.Name, key = dsKey(key) })
end
function DataStore:SetAsync(key, value)
	local t = typeOf(value)
	if isInstance(value) or t == "function" or t == "thread" or t == "userdata" then
		error("DataStores save numbers, strings, booleans, tables and Vector3/Color3 values", 2)
	end
	dsRequest({ op = "set", store = self.Name, key = dsKey(key), value = encodeValue(value) })
end
-- Reads the value, gives it to `fn`, saves what `fn` returns (nil = leave it). Returns the new value.
function DataStore:UpdateAsync(key, fn)
	local old = self:GetAsync(key)
	local new = fn(old)
	if new ~= nil then
		self:SetAsync(key, new)
	end
	return new
end
-- Adds to a number (missing counts as 0) and returns the result, in one step.
function DataStore:IncrementAsync(key, delta)
	return dsRequest({ op = "inc", store = self.Name, key = dsKey(key), delta = tonumber(delta) or 1 })
end
function DataStore:RemoveAsync(key)
	return dsRequest({ op = "remove", store = self.Name, key = dsKey(key) })
end
-- Up to `limit` (100) key names after `after`, in order.
function DataStore:ListKeysAsync(after, limit)
	return dsRequest({ op = "list", store = self.Name, key = "", after = after and tostring(after) or "", limit = tonumber(limit) or 50 })
end

local DataStoreService = {}
function DataStoreService:GetDataStore(name)
	name = tostring(name or "")
	if name == "" or #name > 50 then
		error("GetDataStore needs a name (up to 50 characters)", 2)
	end
	return setmetatable({ Name = name }, DataStore)
end

-- Badges this place made in Studio: scripts award them (server only, and only
-- this place's own); players keep them on their profile.
local badgeOwners = {} -- userId -> { [badgeId] = true }
local badgeInfo = {} -- badgeId -> { Id, Name, Description }

local function setBadgeInfo(list)
	for k, b in list or {} do
		local id = type(k) == "number" and type(b) == "table" and tonumber(b.id)
		if id then
			badgeInfo[id] = table.freeze({ Id = id, Name = tostring(b.name or ""), Description = tostring(b.description or "") })
		end
	end
end

local function setBadgeOwner(userId, list)
	local set = badgeOwners[userId] or {}
	for k, id in list or {} do
		local n = type(k) == "number" and tonumber(id)
		if n then
			set[n] = true
		end
	end
	badgeOwners[userId] = set
end

local BadgeService = {}
-- Gives a player one of this place's badges (once; later calls do nothing). Server only.
-- Returns true when they have it now.
function BadgeService:AwardBadge(userId, badgeId)
	if role ~= "server" then
		error("BadgeService:AwardBadge works in server Scripts only", 2)
	end
	local uid, id = tonumber(userId), tonumber(badgeId)
	if not uid or not id then
		error("AwardBadge needs a UserId and a badge id", 2)
	end
	if not badgeInfo[id] then
		error("badge " .. tostring(badgeId) .. " is not one of this place's badges", 2)
	end
	local set = badgeOwners[uid] or {}
	if set[id] then
		return true
	end
	set[id] = true
	badgeOwners[uid] = set
	emit({ o = "badge", to = uid, id = id })
	return true
end
-- Does the player have this badge? (players in this server; on a device, the LocalPlayer)
function BadgeService:UserHasBadgeAsync(userId, badgeId)
	local set = badgeOwners[tonumber(userId)]
	return set ~= nil and set[tonumber(badgeId)] == true
end
-- { Id, Name, Description } of one of this place's badges, or nil.
function BadgeService:GetBadgeInfo(badgeId)
	return badgeInfo[tonumber(badgeId)]
end

---------------------------------------------------------------------------
-- Players and characters (the server owns health; clients own movement)
---------------------------------------------------------------------------
local playersByUser = {} -- userId -> Player
local respawnAt = {} -- Player -> sim time
local lastHeard = {} -- Player -> sim time their app last reported where they are (server)

local function starterValue(key)
	local sp = services.StarterPlayer
	return sp and D[sp].props[key]
end

-- A spawn for this player: one of their team's colour (or a neutral one), if there is one.
local function spawnPosition(player)
	local spawns = {}
	local teamed = {}
	local pp = player and D[player] and D[player].props
	for _, v in descendants(services.Workspace, {}) do
		local sd = D[v]
		if sd.class.name == "SpawnLocation" and sd.props.Enabled then
			spawns[#spawns + 1] = v
			if pp and not pp.Neutral and (sd.props.Neutral == false) and sd.props.TeamColor == pp.TeamColor then
				teamed[#teamed + 1] = v
			end
		end
	end
	if #teamed > 0 then
		spawns = teamed
	elseif pp and not pp.Neutral then
		-- No spawn of their colour: the neutral ones.
		local neutral = {}
		for _, v in spawns do
			if D[v].props.Neutral ~= false then
				neutral[#neutral + 1] = v
			end
		end
		if #neutral > 0 then
			spawns = neutral
		end
	end
	if #spawns == 0 then
		return v3(0, 3, 0)
	end
	local s = spawns[math.random(1, #spawns)]
	local p = D[s].props
	return p.Position + v3((math.random() - 0.5) * p.Size.X * 0.6, p.Size.Y / 2 + 1.2, (math.random() - 0.5) * p.Size.Z * 0.6)
end

local function backpackOf(player)
	return player and D[player] and Methods.Instance.FindFirstChildOfClass(player, "Backpack")
end

-- Every spawn starts with a fresh Backpack: a copy of each Tool in StarterPack.
local function refillBackpack(player)
	local bp = backpackOf(player)
	if not bp then
		return
	end
	for _, ch in table.clone(D[bp].children) do
		destroy(ch)
	end
	if services.StarterPack then
		for _, ch in D[services.StarterPack].children do
			if D[ch].class.name == "Tool" then
				setParent(clone(ch), bp)
			end
		end
	end
end

local function loadCharacter(player)
	local pd = D[player]
	local old = pd.props.Character
	if old and D[old] then
		destroy(old)
	end
	refillBackpack(player)
	local model = create("Model")
	D[model].name = pd.name
	local root = create("Part")
	D[root].name = "HumanoidRootPart"
	local rp = D[root].props
	rp.Size = v3(1.2, 1.8, 0.8)
	rp.Transparency = 1
	rp.CanCollide = false
	rp.Anchored = true
	rp.CastShadow = false
	local pos = spawnPosition(player)
	rp.Position = pos
	D[root].parent = model
	table.insert(D[model].children, root)
	local hum = create("Humanoid")
	local hp = D[hum].props
	for _, k in { "WalkSpeed", "SprintSpeed", "JumpPower", "CanJump", "AutoHeal", "HealthRegen", "EmotesEnabled", "MaxHealth", "CanSprint", "MaxStamina", "StaminaDrain", "StaminaRegen", "Traction", "Bhop", "BhopMaxSpeed", "StepHeight", "StepSpeed" } do
		local v = starterValue(k)
		if v ~= nil then
			hp[k] = v
		end
	end
	hp.Health = hp.MaxHealth
	D[hum].parent = model
	table.insert(D[model].children, hum)
	setParent(model, services.Workspace)
	pd.props.Character = model
	if inScope(player) then
		emitSet(player, "Character", model)
	end
	firePropChanged(player, "Character")
	emit({ o = "spawn", to = pd.props.UserId, pos = encodeValue(pos) })
	fireEvent(player, "CharacterAdded", model)
end

-- Server: puts `tool` in the character's hand; whatever it held goes back to the Backpack.
local function equipTool(hum, tool)
	local model = D[hum].parent
	if not model or D[hum].props.Health <= 0 then
		return
	end
	local player = Methods.Players.GetPlayerFromCharacter(nil, model)
	local bp = backpackOf(player)
	for _, ch in table.clone(D[model].children) do
		if ch ~= tool and D[ch].class.name == "Tool" then
			setParent(ch, bp)
		end
	end
	if tool and D[tool].parent ~= model then
		setParent(tool, model)
	end
end

local function expectTool(tool)
	if not isInstance(tool) or D[tool].class.name ~= "Tool" then
		error("expected a Tool", 3)
	end
end

-- An animation for PlayAnimation / Rig.Animation: "anim://<id>" (or the bare id) from
-- the animator, or one of Melly's own moves.
local BUILTIN_ANIMS = { idle = true, walk = true, run = true, wave = true, dance = true, cheer = true, sit = true, clap = true, laugh = true, punch = true, throw = true }
local function animRef(anim, level)
	if type(anim) == "number" and anim >= 1 and anim % 1 == 0 then
		return "anim://" .. string.format("%d", anim)
	end
	local s = tostring(anim or "")
	if string.match(s, "^anim://%d+$") or BUILTIN_ANIMS[s] or s == "" then
		return s
	end
	if string.match(s, "^%d+$") then
		return "anim://" .. s
	end
	error('unknown animation "' .. s .. '" (use an animator id like "anim://12" or idle, walk, run, wave, dance, cheer, sit, clap, laugh)', level)
end

Methods.Humanoid = {
	TakeDamage = function(self, amount)
		local p = D[self].props
		if p.Health > 0 then
			self.Health = math.max(0, p.Health - (tonumber(amount) or 0))
		end
	end,
	EquipTool = function(self, tool)
		expectTool(tool)
		if role == "client" then
			emit({ o = "equip", id = D[tool].id })
			return
		end
		equipTool(self, tool)
	end,
	UnequipTools = function(self)
		if role == "client" then
			emit({ o = "equip" })
			return
		end
		equipTool(self, nil)
	end,
	-- Plays an animation on this player's character: one made in the animator
	-- ("anim://12" or just 12) or a built-in emote ("dance", "wave"...). Everyone sees it.
	PlayAnimation = function(self, anim)
		local ref = animRef(anim, 3)
		local model = D[self].parent
		local player = model and Methods.Players.GetPlayerFromCharacter(nil, model)
		if not player then
			error("PlayAnimation works on players' characters (use a Rig for other characters)", 2)
		end
		if role == "server" then
			emit({ o = "anim", to = D[player].props.UserId, anim = ref })
		elseif D[player].props.UserId == localUserId then
			emit({ o = "anim", anim = ref })
		else
			error("a LocalScript can only animate the LocalPlayer's character", 2)
		end
	end,
	StopAnimation = function(self)
		local model = D[self].parent
		local player = model and Methods.Players.GetPlayerFromCharacter(nil, model)
		if player and role == "server" then
			emit({ o = "anim", to = D[player].props.UserId, anim = "" })
		elseif player and D[player].props.UserId == localUserId then
			emit({ o = "anim", anim = "" })
		end
	end,
}

-- DynamicImage: pixels drawn by scripts (up to 128x128), used anywhere an image goes
-- through img:GetContent(). The pixels live in a buffer here; what changed in a call
-- goes out once, as Data (base64 RGBA), for every app to turn into a texture.
local dirtyImages = {}
local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

local function base64(s)
	local out = table.create(math.ceil(#s / 3))
	for i = 1, #s, 3 do
		local a, b, c = string.byte(s, i, i + 2)
		local n = a * 65536 + (b or 0) * 256 + (c or 0)
		local c1 = bit32.extract(n, 18, 6) + 1
		local c2 = bit32.extract(n, 12, 6) + 1
		local c3_ = bit32.extract(n, 6, 6) + 1
		local c4 = bit32.extract(n, 0, 6) + 1
		out[#out + 1] = string.sub(B64, c1, c1) .. string.sub(B64, c2, c2)
			.. (b and string.sub(B64, c3_, c3_) or "=") .. (c and string.sub(B64, c4, c4) or "=")
	end
	return table.concat(out)
end

local function imageBuffer(img)
	local d = D[img]
	local w, h = math.floor(d.props.Width), math.floor(d.props.Height)
	local e = d.extra or {}
	d.extra = e
	if not e.buf or e.w ~= w or e.h ~= h then
		e.buf, e.w, e.h = buffer.create(w * h * 4), w, h
	end
	return e.buf, w, h
end

local function pixelColor(color, transparency, level)
	if typeOf(color) ~= "Color3" then
		error("expected a Color3", level + 1)
	end
	local a = 1 - math.clamp(tonumber(transparency) or 0, 0, 1)
	return math.floor(color.R * 255 + 0.5), math.floor(color.G * 255 + 0.5), math.floor(color.B * 255 + 0.5), math.floor(a * 255 + 0.5)
end

local function plot(buf, w, h, x, y, r, g, b, a)
	x, y = math.floor(x), math.floor(y)
	if x < 0 or y < 0 or x >= w or y >= h then
		return
	end
	local o = (y * w + x) * 4
	buffer.writeu8(buf, o, r)
	buffer.writeu8(buf, o + 1, g)
	buffer.writeu8(buf, o + 2, b)
	buffer.writeu8(buf, o + 3, a)
end

flushImages = function()
	for img in dirtyImages do
		local d = D[img]
		if d and not d.destroyed and d.extra and d.extra.buf then
			setProp(img, "Data", base64(buffer.tostring(d.extra.buf)))
		end
	end
	table.clear(dirtyImages)
end

Methods.DynamicImage = {
	-- Every pixel this color (transparency 1 = see-through).
	Fill = function(self, color, transparency)
		local buf, w, h = imageBuffer(self)
		local r, g, b, a = pixelColor(color, transparency, 2)
		for i = 0, w * h - 1 do
			buffer.writeu8(buf, i * 4, r)
			buffer.writeu8(buf, i * 4 + 1, g)
			buffer.writeu8(buf, i * 4 + 2, b)
			buffer.writeu8(buf, i * 4 + 3, a)
		end
		dirtyImages[self] = true
	end,
	-- All see-through again.
	Clear = function(self)
		local buf = imageBuffer(self)
		buffer.fill(buf, 0, 0)
		dirtyImages[self] = true
	end,
	SetPixel = function(self, x, y, color, transparency)
		local buf, w, h = imageBuffer(self)
		local r, g, b, a = pixelColor(color, transparency, 2)
		plot(buf, w, h, tonumber(x) or 0, tonumber(y) or 0, r, g, b, a)
		dirtyImages[self] = true
	end,
	-- The pixel's Color3 and transparency.
	GetPixel = function(self, x, y)
		local buf, w, h = imageBuffer(self)
		x, y = math.floor(tonumber(x) or 0), math.floor(tonumber(y) or 0)
		if x < 0 or y < 0 or x >= w or y >= h then
			return c3(0, 0, 0), 1
		end
		local o = (y * w + x) * 4
		return c3(buffer.readu8(buf, o) / 255, buffer.readu8(buf, o + 1) / 255, buffer.readu8(buf, o + 2) / 255), 1 - buffer.readu8(buf, o + 3) / 255
	end,
	DrawRect = function(self, x, y, width, height, color, transparency)
		local buf, w, h = imageBuffer(self)
		local r, g, b, a = pixelColor(color, transparency, 2)
		x, y = math.floor(tonumber(x) or 0), math.floor(tonumber(y) or 0)
		for py = math.max(y, 0), math.min(y + math.floor(tonumber(height) or 0), h) - 1 do
			for px = math.max(x, 0), math.min(x + math.floor(tonumber(width) or 0), w) - 1 do
				plot(buf, w, h, px, py, r, g, b, a)
			end
		end
		dirtyImages[self] = true
	end,
	DrawCircle = function(self, cx, cy, radius, color, transparency)
		local buf, w, h = imageBuffer(self)
		local r, g, b, a = pixelColor(color, transparency, 2)
		cx, cy, radius = tonumber(cx) or 0, tonumber(cy) or 0, math.max(tonumber(radius) or 0, 0)
		for py = math.max(math.floor(cy - radius), 0), math.min(math.ceil(cy + radius), h - 1) do
			for px = math.max(math.floor(cx - radius), 0), math.min(math.ceil(cx + radius), w - 1) do
				if (px + 0.5 - cx) ^ 2 + (py + 0.5 - cy) ^ 2 <= radius * radius then
					plot(buf, w, h, px, py, r, g, b, a)
				end
			end
		end
		dirtyImages[self] = true
	end,
	DrawLine = function(self, x1, y1, x2, y2, color, transparency)
		local buf, w, h = imageBuffer(self)
		local r, g, b, a = pixelColor(color, transparency, 2)
		x1, y1, x2, y2 = tonumber(x1) or 0, tonumber(y1) or 0, tonumber(x2) or 0, tonumber(y2) or 0
		local steps = math.max(math.abs(x2 - x1), math.abs(y2 - y1), 1)
		for i = 0, math.min(math.ceil(steps), 512) do
			local t = i / steps
			plot(buf, w, h, x1 + (x2 - x1) * t, y1 + (y2 - y1) * t, r, g, b, a)
		end
		dirtyImages[self] = true
	end,
	-- What to put in an ImageLabel's Image, a Part's Texture or a ParticleEmitter's Texture.
	GetContent = function(self)
		return "dynimg://" .. D[self].id
	end,
}

Methods.ParticleEmitter = {
	-- A burst of `count` particles at once (1-200), whatever its Rate.
	Emit = function(self, count)
		emit({ o = "particles", id = D[self].id, n = math.clamp(math.floor(tonumber(count) or 10), 1, 200) })
	end,
	-- Takes away every particle it has out right now.
	Clear = function(self)
		emit({ o = "particles", id = D[self].id, clear = true })
	end,
}

Methods.Seat = {
	-- Sits that player down on this seat (server: tells their app; they can jump off).
	Sit = function(self, humanoid)
		local model = isInstance(humanoid) and D[humanoid].parent
		local player = model and Methods.Players.GetPlayerFromCharacter(nil, model)
		if not player then
			error("Seat:Sit needs a player's Humanoid", 2)
		end
		if role == "server" then
			emit({ o = "sit", to = D[player].props.UserId, id = D[self].id })
		elseif D[player].props.UserId == localUserId then
			emit({ o = "sit", id = D[self].id })
		end
	end,
}

Methods.Rig = {
	-- Plays an animation on this Rig: "anim://12" (or 12) from the animator, or a built-in move.
	PlayAnimation = function(self, anim)
		local ref = animRef(anim, 3)
		setProp(self, "Animation", ref)
		if inScope(self) then
			-- Starts it over even if it was already this one.
			emit({ o = "rig_anim", id = D[self].id, anim = ref })
		end
	end,
	StopAnimation = function(self)
		setProp(self, "Animation", "idle")
	end,
}

Methods.Tool = {
	-- Fires Activated as if the player clicked (on this side only).
	Activate = function(self)
		if D[self].props.Enabled then
			fireEvent(self, "Activated")
		end
	end,
	Deactivate = function(self)
		fireEvent(self, "Deactivated")
	end,
}

-- Appearance: how a player looks in this place only (their real avatar is untouched).
local LOOK_PARTS = { HeadColor = "head", TorsoColor = "torso", LeftArmColor = "arm_l", RightArmColor = "arm_r", LeftLegColor = "leg_l", RightLegColor = "leg_r" }

local function appearanceLook(app)
	local p = D[app].props
	local look = {
		colors = {},
		face = tostring(p.Face or ":D"),
		accessories = {},
		keep = { colors = p.KeepColors == true, face = p.KeepFace == true, accessories = p.KeepAccessories == true },
	}
	for key, part in LOOK_PARTS do
		look.colors[part] = Color3.ToHex(p[key])
	end
	for a in string.gmatch(tostring(p.Accessories or ""), "[^,%s]+") do
		look.accessories[#look.accessories + 1] = a
	end
	return look
end

-- A look table ({colors, face, accessories}) as a new Appearance.
local function lookToAppearance(look)
	look = type(look) == "table" and look or {}
	local colors = type(look.colors) == "table" and look.colors or {}
	local app = create("Appearance")
	local p = D[app].props
	for key, part in LOOK_PARTS do
		if type(colors[part]) == "string" then
			p[key] = Color3.fromHex(colors[part])
		end
	end
	if look.face then
		p.Face = tostring(look.face)
	end
	p.Accessories = table.concat(type(look.accessories) == "table" and look.accessories or {}, ",")
	return app
end

local function applyLook(player, look)
	local d = D[player]
	d.appliedLook = look
	emit({ o = "look", to = d.props.UserId, look = look or { reset = true } })
end

local function isAppearance(v)
	return typeOf(v) == "Instance" and D[v] and D[v].class.name == "Appearance"
end

Methods.Player = {
	-- LocalScripts: the pointer (Hit, Target, X, Y, Icon, Button1Down...).
	GetMouse = function(self)
		if role ~= "client" or D[self].props.UserId ~= localUserId then
			error("GetMouse only works on the LocalPlayer in a LocalScript", 2)
		end
		return Mouse
	end,
	-- Dresses this player in an Appearance, in this place only.
	ApplyAppearance = function(self, app)
		if role ~= "server" then
			error("ApplyAppearance can only be called from a Script", 2)
		end
		if not isAppearance(app) then
			error("ApplyAppearance needs an Appearance", 2)
		end
		applyLook(self, appearanceLook(app))
	end,
	-- Their own look again.
	ResetAppearance = function(self)
		if role ~= "server" then
			error("ResetAppearance can only be called from a Script", 2)
		end
		applyLook(self, nil)
	end,
	-- Where they came from and what TeleportService sent along (nil when they just joined).
	GetJoinData = function(self)
		local j = D[self].joinData
		if not j and role == "client" and D[self].props.UserId == localUserId then
			j = later.clientJoin
		end
		return { TeleportData = j and j.data or nil, SourcePlaceId = j and j.from or nil }
	end,
	Kick = function(self, message)
		if role ~= "server" then
			-- A LocalScript may kick its own player (shown the same way).
			if localUserId and D[self].props.UserId == localUserId then
				emit({ o = "kick_self", msg = tostring(message or "") })
				return
			end
			error("a LocalScript can only kick the LocalPlayer", 2)
		end
		emit({ o = "kick", to = D[self].props.UserId, msg = tostring(message or "") })
	end,
	LoadCharacter = function(self)
		if role ~= "server" then
			error("LoadCharacter can only be called from a Script", 2)
		end
		respawnAt[self] = nil
		loadCharacter(self)
	end,
	-- Moves the player's character (server: tells their app to teleport).
	-- Server: flies the player's character in a straight line to `pos` over `seconds`
	-- (walls stop it). With Humanoid.Floating on it then stays up there; off, it falls.
	-- The movement check expects the trip, so it isn't taken for a flying cheat.
	Glide = function(self, pos, seconds)
		if role ~= "server" then
			error("Glide can only be called from a Script", 2)
		end
		if typeOf(pos) ~= "Vector3" then
			error("Glide needs a Vector3", 2)
		end
		local t = math.clamp(tonumber(seconds) or 1, 0.05, 30)
		emit({ o = "glide", to = D[self].props.UserId, pos = encodeValue(pos), t = t })
	end,
	-- Server: seconds since this player's app last reported in (it does at least once a
	-- second, standing still too). A few seconds means their connection froze: what
	-- the server knows about them is old, so don't let a hit land on where they were.
	GetNetworkIdle = function(self)
		if role ~= "server" then
			return 0
		end
		local t = lastHeard[self]
		return t and math.max(0, simTime - t) or 0
	end,
	Teleport = function(self, pos)
		if typeOf(pos) ~= "Vector3" then
			error("Teleport needs a Vector3", 2)
		end
		-- Only the server moves characters: a client-side teleport would look like cheating.
		if role ~= "server" then
			error("Teleport can only be called from a Script (use a RemoteEvent to ask the server)", 2)
		end
		emit({ o = "spawn", to = D[self].props.UserId, pos = encodeValue(pos) })
	end,
}

Methods.Players = {
	-- What this player wears here right now, as a new Appearance to change and apply.
	GetAppearanceAsync = function(_, userId)
		local player = playersByUser[tonumber(userId)]
		if not player then
			error("GetAppearanceAsync: that player isn't in this server", 2)
		end
		local own = D[player].ownLook or {}
		local applied = D[player].appliedLook
		local look = { colors = own.colors or {}, face = own.face, accessories = own.accessories or {} }
		if applied then
			if not applied.keep.colors then
				look.colors = applied.colors
			end
			if not applied.keep.face then
				look.face = applied.face
			end
			if not applied.keep.accessories then
				look.accessories = applied.accessories
			end
		end
		return lookToAppearance(look)
	end,
	-- Anyone's own look by their username, even if they aren't here (server Scripts).
	GetUserAppearanceAsync = function(_, username)
		if role ~= "server" then
			error("GetUserAppearanceAsync works in server Scripts only", 2)
		end
		local co = coroutine.running()
		local rid = nextDsRid
		nextDsRid += 1
		pendingDs[rid] = co
		emit({ o = "ulook", rid = rid, name = tostring(username) })
		local ok, value, err = coroutine.yield()
		if not ok then
			error("GetUserAppearanceAsync: " .. tostring(err), 2)
		end
		return lookToAppearance(value)
	end,
	GetPlayers = function(self)
		local out = {}
		for _, ch in D[self].children do
			if D[ch].class.name == "Player" then
				out[#out + 1] = ch
			end
		end
		return out
	end,
	GetPlayerByUserId = function(_, id)
		return playersByUser[tonumber(id)]
	end,
	GetPlayerFromCharacter = function(_, model)
		for _, p in playersByUser do
			if D[p].props.Character == model then
				return p
			end
		end
		return nil
	end,
}

-- Health rules run where health lives (the server): dying, respawning, healing.
local humanoidHealthChanged
propHooks.Humanoid = {
	Health = function(hum)
		humanoidHealthChanged(hum)
	end,
}
function humanoidHealthChanged(hum)
	local d = D[hum]
	local p = d.props
	fireEvent(hum, "HealthChanged", p.Health)
	if p.Health <= 0 and not d.dead then
		d.dead = true
		fireEvent(hum, "Died")
		if role == "server" then
			local model = d.parent
			local player = model and Methods.Players.GetPlayerFromCharacter(nil, model)
			if player then
				respawnAt[player] = simTime + (starterValue("RespawnTime") or 3)
			end
		end
	end
end

local function stepHumanoids(dt)
	for player, at in respawnAt do
		if not D[player] or D[player].destroyed then
			respawnAt[player] = nil
		elseif simTime >= at then
			respawnAt[player] = nil
			loadCharacter(player)
		end
	end
	for _, player in playersByUser do
		local model = D[player].props.Character
		local hum = model and D[model] and Methods.Instance.FindFirstChildOfClass(model, "Humanoid")
		if hum then
			local p = D[hum].props
			if p.AutoHeal and p.Health > 0 and p.Health < p.MaxHealth and p.HealthRegen > 0 then
				hum.Health = math.min(p.MaxHealth, p.Health + p.HealthRegen * dt)
			end
		end
	end
end

---------------------------------------------------------------------------
-- Scripts
---------------------------------------------------------------------------
local sharedEnv -- globals every script sees (read-only)
local moduleCache = {} -- ModuleScript -> { done, value } or { loading = true }

local function scriptPrint(level, ...)
	local n = select("#", ...)
	local parts = {}
	for i = 1, n do
		parts[i] = tostring((select(i, ...)))
	end
	local src = currentScript and D[currentScript] and getFullName(currentScript) or nil
	emit({ o = "print", level = level, msg = table.concat(parts, " "), src = src })
end

function report(msg, scriptInst)
	local src = scriptInst and D[scriptInst] and getFullName(scriptInst) or nil
	emit({ o = "print", level = "error", msg = tostring(msg), src = src })
end

local function loadChunk(scriptInst)
	local d = D[scriptInst]
	local source = d.props.Source or ""
	local fn, err = compile(source, "=" .. getFullName(scriptInst))
	if not fn then
		report(err, scriptInst)
		return nil
	end
	local env = setmetatable({ script = scriptInst }, { __index = sharedEnv })
	setfenv(fn, env)
	return fn
end

local function requireModule(mod)
	if not isInstance(mod) or D[mod].class.name ~= "ModuleScript" then
		error("require needs a ModuleScript", 2)
	end
	local cached = moduleCache[mod]
	if cached then
		if cached.loading then
			error("require loop: " .. getFullName(mod) .. " requires itself", 2)
		end
		return cached.value
	end
	moduleCache[mod] = { loading = true }
	local fn = loadChunk(mod)
	if not fn then
		moduleCache[mod] = nil
		error("module " .. getFullName(mod) .. " failed to compile", 2)
	end
	local prev = currentScript
	currentScript = mod
	local ok, value = pcall(fn)
	currentScript = prev
	if not ok then
		moduleCache[mod] = nil
		error(value, 2)
	end
	moduleCache[mod] = { value = value }
	return value
end

-- Is this script allowed to run where it is right now?
local function runnable(inst)
	local d = D[inst]
	if not d.props.Enabled then
		return false
	end
	local cls = d.class.name
	if cls == "Script" and role == "server" then
		-- The Players service holds Backpacks, so Scripts in a player's Tools run too.
		for _, svc in { services.Workspace, services.ServerScriptService, services.Players } do
			if svc and Methods.Instance.IsDescendantOf(inst, svc) then
				return true
			end
		end
		return false
	elseif cls == "LocalScript" and role == "client" then
		local me = localUserId and playersByUser[localUserId]
		if not me then
			return false
		end
		-- Under the LocalPlayer (PlayerGui, PlayerScripts, Backpack) or in their character.
		local char = D[me].props.Character
		return Methods.Instance.IsDescendantOf(inst, me) or (char ~= nil and D[char] ~= nil and Methods.Instance.IsDescendantOf(inst, char))
	end
	return false
end

local function runScript(inst)
	local d = D[inst]
	if d.ran or not runnable(inst) then
		return
	end
	d.ran = true
	local fn = loadChunk(inst)
	if not fn then
		return
	end
	local co = coroutine.create(fn)
	threadScript[co] = inst
	resume(co)
end

function startScriptsIn(root)
	local list = { root }
	descendants(root, list)
	for _, v in list do
		local cls = D[v].class.name
		if cls == "Script" or cls == "LocalScript" then
			runScript(v)
		end
	end
end

propHooks.Script = {
	Enabled = function(inst)
		if started and D[inst].props.Enabled then
			runScript(inst)
		end
	end,
}
propHooks.LocalScript = propHooks.Script

---------------------------------------------------------------------------
-- Building the tree from a place (.melt) and from the network
---------------------------------------------------------------------------
-- Place instance JSON: { c = class, n = name, p = { props }, k = { children } }
local function buildFromPlace(node, parent, refs, skip)
	if type(node) ~= "table" then
		return nil
	end
	local isRoot = not skip and parent == nil and refs.count == 0 and node.c == "DataModel"
	if not isRoot then
		refs.count += 1
	end
	if skip or not classes[node.c] or (node.c == "DataModel" and not isRoot) then
		for _, ch in node.k or {} do
			buildFromPlace(ch, nil, refs, true)
		end
		return nil
	end
	local inst
	if isRoot then
		inst = DataModel
	elseif classes[node.c].raw.service and parent == DataModel then
		inst = services[node.c] or create(node.c)
		services[node.c] = inst
	else
		inst = create(node.c)
	end
	if not isRoot then
		refs.instances[refs.count] = inst
	end
	local d = D[inst]
	d.name = node.n or node.c
	for k, v in node.p or {} do
		local p = d.class.props[k]
		if p and p.ref_class then
			local marker = type(v) == "table" and next(v)
			local index = marker == "$ref" and next(v, marker) == nil and v[marker]
			if type(index) == "number" and index >= 1 and index <= 20000 and index % 1 == 0 then
				table.insert(refs.links, { owner = inst, key = k, index = index, refClass = p.ref_class })
			end
		elseif p then
			local ok, val = pcall(coerce, d.class, k, p, decodeValue(v))
			if ok then
				d.props[k] = val
			end
		end
	end
	if parent and inst ~= DataModel and d.parent ~= parent then
		d.parent = parent
		table.insert(D[parent].children, inst)
	end
	for _, ch in node.k or {} do
		buildFromPlace(ch, inst, refs)
	end
	return inst
end

local function ensureServices()
	for _, name in schema.services do
		if not services[name] then
			local s = create(name)
			D[s].name = name
			D[s].parent = DataModel
			table.insert(D[DataModel].children, s)
			services[name] = s
		end
	end
	if not services.Players then
		local s = create("Players")
		D[s].name = "Players"
		D[s].parent = DataModel
		table.insert(D[DataModel].children, s)
		services.Players = s
	end
	local sp = services.StarterPlayer
	if not Methods.Instance.FindFirstChildOfClass(sp, "StarterPlayerScripts") then
		local s = create("StarterPlayerScripts")
		D[s].name = "StarterPlayerScripts"
		D[s].parent = sp
		table.insert(D[sp].children, s)
	end
end

-- Snapshot of everything a joining player should see, as "new" operations.
local function snapshotOps()
	local saved = ops
	ops = {}
	for _, ch in D[DataModel].children do
		if inScope(ch) then
			emitNew(ch)
		end
	end
	local out = ops
	ops = saved
	return out
end

---------------------------------------------------------------------------
-- DataModel (game) and the globals scripts see
---------------------------------------------------------------------------
-- TeleportService: moves players to another place of the same game (its main place and
-- sub-places share DataStores, badges and passes). Teleport sends one player to a server
-- with room; TeleportPartyAsync takes a group into a new server of their own (an elevator
-- into a round). TeleportData goes along: player:GetJoinData().TeleportData there.
do
	local TeleportService = { TeleportInitFailed = Signal.new("TeleportInitFailed") }
	local function placeId(p)
		p = tostring(p or "")
		if not string.match(p, "^p%w+$") then
			error("TeleportService needs a place id like \"p1a2b3c4d5\" (Studio: Game > Places)", 3)
		end
		return p
	end
	local function players(list)
		local out = {}
		for _, pl in (typeof(list) == "Instance" and { list } or list or {}) do
			if typeOf(pl) == "Instance" and D[pl] and D[pl].class.name == "Player" then
				table.insert(out, D[pl].props.UserId)
			end
		end
		return out
	end
	local function send(place, list, data, party)
		local uids = players(list)
		if role == "server" then
			if #uids > 0 then
				emit({ o = "tp", to = uids, place = place, data = data, party = party })
			end
		else
			-- A LocalScript can only send its own player.
			if #uids ~= 1 or uids[1] ~= localUserId then
				error("a LocalScript can only teleport the LocalPlayer", 3)
			end
			emit({ o = "tp", place = place, data = data })
		end
	end
	function TeleportService:Teleport(place, player, teleportData)
		send(placeId(place), { player }, teleportData)
	end
	function TeleportService:TeleportAsync(place, list, options)
		local data = type(options) == "table" and options.TeleportData or nil
		local party = type(options) == "table" and options.ShouldReserveServer == true
		send(placeId(place), list, data, party)
	end
	function TeleportService:TeleportPartyAsync(place, list, teleportData)
		if role ~= "server" then
			error("TeleportPartyAsync can only be called from a Script", 2)
		end
		send(placeId(place), list, teleportData, true)
	end
	function TeleportService:GetLocalPlayerTeleportData()
		return later.clientJoin and later.clientJoin.data or nil
	end
	later.TeleportService = setmetatable(TeleportService, {
		__tostring = function()
			return "TeleportService"
		end,
	})
end

-- VRService: where this app's VR player has their head and hands (world space, studs and
-- degrees like a part's Position / Rotation), fresh every frame, for places that move
-- players by hand in their own way (see the gorilla example). Only on the player's own app.
do
	local VRService = {}
	local function pose(kind)
		local all = later.vrPoses
		return all and all[tostring(kind)]
	end
	function VRService:GetUserPosition(kind)
		local e = pose(kind)
		return e and e.p
	end
	function VRService:GetUserRotation(kind)
		local e = pose(kind)
		return e and e.r
	end
	function VRService:GetUserCFrameEnabled(kind)
		return pose(kind) ~= nil
	end
	later.VRService = setmetatable(VRService, {
		__index = function(_, key)
			if key == "VREnabled" then
				return UIS.VREnabled
			end
			return nil
		end,
		__newindex = function(_, key)
			error("VRService." .. tostring(key) .. " can't be changed by scripts", 2)
		end,
		__tostring = function()
			return "VRService"
		end,
	})
end

local specialServices = {
	TeleportService = later.TeleportService,
	VRService = later.VRService,
	RunService = RunService,
	TweenService = TweenService,
	UserInputService = UserInputService,
	ContextActionService = later.ContextActionService,
	GuiService = later.GuiService,
	LocalizationService = LocalizationService,
	Debris = Debris,
	HttpService = HttpService,
	MarketplaceService = MarketplaceService,
	DataStoreService = DataStoreService,
	BadgeService = BadgeService,
	CollectionService = CollectionService,
}
Methods.DataModel = {
	GetService = function(_, name)
		if specialServices[name] then
			return specialServices[name]
		end
		local s = services[name]
		if not s then
			error("no service named " .. tostring(name), 2)
		end
		return s
	end,
}
Methods.DataModel.FindService = Methods.DataModel.GetService

local G = _G
local function buildEnv()
	local safeOs = table.freeze({ clock = os.clock, time = os.time, date = os.date, difftime = os.difftime })
	local safeDebug = table.freeze({ traceback = debug.traceback, info = debug.info })
	local env = {
		game = DataModel,
		Instance = table.freeze({ new = Instance.new }),
		Vector3 = table.freeze(Vector3),
		Vector2 = table.freeze(Vector2),
		Color3 = table.freeze(Color3),
		UDim = table.freeze(UDim),
		UDim2 = table.freeze(UDim2),
		TweenInfo = table.freeze(TweenInfo),
		Random = table.freeze(later.Random),
		RaycastParams = RaycastParams,
		OverlapParams = RaycastParams,
		Enum = Enum,
		task = table.freeze(task),
		wait = task.wait,
		spawn = task.spawn,
		delay = task.delay,
		print = function(...)
			scriptPrint("info", ...)
		end,
		warn = function(...)
			scriptPrint("warn", ...)
		end,
		require = requireModule,
		typeof = function(v)
			if isInstance(v) then
				return "Instance"
			end
			return typeOf(v)
		end,
		tick = function()
			return os.time() + (clock() % 1)
		end,
		time = function()
			return simTime
		end,
		Strings = table.freeze(Strings),
		os = safeOs,
		debug = safeDebug,
	}
	-- Plain Luau libraries and functions; the host hooks (__init...) and fenv stay hidden.
	for _, name in {
		"math", "string", "table", "coroutine", "utf8", "bit32", "buffer", "vector",
		"pairs", "ipairs", "next", "select", "type", "tostring", "tonumber", "pcall", "xpcall", "error",
		"assert", "setmetatable", "getmetatable", "rawget", "rawset", "rawequal", "rawlen", "unpack", "newproxy", "gcinfo",
	} do
		if env[name] == nil and G[name] ~= nil then
			env[name] = G[name]
		end
	end
	env._G = env
	-- On a client the Workspace arrives from the server after this runs, so look it up late.
	setmetatable(env, {
		__index = function(_, key)
			if key == "workspace" or key == "Workspace" then
				return services.Workspace
			end
			return nil
		end,
	})
	return table.freeze(env)
end

---------------------------------------------------------------------------
-- Client setup: PlayerGui and PlayerScripts come from StarterGui / StarterPlayerScripts
---------------------------------------------------------------------------
local localReady = false
local function setupLocalPlayer()
	if localReady or role ~= "client" or not started then
		return
	end
	local me = localUserId and playersByUser[localUserId]
	if not me then
		return
	end
	localReady = true
	local pl = services.Players
	D[pl].extra = D[pl].extra or {}
	D[pl].extra.LocalPlayer = me
	-- workspace.CurrentCamera exists only on this device.
	local ws = services.Workspace
	if ws then
		local cam = create("Camera")
		D[cam].name = "Camera"
		setParent(cam, ws)
		D[ws].extra = D[ws].extra or {}
		D[ws].extra.CurrentCamera = cam
	end
	local gui = create("PlayerGui")
	D[gui].name = "PlayerGui"
	setParent(gui, me)
	local scripts = create("PlayerScripts")
	D[scripts].name = "PlayerScripts"
	setParent(scripts, me)
	if services.StarterGui then
		for _, ch in D[services.StarterGui].children do
			setParent(clone(ch), gui)
		end
	end
	local sps = services.StarterPlayer and Methods.Instance.FindFirstChildOfClass(services.StarterPlayer, "StarterPlayerScripts")
	if sps then
		for _, ch in D[sps].children do
			setParent(clone(ch), scripts)
		end
	end
end

---------------------------------------------------------------------------
-- Host API
---------------------------------------------------------------------------
local handlers = {}

local function characterRoot(player)
	local model = player and D[player] and D[player].props.Character
	return model and D[model] and findChild(model, "HumanoidRootPart")
end
local function humanoidOf(player)
	local model = player and D[player] and D[player].props.Character
	return model and D[model] and Methods.Instance.FindFirstChildOfClass(model, "Humanoid")
end

-- A character's speed (HumanoidRootPart.AssemblyLinearVelocity): read, the app's own player
-- as it moves right now (elsewhere the last one set); set, that player's app moves them
-- off at that speed (a push, a dash, a launch pad, or moving by hand every frame).
do
	local function ownerOf(root)
		local model = D[root].parent
		if D[root].name ~= "HumanoidRootPart" or not model then
			return nil
		end
		return Methods.Players.GetPlayerFromCharacter(nil, model)
	end
	function later.velocityOf(inst)
		local player = ownerOf(inst)
		if role == "client" and player and D[player].props.UserId == localUserId and later.myVel then
			return later.myVel
		end
		return D[inst].vel or v3(0, 0, 0)
	end
	function later.setVelocity(inst, v)
		v = v3(v.X, v.Y, v.Z)
		D[inst].vel = v
		local player = ownerOf(inst)
		if not player then
			return
		end
		if role == "server" then
			emit({ o = "vel", to = D[player].props.UserId, v = encodeValue(v) })
		elseif D[player].props.UserId == localUserId then
			later.myVel = v
			emit({ o = "vel", v = encodeValue(v) })
		end
	end
	-- Every frame from this app: the player's own character (where, how fast) and, in VR,
	-- the headset and the hands.
	function later.stepMe(me, others)
		-- Other players where this app shows them, so LocalScripts see them move too.
		if type(others) == "table" then
			for uid, p in others do
				local root = characterRoot(playersByUser[tonumber(uid)])
				if root and type(p) == "table" then
					setProp(root, "Position", v3(tonumber(p[1]) or 0, tonumber(p[2]) or 0, tonumber(p[3]) or 0), true)
				end
			end
		end
		local player = localUserId and playersByUser[localUserId]
		local root = characterRoot(player)
		local p, v = me.p, me.v
		if root and type(p) == "table" then
			setProp(root, "Position", v3(tonumber(p[1]) or 0, tonumber(p[2]) or 0, tonumber(p[3]) or 0), true)
		end
		if type(v) == "table" then
			later.myVel = v3(tonumber(v[1]) or 0, tonumber(v[2]) or 0, tonumber(v[3]) or 0)
		end
		local poses = nil
		if type(me.vr) == "table" then
			poses = {}
			for kind, e in me.vr do
				local a, b = e.p, e.r
				poses[kind] = {
					p = v3(tonumber(a[1]) or 0, tonumber(a[2]) or 0, tonumber(a[3]) or 0),
					r = v3(tonumber(b[1]) or 0, tonumber(b[2]) or 0, tonumber(b[3]) or 0),
				}
			end
		end
		later.vrPoses = poses
	end
end

---------------------------------------------------------------------------
-- Teams: a player's Team sets their TeamColor (and makes them not Neutral); new players
-- go on the AutoAssignable team with the fewest players.
---------------------------------------------------------------------------
Methods.Team = {
	GetPlayers = function(team)
		local out = {}
		for _, p in playersByUser do
			if D[p].props.Team == team then
				out[#out + 1] = p
			end
		end
		return out
	end,
}
Methods.Teams = {
	GetTeams = function(teams)
		local out = {}
		for _, ch in D[teams].children do
			if D[ch].class.name == "Team" then
				out[#out + 1] = ch
			end
		end
		return out
	end,
}
propHooks.Player = {
	Team = function(p)
		local d = D[p]
		local team = d.props.Team
		local before = d.team
		if team ~= nil and not (D[team] and D[team].class.name == "Team") then
			team = nil
			d.props.Team = nil
		end
		d.team = team
		if team then
			setProp(p, "TeamColor", D[team].props.TeamColor)
			setProp(p, "Neutral", false)
		else
			setProp(p, "Neutral", true)
		end
		if before ~= team then
			if before and D[before] then
				fireEvent(before, "PlayerRemoved", p)
			end
			if team then
				fireEvent(team, "PlayerAdded", p)
			end
		end
	end,
}
propHooks.IntValue = {
	Value = function(inst)
		local v = D[inst].props.Value
		if type(v) == "number" and v ~= math.round(v) then
			setProp(inst, "Value", math.round(v))
		end
	end,
}

function later.autoTeam(player)
	local teams = services.Teams
	if not teams then
		return
	end
	local best, fewest = nil, math.huge
	for _, t in D[teams].children do
		if D[t].class.name == "Team" and D[t].props.AutoAssignable then
			local n = #Methods.Team.GetPlayers(t)
			if n < fewest then
				best, fewest = t, n
			end
		end
	end
	if best then
		setProp(player, "Team", best)
	end
end

-- An Explosion in the Workspace (server): every part in the blast hears Hit, characters
-- close enough die; it cleans itself up a moment later. Apps draw the blast.
function later.explode(inst)
	local d = D[inst]
	if not d or d.destroyed then
		return
	end
	local p = d.props
	local pos = p.Position
	local r = math.max(tonumber(p.BlastRadius) or 0, 0)
	local killR = r * math.clamp(tonumber(p.DestroyJointRadiusPercent) or 0, 0, 1)
	for _, part in queryParts(nil) do
		local dist = (D[part].props.Position - pos).Magnitude
		if dist <= r then
			fireEvent(inst, "Hit", part, dist)
		end
	end
	if killR > 0 then
		for _, player in playersByUser do
			local root = characterRoot(player)
			local hum = humanoidOf(player)
			if root and hum and D[root] and (D[root].props.Position - pos).Magnitude <= killR then
				setProp(hum, "Health", 0)
			end
		end
	end
	task.delay(1.5, function()
		if D[inst] and not D[inst].destroyed then
			destroy(inst)
		end
	end)
end

-- server: a player joined / left
function handlers.player_add(e)
	local p = create("Player")
	local d = D[p]
	d.name = tostring(e.name)
	d.props.DisplayName = tostring(e.display or e.name)
	d.props.UserId = tonumber(e.userId) or 0
	d.props.Language = tostring(e.lang or "en")
	d.props.VREnabled = e.vr == true
	d.props.HasMeltiewPlus = role == "server" and e.meltiew_plus == true
	d.joinData = type(e.join) == "table" and e.join or nil
	setPassOwner(d.props.UserId, e.passes)
	setPassInfo(e.pass_info)
	setBadgeOwner(d.props.UserId, e.badges)
	setBadgeInfo(e.badge_info)
	d.props.CameraMode = starterValue("CameraMode") or "Classic"
	d.props.CameraMinZoom = starterValue("CameraMinZoom") or 0.5
	d.props.CameraMaxZoom = starterValue("CameraMaxZoom") or 14
	playersByUser[d.props.UserId] = p
	d.ownLook = type(e.look) == "table" and e.look or {}
	local bp = create("Backpack")
	D[bp].name = "Backpack"
	setParent(bp, p)
	if role == "server" then
		later.autoTeam(p)
	end
	setParent(p, services.Players)
	fireEvent(services.Players, "PlayerAdded", p)
	-- An Appearance in StarterPlayer dresses everyone who joins (unless a script already did).
	local sp = services.StarterPlayer
	if role == "server" and sp and not d.appliedLook then
		for _, ch in D[sp].children do
			if D[ch].class.name == "Appearance" then
				applyLook(p, appearanceLook(ch))
				break
			end
		end
	end
	loadCharacter(p)
end
function handlers.player_plus(e)
	if role ~= "server" then
		return
	end
	local player = playersByUser[tonumber(e.userId)]
	if player then
		setProp(player, "HasMeltiewPlus", e.active == true)
	end
end

function handlers.player_remove(e)
	local p = playersByUser[tonumber(e.userId)]
	if not p then
		return
	end
	fireEvent(services.Players, "PlayerRemoving", p)
	playersByUser[tonumber(e.userId)] = nil
	respawnAt[p] = nil
	lastHeard[p] = nil
	local model = D[p].props.Character
	if model and D[model] then
		destroy(model)
	end
	destroy(p)
end
-- where a player's character is (sent by their app; kept off the wire)
function handlers.pos(e)
	local player = role == "server" and playersByUser[tonumber(e.userId)] or (localUserId and playersByUser[localUserId])
	if player and role == "server" then
		lastHeard[player] = simTime
	end
	local root = characterRoot(player)
	if root then
		setProp(root, "Position", decodeValue(e.p), true)
	end
end
-- Physics parts: the app simulating each unanchored part reports where it went.
-- Scripts see it there (and new players get it there) without echoing it back.
function handlers.phys(e)
	for _, u in e.u or {} do
		local inst = byId[tostring(u[1])]
		local d = inst and D[inst]
		if d and d.props.Anchored == false and d.props.Position ~= nil then
			setProp(inst, "Position", v3(tonumber(u[2]) or 0, tonumber(u[3]) or 0, tonumber(u[4]) or 0), true)
			setProp(inst, "Rotation", v3(tonumber(u[5]) or 0, tonumber(u[6]) or 0, tonumber(u[7]) or 0), true)
		end
	end
end
-- TeleportService couldn't send this player (not a place of this game).
function handlers.tp_failed(e)
	local player = playersByUser[tonumber(e.userId)]
	if player then
		later.TeleportService.TeleportInitFailed:_fire(player, "InvalidPlace", tostring(e.err or ""), tostring(e.place or ""))
	end
end
function handlers.died(e)
	local hum = humanoidOf(playersByUser[tonumber(e.userId)])
	if hum and D[hum].props.Health > 0 then
		hum.Health = 0
	end
end
function handlers.fire(e)
	local remote = byId[e.id]
	if not remote or D[remote].class.name ~= "RemoteEvent" then
		return
	end
	if role == "server" then
		local player = playersByUser[tonumber(e.userId)]
		if player then
			fireEvent(remote, "OnServerEvent", player, unpackArgs(e.args))
		end
	else
		fireEvent(remote, "OnClientEvent", unpackArgs(e.args))
	end
end
function handlers.invoke(e)
	local remote = byId[e.id]
	local player = playersByUser[tonumber(e.userId)]
	if not remote or not player then
		return
	end
	local rid = e.rid
	task.spawn(function()
		local cb = D[remote].extra and D[remote].extra.OnServerInvoke
		local result
		if type(cb) ~= "function" then
			result = { false, "OnServerInvoke is not set on " .. getFullName(remote) }
		else
			result = table.pack(pcall(cb, player, unpackArgs(e.args)))
		end
		local ok = result[1]
		local values = ok and packArgs(table.unpack(result, 2, result.n)) or tostring(result[2])
		emit({ o = "ret", to = D[player].props.UserId, rid = rid, ok = ok, values = values })
	end)
end
function handlers.ret(e)
	local co = pendingInvokes[e.rid]
	pendingInvokes[e.rid] = nil
	if co and coroutine.status(co) == "suspended" then
		resume(co, e.ok, e.values)
	end
end
-- a player sat down on a Seat (id) or got up (no id)
function handlers.seat(e)
	local player = playersByUser[tonumber(e.userId)]
	local hum = player and humanoidOf(player)
	if not hum then
		return
	end
	for _, s in descendants(services.Workspace, {}) do
		if D[s].class.isA.Seat and D[s].props.Occupant == hum then
			setProp(s, "Occupant", nil)
			later.vehicleChanged(s)
		end
	end
	local seat = e.id and byId[e.id]
	if seat and D[seat].class.isA.Seat and not D[seat].props.Disabled then
		-- One per seat: someone (alive) is already on it, so this player stands back up.
		local occ = D[seat].props.Occupant
		if occ and occ ~= hum and D[occ] and not D[occ].destroyed and (D[occ].props.Health or 0) > 0 then
			emit({ o = "sit", to = D[player].props.UserId, id = "" })
			return
		end
		setProp(seat, "Occupant", hum)
		later.vehicleChanged(seat)
	end
end

-- The driver's app drove a VehicleSeat somewhere: the whole vehicle is there now (quietly:
-- everyone's apps already move it), and scripts see the driver's throttle and steering.
function handlers.veh(e)
	local vs = byId[tostring(e.id)]
	if not vs or D[vs].class.name ~= "VehicleSeat" or type(e.p) ~= "table" or type(e.r) ~= "table" then
		return
	end
	local function num(t, i)
		return tonumber(t[i]) or 0
	end
	later.moveVehicle(vs, v3(num(e.p, 1), num(e.p, 2), num(e.p, 3)), v3(num(e.r, 1), num(e.r, 2), num(e.r, 3)))
	local th = math.clamp(tonumber(e.th) or 0, -1, 1)
	local st = math.clamp(tonumber(e.st) or 0, -1, 1)
	local function sign(x)
		return x > 0.1 and 1 or (x < -0.1 and -1 or 0)
	end
	-- (Everything else first: a script woken by Throttle sees the rest as it is now.)
	setProp(vs, "Speed", math.round((tonumber(e.sp) or 0) * 10) / 10)
	setProp(vs, "ThrottleFloat", math.round(th * 100) / 100)
	setProp(vs, "SteerFloat", math.round(st * 100) / 100)
	setProp(vs, "Steer", sign(st))
	setProp(vs, "Throttle", sign(th))
end

function handlers.touch(e)
	local part = byId[e.id]
	local player = role == "server" and playersByUser[tonumber(e.userId)] or (localUserId and playersByUser[localUserId])
	local root = characterRoot(player)
	if part and root and D[part].props.CanTouch then
		fireEvent(part, e.ended and "TouchEnded" or "Touched", root)
		-- Walking into a Tool lying in the world picks it up.
		local tool = D[part] and D[part].parent
		if role == "server" and not e.ended and D[part].name == "Handle" and tool and D[tool].class.name == "Tool" then
			local hum = humanoidOf(player)
			local ws = services.Workspace
			if hum and D[hum].props.Health > 0 and not isCharacter(D[tool].parent) and Methods.Instance.IsDescendantOf(tool, ws)
				and simTime - (D[tool].droppedAt or -10) > 1.5 then
				setParent(tool, backpackOf(player))
				if not Methods.Instance.FindFirstChildOfClass(D[hum].parent, "Tool") then
					equipTool(hum, tool)
				end
			end
		end
	end
end

-- The player picked a tool in their hotbar, clicked with it, or dropped it.
function handlers.tool(e)
	local player = role == "server" and playersByUser[tonumber(e.userId)] or (localUserId and playersByUser[localUserId])
	local hum = humanoidOf(player)
	if not hum then
		return
	end
	local model = D[hum].parent
	local tool = e.id and byId[e.id]
	if tool and D[tool].class.name ~= "Tool" then
		return
	end
	if e.ev == "activate" or e.ev == "deactivate" then
		if tool and D[tool].parent == model and D[tool].props.Enabled and D[hum].props.Health > 0 then
			fireEvent(tool, e.ev == "activate" and "Activated" or "Deactivated")
		end
		return
	end
	if role ~= "server" then
		return
	end
	if e.ev == "equip" and tool and D[tool].parent == backpackOf(player) then
		equipTool(hum, tool)
	elseif e.ev == "unequip" then
		equipTool(hum, nil)
	elseif e.ev == "drop" and tool and D[tool].parent == model and D[tool].props.CanBeDropped then
		-- Lands in front of the character (the app says where "in front" is).
		local root = characterRoot(player)
		local at = decodeValue(e.p)
		if typeOf(at) ~= "Vector3" or (root and (at - D[root].props.Position).Magnitude > 8) then
			at = root and D[root].props.Position or v3(0, 5, 0)
		end
		local handle = findChild(tool, "Handle")
		local delta = handle and at - D[handle].props.Position or v3(0, 0, 0)
		for _, v in descendants(tool, {}) do
			if D[v].class.isA.BasePart then
				v.Position = D[v].props.Position + delta
			end
		end
		D[tool].droppedAt = simTime
		setParent(tool, services.Workspace)
	end
end

-- client: a ProceduralMesh's shape from the server (whole, or some points)
function handlers.mesh(e)
	local inst = byId[e.id]
	if not inst or D[inst].class.name ~= "ProceduralMesh" then
		return
	end
	local function nums(a)
		local o = {}
		for i, x in a or {} do
			if type(i) == "number" then
				o[i] = x
			end
		end
		return o
	end
	D[inst].mesh = { v = nums(e.v), c = nums(e.c), t = nums(e.t) }
	markMesh(inst)
end
function handlers.meshv(e)
	local inst = byId[e.id]
	local m = inst and D[inst].mesh
	if not m then
		return
	end
	for k, i in e.i or {} do
		for a = 1, 3 do
			m.v[i * 3 + a] = e.v[(k - 1) * 3 + a]
			m.c[i * 3 + a] = e.c[(k - 1) * 3 + a]
		end
		markMesh(inst, i)
	end
end

-- server: a DataStore answer
function handlers.ds_ret(e)
	local co = pendingDs[e.rid]
	pendingDs[e.rid] = nil
	if co and coroutine.status(co) == "suspended" then
		resume(co, e.ok == true, e.value, e.err)
	end
end

-- a badge was awarded to the LocalPlayer (client)
function handlers.badge_got(e)
	local id = tonumber(e.id)
	if id and localUserId then
		setBadgeOwner(localUserId, { id })
	end
end

-- a gamepass was bought (server: from the website or app; client: the dialog's answer)
function handlers.pass_bought(e)
	local uid = role == "server" and tonumber(e.userId) or localUserId
	local id = tonumber(e.id)
	local bought = e.bought ~= false
	if bought and uid and id then
		setPassOwner(uid, { id })
	end
	local player = uid and playersByUser[uid]
	if player then
		MarketplaceService.PromptGamePassPurchaseFinished:_fire(player, id, bought)
	end
end

-- client: where the pointer is and what's under it (sent by the app while it moves)
function handlers.mouse(e)
	local x, y = tonumber(e.x) or 0, tonumber(e.y) or 0
	local moved = x ~= mouseState.x or y ~= mouseState.y
	mouseState.x, mouseState.y = x, y
	mouseState.hit = decodeValue(e.hit) or mouseState.hit
	mouseState.origin = decodeValue(e.origin) or mouseState.origin
	mouseState.dir = decodeValue(e.dir) or mouseState.dir
	mouseState.target = e.target and byId[e.target] or nil
	if moved then
		mouseSignals.Move:_fire()
		UIS.InputChanged:_fire(table.freeze({ KeyCode = "Unknown", UserInputType = "MouseMovement", Position = v2(x, y) }), false)
	end
end

-- client: where the game's camera is (Camera.Position, Focus, LookVector)
function handlers.camera(e)
	local ws = services.Workspace
	local cam = ws and D[ws].extra and D[ws].extra.CurrentCamera
	if not cam or not D[cam] or D[cam].destroyed then
		return
	end
	local pos, focus, look = decodeValue(e.p), decodeValue(e.f), decodeValue(e.look)
	if D[cam].props.CameraType ~= "Scriptable" and isV3(pos) and isV3(focus) then
		setProp(cam, "Position", pos, true)
		setProp(cam, "Focus", focus, true)
	end
	if isV3(look) then
		setProp(cam, "LookVector", look, true)
	end
end
-- A ProximityPrompt used (the key held long enough, or a tap). The server checks the
-- player is really near it; each app fires it for its own player too.
function handlers.prompt(e)
	local pr = byId[e.id]
	if not pr or D[pr].destroyed or D[pr].class.name ~= "ProximityPrompt" or not D[pr].props.Enabled then
		return
	end
	local player = role == "server" and playersByUser[tonumber(e.userId)] or (localUserId and playersByUser[localUserId])
	if not player then
		return
	end
	if role == "server" then
		local root = characterRoot(player)
		local part = D[pr].parent
		if not root or not part or not D[part] or not D[part].class.isA.BasePart then
			return
		end
		if (D[root].props.Position - D[part].props.Position).Magnitude > D[pr].props.MaxActivationDistance + 6 then
			return
		end
	end
	fireEvent(pr, "Triggered", player)
end
function handlers.click(e)
	local det = byId[e.id]
	local player = playersByUser[tonumber(e.userId)]
	if det and player and D[det].class.name == "ClickDetector" then
		fireEvent(det, "MouseClick", player)
	end
end
-- A player drags a part with a DragDetector: the events, and (Geometric, anchored) the part
-- goes where they drag it, if they're close enough to be holding it.
function handlers.drag(e)
	local det = byId[e.id]
	local player = playersByUser[tonumber(e.userId)]
	local d = det and D[det]
	if not d or not player or d.class.name ~= "DragDetector" or not d.props.Enabled then
		return
	end
	local part = d.parent
	if not part or not D[part] or not D[part].class.isA.BasePart then
		return
	end
	local function vec(t)
		return type(t) == "table" and v3(tonumber(t[1]) or 0, tonumber(t[2]) or 0, tonumber(t[3]) or 0) or nil
	end
	local cursor = vec(e.p) or D[part].props.Position
	local root = characterRoot(player)
	local reach = (tonumber(d.props.MaxActivationDistance) or 30) + D[part].props.Size.Magnitude / 2 + 6
	if root and (D[root].props.Position - cursor).Magnitude > reach then
		return
	end
	if e.phase == "start" then
		fireEvent(det, "DragStart", player, cursor)
	elseif e.phase == "move" then
		local to = vec(e.pos)
		if to and d.props.ResponseStyle ~= "Custom" and D[part].props.Anchored ~= false and (not root or (D[root].props.Position - to).Magnitude <= reach + D[part].props.Size.Magnitude) then
			setProp(part, "Position", to)
		end
		fireEvent(det, "DragContinue", player, cursor)
	elseif e.phase == "end" then
		fireEvent(det, "DragEnd", player)
	end
end
-- client: buttons, text boxes and hover from the rendered UI
function handlers.gui(e)
	local inst = byId[e.id]
	if not inst then
		return
	end
	if e.ev == "text" then
		setProp(inst, "Text", tostring(e.value or ""), true)
	elseif e.ev == "activated" then
		fireEvent(inst, "Activated")
		fireEvent(inst, "MouseButton1Click")
	elseif e.ev == "focus_lost" then
		fireEvent(inst, "FocusLost", e.value == true)
	elseif e.ev == "focused" then
		fireEvent(inst, "Focused")
	elseif e.ev == "drag" and type(e.value) == "table" and D[inst].props.Draggable then
		-- Dragged on the screen (GuiObject.Draggable): where it is now; the host moved it already.
		local u = e.value
		local pos = udim2(tonumber(u[1]) or 0, tonumber(u[2]) or 0, tonumber(u[3]) or 0, tonumber(u[4]) or 0)
		if u[5] == "start" then
			fireEvent(inst, "DragBegin", D[inst].props.Position)
		end
		setProp(inst, "Position", pos, true)
		if u[5] == "end" then
			fireEvent(inst, "DragStopped", tonumber(u[6]) or 0, tonumber(u[7]) or 0)
		end
	elseif e.ev == "enter" then
		fireEvent(inst, "MouseEnter")
	elseif e.ev == "leave" then
		fireEvent(inst, "MouseLeave")
	end
end
function handlers.input(e)
	local kind = tostring(e.kind or "Keyboard")
	local key = (kind == "Keyboard" or kind == "Gamepad1") and tostring(e.key) or "Unknown"
	local pad = kind == "Gamepad1"
	-- Gamepad sticks and triggers: Position is a Vector3 (X, Y of the stick; Z of a trigger).
	local pos = pad and v3(tonumber(e.x) or 0, tonumber(e.y) or 0, tonumber(e.z) or 0) or v2(tonumber(e.x) or mouseState.x, tonumber(e.y) or mouseState.y)
	local state = e.change and "Change" or (e.down and "Begin" or "End")
	local input = table.freeze({ KeyCode = key, UserInputType = kind, Position = pos, UserInputState = state, Delta = pad and v3(0, 0, 0) or v2(0, 0) })
	if kind ~= UIS._last and kind ~= "MouseWheel" then
		UIS._last = kind
		UIS.LastInputTypeChanged:_fire(kind)
	end
	local sunk = later.casInput(input, state)
	local processed = e.ui == true or sunk
	if kind == "MouseWheel" then
		UIS.InputChanged:_fire(input, processed)
		mouseSignals[e.down and "WheelForward" or "WheelBackward"]:_fire()
		return
	end
	if e.change then
		UIS.InputChanged:_fire(input, processed)
		return
	end
	UIS._down[(kind == "Keyboard" or pad) and key or kind] = e.down == true
	if e.down then
		UIS.InputBegan:_fire(input, processed)
	else
		UIS.InputEnded:_fire(input, processed)
	end
	if e.ui ~= true then
		if kind == "MouseButton1" or kind == "Touch" then
			mouseSignals[e.down and "Button1Down" or "Button1Up"]:_fire()
		elseif kind == "MouseButton2" then
			mouseSignals[e.down and "Button2Down" or "Button2Up"]:_fire()
		end
	end
end
-- The device changed: a gamepad connected or not, what the player uses now.
function handlers.device(e)
	local had = UIS.GamepadEnabled
	UIS.GamepadEnabled = e.gamepad == true
	UIS.PreferredInput = tostring(e.preferred or UIS.PreferredInput)
	if had ~= UIS.GamepadEnabled then
		(UIS.GamepadEnabled and UIS.GamepadConnected or UIS.GamepadDisconnected):_fire("Gamepad1")
	end
end
-- An on-screen action button (ContextActionService, phones) pressed or let go.
function handlers.cas(e)
	later.casTouch(e.name, e.down == true)
end
-- client: replication from the server (same shape as the server's operations)
function handlers.new(e)
	if byId[e.id] then
		return
	end
	local info = classes[e.c]
	if not info then
		return
	end
	local inst = create(e.c, e.id)
	local d = D[inst]
	d.name = e.n or e.c
	for k, v in e.p or {} do
		local spec = info.props[k]
		if spec and spec.ref_class then
			later.applyWireTyped(inst, k, spec, v, true)
		elseif spec then
			d.props[k] = decodeValue(v)
		end
	end
	local parent = e.parent and byId[e.parent]
	if info.raw.service and parent == DataModel then
		services[e.c] = inst
	end
	if e.c == "Player" then
		playersByUser[d.props.UserId] = inst
	end
	if parent then
		setParent(inst, parent)
	end
	if e.c == "Player" and d.props.UserId == localUserId then
		setupLocalPlayer()
	end
end
function handlers.set(e)
	local inst = byId[e.id]
	if not inst then
		return
	end
	if e.k == "Name" then
		inst.Name = e.v
	else
		local spec = D[inst].class.props[e.k]
		if spec and spec.ref_class then
			later.applyWireTyped(inst, e.k, spec, e.v)
		elseif spec then
			setProp(inst, e.k, decodeValue(e.v))
		end
	end
end
function handlers.del(e)
	local inst = byId[e.id]
	if inst then
		if D[inst].class.name == "Player" then
			playersByUser[D[inst].props.UserId] = nil
		end
		destroy(inst)
	end
end
function handlers.parent(e)
	local inst, parent = byId[e.id], byId[e.parent]
	if inst and parent then
		setParent(inst, parent)
	end
end

local function hostCall(fn)
	return function(arg)
		guard.count = {}
		guard.total = 0
		guard.depth = 0
		fn(arg ~= "" and json.decode(arg) or nil)
		runDeferred()
		return flush()
	end
end

G.__init = hostCall(function(cfg)
	role = cfg.role == "client" and "client" or "server"
	idPrefix = role == "client" and "c" or ""
	buildClasses(cfg.schema)
	localUserId = tonumber(cfg.userId)
	playerLang = tostring(cfg.lang or "en")
	stringsTable = cfg.strings or {}
	if cfg.passes and localUserId then
		setPassOwner(localUserId, cfg.passes)
	end
	setPassInfo(cfg.pass_info)
	if cfg.badges and localUserId then
		setBadgeOwner(localUserId, cfg.badges)
	end
	setBadgeInfo(cfg.badge_info)
	local device = cfg.device or {}
	UIS.TouchEnabled = device.touch == true
	UIS.KeyboardEnabled = device.keyboard == true
	UIS.MouseEnabled = device.mouse == true
	UIS.GamepadEnabled = device.gamepad == true
	UIS.VREnabled = device.vr == true
	UIS.PreferredInput = tostring(device.preferred or (device.touch and "Touch" or "KeyboardAndMouse"))
	UIS._platform = tostring(device.platform or "Windows")
	UIS._tv = device.tv == true
	math.randomseed(tonumber(cfg.seed) or 1)
	DataModel = create("DataModel", "0")
	D[DataModel].name = "Game"
	D[DataModel].props.PlaceId = tostring(cfg.placeId or "")
	D[DataModel].props.GameId = tostring(cfg.gameId or cfg.placeId or "")
	later.clientJoin = cfg.join
	if role == "server" then
		if cfg.place and cfg.place.tree then
			local refs = { count = 0, instances = {}, links = {} }
			buildFromPlace(cfg.place.tree, nil, refs)
			for _, ref in refs.links do
				local target = refs.instances[ref.index]
				local d = target and D[target]
				if d and d.class.isA[ref.refClass] then
					setProp(ref.owner, ref.key, target, true)
				end
			end
		end
		ensureServices()
	end
	sharedEnv = buildEnv()
	-- Nothing is sent for the initial tree: joining players get a snapshot instead.
	ops = {}
end)

G.__start = hostCall(function()
	started = true
	if role == "server" then
		startScriptsIn(services.Workspace)
		startScriptsIn(services.ServerScriptService)
	else
		setupLocalPlayer()
	end
end)

G.__dispatch = hostCall(function(events)
	for _, e in events or {} do
		local h = handlers[e.e or e.o]
		if h then
			local ok, err = pcall(h, e)
			if not ok then
				report("runtime: " .. tostring(err))
			end
		end
	end
end)

G.__step = hostCall(function(t)
	local dt = math.clamp(tonumber(t and t.dt) or 0, 0, 1)
	if role == "client" and t and type(t.me) == "table" then
		later.stepMe(t.me, t.others)
	end
	simTime += dt
	RunService.Stepped:_fire(simTime, dt)
	runWaiting()
	for tw in table.clone(tweens) do
		tw:_step(dt)
	end
	if role == "server" then
		stepHumanoids(dt)
	end
	RunService.Heartbeat:_fire(dt)
end)

-- Studio: compile a script without running it; returns "" or the error message.
G.__check = function(source)
	local fn, err = compile(source, "=script")
	return fn and "" or tostring(err)
end

G.__snapshot = function()
	return json.encode(snapshotOps())
end

-- Movement limits per player for the server's anti-cheat: how fast and how high
-- each character may legitimately go right now.
-- For the server's movement check: is anything solid under this player (they may be
-- in the air only as long as a jump or a fall lasts), and are they by a Climbable part?
-- `solid` is the collidable parts outside characters, gathered once per check.
local function nearPart(part, pos, radius)
	local p = D[part].props
	local m = rotMatrix(p.Rotation)
	local h = p.Size / 2
	local d2 = 0
	for i, axis in { "X", "Y", "Z" } do
		local e = math.abs(m[i * 3 - 2]) * h.X + math.abs(m[i * 3 - 1]) * h.Y + math.abs(m[i * 3]) * h.Z
		local dist = math.max(math.abs(pos[axis] - p.Position[axis]) - e, 0)
		d2 += dist * dist
	end
	return d2 <= radius * radius
end

-- Something to stand on right under `feet` (the reported position is the feet): the
-- nearest point of the part is below them, not beside (a wall you hug isn't a floor),
-- and they aren't buried deep inside it.
local function underFeet(part, feet)
	local p = D[part].props
	local m = rotMatrix(p.Rotation)
	local h = p.Size / 2
	local r = feet - p.Position
	local l = { r.X * m[1] + r.Y * m[4] + r.Z * m[7], r.X * m[2] + r.Y * m[5] + r.Z * m[8], r.X * m[3] + r.Y * m[6] + r.Z * m[9] }
	local e = { h.X, h.Y, h.Z }
	local d = {}
	local inside = true
	for i = 1, 3 do
		local c = math.clamp(l[i], -e[i], e[i])
		d[i] = l[i] - c
		if d[i] ~= 0 then
			inside = false
		end
	end
	if inside then
		-- In it: fine near its top (sunk in a little, a slope), not deep inside a wall.
		local up = feet + v3(0, 0.8, 0) - p.Position
		for i = 1, 3 do
			local u = up.X * m[i] + up.Y * m[i + 3] + up.Z * m[i + 6]
			if math.abs(u) > e[i] then
				return true
			end
		end
		return false
	end
	local wx = m[1] * d[1] + m[2] * d[2] + m[3] * d[3]
	local wy = m[4] * d[1] + m[5] * d[2] + m[6] * d[3]
	local wz = m[7] * d[1] + m[8] * d[2] + m[9] * d[3]
	local len = math.sqrt(wx * wx + wy * wy + wz * wz)
	return len <= 1.6 and wy >= len * 0.6
end

local function footing(pos, solid)
	local grounded, climb = false, false
	for _, part in solid do
		-- Only parts moving now or lately (still ones: the server checks those itself).
		local d = D[part]
		local moving = d.props.Anchored == false or (d.movedAt ~= nil and simTime - d.movedAt < 2)
		if not grounded and moving then
			for _, o in { v3(0, 0, 0), v3(0.4, 0, 0), v3(-0.4, 0, 0), v3(0, 0, 0.4), v3(0, 0, -0.4) } do
				if underFeet(part, pos + o) then
					grounded = true
					break
				end
			end
		end
		if not climb and D[part].props.Climbable and nearPart(part, pos, 2.5) then
			climb = true
		end
		if grounded and climb then
			break
		end
	end
	return grounded, climb
end

-- For the server's anti-cheat: the world's parts outside characters, as boxes
-- [x, y, z, half X, half Y, half Z, rotation matrix (9), flags]. Flags: 1 = hides what's
-- behind it (a block, not see-through, big in two directions: the anti-wallhack),
-- 2 = solid (CanCollide: what players can stand on, for the fly check).
G.__geometry = function()
	local characters = {}
	for _, player in playersByUser do
		local ch = D[player].props.Character
		if ch and D[ch] then
			characters[#characters + 1] = ch
		end
	end
	local out = {}
	for _, part in queryParts({ FilterDescendantsInstances = characters, FilterType = "Exclude" }) do
		local p = D[part].props
		local sz = p.Size
		if sz and p.Position then
			local a, b, c = sz.X, sz.Y, sz.Z
			-- the middle one of the three sizes
			local mid = math.max(math.min(a, b), math.min(math.max(a, b), c))
			local flags = 0
			if (p.Shape == nil or p.Shape == "Block") and (tonumber(p.Transparency) or 0) < 0.3 and mid >= 1.5 then
				flags += 1
			end
			if p.CanCollide ~= false then
				flags += 2
			end
			if flags > 0 then
				local m = rotMatrix(p.Rotation or v3(0, 0, 0))
				local e = { p.Position.X, p.Position.Y, p.Position.Z, a / 2, b / 2, c / 2 }
				for i = 1, 9 do
					e[6 + i] = m[i]
				end
				e[16] = flags
				out[#out + 1] = e
			end
		end
	end
	return json.encode(out)
end

G.__limits = function()
	local out = {}
	local ws = services.Workspace and D[services.Workspace].props or {}
	local characters = {}
	for _, player in playersByUser do
		local ch = D[player].props.Character
		if ch and D[ch] then
			characters[#characters + 1] = ch
		end
	end
	local solid = queryParts({ FilterDescendantsInstances = characters, FilterType = "Exclude", RespectCanCollide = true })
	for uid, player in playersByUser do
		local hum = humanoidOf(player)
		local hp = hum and D[hum] and D[hum].props
		out[tostring(uid)] = {
			walk = hp and hp.WalkSpeed or 5,
			sprint = hp and math.max(hp.CanSprint ~= false and math.max(hp.SprintSpeed, hp.WalkSpeed) or hp.WalkSpeed, hp.Bhop and hp.BhopMaxSpeed or 0) or 7,
			jump = hp and (hp.CanJump and hp.JumpPower or 0) or 8.2,
			-- stepping onto ledges without jumping: how high, and how many steps a second
			step = hp and hp.StepHeight or 0.65,
			stepRate = (hp and hp.StepSpeed or 1) / 0.2,
			gravity = ws.Gravity or 22,
			-- climbing Climbable parts goes up at 6 studs a second
			rise = 7,
			check = starterValue("AntiCheat") ~= false,
			-- Where other players are: only within this many studs (0 = everywhere), unless
			-- the place lets this player see everyone (Player.SyncAll: spectators, abilities).
			range = starterValue("PlayerSyncRange") or 0,
			all = D[player].props.SyncAll == true,
			-- how far the camera can get from the head (the anti-wallhack looks from there too)
			zoom = D[player].props.CameraMode == "LockFirstPerson" and 0.5 or tonumber(D[player].props.CameraMaxZoom) or 16,
		}
		local root = characterRoot(player)
		local pos = root and D[root] and D[root].props.Position
		if pos then
			local grounded, climb = footing(pos, solid)
			out[tostring(uid)].grounded = grounded
			out[tostring(uid)].climb = climb
			out[tostring(uid)].floating = hp ~= nil and hp.Floating == true
		end
	end
	return json.encode(out)
end
