extends Control

const TILE_SIZE := 78
const Commands = preload("res://src/game/commands.gd")

var game := JoustGameState.new()

var selected_unit_id: int = -1
var selected_recruit_type: int = -1
var move_targets: Dictionary = {}
var attack_targets: Dictionary = {}

var tile_views: Array = []
var recruit_buttons: Dictionary = {}

var turn_label: Label
var resource_label: Label
var status_label: Label
var log_label: RichTextLabel
var gameplay_root: MarginContainer
var board_grid_ref: GridContainer
var undo_button_ref: Button
var pause_overlay: ColorRect
var steam_service: Variant = null
var local_player_slot: int = JoustRules.PLAYER_1
var match_active: bool = false

var net_status_label: Label
var net_session_label: Label
var net_lobby_list: ItemList
var net_create_button: Button
var net_refresh_button: Button
var net_join_button: Button
var net_leave_button: Button

var start_overlay: ColorRect
var start_status_label: Label
var start_steam_label: Label
var start_lobby_list: ItemList
var start_member_label: Label
var start_member_list: ItemList
var start_host_button: Button
var start_refresh_button: Button
var start_join_button: Button
var start_invite_button: Button
var start_match_button: Button
var start_leave_button: Button
var start_local_button: Button
var ui_startup_msec: int = 0


func _ready() -> void:
	ui_startup_msec = Time.get_ticks_msec()
	_setup_steam_integration()
	_build_ui()
	_build_start_menu()
	_set_match_active(false, "Choose local or online mode.")
	_refresh_all("Choose local or online mode.")


func _setup_steam_integration() -> void:
	var service_node := get_node_or_null("/root/SteamService")
	if service_node == null:
		return
	steam_service = service_node

	steam_service.steam_status_changed.connect(_on_steam_status_changed)
	steam_service.lobby_list_updated.connect(_on_lobby_list_updated)
	steam_service.lobby_join_state_changed.connect(_on_lobby_join_state_changed)
	steam_service.lobby_members_changed.connect(_on_lobby_members_changed)
	steam_service.payload_received.connect(_on_steam_payload_received)
	if bool(steam_service.in_lobby()):
		local_player_slot = JoustRules.PLAYER_1 if bool(steam_service.is_host()) else JoustRules.PLAYER_2

func _build_ui() -> void:
	gameplay_root = MarginContainer.new()
	gameplay_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	gameplay_root.add_theme_constant_override("margin_left", 14)
	gameplay_root.add_theme_constant_override("margin_right", 14)
	gameplay_root.add_theme_constant_override("margin_top", 14)
	gameplay_root.add_theme_constant_override("margin_bottom", 14)
	add_child(gameplay_root)

	var root := VBoxContainer.new()
	gameplay_root.add_child(root)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 16)
	root.add_child(header)

	turn_label = Label.new()
	turn_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(turn_label)

	resource_label = Label.new()
	resource_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(resource_label)

	status_label = Label.new()
	status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(status_label)

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 16)
	root.add_child(body)

	var left_panel := PanelContainer.new()
	left_panel.custom_minimum_size = Vector2(230, 0)
	body.add_child(left_panel)

	var left_box := VBoxContainer.new()
	left_box.add_theme_constant_override("separation", 8)
	left_panel.add_child(left_box)

	var summon_title := Label.new()
	summon_title.text = "Summon Units"
	left_box.add_child(summon_title)

	for unit_type in game.get_recruitable_units_for_mode():
		var button := Button.new()
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_on_recruit_pressed.bind(unit_type))
		left_box.add_child(button)
		recruit_buttons[unit_type] = button

	var clear_button := Button.new()
	clear_button.text = "Clear Selection"
	clear_button.pressed.connect(_on_clear_selection_pressed)
	left_box.add_child(clear_button)

	undo_button_ref = Button.new()
	undo_button_ref.text = "Undo"
	undo_button_ref.pressed.connect(_on_undo_pressed)
	left_box.add_child(undo_button_ref)

	var end_turn_button := Button.new()
	end_turn_button.text = "End Turn"
	end_turn_button.pressed.connect(_on_end_turn_pressed)
	left_box.add_child(end_turn_button)

	var reset_button := Button.new()
	reset_button.text = "Reset Match"
	reset_button.pressed.connect(_on_reset_pressed)
	left_box.add_child(reset_button)

	var help := Label.new()
	help.text = "Click active unit to select.\nClick tile to move/attack.\nSummon supports replacement.\nEsc: exit fullscreen or open pause."
	left_box.add_child(help)

	_build_network_panel(left_box)

	var board_panel := PanelContainer.new()
	board_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	board_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(board_panel)

	board_grid_ref = GridContainer.new()
	board_grid_ref.columns = game.board_size.x
	board_grid_ref.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	board_grid_ref.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	board_panel.add_child(board_grid_ref)

	for y in game.board_size.y:
		for x in game.board_size.x:
			var pos := Vector2i(x, y)
			var tile_button := Button.new()
			tile_button.custom_minimum_size = Vector2(TILE_SIZE, TILE_SIZE)
			tile_button.clip_text = true
			tile_button.size_flags_horizontal = Control.SIZE_FILL
			tile_button.size_flags_vertical = Control.SIZE_FILL

			var style_normal := StyleBoxFlat.new()
			style_normal.border_color = Color(0.20, 0.20, 0.20)
			style_normal.set_border_width_all(1)
			var style_hover := StyleBoxFlat.new()
			style_hover.border_color = Color(0.20, 0.20, 0.20)
			style_hover.set_border_width_all(1)
			var style_pressed := StyleBoxFlat.new()
			style_pressed.border_color = Color(0.20, 0.20, 0.20)
			style_pressed.set_border_width_all(1)

			tile_button.add_theme_stylebox_override("normal", style_normal)
			tile_button.add_theme_stylebox_override("hover", style_hover)
			tile_button.add_theme_stylebox_override("pressed", style_pressed)
			tile_button.add_theme_stylebox_override("focus", style_normal)
			tile_button.add_theme_stylebox_override("disabled", style_normal)

			tile_button.pressed.connect(_on_tile_pressed.bind(pos))
			board_grid_ref.add_child(tile_button)
			tile_views.append({
				"pos": pos,
				"button": tile_button,
				"style_normal": style_normal,
				"style_hover": style_hover,
				"style_pressed": style_pressed,
				"last_color": Color(-1.0, -1.0, -1.0, -1.0),
				"last_selected": false,
				"last_has_unit": false,
			})

	var log_panel := PanelContainer.new()
	log_panel.custom_minimum_size = Vector2(320, 0)
	log_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(log_panel)

	var log_box := VBoxContainer.new()
	log_panel.add_child(log_box)

	var log_title := Label.new()
	log_title.text = "Action Log"
	log_box.add_child(log_title)

	log_label = RichTextLabel.new()
	log_label.fit_content = true
	log_label.scroll_following = true
	log_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_box.add_child(log_label)

	_build_pause_menu()


func _build_pause_menu() -> void:
	pause_overlay = ColorRect.new()
	pause_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	pause_overlay.color = Color(0.02, 0.02, 0.02, 0.70)
	pause_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	pause_overlay.visible = false
	add_child(pause_overlay)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(360, 220)
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -180
	panel.offset_top = -110
	panel.offset_right = 180
	panel.offset_bottom = 110
	pause_overlay.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)

	var title := Label.new()
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.text = "Paused"
	box.add_child(title)

	var resume_button := Button.new()
	resume_button.text = "Resume"
	resume_button.pressed.connect(_on_pause_resume_pressed)
	box.add_child(resume_button)

	var fullscreen_button := Button.new()
	fullscreen_button.text = "Toggle Fullscreen"
	fullscreen_button.pressed.connect(_on_pause_toggle_fullscreen_pressed)
	box.add_child(fullscreen_button)

	var reset_button := Button.new()
	reset_button.text = "Reset Match"
	reset_button.pressed.connect(_on_pause_reset_pressed)
	box.add_child(reset_button)

	var quit_button := Button.new()
	quit_button.text = "Back To Main Menu"
	quit_button.pressed.connect(_on_pause_main_menu_pressed)
	box.add_child(quit_button)


func _build_start_menu() -> void:
	start_overlay = ColorRect.new()
	start_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	start_overlay.color = Color(0.02, 0.02, 0.02, 0.82)
	start_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(start_overlay)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(560, 520)
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -280
	panel.offset_top = -260
	panel.offset_right = 280
	panel.offset_bottom = 260
	start_overlay.add_child(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)

	var title := Label.new()
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.text = "JOUST Online Lobby"
	box.add_child(title)

	start_status_label = Label.new()
	start_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	start_status_label.text = "Choose local or online mode."
	box.add_child(start_status_label)

	start_steam_label = Label.new()
	start_steam_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	start_steam_label.text = "Steam: checking..."
	box.add_child(start_steam_label)

	start_local_button = Button.new()
	start_local_button.text = "Start Local Match"
	start_local_button.pressed.connect(_on_start_local_pressed)
	box.add_child(start_local_button)

	var row1 := HBoxContainer.new()
	box.add_child(row1)

	start_host_button = Button.new()
	start_host_button.text = "Create Room"
	start_host_button.pressed.connect(_on_start_host_pressed)
	row1.add_child(start_host_button)

	start_refresh_button = Button.new()
	start_refresh_button.text = "Refresh Rooms"
	start_refresh_button.pressed.connect(_on_start_refresh_pressed)
	row1.add_child(start_refresh_button)

	start_lobby_list = ItemList.new()
	start_lobby_list.custom_minimum_size = Vector2(0, 180)
	box.add_child(start_lobby_list)

	start_member_label = Label.new()
	start_member_label.text = "Room Members (0)"
	box.add_child(start_member_label)

	start_member_list = ItemList.new()
	start_member_list.custom_minimum_size = Vector2(0, 110)
	start_member_list.select_mode = ItemList.SELECT_SINGLE
	start_member_list.allow_reselect = true
	start_member_list.allow_rmb_select = false
	box.add_child(start_member_list)

	var row2 := HBoxContainer.new()
	box.add_child(row2)

	start_join_button = Button.new()
	start_join_button.text = "Join Selected Room"
	start_join_button.pressed.connect(_on_start_join_pressed)
	row2.add_child(start_join_button)

	start_leave_button = Button.new()
	start_leave_button.text = "Leave Room"
	start_leave_button.pressed.connect(_on_start_leave_pressed)
	row2.add_child(start_leave_button)

	var row3 := HBoxContainer.new()
	box.add_child(row3)

	start_invite_button = Button.new()
	start_invite_button.text = "Invite Friend"
	start_invite_button.action_mode = BaseButton.ACTION_MODE_BUTTON_RELEASE
	start_invite_button.pressed.connect(_on_start_invite_pressed)
	row3.add_child(start_invite_button)

	start_match_button = Button.new()
	start_match_button.text = "Start Online Match"
	start_match_button.pressed.connect(_on_start_match_pressed)
	row3.add_child(start_match_button)

	var quit_row := HBoxContainer.new()
	box.add_child(quit_row)

	var start_quit_button := Button.new()
	start_quit_button.text = "Quit Game"
	start_quit_button.pressed.connect(_on_start_quit_pressed)
	quit_row.add_child(start_quit_button)

	var hint := Label.new()
	hint.text = "Host creates room and invites friend. Host starts match after friend joins."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(hint)

	_refresh_start_menu_ui()


func _set_match_active(active: bool, message: String = "") -> void:
	match_active = active
	if not match_active and pause_overlay != null:
		pause_overlay.visible = false
	if gameplay_root != null:
		gameplay_root.visible = match_active
	if start_overlay != null:
		start_overlay.visible = not match_active
	if message != "" and start_status_label != null:
		start_status_label.text = message
	_refresh_start_menu_ui()


func _refresh_start_menu_ui() -> void:
	if start_overlay == null:
		return

	var has_service: bool = steam_service != null
	var steam_ok: bool = false
	var in_lobby: bool = false
	var host: bool = false
	var member_count: int = 0
	if has_service:
		steam_ok = bool(steam_service.steam_ready)
		in_lobby = bool(steam_service.in_lobby())
		host = bool(steam_service.is_host())
		member_count = int(steam_service.lobby_members.size())
	if start_steam_label != null:
		if not has_service:
			start_steam_label.text = "Steam: service unavailable"
		else:
			start_steam_label.text = "Steam: %s" % String(steam_service.steam_message)

	if start_host_button != null:
		start_host_button.disabled = not steam_ok or in_lobby
	if start_refresh_button != null:
		start_refresh_button.disabled = not steam_ok
	if start_join_button != null:
		start_join_button.disabled = not steam_ok or in_lobby
	if start_leave_button != null:
		start_leave_button.disabled = not in_lobby
	if start_invite_button != null:
		start_invite_button.disabled = not in_lobby
	if start_match_button != null:
		start_match_button.disabled = not (in_lobby and host and member_count >= 2)
	_refresh_start_member_list()


func _refresh_start_member_list() -> void:
	if start_member_label == null or start_member_list == null:
		return
	start_member_list.clear()

	if steam_service == null or not bool(steam_service.in_lobby()):
		start_member_label.text = "Room Members (0)"
		start_member_list.add_item("Not in a room.")
		return

	var members: Array[int] = steam_service.lobby_members
	start_member_label.text = "Room Members (%d)" % members.size()

	for member_id: int in members:
		var member_name := String(steam_service.get_user_display_name(member_id))
		var tag := ""
		if member_id == int(steam_service.lobby_owner_id):
			tag += " [Host]"
		if member_id == int(steam_service.local_steam_id):
			tag += " [You]"
		var item_text := "%s%s | %d" % [member_name, tag, member_id]
		start_member_list.add_item(item_text)
		var idx: int = start_member_list.get_item_count() - 1
		start_member_list.set_item_metadata(idx, member_id)


func _on_start_local_pressed() -> void:
	if steam_service != null and bool(steam_service.in_lobby()):
		steam_service.leave_lobby()
	local_player_slot = JoustRules.PLAYER_1
	game.reset_standard_game()
	_set_match_active(true, "Local match started.")
	_refresh_all("Local match started.")


func _on_start_host_pressed() -> void:
	_on_net_create_pressed()


func _on_start_refresh_pressed() -> void:
	_on_net_refresh_pressed()


func _on_start_join_pressed() -> void:
	if steam_service == null:
		_refresh_all("Steam service unavailable.")
		return
	var selected: PackedInt32Array = start_lobby_list.get_selected_items()
	if selected.is_empty():
		_refresh_all("Select a room first.")
		return
	var index: int = int(selected[0])
	var lobby_id: int = int(start_lobby_list.get_item_metadata(index))
	if lobby_id <= 0:
		_refresh_all("Invalid room id.")
		return
	if not bool(steam_service.join_lobby(lobby_id)):
		_refresh_all("Join room failed.")
		return
	_refresh_all("Joining room %d..." % lobby_id)


func _on_start_leave_pressed() -> void:
	_on_net_leave_pressed()
	_set_match_active(false, "Left room. Choose local or online mode.")
	_refresh_start_menu_ui()


func _on_start_invite_pressed() -> void:
	if Time.get_ticks_msec() - ui_startup_msec < 1000:
		return
	if start_overlay == null or not start_overlay.visible or match_active:
		return
	if steam_service == null:
		_refresh_all("Steam service unavailable.")
		return
	if not bool(steam_service.invite_friends()):
		_refresh_all("Unable to invite friend: %s" % String(steam_service.steam_message))
		return
	_refresh_all("Invite dialog opened.")


func _on_start_match_pressed() -> void:
	if steam_service == null:
		_refresh_all("Steam service unavailable.")
		return
	if not bool(steam_service.in_lobby()):
		_refresh_all("You are not in a room.")
		return
	if not bool(steam_service.is_host()):
		_refresh_all("Only host can start online match.")
		return
	var member_count: int = int(steam_service.lobby_members.size())
	if member_count < 2:
		_refresh_all("Need at least 2 players to start.")
		return

	game.reset_standard_game()
	local_player_slot = JoustRules.PLAYER_1
	var snapshot: Dictionary = game.export_sync_snapshot()
	steam_service.broadcast_payload({
		"type": "match_start",
		"snapshot": snapshot,
	})
	_set_match_active(true, "Online match started.")
	_refresh_all("Online match started.")


func _on_start_quit_pressed() -> void:
	get_tree().quit()

func _build_network_panel(parent_box: VBoxContainer) -> void:
	var net_panel := PanelContainer.new()
	parent_box.add_child(net_panel)

	var net_box := VBoxContainer.new()
	net_box.add_theme_constant_override("separation", 6)
	net_panel.add_child(net_box)

	var title := Label.new()
	title.text = "Online (Steam)"
	net_box.add_child(title)

	net_status_label = Label.new()
	net_status_label.text = "Steam: not linked"
	net_box.add_child(net_status_label)

	net_session_label = Label.new()
	net_session_label.text = "Session: offline local"
	net_box.add_child(net_session_label)

	var button_row := HBoxContainer.new()
	net_box.add_child(button_row)

	net_create_button = Button.new()
	net_create_button.text = "Host"
	net_create_button.pressed.connect(_on_net_create_pressed)
	button_row.add_child(net_create_button)

	net_refresh_button = Button.new()
	net_refresh_button.text = "Refresh"
	net_refresh_button.pressed.connect(_on_net_refresh_pressed)
	button_row.add_child(net_refresh_button)

	net_lobby_list = ItemList.new()
	net_lobby_list.custom_minimum_size = Vector2(0, 100)
	net_box.add_child(net_lobby_list)

	var join_row := HBoxContainer.new()
	net_box.add_child(join_row)

	net_join_button = Button.new()
	net_join_button.text = "Join Selected"
	net_join_button.pressed.connect(_on_net_join_pressed)
	join_row.add_child(net_join_button)

	net_leave_button = Button.new()
	net_leave_button.text = "Leave"
	net_leave_button.pressed.connect(_on_net_leave_pressed)
	join_row.add_child(net_leave_button)

	_refresh_network_ui()


func _on_net_create_pressed() -> void:
	if steam_service == null:
		_refresh_all("Steam service unavailable.")
		return
	if not steam_service.create_public_lobby(2):
		_refresh_all("Failed to create lobby.")
		return
	_refresh_all("Creating lobby...")


func _on_net_refresh_pressed() -> void:
	if steam_service == null:
		_refresh_all("Steam service unavailable.")
		return
	if not steam_service.request_lobby_list():
		_refresh_all("Failed to request lobby list.")
		return
	_refresh_all("Refreshing lobby list...")


func _on_net_join_pressed() -> void:
	if steam_service == null:
		_refresh_all("Steam service unavailable.")
		return
	var selected: PackedInt32Array = net_lobby_list.get_selected_items()
	if selected.is_empty():
		_refresh_all("Select a lobby first.")
		return
	var index := int(selected[0])
	var lobby_id := int(net_lobby_list.get_item_metadata(index))
	if lobby_id <= 0:
		_refresh_all("Invalid lobby id.")
		return
	if not steam_service.join_lobby(lobby_id):
		_refresh_all("Join lobby failed.")
		return
	_refresh_all("Joining lobby %d..." % lobby_id)


func _on_net_leave_pressed() -> void:
	if steam_service == null:
		_refresh_all("Steam service unavailable.")
		return
	var was_in_lobby: bool = bool(steam_service.in_lobby())
	steam_service.leave_lobby()
	if was_in_lobby and match_active:
		_set_match_active(false, "Left room. Choose local or online mode.")
	_refresh_all("Left lobby.")


func _on_steam_status_changed(is_ready: bool, message: String) -> void:
	var state_text := "ready" if is_ready else "not ready"
	if net_status_label != null:
		net_status_label.text = "Steam: %s | %s" % [state_text, message]
	_refresh_network_ui()


func _on_lobby_list_updated(lobbies: Array[Dictionary]) -> void:
	if net_lobby_list != null:
		net_lobby_list.clear()
	if start_lobby_list != null:
		start_lobby_list.clear()

	for lobby in lobbies:
		var lobby_id := int(lobby.get("id", 0))
		var lobby_name := String(lobby.get("name", ""))
		var members := int(lobby.get("members", 0))
		var item_text := "%s | %d players | id=%d" % [
			lobby_name if lobby_name != "" else "Unnamed",
			members,
			lobby_id,
		]
		if net_lobby_list != null:
			net_lobby_list.add_item(item_text)
			var idx_net: int = net_lobby_list.get_item_count() - 1
			net_lobby_list.set_item_metadata(idx_net, lobby_id)
		if start_lobby_list != null:
			start_lobby_list.add_item(item_text)
			var idx_start: int = start_lobby_list.get_item_count() - 1
			start_lobby_list.set_item_metadata(idx_start, lobby_id)
	_refresh_all("Lobby list updated.")


func _on_lobby_join_state_changed(in_lobby: bool, lobby_id: int, is_host: bool) -> void:
	if in_lobby:
		local_player_slot = JoustRules.PLAYER_1 if is_host else JoustRules.PLAYER_2
		_refresh_all("Online lobby joined: %d (%s)." % [lobby_id, "Host" if is_host else "Client"])
		if start_status_label != null:
			start_status_label.text = "Room %d joined (%s)." % [lobby_id, "Host" if is_host else "Client"]
		if not is_host:
			steam_service.send_to_host({
				"type": "snapshot_request",
			})
	else:
		local_player_slot = JoustRules.PLAYER_1
		_refresh_all("Online lobby left. Local mode active.")
		if not match_active and start_status_label != null:
			start_status_label.text = "Choose local or online mode."
	_refresh_network_ui()


func _on_lobby_members_changed(member_ids: Array[int]) -> void:
	_refresh_network_ui()
	if status_label != null and member_ids.size() > 1:
		status_label.text = "Peer connected. Match can be synchronized."
	if start_status_label != null and not match_active and member_ids.size() > 1:
		start_status_label.text = "Friend joined. Host can start the match."
	if steam_service != null and bool(steam_service.is_host()) and match_active and member_ids.size() > 1:
		steam_service.broadcast_payload({
			"type": "state_snapshot",
			"snapshot": game.export_sync_snapshot(),
		})


func _on_steam_payload_received(payload: Dictionary) -> void:
	if steam_service == null:
		return
	var payload_type := String(payload.get("type", ""))
	var sender_id := int(payload.get("__from", 0))

	if payload_type == "command_request":
		_handle_command_request_from_client(payload, sender_id)
		return
	if payload_type == "command_applied":
		_handle_command_applied_from_host(payload)
		return
	if payload_type == "match_start":
		_handle_match_start(payload)
		return
	if payload_type == "snapshot_request":
		_handle_snapshot_request_from_client()
		return
	if payload_type == "state_snapshot":
		_handle_state_snapshot_from_host(payload)
		return
	if payload_type == "command_reject":
		var reason := String(payload.get("reason", "Host rejected command."))
		_refresh_all(reason)


func _handle_command_request_from_client(payload: Dictionary, sender_id: int) -> void:
	if steam_service == null or not steam_service.is_host():
		return
	var sender_slot: int = int(steam_service.get_player_slot_for_steam(sender_id))
	if sender_slot == 0 or sender_slot != game.current_player:
		steam_service.broadcast_payload({
			"type": "command_reject",
			"reason": "Rejected: not your turn.",
		})
		return

	var command: Dictionary = payload.get("command", {})
	var result := game.execute_command(command, {
		"record_undo": false,
		"record_history": true,
		"source": "host_from_remote",
	})
	if result["ok"]:
		steam_service.broadcast_payload({
			"type": "command_applied",
			"command": Commands.normalize(command),
		})
		_refresh_all(String(result["message"]))
	else:
		steam_service.broadcast_payload({
			"type": "command_reject",
			"reason": String(result["message"]),
		})


func _handle_command_applied_from_host(payload: Dictionary) -> void:
	if steam_service == null:
		return
	if steam_service.is_host():
		return
	var command: Dictionary = payload.get("command", {})
	var result := game.apply_remote_command(command)
	_refresh_all(String(result.get("message", "Remote command applied.")))


func _handle_snapshot_request_from_client() -> void:
	if steam_service == null or not steam_service.is_host():
		return
	steam_service.broadcast_payload({
		"type": "state_snapshot",
		"snapshot": game.export_sync_snapshot(),
	})


func _handle_state_snapshot_from_host(payload: Dictionary) -> void:
	if steam_service == null or steam_service.is_host():
		return
	var snapshot: Dictionary = payload.get("snapshot", {})
	if snapshot.is_empty():
		return
	game.import_sync_snapshot(snapshot)
	_clear_unit_selection()
	_refresh_all("Synchronized from host snapshot.")


func _handle_match_start(payload: Dictionary) -> void:
	var snapshot: Dictionary = payload.get("snapshot", {})
	if not snapshot.is_empty():
		game.import_sync_snapshot(snapshot)
	local_player_slot = JoustRules.PLAYER_1 if (steam_service != null and bool(steam_service.is_host())) else JoustRules.PLAYER_2
	_set_match_active(true, "Online match started.")
	_clear_unit_selection()
	_refresh_all("Online match started.")


func _refresh_network_ui() -> void:
	if net_status_label == null:
		return

	var has_service: bool = steam_service != null
	var steam_ok: bool = false
	var in_lobby: bool = false
	var host: bool = false
	var member_count: int = 0
	var lobby_id: int = 0
	var steam_text := "service unavailable"
	if has_service:
		steam_ok = bool(steam_service.steam_ready)
		in_lobby = bool(steam_service.in_lobby())
		host = bool(steam_service.is_host())
		member_count = int(steam_service.lobby_members.size())
		lobby_id = int(steam_service.current_lobby_id)
		steam_text = String(steam_service.steam_message)

	net_status_label.text = "Steam: %s" % steam_text
	if in_lobby:
		net_session_label.text = "Session: Lobby %d | %s | members=%d" % [
			lobby_id,
			"Host" if host else "Client",
			member_count,
		]
	else:
		net_session_label.text = "Session: offline local"

	if net_create_button != null:
		net_create_button.disabled = not steam_ok or in_lobby
	if net_refresh_button != null:
		net_refresh_button.disabled = not steam_ok
	if net_join_button != null:
		net_join_button.disabled = not steam_ok or in_lobby
	if net_leave_button != null:
		net_leave_button.disabled = not in_lobby
	_refresh_start_menu_ui()


func _on_recruit_pressed(unit_type: int) -> void:
	if _is_pause_menu_open():
		return
	if not match_active:
		_refresh_all("Match not started.")
		return
	if game.winner != 0:
		_refresh_all("Game is over. Reset to play again.")
		return
	if selected_recruit_type == unit_type:
		selected_recruit_type = -1
		_refresh_all("Summon cancelled.")
		return
	selected_recruit_type = unit_type
	_clear_unit_selection()
	_refresh_all("Select a tile to summon %s." % JoustRules.get_unit_name(unit_type))


func _on_clear_selection_pressed() -> void:
	if _is_pause_menu_open():
		return
	if not match_active:
		_refresh_all("Match not started.")
		return
	selected_recruit_type = -1
	_clear_unit_selection()
	_refresh_all("Selection cleared.")


func _on_end_turn_pressed() -> void:
	if _is_pause_menu_open():
		return
	if not match_active:
		_refresh_all("Match not started.")
		return
	if not _can_local_issue_turn_command():
		_refresh_all("Not your turn.")
		return
	selected_recruit_type = -1
	_clear_unit_selection()
	var result := _submit_local_command(Commands.make_end_turn())
	_refresh_all(result["message"])


func _on_reset_pressed() -> void:
	if _is_pause_menu_open():
		return
	if not match_active:
		_refresh_all("Match not started.")
		return
	selected_recruit_type = -1
	_clear_unit_selection()
	game.reset_standard_game()
	_refresh_all("Match reset.")


func _on_undo_pressed() -> void:
	if _is_pause_menu_open():
		return
	if not match_active:
		_refresh_all("Match not started.")
		return
	if steam_service != null and steam_service.in_lobby():
		_refresh_all("Undo is disabled in online mode.")
		return
	selected_recruit_type = -1
	_clear_unit_selection()
	var result := game.undo_last_action()
	_refresh_all(result["message"])


func _on_tile_pressed(pos: Vector2i) -> void:
	if _is_pause_menu_open():
		return
	if not match_active:
		_refresh_all("Match not started.")
		return
	if game.winner != 0:
		_refresh_all("Game is over. Reset to play again.")
		return

	if selected_recruit_type != -1:
		if not _can_local_issue_turn_command():
			_refresh_all("Not your turn.")
			return
		var summon_result := _submit_local_command(Commands.make_recruit(selected_recruit_type, pos))
		if summon_result["ok"]:
			selected_recruit_type = -1
			_clear_unit_selection()
		_refresh_all(summon_result["message"])
		return

	if selected_unit_id != -1:
		var selected_unit := game.get_unit(selected_unit_id)
		if selected_unit.is_empty():
			_clear_unit_selection()
			_refresh_all("Selection cleared.")
			return

		if pos == selected_unit["position"]:
			_clear_unit_selection()
			_refresh_all("Selection cleared.")
			return

		if _contains_pos(move_targets, pos):
			if not _can_local_issue_turn_command():
				_refresh_all("Not your turn.")
				return
			var move_result := _submit_local_command(Commands.make_move(selected_unit_id, pos))
			if move_result["ok"]:
				_clear_unit_selection()
			_refresh_all(move_result["message"])
			return

		if _contains_pos(attack_targets, pos):
			if not _can_local_issue_turn_command():
				_refresh_all("Not your turn.")
				return
			var attack_result := _submit_local_command(Commands.make_attack(selected_unit_id, pos))
			if attack_result["ok"]:
				_clear_unit_selection()
			_refresh_all(attack_result["message"])
			return

	var clicked_unit := game.get_unit_at(pos)
	if clicked_unit.is_empty():
		_refresh_all("No selectable unit on this tile.")
		return
	if int(clicked_unit["owner"]) != game.current_player:
		_refresh_all("Select your own unit.")
		return
	if not clicked_unit["is_active"] or clicked_unit["is_sleeping"]:
		_refresh_all("This unit cannot act this turn.")
		return

	_select_unit(clicked_unit["id"])
	_refresh_all("Selected %s." % JoustRules.get_unit_name(clicked_unit["type"]))


func _select_unit(unit_id: int) -> void:
	selected_recruit_type = -1
	selected_unit_id = unit_id
	move_targets = game.get_move_targets_for_unit(unit_id)
	attack_targets = game.get_attack_targets_for_unit(unit_id)


func _clear_unit_selection() -> void:
	selected_unit_id = -1
	move_targets.clear()
	attack_targets.clear()


func _contains_pos(pos_set: Dictionary, pos: Vector2i) -> bool:
	return pos_set.has(_pos_key(pos))


func _can_local_issue_turn_command() -> bool:
	if not match_active:
		return false
	if steam_service == null or not steam_service.in_lobby():
		return true
	return local_player_slot == game.current_player


func _submit_local_command(command: Dictionary) -> Dictionary:
	if not match_active:
		return {
			"ok": false,
			"message": "Match not started.",
		}
	if steam_service == null or not steam_service.in_lobby():
		return game.execute_local_command(command)

	if steam_service.is_host():
		var host_result: Dictionary = game.execute_command(command, {
			"record_undo": false,
			"record_history": true,
			"source": "host_local_online",
		})
		if host_result["ok"]:
			steam_service.broadcast_payload({
				"type": "command_applied",
				"command": Commands.normalize(command),
			})
		return host_result

	var sent: bool = bool(steam_service.send_to_host({
		"type": "command_request",
		"command": Commands.normalize(command),
	}))
	if sent:
		return {
			"ok": true,
			"message": "Command sent to host.",
		}
	return {
		"ok": false,
		"message": "Failed to send command to host.",
	}


func _pos_key(pos: Vector2i) -> String:
	return "%d,%d" % [pos.x, pos.y]


func _refresh_all(status_message: String) -> void:
	var winner_text := ""
	if game.winner != 0:
		winner_text = " | WINNER: %s" % game.get_player_name(game.winner)
	turn_label.text = "Turn %d | Current: %s%s" % [game.turn_number, game.get_player_name(game.current_player), winner_text]
	resource_label.text = "Resource  P1:%d  P2:%d" % [game.resources[JoustRules.PLAYER_1], game.resources[JoustRules.PLAYER_2]]
	status_label.text = status_message

	_refresh_recruit_buttons()
	_refresh_tiles()
	_refresh_logs()


func _refresh_recruit_buttons() -> void:
	var current_resource: int = game.get_current_resource()
	for unit_type in recruit_buttons.keys():
		var button: Button = recruit_buttons[unit_type]
		var stats := JoustRules.get_unit_stats(unit_type)
		var cost: int = int(stats.get("cost", 0))
		var selected: bool = int(unit_type) == selected_recruit_type
		button.text = "%s (%d)%s" % [
			JoustRules.get_unit_name(unit_type),
			cost,
			" [SELECTED]" if selected else "",
		]
		button.disabled = (not match_active) or game.winner != 0 or current_resource < cost
	if undo_button_ref != null:
		var online_locked: bool = steam_service != null and bool(steam_service.in_lobby())
		undo_button_ref.disabled = (not match_active) or online_locked or not game.can_undo()


func _is_pause_menu_open() -> bool:
	return pause_overlay != null and pause_overlay.visible


func _set_pause_menu_visible(menu_visible: bool) -> void:
	if pause_overlay == null:
		return
	pause_overlay.visible = menu_visible


func _on_pause_resume_pressed() -> void:
	_set_pause_menu_visible(false)
	_refresh_all("Resumed.")


func _on_pause_toggle_fullscreen_pressed() -> void:
	if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		_refresh_all("Fullscreen disabled.")
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		_refresh_all("Fullscreen enabled.")


func _on_pause_reset_pressed() -> void:
	_set_pause_menu_visible(false)
	selected_recruit_type = -1
	_clear_unit_selection()
	game.reset_standard_game()
	_refresh_all("Match reset.")


func _on_pause_main_menu_pressed() -> void:
	_return_to_main_menu("Returned to main menu.")


func _return_to_main_menu(message: String) -> void:
	_set_pause_menu_visible(false)
	selected_recruit_type = -1
	_clear_unit_selection()
	if steam_service != null and bool(steam_service.in_lobby()):
		steam_service.leave_lobby()
	game.reset_standard_game()
	_set_match_active(false, "Choose local or online mode.")
	_refresh_all(message)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if _is_pause_menu_open():
			_set_pause_menu_visible(false)
			_refresh_all("Resumed.")
			get_viewport().set_input_as_handled()
			return

		if not match_active:
			if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN:
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
				_refresh_all("Exited fullscreen.")
			get_viewport().set_input_as_handled()
			return

		if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			_refresh_all("Exited fullscreen. Press Esc again for pause menu.")
		else:
			_set_pause_menu_visible(true)
			_refresh_all("Paused.")
		get_viewport().set_input_as_handled()


func _refresh_tiles() -> void:
	for tile_view in tile_views:
		var pos: Vector2i = tile_view["pos"]
		var button: Button = tile_view["button"]
		var tile := game.get_tile(pos)
		var has_unit: bool = tile["unit_id"] != null
		var is_selected: bool = false
		if selected_unit_id != -1:
			var selected_unit: Dictionary = game.get_unit(selected_unit_id)
			is_selected = not selected_unit.is_empty() and selected_unit["position"] == pos

		var base_color := _get_tile_color(pos, tile)
		_apply_tile_style(tile_view, base_color, is_selected, has_unit)

		var text := _get_tile_text(tile)
		button.text = text
		button.add_theme_font_size_override("font_size", 11)
		button.add_theme_color_override("font_color", _get_tile_font_color(tile))


func _get_tile_color(pos: Vector2i, tile: Dictionary) -> Color:
	var checker := Color(0.90, 0.90, 0.90) if ((pos.x + pos.y) % 2 == 0) else Color(0.80, 0.80, 0.80)
	if tile["destroyed"]:
		checker = Color(0.22, 0.14, 0.14)
	elif int(tile["block_hp"]) > 0:
		checker = Color(0.45, 0.37, 0.26)

	var key := _pos_key(pos)
	if move_targets.has(key):
		return Color(0.56, 0.83, 0.60)
	if attack_targets.has(key):
		return Color(0.90, 0.52, 0.52)
	return checker


func _apply_tile_style(tile_view: Dictionary, base_color: Color, is_selected: bool, has_unit: bool) -> void:
	var last_color: Color = tile_view["last_color"]
	var last_selected: bool = bool(tile_view.get("last_selected", false))
	var last_has_unit: bool = bool(tile_view.get("last_has_unit", false))
	if last_color == base_color and last_selected == is_selected and last_has_unit == has_unit:
		return

	var normal: StyleBoxFlat = tile_view["style_normal"]
	var hover: StyleBoxFlat = tile_view["style_hover"]
	var pressed: StyleBoxFlat = tile_view["style_pressed"]

	normal.bg_color = base_color
	if has_unit:
		hover.bg_color = base_color.darkened(0.18)
	else:
		hover.bg_color = base_color.lightened(0.08)
	pressed.bg_color = base_color.darkened(0.08)

	if is_selected:
		var selected_border := Color(0.96, 0.82, 0.23)
		normal.border_color = selected_border
		hover.border_color = selected_border
		pressed.border_color = selected_border
		normal.set_border_width_all(3)
		hover.set_border_width_all(3)
		pressed.set_border_width_all(3)
	else:
		var default_border := Color(0.20, 0.20, 0.20)
		normal.border_color = default_border
		hover.border_color = default_border
		pressed.border_color = default_border
		normal.set_border_width_all(1)
		hover.set_border_width_all(1)
		pressed.set_border_width_all(1)

	tile_view["last_color"] = base_color
	tile_view["last_selected"] = is_selected
	tile_view["last_has_unit"] = has_unit


func _get_tile_text(tile: Dictionary) -> String:
	if tile["destroyed"]:
		return "DESTROYED"
	if int(tile["block_hp"]) > 0:
		return "BLOCK\nHP:%d" % int(tile["block_hp"])
	if tile["unit_id"] == null:
		return ""

	var unit := game.get_unit(int(tile["unit_id"]))
	if unit.is_empty():
		return ""

	var state := "RDY"
	if unit["is_sleeping"]:
		state = "SLP"
	elif not unit["is_active"]:
		state = "USED"
	return "%s %s %s\nHP:%d ATK:%d DEF:%d" % [
		game.get_player_name(unit["owner"]),
		JoustRules.get_unit_short(unit["type"]),
		state,
		unit["hp"],
		unit["atk"],
		unit["def"],
	]


func _get_tile_font_color(tile: Dictionary) -> Color:
	if tile["destroyed"]:
		return Color(0.95, 0.95, 0.95)
	if int(tile["block_hp"]) > 0:
		return Color(0.98, 0.96, 0.90)
	if tile["unit_id"] == null:
		return Color(0.10, 0.10, 0.10)

	var unit := game.get_unit(int(tile["unit_id"]))
	if unit.is_empty():
		return Color(0.10, 0.10, 0.10)
	if unit["is_sleeping"]:
		return Color(0.52, 0.52, 0.52)
	if unit["is_active"]:
		if int(unit["owner"]) == JoustRules.PLAYER_1:
			return Color(0.08, 0.22, 0.72)
		return Color(0.72, 0.10, 0.10)
	if int(unit["owner"]) == JoustRules.PLAYER_1:
		return Color(0.34, 0.39, 0.58)
	return Color(0.58, 0.34, 0.34)


func _refresh_logs() -> void:
	log_label.clear()
	for line in game.logs:
		log_label.append_text("- %s\n" % line)
