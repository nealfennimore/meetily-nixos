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

Meetily downloads its models when you select them in the UI. The package contains no models.

- Parakeet (ONNX) from `huggingface.co/istupakov/parakeet-tdt-0.6b-v{2,3}-onnx`.
- Whisper (GGML) models.
- Built-in summary models (GGUF) from Hugging Face: Qwen3.5 2B/4B and Gemma 3 1B/4B. The `llama-helper` sidecar runs them.

## Transcription and summary providers

Read this before you connect Meetily to GoModel.

**Transcription is local only.** In the v0.5.0 community source, the recording path accepts only the `localWhisper` and `parakeet` providers (`frontend/src-tauri/src/audio/transcription/engine.rs`). Any other provider gives the error "Provider '…' is not supported for local transcription". The source contains no call to an `/audio/transcriptions` endpoint. The `deepgram`, `groq`, `openai`, and `elevenLabs` names are only API key columns in the `transcript_settings` table. Thus Meetily cannot send audio to GoModel without a patch.

**Summaries can use GoModel.** The summary provider `custom-openai` sends chat completions to an OpenAI-compatible endpoint. The community code does not check a license for it. Its configuration is a JSON value in the `settings.customOpenAIConfig` column of `meeting_minutes.sqlite`:

```json
{"endpoint": "...", "apiKey": "...", "model": "...", "maxTokens": null, "temperature": null, "topP": null}
```

Set the provider in the UI (Settings, summary model). No configuration file exists that Nix can write. A Nix module can only seed the SQLite database, and the UI can overwrite that value.

Other summary providers in the source: OpenAI, Anthropic, Groq, Ollama, OpenRouter, Gemini, and the built-in local models.

Analytics (PostHog) is off by default (`analyticsOptedIn = false`).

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
- M3: Speaker diarization patch.
