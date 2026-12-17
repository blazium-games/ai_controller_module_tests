extends SceneTree

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var autowork = ClassDB.instantiate("Autowork")
	root.add_child(autowork)
	autowork.tests_finished.connect(func() -> void:
		quit(autowork.get_fail_count())
	)
	autowork.run_tests()
	if autowork.has_method("is_finished") and autowork.is_finished():
		quit(autowork.get_fail_count())
