extends AutoworkTest

var _server: AIControllerServer = null
var _client: AIControllerClient = null


func _after_each() -> void:
	if is_instance_valid(_client):
		_client.disconnect_from_server(1000, "test_done")
		_client.queue_free()
		_client = null
	if is_instance_valid(_server):
		_server.stop_listening()
		_server.queue_free()
		_server = null


func _start_server_on_free_port(server: AIControllerServer) -> int:
	for port in range(19410, 19440):
		var err := server.start_listening(port, "127.0.0.1")
		if err == OK:
			return port
		if err == ERR_UNAVAILABLE:
			return -2
	return -1


func test_loopback_websocket_handshake_action_and_result_roundtrip() -> void:
	_server = AIControllerServer.new()
	_server.set_character_id("ws_neuro")
	_server.set_character_display_name("WS Neuro")
	_server.set_force_retry_delay_sec(0.0)
	add_child(_server)
	watch_signals(_server)

	var randy := AIControllerRandyBackend.new()
	randy.set_seed(99)
	_server.set_backend(randy)

	var port := _start_server_on_free_port(_server)
	if port == -2:
		pending("WebSocket module unavailable in this build")
		return
	assert_gt(port, 0, "Should bind loopback WebSocket server on an ephemeral test port")
	assert_true(_server.is_listening())

	_client = AIControllerClient.new()
	_client.set_game_name("LoopbackWSGame")
	_client.set_auto_reconnect(false)
	add_child(_client)
	watch_signals(_client)

	var exec_state := {"executed": false, "step": ""}
	var act := AIAction.create(
		"step",
		"Take a step",
		AIAction.schema_object({"dir": AIAction.schema_enum(["forward", "back"])}, PackedStringArray(["dir"])),
		func(data: Dictionary, state: Dictionary) -> AIActionResult:
			state["dir"] = data.get("dir", "")
			return AIActionResult.success("stepped"),
		func(state: Dictionary) -> void:
			exec_state["executed"] = true
			exec_state["step"] = state.get("dir", "")
	)

	var url := "ws://127.0.0.1:%d" % port
	assert_eq(_client.connect_to_server(url), OK)

	# Bounded poll loop for WebSocket handshake (never hangs).
	for _i in range(60):
		await wait_process_frames(1)
		if _client.is_connected_to_server() and _server.get_connected_peer_ids().size() == 1:
			break

	assert_true(_client.is_connected_to_server(), "Client should connect to loopback server within 60 frames")
	assert_eq(_server.get_connected_peer_ids().size(), 1, "Server should accept 1 loopback peer")

	assert_eq(_client.register_action(act), OK)
	for _i in range(30):
		await wait_process_frames(1)
		var peers := _server.get_connected_peer_ids()
		if peers.size() == 1 and _server.get_peer_actions(peers[0]).size() == 1:
			break

	var peer_id := _server.get_connected_peer_ids()[0]
	assert_eq(_server.get_peer_actions(peer_id).size(), 1, "Registered action should arrive at server")

	_client.force_actions("Lobby", "Take a step", PackedStringArray(["step"]), false, AIControllerProtocol.PRIORITY_HIGH)

	# Bounded poll loop for forced action -> Randy -> client execution -> action/result back to server.
	for _i in range(60):
		await wait_process_frames(1)
		if exec_state["executed"] and get_signal_emit_count(_server, "action_result_received") > 0:
			break

	assert_true(exec_state["executed"], "Loopback forced action should execute on client")
	assert_has(["forward", "back"], exec_state["step"])
	assert_signal_emitted(_client, "action_completed")
	assert_signal_emitted(_server, "action_result_received")

	_client.disconnect_from_server(1000, "done")
	_server.stop_listening()
	assert_false(_server.is_listening())
