extends Node

signal steam_status_changed(is_ready: bool, message: String)
signal lobby_list_updated(lobbies: Array[Dictionary])
signal lobby_join_state_changed(in_lobby: bool, lobby_id: int, is_host: bool)
signal lobby_members_changed(member_ids: Array[int])
signal payload_received(payload: Dictionary)

const PROTOCOL := "joust_v1"
const LOBBY_TYPE_PUBLIC := 2
const LOBBY_DATA_KEY_NAME := "name"
const CMD_CONNECT_LOBBY := "+connect_lobby"

var steam_ready: bool = false
var steam_message: String = "Steam not initialized."

var current_lobby_id: int = 0
var local_steam_id: int = 0
var lobby_owner_id: int = 0
var lobby_members: Array[int] = []
var _overlay_state_known: bool = false
var _last_overlay_available: bool = false

var _steam: Object = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(true)
	_initialize_steam()
	_check_command_line_for_lobby_invite()


func _process(_delta: float) -> void:
	if _steam != null and _steam.has_method("run_callbacks"):
		_steam.callv("run_callbacks", [])
	_refresh_overlay_status()


func _initialize_steam() -> void:
	if not Engine.has_singleton("Steam"):
		_set_steam_status(false, "Steam singleton unavailable.")
		return

	_steam = Engine.get_singleton("Steam")
	_connect_steam_signals()

	var init_result: Variant = null
	if _steam.has_method("steamInitEx"):
		init_result = _steam.callv("steamInitEx", [])
	elif _steam.has_method("steamInit"):
		init_result = _steam.callv("steamInit", [])
	else:
		_set_steam_status(false, "No steam init method found.")
		return

	var init_ok := _interpret_init_result(init_result)
	if not init_ok:
		var reason := _build_init_failure_reason(init_result)
		_set_steam_status(false, reason)
		return

	if _steam.has_method("getSteamID"):
		local_steam_id = int(_steam.callv("getSteamID", []))
	if local_steam_id <= 0:
		_set_steam_status(false, _build_zero_id_reason())
		return
	# Mark ready before refreshing overlay-dependent status text.
	# Otherwise _refresh_overlay_status() returns early and Steam stays "disconnected".
	steam_ready = true
	_refresh_overlay_status(true)


func _interpret_init_result(init_result: Variant) -> bool:
	if init_result == null:
		return false
	if init_result is bool:
		return bool(init_result)
	if init_result is Dictionary:
		var status := int(init_result.get("status", 0))
		# Some builds report 0 (OK), others 1 for success states.
		return status == 0 or status == 1
	return true


func _build_init_failure_reason(init_result: Variant) -> String:
	var reason := "Steam init failed."
	if init_result is Dictionary:
		reason = String(init_result.get("verbal", reason))
	var app_id: int = int(ProjectSettings.get_setting("steam/initialization/app_id", 0))
	if app_id == 0 and not _has_local_app_id_file():
		return "%s Missing steam_appid.txt near executable." % reason
	return reason


func _build_zero_id_reason() -> String:
	var app_id: int = int(ProjectSettings.get_setting("steam/initialization/app_id", 0))
	if app_id == 0 and not _has_local_app_id_file():
		return "Steam ID is 0. Missing steam_appid.txt near executable."
	return "Steam ID is 0. Ensure Steam client is logged in and launch from exported folder."


func _has_local_app_id_file() -> bool:
	var exe_dir := OS.get_executable_path().get_base_dir()
	var app_id_path := exe_dir.path_join("steam_appid.txt")
	return FileAccess.file_exists(app_id_path)


func _set_steam_status(is_ready: bool, message: String) -> void:
	steam_ready = is_ready
	steam_message = message
	steam_status_changed.emit(steam_ready, steam_message)


func _refresh_overlay_status(force_emit: bool = false) -> void:
	if not steam_ready:
		return
	var overlay_available := _is_overlay_available()
	if not force_emit and _overlay_state_known and overlay_available == _last_overlay_available:
		return
	_overlay_state_known = true
	_last_overlay_available = overlay_available
	_set_steam_status(true, _build_ready_status_message())


func _build_ready_status_message() -> String:
	var overlay_text := "enabled" if _last_overlay_available else "unavailable"
	return "Steam ready. Local ID: %d | Overlay: %s" % [local_steam_id, overlay_text]


func _connect_steam_signals() -> void:
	_connect_signal_if_exists("join_requested", Callable(self, "_on_join_requested"))
	_connect_signal_if_exists("lobby_invite", Callable(self, "_on_lobby_invite"))
	_connect_signal_if_exists("lobby_created", Callable(self, "_on_lobby_created"))
	_connect_signal_if_exists("lobby_joined", Callable(self, "_on_lobby_joined"))
	_connect_signal_if_exists("lobby_match_list", Callable(self, "_on_lobby_match_list"))
	_connect_signal_if_exists("lobby_chat_update", Callable(self, "_on_lobby_chat_update"))
	_connect_signal_if_exists("lobby_data_update", Callable(self, "_on_lobby_data_update"))
	_connect_signal_if_exists("lobby_message", Callable(self, "_on_lobby_message"))


func _check_command_line_for_lobby_invite() -> void:
	var args: PackedStringArray = OS.get_cmdline_args()
	if args.is_empty():
		return
	var marker_index := args.find(CMD_CONNECT_LOBBY)
	if marker_index == -1:
		return
	var lobby_index := marker_index + 1
	if lobby_index >= args.size():
		return
	var invited_lobby_id := int(String(args[lobby_index]))
	if invited_lobby_id <= 0:
		return
	call_deferred("_join_lobby_from_invite", invited_lobby_id)


func _join_lobby_from_invite(lobby_id: int) -> void:
	if lobby_id <= 0:
		return
	if not steam_ready:
		return
	if current_lobby_id == lobby_id:
		return
	if current_lobby_id != 0:
		leave_lobby()
	join_lobby(lobby_id)


func _connect_signal_if_exists(signal_name: String, callable: Callable) -> void:
	if _steam == null:
		return
	if _steam.has_signal(signal_name) and not _steam.is_connected(signal_name, callable):
		_steam.connect(signal_name, callable)


func request_lobby_list() -> bool:
	if not steam_ready or _steam == null:
		return false
	if not _steam.has_method("requestLobbyList"):
		return false
	_steam.callv("requestLobbyList", [])
	return true


func create_public_lobby(max_members: int = 2) -> bool:
	if not steam_ready or _steam == null:
		return false
	if not _steam.has_method("createLobby"):
		return false
	_steam.callv("createLobby", [LOBBY_TYPE_PUBLIC, max_members])
	return true


func join_lobby(lobby_id: int) -> bool:
	if not steam_ready or _steam == null or lobby_id <= 0:
		return false
	if not _steam.has_method("joinLobby"):
		return false
	_steam.callv("joinLobby", [lobby_id])
	return true


func leave_lobby() -> void:
	if _steam == null or current_lobby_id == 0:
		return
	if _steam.has_method("leaveLobby"):
		_steam.callv("leaveLobby", [current_lobby_id])
	current_lobby_id = 0
	lobby_owner_id = 0
	lobby_members.clear()
	lobby_join_state_changed.emit(false, 0, false)
	lobby_members_changed.emit([])


func invite_friends() -> bool:
	if _steam == null or current_lobby_id == 0:
		return false
	if not _is_overlay_available():
		_set_steam_status(steam_ready, _overlay_unavailable_message())
		return false
	if _steam.has_method("activateGameOverlayInviteDialog"):
		_steam.callv("activateGameOverlayInviteDialog", [current_lobby_id])
		return true
	# Fallback for runtimes where direct lobby invite dialog is unavailable.
	if _steam.has_method("activateGameOverlay"):
		_steam.callv("activateGameOverlay", ["lobbyinvite"])
		return true
	_set_steam_status(steam_ready, "Invite dialog API unavailable in current runtime.")
	return false


func in_lobby() -> bool:
	return current_lobby_id != 0


func _is_overlay_available() -> bool:
	if _steam == null:
		return false
	if _steam.has_method("isOverlayEnabled"):
		return bool(_steam.callv("isOverlayEnabled", []))
	# Some builds may not expose this method; try invite calls directly in that case.
	return true


func _overlay_unavailable_message() -> String:
	var base := "Overlay unavailable."
	if OS.has_feature("editor"):
		var rendering_method := String(ProjectSettings.get_setting("rendering/renderer/rendering_method", "forward_plus"))
		if rendering_method == "forward_plus":
			return "%s Editor + Forward+ often blocks Steam overlay; switch to Compatibility renderer for testing." % base
		return "%s Editor run detected; test with exported build if invite still fails." % base
	return "%s Enable Steam Overlay in Steam settings and launch with Steam client running." % base


func is_host() -> bool:
	return in_lobby() and local_steam_id != 0 and local_steam_id == lobby_owner_id


func get_user_display_name(steam_id: int) -> String:
	if steam_id <= 0:
		return "Unknown"
	if _steam != null and _steam.has_method("getFriendPersonaName"):
		var persona_name := String(_steam.callv("getFriendPersonaName", [steam_id]))
		if persona_name != "":
			return persona_name
	return "Steam %d" % steam_id


func get_player_slot_for_steam(steam_id: int) -> int:
	if steam_id == 0 or lobby_owner_id == 0:
		return 0
	if steam_id == lobby_owner_id:
		return JoustRules.PLAYER_1
	# First non-owner member is player 2.
	for member_id: int in lobby_members:
		if member_id != lobby_owner_id:
			if steam_id == member_id:
				return JoustRules.PLAYER_2
			break
	return 0


func send_to_host(payload: Dictionary) -> bool:
	if not in_lobby() or lobby_owner_id == 0:
		return false
	return _send_lobby_payload("host", payload)


func broadcast_payload(payload: Dictionary) -> bool:
	if not in_lobby():
		return false
	return _send_lobby_payload("all", payload)


func _send_lobby_payload(target: String, payload: Dictionary) -> bool:
	if _steam == null or not _steam.has_method("sendLobbyChatMsg"):
		return false
	var envelope := {
		"protocol": PROTOCOL,
		"from": local_steam_id,
		"target": target,
		"payload": payload,
	}
	var raw := JSON.stringify(envelope)
	var result: Variant = _steam.callv("sendLobbyChatMsg", [current_lobby_id, raw])
	return bool(result)


func _refresh_lobby_members() -> void:
	if _steam == null or current_lobby_id == 0:
		lobby_members.clear()
		lobby_members_changed.emit([])
		return
	if not _steam.has_method("getNumLobbyMembers") or not _steam.has_method("getLobbyMemberByIndex"):
		return

	var members: Array[int] = []
	var count := int(_steam.callv("getNumLobbyMembers", [current_lobby_id]))
	for i in count:
		var member_id := int(_steam.callv("getLobbyMemberByIndex", [current_lobby_id, i]))
		if member_id != 0:
			members.append(member_id)
	lobby_members = members
	lobby_members_changed.emit(lobby_members.duplicate())


func _update_lobby_owner() -> void:
	if _steam == null or current_lobby_id == 0:
		lobby_owner_id = 0
		return
	if _steam.has_method("getLobbyOwner"):
		lobby_owner_id = int(_steam.callv("getLobbyOwner", [current_lobby_id]))


func _on_lobby_created(connect_code: int, lobby_id: int) -> void:
	if connect_code != 1:
		_set_steam_status(steam_ready, "Lobby create failed: %d" % connect_code)
		return
	current_lobby_id = lobby_id
	if _steam != null and _steam.has_method("setLobbyData"):
		var lobby_name := "JOUST %d" % local_steam_id
		_steam.callv("setLobbyData", [current_lobby_id, LOBBY_DATA_KEY_NAME, lobby_name])
	_update_lobby_owner()
	_refresh_lobby_members()
	lobby_join_state_changed.emit(true, current_lobby_id, is_host())


func _on_lobby_joined(lobby_id: int, _permissions: int, _locked: bool, response: int) -> void:
	# Expected success code is 1.
	if response != 1:
		_set_steam_status(steam_ready, "Lobby join failed: %d" % response)
		return
	current_lobby_id = lobby_id
	_update_lobby_owner()
	_refresh_lobby_members()
	lobby_join_state_changed.emit(true, current_lobby_id, is_host())


func _on_lobby_match_list(lobbies: Array) -> void:
	var parsed: Array[Dictionary] = []
	if _steam == null:
		lobby_list_updated.emit(parsed)
		return

	for lobby_variant in lobbies:
		var lobby_id := int(lobby_variant)
		var lobby_name := ""
		var owner_id := 0
		var member_count := 0
		if _steam.has_method("getLobbyData"):
			lobby_name = String(_steam.callv("getLobbyData", [lobby_id, LOBBY_DATA_KEY_NAME]))
		if _steam.has_method("getLobbyOwner"):
			owner_id = int(_steam.callv("getLobbyOwner", [lobby_id]))
		if _steam.has_method("getNumLobbyMembers"):
			member_count = int(_steam.callv("getNumLobbyMembers", [lobby_id]))

		parsed.append({
			"id": lobby_id,
			"name": lobby_name,
			"owner": owner_id,
			"members": member_count,
		})

	lobby_list_updated.emit(parsed)


func _on_lobby_chat_update(_lobby_id: int, _changed_user: int, _making_change_user: int, _chat_state: int) -> void:
	_refresh_lobby_members()


func _on_join_requested(lobby_id: int, _friend_id: int) -> void:
	_join_lobby_from_invite(lobby_id)


func _on_lobby_invite(_friend_id: int, lobby_id: int, _game_id: int) -> void:
	# Keep this callback wired for runtimes that emit lobby_invite before join_requested.
	if lobby_id > 0 and not in_lobby():
		_set_steam_status(steam_ready, "Lobby invite received: %d" % lobby_id)


func _on_lobby_data_update(lobby_id: int, _member_id: int, _success: bool) -> void:
	if lobby_id == current_lobby_id:
		_update_lobby_owner()
		_refresh_lobby_members()
		lobby_join_state_changed.emit(true, current_lobby_id, is_host())


func _on_lobby_message(_result: int, user_id: int, message: Variant, _message_type: int) -> void:
	var raw := ""
	if message is String:
		raw = message
	elif message is PackedByteArray:
		raw = message.get_string_from_utf8()
	else:
		raw = str(message)

	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		return
	var envelope: Dictionary = parsed
	if String(envelope.get("protocol", "")) != PROTOCOL:
		return

	var target := String(envelope.get("target", "all"))
	if target == "host" and not is_host():
		return
	if target != "all" and target != "host":
		return

	var payload: Dictionary = envelope.get("payload", {})
	payload["__from"] = user_id
	payload_received.emit(payload)
