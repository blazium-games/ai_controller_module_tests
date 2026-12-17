extends AutoworkTest


func test_two_phase_action_window_lifecycle() -> void:
	var client := AIControllerClient.new()
	client.set_game_name("WindowTestGame")
	add_child_autofree(client)

	var state_tracker := {"validate_calls": 0, "execute_calls": 0, "choice": ""}
	var schema := AIAction.schema_object(
		{"choice": AIAction.schema_enum(["rock", "paper", "scissors"])},
		PackedStringArray(["choice"])
	)
	var act := AIAction.create(
		"pick",
		"Pick a hand",
		schema,
		func(data: Dictionary, state: Dictionary) -> AIActionResult:
			state_tracker["validate_calls"] += 1
			state["choice"] = data.get("choice", "")
			return AIActionResult.success("ok"),
		func(state: Dictionary) -> void:
			state_tracker["execute_calls"] += 1
			state_tracker["choice"] = state.get("choice", "")
	)

	var win := client.create_action_window()
	watch_signals(win)
	assert_eq(win.get_window_state(), AIActionWindow.STATE_BUILDING)
	assert_eq(win.add_action(act), OK)
	assert_eq(win.get_action_names(), PackedStringArray(["pick"]))
	assert_eq(win.get_actions().size(), 1)

	win.set_context("Round 1 begins", false)
	win.set_force(0.0, "Choose a hand", "Score 0-0", false, AIControllerProtocol.PRIORITY_HIGH)
	assert_eq(win.register_window(), OK)
	assert_eq(win.get_window_state(), AIActionWindow.STATE_FORCED)
	assert_true(win.is_forced())
	assert_true(client.has_active_forced_window())
	assert_signal_emitted(win, "window_registered")
	assert_signal_emitted(win, "window_forced")

	# Second forced window must be rejected while first is active.
	var win2 := client.create_action_window()
	assert_eq(win2.add_action(act), OK)
	win2.set_force(0.0, "Duplicate force")
	assert_eq(win2.register_window(), ERR_BUSY)
	win2.end_window("cleanup")

	# Invalid payload fails before calling validate/execute and keeps window open.
	var bad_res := client.invoke_action_locally("pick", {"choice": "lizard"})
	assert_false(bool(bad_res["success"]))
	assert_eq(state_tracker["validate_calls"], 0)
	assert_eq(state_tracker["execute_calls"], 0)
	assert_false(win.is_ended())

	# Valid payload runs validate -> ends window -> runs execute.
	var ok_res := client.invoke_action_locally("pick", {"choice": "paper"})
	assert_true(bool(ok_res["success"]))
	assert_eq(state_tracker["validate_calls"], 1)
	assert_eq(state_tracker["execute_calls"], 1)
	assert_eq(state_tracker["choice"], "paper")
	assert_true(win.is_ended())
	assert_eq(win.get_window_state(), AIActionWindow.STATE_ENDED)
	assert_false(client.has_active_forced_window())
	assert_signal_emitted(win, "action_executed")
	assert_signal_emitted(win, "window_ended")

	# Late call during dying grace period fails cleanly.
	var late_res := client.invoke_action_locally("pick", {"choice": "rock"})
	assert_false(bool(late_res["success"]))


func test_controller_registry_tracks_nodes_in_tree() -> void:
	assert_true(Engine.has_singleton("AIControllerRegistry"), "AIControllerRegistry singleton should be registered")
	var reg := Engine.get_singleton("AIControllerRegistry")
	assert_not_null(reg)

	var server := AIControllerServer.new()
	var client := AIControllerClient.new()
	client.set_game_name("RegistryProbeGame")
	add_child_autofree(server)
	add_child_autofree(client)

	assert_has(reg.get_servers(), server)
	assert_has(reg.get_clients(), client)
	assert_same(reg.find_client_by_game("RegistryProbeGame"), client)
	assert_not_null(reg.get_primary_client())
	assert_not_null(reg.get_primary_server())

	var snap: Dictionary = reg.get_status_snapshot()
	assert_typeof(snap, TYPE_DICTIONARY)
	assert_false(snap.is_empty())


func test_neuro_controller_strict_defaults_and_wrappers() -> void:
	var neuro := NeuroController.new()
	# Disable auto_connect before adding to tree so it doesn't try to dial an external URL.
	assert_true(neuro.is_strict_neuro_mode(), "NeuroController should default to strict_neuro_mode = true")
	assert_true(neuro.get_auto_connect(), "NeuroController should default to auto_connect = true")
	assert_true(neuro.get_auto_reconnect(), "NeuroController should default to auto_reconnect = true")

	neuro.set_auto_connect(false)
	neuro.set_game_name("NeuroPresetTest")
	add_child_autofree(neuro)

	var good_act := AIAction.create("wave", "Wave hello", AIAction.schema_object({}))
	assert_eq(neuro.register_neuro_actions([good_act]), OK)
	assert_has(Array(neuro.get_registered_action_names()), "wave")

	neuro.send_neuro_context("Player entered room", true)
	neuro.force_neuro_actions("Idle", "Wave now", PackedStringArray(["wave"]), false, AIControllerProtocol.PRIORITY_LOW)
	neuro.unregister_neuro_actions(PackedStringArray(["wave"]))
	assert_does_not_have(Array(neuro.get_registered_action_names()), "wave")
