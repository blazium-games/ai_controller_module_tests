extends SceneTree

func _initialize() -> void:
	var autowork = ClassDB.instantiate("Autowork")
	root.add_child(autowork)
	autowork.connect("tests_finished", func() -> void:
		quit(autowork.get_fail_count())
	)
	autowork.run_tests()
	if autowork.is_finished():
		quit(autowork.get_fail_count())