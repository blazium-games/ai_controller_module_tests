# ai_controller_module_tests

<p align="center"><img src=".github/readme/card.png" width="100%" alt="AI Controller module tests for Blazium Engine"></p>

**AI Controller:** Lets an AI play or steer your game through declared actions, speaking the Neuro Game API over WebSocket or in-process bridges.

Main classes: `AIControllerServer`, `AIAction`, `AIActionWindow`, `NeuroController`, `AIControllerLocalLLMBackend`.

## Watch it run

<a href="https://github.com/blazium-games/blazium-assets/blob/main/Marketing/Videos/modules/module-ai-controller-walkthrough.mp4"><img src=".github/readme/results.png" width="100%" alt="The AI Controller tests running on Blazium 0.9.83"></a>

Recorded on 2026-12-19 with the released Blazium 0.9.83 editor for Windows (Godot 4.8 line): **14 tests, 168 checks, none failing.** [Watch the walkthrough](https://github.com/blazium-games/blazium-assets/blob/main/Marketing/Videos/modules/module-ai-controller-walkthrough.mp4) (27 s). It shows the test files, the code of one test and the real run, with nothing typed by hand.

Run the same tests yourself from this folder. The [Blazium CLI](https://blazium.app/download/cli) downloads the exact editor version and gives you its path, so you test on the same build as the recording:

```bash
blazium-cli install 0.9.83
"$(blazium-cli editors path 0.9.83)" --headless --path . -s run_tests.gd
```

In PowerShell:

```powershell
blazium-cli install 0.9.83
& (blazium-cli editors path 0.9.83) --headless --path . -s run_tests.gd
```

To try another build, install it by version number (`blazium-cli install <version>`) and pass that number to `editors path`. `blazium-cli editors` lists what you have installed.

Autowork test suite for the Blazium `ai_controller` module.

## Supported Engine Branches

- `blazium_4.8`

## Running Locally

```bash
blazium --headless --path . -s run_tests.gd
```

With JUnit output:

```bash
blazium --headless --path . -s run_tests.gd --aw-junit=results/junit.xml
```

## Test Coverage

| Test File | Classes Covered | Key Scenarios |
|---|---|---|
| `tests/test_ai_controller_protocol.gd` | `AIControllerProtocol`, `AIAction`, `AIActionResult` | Action name & JSON Schema validation (strict Neuro vs relaxed), all `build_*` message builders, codec round-trip, `parse_action_data`, priority mapping, `AIAction` schema helpers, GBNF grammar generation, `AIActionResult` |
| `tests/test_ai_action_window_and_registry.gd` | `AIActionWindow`, `AIControllerRegistry`, `NeuroController` | Two-phase validate-before-execute, `AIActionWindow` state machine & signals, duplicate forced window `ERR_BUSY`, dying grace period, `AIControllerRegistry` singleton discovery, `NeuroController` strict defaults & wrappers |
| `tests/test_ai_controller_backends.gd` | `AIControllerBackend`, `AIControllerRandyBackend`, `AIControllerLocalLLMBackend`, `AIControllerServer`, `AIControllerClient` | Seeded `AIControllerRandyBackend` direct round-trip, speech gating deferral, graceful shutdown handshake, custom callable `AIControllerBackend`, `AIControllerLocalLLMBackend` GBNF + async JSON dispatch |
| `tests/test_ai_controller_loopback_ws.gd` | `AIControllerServer`, `AIControllerClient`, `AIControllerRandyBackend` | Bounded loopback WebSocket (`127.0.0.1`) client-server handshake, action registration, forced action, Randy execution, `action_completed` & `action_result_received` round-trip |
| `tests/test_ai_controller_voice.gd` | `AIControllerVoiceChannel`, `AIControllerVoiceBridge` | PCM mono resampling & int16 LE conversion, direct channel pairing, speaker registration, bounded ring buffer, speaking/cancel state, `AIControllerVoiceBridge` TTS + VAD barge-in + ASR transcript |
