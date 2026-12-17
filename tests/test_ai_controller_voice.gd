extends AutoworkTest

class MockVoiceTTS extends RefCounted:
	signal chunk_generated(request_id: int, samples: PackedFloat32Array, sample_rate: int)
	signal speech_generated(request_id: int, samples: PackedFloat32Array, sample_rate: int)

	var cancel_calls: int = 0
	var last_text: String = ""

	func speak_streaming(text: String) -> int:
		last_text = text
		return 55

	func cancel_generation() -> void:
		cancel_calls += 1


class MockVoiceVAD extends RefCounted:
	var speech_flag: bool = false
	var received_frames: int = 0

	func accept_waveform(pcm: PackedFloat32Array) -> void:
		received_frames += pcm.size()

	func is_speech_detected() -> bool:
		return speech_flag


class MockVoiceASR extends RefCounted:
	signal transcription_completed(request_id: int, result: Dictionary)

	var transcribe_calls: int = 0

	func transcribe_async(_pcm: PackedFloat32Array, _sample_rate: int = 16000) -> int:
		transcribe_calls += 1
		return 1


func test_voice_channel_pcm_resampling_and_int16_conversion() -> void:
	var stereo_24k := PackedFloat32Array()
	stereo_24k.resize(480 * 2)
	for i in range(480):
		stereo_24k[i * 2] = 0.5
		stereo_24k[i * 2 + 1] = 0.5

	var mono_48k := AIControllerVoiceChannel.resample_to_mono(stereo_24k, 24000, 2, 48000)
	assert_eq(mono_48k.size(), 960)
	assert_almost_eq(mono_48k[10], 0.5, 0.01)

	var pcm16 := AIControllerVoiceChannel.float_pcm_to_int16_le(mono_48k)
	assert_eq(pcm16.size(), 960 * 2)

	var restored := AIControllerVoiceChannel.int16_le_to_float_pcm(pcm16)
	assert_eq(restored.size(), 960)
	assert_almost_eq(restored[10], 0.5, 0.01)


func test_voice_channel_direct_pairing_speakers_ring_buffer_and_speaking_state() -> void:
	var ch_a := AIControllerVoiceChannel.new()
	var ch_b := AIControllerVoiceChannel.new()
	add_child_autofree(ch_a)
	add_child_autofree(ch_b)
	watch_signals(ch_b)

	ch_a.set_target_sample_rate(8000)
	ch_b.set_target_sample_rate(8000)
	ch_b.set_max_buffer_seconds(1)
	assert_eq(ch_b.get_max_buffer_seconds(), 1)
	assert_eq(ch_b.get_target_sample_rate(), 8000)

	ch_a.pair_direct_channel(ch_b)
	assert_true(ch_a.is_voice_ready())
	assert_true(ch_b.is_voice_ready())

	ch_a.register_speaker("spk_1", "Alice")
	assert_eq(ch_b.get_registered_speakers().get("spk_1", ""), "Alice")
	assert_signal_emitted_with_parameters(ch_b, "speaker_registered", ["spk_1", "Alice"])

	ch_a.unregister_speaker("spk_1")
	assert_does_not_have(ch_b.get_registered_speakers(), "spk_1")
	assert_signal_emitted_with_parameters(ch_b, "speaker_unregistered", ["spk_1"])

	# Ring buffer cap: 1.5s sent into 1s buffer should cap at 8000 samples.
	var big := PackedFloat32Array()
	big.resize(12000)
	ch_a.send_agent_audio(big, 8000, 1)
	assert_eq(ch_b.get_buffered_sample_count(), 8000)
	assert_signal_emitted(ch_b, "audio_received")

	var drained := ch_b.drain_received_audio()
	assert_eq(drained.size(), 8000)
	assert_eq(ch_b.get_buffered_sample_count(), 0)

	ch_a.notify_speaking_started()
	assert_true(ch_a.is_agent_speaking())
	ch_a.cancel_speech()
	assert_false(ch_a.is_agent_speaking())
	assert_signal_emitted(ch_b, "speech_cancelled")

	ch_a.unpair_direct_channel()


func test_voice_bridge_tts_vad_barge_in_and_asr_transcript() -> void:
	var ch_server := AIControllerVoiceChannel.new()
	var ch_client := AIControllerVoiceChannel.new()
	ch_server.set_target_sample_rate(16000)
	ch_client.set_target_sample_rate(16000)
	add_child_autofree(ch_server)
	add_child_autofree(ch_client)
	ch_server.pair_direct_channel(ch_client)

	var bridge := AIControllerVoiceBridge.new()
	add_child_autofree(bridge)
	watch_signals(bridge)

	var tts := MockVoiceTTS.new()
	var vad := MockVoiceVAD.new()
	var asr := MockVoiceASR.new()
	bridge.attach_voice_channel(ch_server)
	bridge.attach_tts(tts)
	bridge.attach_vad(vad)
	bridge.attach_asr(asr)
	bridge.set_barge_in_enabled(true)
	assert_true(bridge.is_barge_in_enabled())
	bridge.set_auto_transcribe_incoming(true)
	assert_true(bridge.get_auto_transcribe_incoming())

	var req_id := bridge.speak_text("Hello player!")
	assert_eq(req_id, 55)
	assert_eq(tts.last_text, "Hello player!")
	assert_true(ch_server.is_agent_speaking())

	# Simulate player voice triggering VAD barge-in while agent is speaking.
	vad.speech_flag = true
	var speech_pcm := PackedFloat32Array()
	speech_pcm.resize(320)
	speech_pcm.fill(0.25)
	ch_client.send_speaker_audio(speech_pcm, 16000, 1, "player1")

	assert_gt(vad.received_frames, 0)
	assert_signal_emitted(bridge, "barge_in_triggered")
	assert_ge(tts.cancel_calls, 1)
	assert_false(ch_server.is_agent_speaking())

	# Simulate ASR completion emitting transcript_received.
	asr.transcription_completed.emit(1, {"text": "Stop and listen"})
	assert_signal_emitted_with_parameters(bridge, "transcript_received", ["Stop and listen"])

	ch_server.unpair_direct_channel()
