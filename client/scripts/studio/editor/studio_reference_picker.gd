extends ConfirmationDialog

signal chosen(id: String)

const Style = preload("res://scripts/studio/editor/studio_style.gd")
const MAX_RESULTS := 250

var search: LineEdit
var results: ItemList
var _details: Label
var _notice: Label
var _options: Array[Dictionary] = []
var _current := ""


func _ready() -> void:
	name = "ReferencePicker"
	ok_button_text = L.t("st_reference_choose")
	cancel_button_text = L.t("cancel")
	dialog_hide_on_ok = false
	var body := UI.vbox(7)
	add_child(body)
	_details = UI.label("", 14, Style.MUTED)
	_details.clip_text = true
	_details.mouse_filter = Control.MOUSE_FILTER_PASS
	body.add_child(_details)
	search = UI.input(L.t("st_reference_search"))
	search.custom_minimum_size.y = 31
	search.accessibility_name = L.t("st_reference_search")
	search.text_changed.connect(func(_text): _fill())
	search.text_submitted.connect(func(_text): _confirm_choice())
	search.gui_input.connect(_search_input)
	body.add_child(search)
	results = ItemList.new()
	results.name = "ReferenceResults"
	results.accessibility_name = L.t("st_reference_results")
	results.custom_minimum_size.y = 220
	results.size_flags_vertical = Control.SIZE_EXPAND_FILL
	results.item_activated.connect(_choose)
	body.add_child(results)
	_notice = UI.label("", 14, Style.MUTED)
	_notice.clip_text = true
	body.add_child(_notice)
	confirmed.connect(_confirm_choice)


func present(class_name_: String, details: String, options: Array[Dictionary], current: String) -> void:
	title = L.t("st_choose_reference_type", [class_name_])
	_details.text = details
	_details.tooltip_text = details
	_options = options
	_current = current
	search.clear()
	_fill()
	popup_centered_clamped(Vector2i(540, 365))
	search.grab_focus.call_deferred()


func _fill() -> void:
	results.clear()
	var terms := search.text.to_lower().split(" ", false)
	var found := 0
	var selected := 0
	for option in _options:
		var matches := true
		for term in terms:
			if not str(option.search).contains(term):
				matches = false
				break
		if not matches:
			continue
		found += 1
		if found > MAX_RESULTS:
			continue
		var row := results.add_item(str(option.label), option.icon)
		results.set_item_metadata(row, option.id)
		results.set_item_tooltip(row, str(option.path))
		if option.id == _current:
			selected = row
	_notice.visible = found == 0 or found > MAX_RESULTS
	if found == 0:
		_notice.text = L.t("st_reference_empty")
	elif found > MAX_RESULTS:
		_notice.text = L.t("st_reference_limit", [MAX_RESULTS, found])
	get_ok_button().disabled = found == 0
	if found > 0:
		results.select(selected)
		results.ensure_current_is_visible()


func _search_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and event.keycode in [KEY_UP, KEY_DOWN]) or results.item_count == 0:
		return
	var current := results.get_selected_items()
	var i := current[0] if not current.is_empty() else 0
	results.select(clampi(i + (1 if event.keycode == KEY_DOWN else -1), 0, results.item_count - 1))
	results.ensure_current_is_visible()
	search.accept_event()


func _confirm_choice() -> void:
	var selected := results.get_selected_items()
	if not selected.is_empty():
		_choose(selected[0])


func _choose(row: int) -> void:
	if row >= 0 and row < results.item_count:
		chosen.emit(str(results.get_item_metadata(row)))
		hide()
