extends AutoworkTest


func test_action_name_and_schema_validation_strict_neuro() -> void:
	assert_true(AIControllerProtocol.validate_action_name("move_north"))
	assert_true(AIControllerProtocol.validate_action_name("attack-1_alt"))
	assert_false(AIControllerProtocol.validate_action_name(""))
	assert_false(AIControllerProtocol.validate_action_name("MoveNorth"))
	assert_false(AIControllerProtocol.validate_action_name("bad name!"))

	var bad_ref := {"$ref": "#/defs/pos"}
	var strict_res := AIControllerProtocol.validate_action_schema(bad_ref, true)
	assert_false(bool(strict_res["valid"]), "Strict Neuro mode must reject $ref")
	var relaxed_res := AIControllerProtocol.validate_action_schema(bad_ref, false)
	assert_true(bool(relaxed_res["valid"]), "Relaxed mode may accept $ref")

	var bad_oneof := {"oneOf": [{"type": "string"}, {"type": "integer"}]}
	assert_false(bool(AIControllerProtocol.validate_action_schema(bad_oneof, true)["valid"]), "Strict Neuro mode must reject oneOf")


func test_protocol_message_builders_codec_and_priorities() -> void:
	var startup := AIControllerProtocol.build_startup("TestGame")
	assert_eq(startup["command"], "startup")
	assert_eq(startup["game"], "TestGame")

	var ctx := AIControllerProtocol.build_context("TestGame", "Hello world", true)
	assert_eq(ctx["command"], "context")

	var invoke := AIControllerProtocol.build_action_invoke("act_1", "move", {"dir": "north"}, true)
	var encoded := AIControllerProtocol.encode_message(invoke)
	var parsed := AIControllerProtocol.parse_message(encoded)
	assert_true(bool(parsed["ok"]))
	assert_eq(parsed["command"], "action")

	var pd_str := AIControllerProtocol.parse_action_data("{\"x\": 7}")
	assert_true(bool(pd_str["ok"]))
	assert_eq(int(pd_str["data"]["x"]), 7)

	var pd_dict := AIControllerProtocol.parse_action_data({"y": 9})
	assert_true(bool(pd_dict["ok"]))
	assert_eq(int(pd_dict["data"]["y"]), 9)

	var pd_bad := AIControllerProtocol.parse_action_data("{broken json")
	assert_false(bool(pd_bad["ok"]))

	assert_eq(AIControllerProtocol.priority_to_string(AIControllerProtocol.PRIORITY_LOW), "low")
	assert_eq(AIControllerProtocol.priority_to_string(AIControllerProtocol.PRIORITY_MEDIUM), "medium")
	assert_eq(AIControllerProtocol.priority_to_string(AIControllerProtocol.PRIORITY_HIGH), "high")
	assert_eq(AIControllerProtocol.priority_to_string(AIControllerProtocol.PRIORITY_CRITICAL), "critical")
	assert_eq(AIControllerProtocol.string_to_priority("HIGH"), AIControllerProtocol.PRIORITY_HIGH)
	assert_eq(AIControllerProtocol.string_to_priority("critical"), AIControllerProtocol.PRIORITY_CRITICAL)

	assert_eq(AIControllerProtocol.build_action_result("G", "1", true, "ok")["command"], "action/result")
	assert_eq(AIControllerProtocol.build_actions_register("G", [])["command"], "actions/register")
	assert_eq(AIControllerProtocol.build_actions_unregister("G", PackedStringArray(["a"]))["command"], "actions/unregister")
	assert_eq(AIControllerProtocol.build_actions_force("G", "st", "q", false, PackedStringArray(["a"]), AIControllerProtocol.PRIORITY_HIGH)["command"], "actions/force")
	assert_eq(AIControllerProtocol.build_reregister_all()["command"], "actions/reregister_all")
	assert_eq(AIControllerProtocol.build_shutdown_graceful(true)["command"], "shutdown/graceful")
	assert_eq(AIControllerProtocol.build_shutdown_ready("G")["command"], "shutdown/ready")
	assert_eq(AIControllerProtocol.build_speech_started("G", "NPC", "Hi")["command"], "speech/started")
	assert_eq(AIControllerProtocol.build_speech_ended("G")["command"], "speech/ended")
	assert_false(AIControllerProtocol.build_character_metadata("c1", "Char 1").is_empty())
	assert_false(AIControllerProtocol.build_observation("G", {"hp": 10}).is_empty())
	assert_false(AIControllerProtocol.build_episodic_event("G", "loot", {"gold": 5}).is_empty())
	assert_false(AIControllerProtocol.build_vision_frame("G", {"ascii": "@"}).is_empty())


func test_action_schema_helpers_value_validation_and_gbnf() -> void:
	var props := {
		"slot": AIAction.schema_int(0, 8, "Board slot"),
		"power": AIAction.schema_number(0.0, 1.0, "Power level"),
		"label": AIAction.schema_string("Move label"),
		"confirm": AIAction.schema_bool("Confirm flag"),
		"dir": AIAction.schema_enum(["north", "south"], "Direction"),
		"tags": AIAction.schema_array(AIAction.schema_string(), "Tags"),
	}
	var schema := AIAction.schema_object(props, PackedStringArray(["slot", "dir"]))

	var ok_val := AIControllerProtocol.validate_value_against_schema({"slot": 4, "dir": "north"}, schema)
	assert_true(bool(ok_val["valid"]))

	var bad_range := AIControllerProtocol.validate_value_against_schema({"slot": 99, "dir": "north"}, schema)
	assert_false(bool(bad_range["valid"]))

	var bad_enum := AIControllerProtocol.validate_value_against_schema({"slot": 1, "dir": "west"}, schema)
	assert_false(bool(bad_enum["valid"]))

	var action := AIAction.create("play_tile", "Play a board tile", schema)
	assert_eq(action.get_action_name(), "play_tile")
	assert_eq(action.get_action_description(), "Play a board tile")
	assert_eq(action.get_action_schema()["type"], "object")

	var proto := action.to_protocol_dict()
	assert_eq(proto["name"], "play_tile")

	var gbnf := AIControllerProtocol.actions_to_gbnf([proto])
	assert_string_contains(gbnf, "root ::=")
	assert_string_contains(gbnf, "play_tile")
	assert_string_contains(gbnf, "north")


func test_action_result_factory_methods() -> void:
	var ok_res := AIActionResult.success("Done")
	assert_true(ok_res.is_success())
	assert_eq(ok_res.get_message(), "Done")

	var fail_res := AIActionResult.failure("Out of bounds")
	assert_false(fail_res.is_success())
	assert_eq(fail_res.get_message(), "Out of bounds")
