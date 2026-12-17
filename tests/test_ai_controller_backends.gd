extends AutoworkTest

class MockLLMForBackend extends RefCounted:
	signal generation_completed(request_id: int, full_text: String, stats: Dictionary)
	signal generation_failed(request_id: int, error: String)
	signal generation_cancelled(request_id: int)

	var last_grammar: String = ""
	var last_messages: Array = []
	var next_req_id: int = 100

	func set_grammar(gbnf: String) -> void:
		last_grammar = gbnf

	func chat_async(messages: Array) -> int:
		last_messages = messages
		var rid := next_req_id
		next_req_id += 1
		return rid

	func cancel_generation() -> void:
		pass


func test_randy_backend_direct_roundtrip_speech_gating_and_shutdown() -> void:
	var server := AIControllerServer.new()
	server.set_character_id("randy_char")
	server.set_character_display_name("Randy Tester")
	server.set_force_retry_delay_sec(0.0)
	add_child_autofree(server)
	watch_signals(server)

	var randy := AIControllerRandyBackend.new()
	randy.set_seed(1337)
	assert_eq(randy.get_seed(), 1337)
	server.set_backend(randy)
	assert_same(server.get_backend(), randy)

	var sample = randy.generate_sample_for_schema(AIAction.schema_object(
		{"n": AIAction.schema_int(1, 5), "dir": AIAction.schema_enum(["left", "right"])},
		PackedStringArray(["n", "dir"])
	))
	assert_typeof(sample, TYPE_DICTIONARY)
	assert_between(int(sample["n"]), 1, 5)
	assert_has(["left", "right"], sample["dir"])

	var client := AIControllerClient.new()
	client.set_game_name("RandyDirectGame")
	add_child_autofree(client)
	watch_signals(client)

	var exec_log := {"count": 0, "choice": ""}
	var act := AIAction.create(
		"turn",
		"Turn left or right",
		AIAction.schema_object({"choice": AIAction.schema_enum(["left", "right"])}, PackedStringArray(["choice"])),
		func(data: Dictionary, state: Dictionary) -> AIActionResult:
			state["choice"] = data.get("choice", "")
			return AIActionResult.success("turned"),
		func(state: Dictionary) -> void:
			exec_log["count"] += 1
			exec_log["choice"] = state.get("choice", "")
	)

	assert_eq(client.attach_local_server(server), OK)
	assert_true(client.is_connected_to_server())
	assert_eq(client.get_transport_mode(), AIControllerClient.TRANSPORT_DIRECT)
	assert_eq(client.get_character_id(), "randy_char")
	assert_eq(client.get_character_display_name(), "Randy Tester")

	assert_eq(client.register_action(act), OK)
	var peers := server.get_connected_peer_ids()
	assert_eq(peers.size(), 1)
	var peer_id := peers[0]
	assert_eq(server.get_peer_actions(peer_id).size(), 1)
	assert_false(server.get_peer_state(peer_id).is_empty())

	# Speech gating defers non-critical forced action until speech ends.
	client.notify_speech_started("Narrator", "Speaking...")
	assert_true(server.is_peer_speech_active(peer_id))
	client.force_actions("Hallway", "Pick a turn", PackedStringArray(["turn"]), false, AIControllerProtocol.PRIORITY_LOW)
	assert_eq(exec_log["count"], 0, "Non-critical force should be deferred while speech is active")

	client.notify_speech_ended()
	assert_false(server.is_peer_speech_active(peer_id))
	assert_eq(exec_log["count"], 1, "Ending speech should trigger deferred Randy execution")
	assert_has(["left", "right"], exec_log["choice"])
	assert_signal_emitted(server, "action_result_received")

	# Graceful shutdown handshake
	server.request_graceful_shutdown(peer_id, true)
	assert_signal_emitted_with_parameters(client, "shutdown_requested", [true])
	client.notify_shutdown_ready()
	assert_signal_emitted_with_parameters(server, "shutdown_ready_received", [peer_id])

	client.detach_local_server()


func test_custom_callable_backend() -> void:
	var server := AIControllerServer.new()
	add_child_autofree(server)

	var backend := AIControllerBackend.new()
	var seen := {"context": "", "result_ok": false}
	backend.set_context_callable(func(_peer_id: int, msg: String, _silent: bool) -> void:
		seen["context"] = msg
	)
	backend.set_result_callable(func(_peer_id: int, _aid: String, ok: bool, _msg: String) -> void:
		seen["result_ok"] = ok
	)
	backend.set_decide_callable(func(_peer_id: int, _state: Dictionary, _actions: Array, _force: Dictionary) -> Dictionary:
		return {"action": "ping", "data": {"val": 7}}
	)
	server.set_backend(backend)

	var client := AIControllerClient.new()
	client.set_game_name("CallableBackendGame")
	add_child_autofree(client)

	var got_val := {"val": 0}
	var ping_act := AIAction.create(
		"ping",
		"Ping action",
		AIAction.schema_object({"val": AIAction.schema_int(0, 10)}, PackedStringArray(["val"])),
		func(data: Dictionary, state: Dictionary) -> AIActionResult:
			state["val"] = data["val"]
			return AIActionResult.success("pong"),
		func(state: Dictionary) -> void:
			got_val["val"] = int(state["val"])
	)

	assert_eq(client.attach_local_server(server), OK)
	assert_eq(client.register_action(ping_act), OK)
	client.send_context("Player waved", false)
	assert_eq(seen["context"], "Player waved")

	var peer_id := server.get_connected_peer_ids()[0]
	server.trigger_decision(peer_id)
	assert_eq(got_val["val"], 7)
	assert_true(seen["result_ok"])

	client.detach_local_server()


func test_local_llm_backend_gbnf_and_async_dispatch() -> void:
	var server := AIControllerServer.new()
	add_child_autofree(server)

	var llm := MockLLMForBackend.new()
	var backend := AIControllerLocalLLMBackend.new()
	backend.set_use_gbnf_grammar(true)
	assert_true(backend.get_use_gbnf_grammar())
	backend.set_memory_namespace("ctrl_ns")
	assert_eq(backend.get_memory_namespace(), "ctrl_ns")
	backend.attach_llm_session(llm)
	server.set_backend(backend)

	var client := AIControllerClient.new()
	client.set_game_name("LocalLLMGame")
	add_child_autofree(client)

	var executed := {"done": false}
	var jump_act := AIAction.create(
		"jump",
		"Jump up",
		AIAction.schema_object({}),
		func(_d: Dictionary, _s: Dictionary) -> AIActionResult:
			return AIActionResult.success("jumped"),
		func(_s: Dictionary) -> void:
			executed["done"] = true
	)

	assert_eq(client.attach_local_server(server), OK)
	assert_eq(client.register_action(jump_act), OK)
	var peer_id := server.get_connected_peer_ids()[0]
	server.trigger_decision(peer_id)

	assert_string_contains(llm.last_grammar, "jump", "LocalLLMBackend should push GBNF grammar to session")
	assert_false(llm.last_messages.is_empty(), "LocalLLMBackend should call chat_async with prompt messages")

	llm.generation_completed.emit(100, "{\"action\": \"jump\", \"data\": {}}", {})
	assert_true(executed["done"], "Emitting generation_completed JSON should dispatch action to client")

	backend.detach_llm_session()
	backend.detach_ai_context()
	client.detach_local_server()
