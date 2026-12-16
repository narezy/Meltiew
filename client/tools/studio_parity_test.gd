extends Node

const SERVER_CODE := """
local fixture = workspace.Bridge
local beam = fixture.Span
assert(beam.Attachment0 == fixture.Left.Near and beam.Attachment1 == fixture.Right.Far)
local size = fixture:GetExtentsSize()
assert((size - Vector3.new(12, 2, 2)).Magnitude < 0.00001)
fixture:SetAttribute("ServerOnly", "private fixture")
local observed
fixture:GetAttributeChangedSignal("Open"):Connect(function()
	observed = fixture:GetAttribute("Open")
end)
fixture:SetAttribute("Open", true)
assert(observed == true)
task.delay(0.65, function()
	local app = Instance.new("Attachment")
	app.Name = "NextAnchor"
	beam.Attachment1 = app
	app.Parent = fixture.Right
end)
print("LocalNet server parity")
"""

const CLIENT_CODE := """
local fixture = workspace.Bridge
local beam = fixture.Span
assert(beam.Attachment0 == fixture.Left.Near and beam.Attachment1 == fixture.Right.Far)
assert(fixture:GetAttribute("ServerOnly") == nil)
local count = 0
fixture.AttributeChanged:Connect(function(name)
	assert(name == "Preview")
	count += 1
end)
fixture:SetAttribute("Preview", false)
fixture:SetAttribute("Preview", false)
assert(count == 1)
beam:GetPropertyChangedSignal("Attachment1"):Connect(function()
	local current = beam.Attachment1
	if current and current.Name == "NextAnchor" then
		assert(current.Parent == fixture.Right)
		print("LocalNet client updated endpoint")
	end
end)
print("LocalNet client parity")
"""

var _errors := 0
var _notes: Array[String] = []
var _host: PlaceHost


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	if not PlaceHost.supported():
		_check(false, "LuauVM is available")
		get_tree().quit(1)
		return
	Api.offline = true
	Session.token = ""
	Session.studio_place_id = ""
	Session.user = {
		"id": 21, "username": "parityfixture", "display_name": "Runtime fixture", "birthdate": "2000-01-01",
		"colors": Session.DEFAULT_COLORS, "face": ":D", "accessories": [],
	}
	var doc := EditDoc.new()
	doc.load_melt({})
	var tree := doc.tree
	var ws := tree.service("Workspace")
	var bridge := doc.insert("Model", ws, {}, "Bridge")
	var beam_id := doc.insert("Beam", bridge, {}, "Span")
	var left := doc.insert("Part", bridge, {"Position": Vector3(0, 3, 0), "Size": Vector3(2, 2, 2)}, "Left")
	var near := doc.insert("Attachment", left, {}, "Near")
	var right := doc.insert("Part", bridge, {"Position": Vector3(10, 3, 0), "Size": Vector3(2, 2, 2)}, "Right")
	var far := doc.insert("Attachment", right, {}, "Far")
	doc.set_prop(beam_id, "Attachment0", {"$i": near})
	doc.set_prop(beam_id, "Attachment1", {"$i": far})
	doc.insert("Script", tree.service("ServerScriptService"), {"Source": SERVER_CODE}, "ParityServer")
	var starter := tree.service("StarterPlayer")
	var starters := tree.child_of_class(starter, "StarterPlayerScripts")
	if starters == "":
		starters = doc.insert("StarterPlayerScripts", starter)
	doc.insert("LocalScript", starters, {"Source": CLIENT_CODE}, "ParityClient")
	var melt: Dictionary = JSON.parse_string(JSON.stringify(doc.to_melt()))
	doc.load_melt({})

	_host = PlaceHost.new()
	add_child(_host)
	var net := LocalNet.new(melt)
	add_child(net)
	_host.send.connect(net.send)
	_host.output.connect(_on_output)
	net.message.connect(_on_message)
	net.connected.connect(func(): net.send({"t": "join"}))
	net.connect_to_game()
	var until := Time.get_ticks_msec() + 4000
	while "LocalNet client updated endpoint" not in _notes and _errors == 0 and Time.get_ticks_msec() < until:
		await get_tree().process_frame
	_check("LocalNet server parity" in _notes, "server decoded disk references, attributes, and extents")
	_check("LocalNet client parity" in _notes, "client received initial forward links without server attributes")
	_check("LocalNet client updated endpoint" in _notes, "client observed a late attachment")
	var live := _host.tree
	var replicated := live.child_named(live.service("Workspace"), "Bridge")
	var span := live.child_named(replicated, "Span")
	var endpoint := live.reference_target(span, "Attachment1")
	_check(live.name_of(endpoint) == "NextAnchor", "client PlaceTree sees the typed link after delivery")
	_host.close()
	net.close()
	_host.queue_free()
	net.queue_free()
	await get_tree().process_frame
	print("Studio Luau parity via LocalNet: %d failures" % _errors)
	get_tree().quit(0 if _errors == 0 else 1)


func _on_message(message: Dictionary) -> void:
	match str(message.get("t", "")):
		"welcome":
			var snapshot: Array = message.get("place", {}).get("snapshot", [])
			_check(_host.start(21, "en", {}, snapshot, self), "client runtime starts on the LocalNet snapshot")
		"r":
			_host.server_ops(message.get("o", []))
		"error":
			_check(false, str(message.get("m", "LocalNet error")))


func _on_output(line: Dictionary) -> void:
	var msg := str(line.get("msg", ""))
	if line.get("level", "") == "error":
		_check(false, msg)
	else:
		_notes.append(msg)


func _check(condition: bool, message: String) -> void:
	if not condition:
		_errors += 1
		printerr("FAIL: ", message)
