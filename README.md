# nixos-transcription

This repository packages the Meetily meeting recorder for NixOS.
Meetily records the microphone and the system audio, then makes a transcript and a summary.

- Upstream: https://github.com/Zackriya-Solutions/meetily (community edition, MIT)
- Packaged version: v0.5.0 (tag commit `9e50dc2`)

## Outputs

| Output | Description |
|---|---|
| `packages.x86_64-linux.meetily` | Meetily, built from source |
| `homeManagerModules.meetily` | Installs Meetily with `programs.meetily.enable` |
| `checks.x86_64-linux.meetily-starts` | Starts Meetily under Xvfb and checks that it keeps running |

Build and check:

```sh
nix build .#meetily
nix flake check
```

Use the home-manager module:

```nix
{
  inputs.nixos-transcription.url = "github:nealfennimore/meetily-nixos";

  # In the home-manager configuration:
  imports = [ inputs.nixos-transcription.homeManagerModules.meetily ];
  programs.meetily.enable = true;
}
```

## How the package is built

The package is a source build. It does not repackage the upstream `.deb`.

1. `fetchPnpmDeps` fetches the Next.js frontend dependencies.
2. `cargo-tauri.hook` builds the Tauri app and the `.deb` bundle, then installs the bundle contents.
3. Before the Tauri build, `preBuild` builds the `llama-helper` sidecar from the same Cargo workspace.

Changes against upstream:

- The Tauri updater is off. Nix does the updates.
- `next/font/google` downloads a font during the build, and the sandbox has no network. The package uses the same font (Source Sans 3) from nixpkgs through `next/font/local`.
- `build.rs` downloads a static ffmpeg if it is missing. The package uses `ffmpeg-headless` from nixpkgs.
- The `ort` crate downloads a prebuilt ONNX Runtime. The package links `onnxruntime` from nixpkgs (`ORT_STRATEGY=system`).
- The app and its two sidecars (`ffmpeg`, `llama-helper`) are in `libexec/meetily/`. Only the wrapper is in `bin/`. Thus `ffmpeg` does not collide with an `ffmpeg` in the user profile. Meetily looks for its sidecars next to its own executable.
- The build uses the upstream default features (CPU only). Upstream release builds add `openblas`.
- Tauri resolves the resource directory to `/usr/lib/meetily` on Linux, and that path does not exist on NixOS. Only 2 of the 6 summary templates are compiled into the binary. A patch makes the app read `MEETILY_TEMPLATES_DIR` first, and the wrapper sets it to `lib/meetily/templates` in the package. The start check fails if the template directory from the app log does not hold all 6 templates.
- The relay builder cannot fetch git repositories from GitHub, and its TLS proxy CA fails the Python check in `fetchCargoVendor`. Thus the `src` derivation takes the three Cargo git dependencies (`cidre`, `silero-rs`, `ffmpeg-sidecar`) from GitHub tarballs as path dependencies. `importCargoLock` with `pkgs/meetily/Cargo.lock` fetches the crates. That file is the upstream `Cargo.lock` without the three git sources, and the `src` derivation fails if the two files differ.

## Patches

The patches are in `pkgs/meetily/patches/`, and `package.nix` applies them in the order of the `patches` list. The first lines of each patch file tell what it changes.

| Patch | Task | Change |
|---|---|---|
| `0001-openai-compatible-transcription.patch` | M4 | The transcription provider `openaiCompatible` (see "Transcription and summary providers") |
| `0002-speaker-diarization.patch` | M3, M5 | Speaker identification after the recording, remote or local (see "Speaker identification") |

The build runs only the tests of the patches: `checkFlags = [ "openai_compatible" "diarization" ]` selects the tests whose names contain one of these texts. Most upstream tests need audio devices or model files.

To refresh a patch for a new upstream version:

1. Get the new upstream tag in a git checkout, and make a branch from it.
2. Apply the patches in order with `git apply --3way`, for example `git apply --3way pkgs/meetily/patches/0001-openai-compatible-transcription.patch`. Commit each patch before you apply the next one, because each patch file is a diff against the one before it.
3. If a part of the patch does not apply, fix that part by hand. The parts are listed in the first lines of the patch.
4. Keep the first lines of the old patch, and change the base version in them.
5. Write the new patch with `git add -N . && git diff`, after the first lines.
6. Make sure that the migration file name sorts after each upstream migration. If an upstream migration sorts after it, rename the patch migration to a later date.
7. Build the package. The build runs the patch tests.

## Where Meetily stores data

Meetily uses the Tauri app data directory for the identifier `com.meetily.ai`.

| Data | Location |
|---|---|
| Settings, meetings, transcripts, summaries | `~/.local/share/com.meetily.ai/meeting_minutes.sqlite` |
| UI preferences and onboarding state | `~/.local/share/com.meetily.ai/*.json` (`preferences.json`, `recording_preferences.json`, `onboarding-status.json`, `analytics.json`) |
| Transcription models (Whisper, Parakeet) | `~/.local/share/com.meetily.ai/models/` |
| Logs | `~/.local/share/com.meetily.ai/logs/` |
| Recordings (default) | `~/Documents/meetily-recordings/` (change it in the recording settings) |

## Models download at run time

Meetily downloads its transcription and summary models when you select them in the UI. Only the two speaker identification models are in the Nix store (see "Speaker identification").

- Parakeet (ONNX) from `huggingface.co/istupakov/parakeet-tdt-0.6b-v{2,3}-onnx`.
- Whisper (GGML) models.
- Built-in summary models (GGUF) from Hugging Face: Qwen3.5 2B/4B and Gemma 3 1B/4B. The `llama-helper` sidecar runs them.

## Transcription and summary providers

Read this before you connect Meetily to GoModel.

**Upstream transcription is local only.** In the v0.5.0 community source, the recording path accepts only the `localWhisper` and `parakeet` providers (`frontend/src-tauri/src/audio/transcription/engine.rs`). The source contains no call to an `/audio/transcriptions` endpoint. The `deepgram`, `groq`, `openai`, and `elevenLabs` names are only API key columns in the `transcript_settings` table.

**This package adds a remote provider.** Patch `0001` adds the transcription provider `openaiCompatible`. It sends each speech chunk to `<base URL>/audio/transcriptions` on an OpenAI-compatible server, for example GoModel. The audio leaves the computer.

The request for each chunk:

- `POST <base URL>/audio/transcriptions`, as `multipart/form-data`.
- Field `file`: the chunk as a 16 kHz mono 16-bit PCM WAV file (`audio.wav`).
- Field `model`: the model from the settings.
- Field `response_format`: `json`.
- Field `language`: the language preference. The field is not sent if the preference is `auto`.
- Header `Authorization: Bearer <key>`, if a key is set.

The response must be JSON with a `text` field.

To use GoModel for transcription:

1. Open Settings, then the transcription model.
2. Select "OpenAI-compatible endpoint".
3. Enter the base URL with the API version, for example `https://gomodel.example/v1`.
4. Enter the model, for example `fwdesktop-audio/qwen3-asr-0.6b`.
5. If the server needs a key, enter the API key.
6. Click "Use this provider".

The settings are in the `transcript_settings` table of `meeting_minutes.sqlite`: the `model` column and the new columns `openaiCompatibleBaseUrl` and `openaiCompatibleApiKey`. The key is in the same table as the other transcription API keys. Do not put the key in a Nix file. The Nix store is readable by all users. The app log shows only the origin of the base URL and whether a key is set.

If a request fails, the recording continues and Meetily saves the audio. The app shows the error, and that chunk has no transcript. Retranscription and audio import can also use the remote model. If a request fails during retranscription, the job stops and the old transcript does not change.

**Summaries can use GoModel.** The summary provider `custom-openai` sends chat completions to an OpenAI-compatible endpoint. The community code does not check a license for it. Its configuration is a JSON value in the `settings.customOpenAIConfig` column of `meeting_minutes.sqlite`:

```json
{"endpoint": "...", "apiKey": "...", "model": "...", "maxTokens": null, "temperature": null, "topP": null}
```

Set the provider in the UI (Settings, summary model). No configuration file exists that Nix can write. A Nix module can only seed the SQLite database, and the UI can overwrite that value.

Other summary providers in the source: OpenAI, Anthropic, Groq, Ollama, OpenRouter, Gemini, and the built-in local models.

Analytics (PostHog) is off by default (`analyticsOptedIn = false`).

## Speaker identification

Patch `0002` adds a speaker identification pass. Upstream speaker diarization is in the paid Pro edition. This patch is our own code and copies nothing from Pro.

The pass has two engines:

| Engine | Where it runs | Default | Limit |
|---|---|---|---|
| GoModel (audio.cpp) | audio.cpp with Nemotron 3 Diarization on fwdesktop, through GoModel | Yes, if it has a URL: the speaker URL, or the base URL of the `openaiCompatible` provider | 100 MiB in one request: about 54 minutes as 16-bit WAV, about 109 minutes as 8-bit µ-law WAV |
| This computer (sherpa-onnx) | fw16 | Only without a URL for the remote engine | No length limit |

To identify the speakers of a meeting:

1. Open the meeting.
2. Click **Speakers** above the transcript.
3. Choose the engine.
4. Local engine only, optional: type the number of speakers. If you leave it empty, the clustering finds the number.
5. Click **Identify speakers**.
6. To give a speaker a name, type the name next to the label, then click **Save names**.

How it works:

- The pass decodes the saved recording of the meeting. The recording is the mix of the microphone and the system audio, so your own voice is one of the speakers.
- The remote engine sends the recording as a 16 kHz mono WAV to the speaker URL, with the speaker model. The audio leaves the computer.
- The details route of audio.cpp decodes only WAV. It refuses FLAC, MP3, and Opus, and the model needs 16 kHz. The remote engine sends 16-bit PCM if that fits in one request. If it does not fit, the engine sends 8-bit µ-law (G.711), which is half the size.
- The µ-law form has evidence only from synthetic speech: the 2-speaker fixture below. No real meeting recording was tested with it.
- The remote engine has three settings. See "Settings of the remote engine" below.
- audio.cpp finds the number of speakers itself, up to 8. It splits one turn into short segments at each pause. The pass joins consecutive segments of one speaker with a gap of at most 1 s.
- The local engine is sherpa-onnx (from nixpkgs, through its C API). It uses two models: pyannote segmentation 3.0 (MIT) and the 3D-Speaker CAM++ VoxCeleb model (3D-Speaker is Apache-2.0).
- Each transcript segment gets the speaker with the largest overlap. A segment with no turn within 1 s gets no label.
- The labels go into `transcripts.speaker`. The transcript, the copied text, and the summary input show them.
- All new names of one save change together. Thus you can swap two names, for example Alice and Bob. If two speakers get the same name, they become one speaker. If one name is not valid, no name changes.

Settings of the remote engine:

The settings are in Settings, transcription model, in the section "Speaker identification (remote engine)". The section shows for each transcription provider. Each field is optional. If you leave a field empty, the app uses its default.

| Field | Default if empty |
|---|---|
| Speaker URL | Derived from the base URL of the `openaiCompatible` transcription provider. The app removes a trailing `/v1`, because the passthrough route of GoModel is not under `/v1`. For example, `https://gomodel.example/v1` gives `https://gomodel.example/p/audiocpp/audio/transcriptions/details`. |
| Speaker model | `nemotron-3-diar` |
| Speaker API key | The API key of the `openaiCompatible` transcription provider, but only if the speaker URL has the same scheme, host, and port as its base URL. Otherwise the app sends no key. |

- Enter the full URL of the details route, for example `https://gomodel.example/p/audiocpp/audio/transcriptions/details`. The app uses this URL as you enter it. It does not add a path.
- A speaker URL that does not start with `http://` or `https://` is refused when you save.
- The key rule prevents that the app sends your GoModel key to another server. If the speaker server needs a key, enter it in the speaker key field.
- The settings are in the columns `diarizationDetailsUrl`, `diarizationModel`, and `diarizationApiKey` of the `transcript_settings` table. An empty field is stored as `NULL`.

Limits:

- GoModel accepts at most 100 MiB in one request, its hard maximum. That is about 54 minutes as 16-bit WAV and about 109 minutes as µ-law WAV. For a recording above 109 minutes, the remote engine sends nothing and tells you to use the local engine.
- If the remote engine fails, the dialog shows the reason: the speaker server not reachable, an HTTP error with its status, or a recording that is too long. The transcript and the old speaker names do not change.
- Local engine: the automatic speaker count can split one person into two speakers. On the test fixture, the default clustering threshold (0.5) gave a third speaker for some alignments of the audio: a shift of 10 ms, 250 ms, or 500 ms. With the count set to 2, all 12 tested shifts gave the 2 correct speakers. If the automatic count splits a person, type the number of speakers and run again, or give the two labels the same name.
- A new run replaces all speaker names of the meeting, also the names that you typed.
- Retranscription (**Enhance**) writes new transcript segments without speakers. Run **Speakers** again after it.
- The pass runs only when you click the button, not after each recording.

The models are fixed-output fetches from Hugging Face (`pkgs/meetily/diarization-models.nix`). The hashes are the LFS sha256 values from the Hugging Face API. The wrapper sets `MEETILY_DIARIZATION_SEGMENTATION_MODEL` and `MEETILY_DIARIZATION_EMBEDDING_MODEL` to the store paths.

The test `diarization_remote_two_speaker_fixture` runs in the package build. It starts a real `audiocpp_server` (`pkgs/audio-cpp`, the same build and model as on fwdesktop) and runs the remote engine against it with the fixture below. It runs the fixture twice: as 16-bit WAV with the usual limit, and as µ-law WAV with a smaller limit that 16-bit does not fit. Each run requires two distinct labels in the order A B A B and each turn boundary within 1 s of the truth. The test also requires an HTTP error for an unknown model. `diarization_remote_choose_form_at_the_limits` checks the choice of the form at each limit of 100 MiB. `diarization_remote_failure_keeps_the_transcript` checks that a failed run leaves the speaker names as they were. `diarization_remote_settings_url`, `diarization_remote_settings_model`, and `diarization_remote_settings_key` check the defaults of the three settings and the key rule. `diarization_remote_settings_saved_and_used` saves the settings in the database and runs the remote engine against a local fake server. It checks the path, the model field, and the `Authorization` header of the request.

The test `diarization_two_speaker_fixture` runs in the package build too. Its fixture (`pkgs/meetily/diarization-fixture.nix`) has two synthetic espeak-ng voices in four turns. The test sets the count to 2. It requires two distinct labels in the order A B A B, and each turn boundary within 1 s of the truth.

## Audio capture and runtime libraries

| Path | Library | On NixOS |
|---|---|---|
| Microphone | ALSA through `cpal` (`alsa-lib`) | `services.pipewire.alsa.enable = true` routes ALSA to PipeWire |
| System audio | PulseAudio client API (`libpulse`, through `libpulse-binding`) | `services.pipewire.pulse.enable = true` (pipewire-pulse) |
| Tray icon | `libayatana-appindicator` (loaded at run time) | The wrapper puts it on `LD_LIBRARY_PATH` |
| Window | WebKitGTK 4.1, GTK 3 | In the package closure |

The upstream `.deb` declares `libvulkan1`, `libpulse0`, and `libasound2`. This package uses the CPU build, so it does not need Vulkan.

## Status

- M1: Nix package and home-manager module for Meetily v0.5.0.
- M2: Enable Meetily on fw16 and connect it to GoModel.
- M3: Speaker diarization patch (patch `0002`), local engine.
- M5: Remote diarization engine through GoModel (patch `0002`).
- M4: OpenAI-compatible transcription provider patch (patch `0001`).
