{
  lib,
  stdenv,
  rustPlatform,
  fetchFromGitHub,
  runCommand,
  fetchPnpmDeps,
  nodejs,
  bun,
  pnpm_10,
  pnpmConfigHook,
  cargo-tauri,
  cmake,
  jq,
  moreutils,
  pkg-config,
  wrapGAppsHook3,
  makeWrapper,
  alsa-lib,
  ffmpeg-headless,
  glib-networking,
  gtk3,
  libayatana-appindicator,
  libpulseaudio,
  librsvg,
  onnxruntime,
  openssl,
  source-sans,
  sqlite,
  webkitgtk_4_1,
  callPackage,
  sherpa-onnx,
}:

let
  pnpm = pnpm_10;
  # Speaker diarization (patch 0002): models and the test fixture.
  diarizationModels = callPackage ./diarization-models.nix { };
  diarizationFixture = callPackage ./diarization-fixture.nix { };
  # The remote engine (patch 0002, M5) is tested against a real
  # audiocpp_server with the same model as on fwdesktop.
  audioCpp = callPackage ../audio-cpp/package.nix { };
  triple = stdenv.hostPlatform.rust.rustcTarget;
in
rustPlatform.buildRustPackage (finalAttrs: {
  pname = "meetily";
  version = "0.5.0";

  # The relay builder cannot fetch git repositories from GitHub (fetchgit
  # hangs), but GitHub tarballs work. So fetch the three Cargo git
  # dependencies as tarballs and turn them into path dependencies.
  src =
    let
      upstream = fetchFromGitHub {
        owner = "Zackriya-Solutions";
        repo = "meetily";
        tag = "v${finalAttrs.version}";
        hash = "sha256-+KXjH/+xiyLNrHoB30nNp0UMrfeHNTH4mBRHPXMIohk=";
      };
      cidre = fetchFromGitHub {
        owner = "yury";
        repo = "cidre";
        rev = "a9587fa1d4ff6f0d5d082849ae7c62880fd739f7";
        hash = "sha256-6bXfAbR1E5u3+fZl5XzuRHHSZLpGR8mHJcX1fq14Dwk=";
      };
      silero-rs = fetchFromGitHub {
        owner = "emotechlab";
        repo = "silero-rs";
        rev = "26a646003cd8532ae2dde424ccdab1b6cdf5d7b0";
        hash = "sha256-1d9xXvvvgPOZ5FZsZYvvWVlfgCsDZmIKNxFZBuxc5Fo=";
      };
      ffmpeg-sidecar = fetchFromGitHub {
        owner = "nathanbabcock";
        repo = "ffmpeg-sidecar";
        rev = "b0f48a514235d1278d860f4a0af66aa9d6e1618d";
        hash = "sha256-/fYkQTCAogaDfJbspQEpkVTux/yJlpSnTnS/xmYNUmE=";
      };
    in
    runCommand "meetily-${finalAttrs.version}-source" { } ''
      cp -r ${upstream} $out
      chmod -R u+w $out
      mkdir $out/nix-vendor
      cp -r ${cidre} $out/nix-vendor/cidre
      cp -r ${silero-rs} $out/nix-vendor/silero-rs
      cp -r ${ffmpeg-sidecar} $out/nix-vendor/ffmpeg-sidecar
      chmod -R u+w $out/nix-vendor
      cd $out

      # Path packages have no source line in Cargo.lock.
      sed -i -E '/^source = "git\+https:\/\/github.com\/(yury\/cidre|emotechlab\/silero-rs|nathanbabcock\/ffmpeg-sidecar)[?#]/d' Cargo.lock
      if grep -q '^source = "git+' Cargo.lock; then
        echo "Cargo.lock still has a git source:" >&2
        grep '^source = "git+' Cargo.lock >&2
        exit 1
      fi
      if ! cmp -s ${./Cargo.lock} Cargo.lock; then
        echo "pkgs/meetily/Cargo.lock differs from the rewritten upstream Cargo.lock" >&2
        exit 1
      fi

      substituteInPlace Cargo.toml --replace-fail '    "llama-helper"
      ]' '    "llama-helper"
      ]
      exclude = [ "nix-vendor" ]'

      substituteInPlace frontend/src-tauri/Cargo.toml \
        --replace-fail 'silero_rs = { git = "https://github.com/emotechlab/silero-rs", rev = "26a6460", package = "silero" }' \
                       'silero_rs = { path = "../../nix-vendor/silero-rs", package = "silero" }' \
        --replace-fail 'ffmpeg-sidecar = { git = "https://github.com/nathanbabcock/ffmpeg-sidecar", branch = "main" }' \
                       'ffmpeg-sidecar = { path = "../../nix-vendor/ffmpeg-sidecar" }' \
        --replace-fail 'cidre = { git = "https://github.com/yury/cidre", rev = "a9587fa", features = ["av"] }' \
                       'cidre = { path = "../../nix-vendor/cidre/cidre", features = ["av"] }'
    '';

  # fetchCargoVendor fails on the relay builder (its TLS proxy CA is not
  # accepted by Python). importCargoLock uses fetchurl with the checksums in
  # Cargo.lock. This is the upstream lock with the three git sources removed;
  # the src derivation checks that the two files stay equal.
  cargoLock.lockFile = ./Cargo.lock;

  pnpmDeps = fetchPnpmDeps {
    inherit (finalAttrs) pname version src;
    inherit pnpm;
    sourceRoot = "${finalAttrs.src.name}/frontend";
    fetcherVersion = 5;
    hash = "sha256-/aurBfH4nQ6Kmq+OcgEqbhjvnYsKw7+xelnGYF2QsuY=";
  };
  pnpmRoot = "frontend";

  buildAndTestSubdir = "frontend/src-tauri";

  # Patches of this repository. Each patch says in its first lines what it
  # changes. To refresh a patch for a new upstream version, see the README.
  patches = [
    # A transcription provider 'openaiCompatible' that posts each speech chunk
    # to <base URL>/audio/transcriptions, for example on GoModel.
    ./patches/0001-openai-compatible-transcription.patch
    # Speaker diarization with the sherpa-onnx C API, after the recording.
    ./patches/0002-speaker-diarization.patch
  ];

  postPatch = ''
    # The updater needs a signing key and fetches GitHub releases. Nix
    # handles updates, so remove it from the bundle configuration.
    jq '
      .plugins.updater.endpoints = [ ] |
      .bundle.createUpdaterArtifacts = false |
      .bundle.targets = [ "deb" ]
    ' frontend/src-tauri/tauri.conf.json | sponge frontend/src-tauri/tauri.conf.json

    # next/font/google downloads the font during the build. The sandbox has
    # no network, so use the same font from nixpkgs through next/font/local.
    mkdir -p frontend/src/app/fonts
    for w in Regular Medium Semibold Bold; do
      cp ${source-sans}/share/fonts/truetype/SourceSans3-$w.ttf frontend/src/app/fonts/
    done
    substituteInPlace frontend/src/app/layout.tsx \
      --replace-fail "import { Source_Sans_3 } from 'next/font/google'" \
                     "import localFont from 'next/font/local'" \
      --replace-fail "Source_Sans_3({" "localFont({
      src: [
        { path: './fonts/SourceSans3-Regular.ttf', weight: '400', style: 'normal' },
        { path: './fonts/SourceSans3-Medium.ttf', weight: '500', style: 'normal' },
        { path: './fonts/SourceSans3-Semibold.ttf', weight: '600', style: 'normal' },
        { path: './fonts/SourceSans3-Bold.ttf', weight: '700', style: 'normal' },
      ]," \
      --replace-fail "  subsets: ['latin'],
" "" \
      --replace-fail "  weight: ['400', '500', '600', '700'],
" ""

    # Tauri resolves the resource directory to /usr/lib/meetily on Linux,
    # which does not exist on NixOS. Only 2 of the 6 summary templates are
    # compiled into the binary, so read MEETILY_TEMPLATES_DIR first. The
    # wrapper sets it to the templates in this package.
    substituteInPlace frontend/src-tauri/src/lib.rs \
      --replace-fail 'let templates_dir = resource_path.join("templates");' \
                     'let templates_dir = std::env::var_os("MEETILY_TEMPLATES_DIR").map(std::path::PathBuf::from).unwrap_or_else(|| resource_path.join("templates"));'
  '';

  nativeBuildInputs = [
    nodejs
    pnpm
    pnpmConfigHook
    cargo-tauri.hook
    cmake
    jq
    moreutils
    pkg-config
    rustPlatform.bindgenHook
    wrapGAppsHook3
    makeWrapper
  ];

  buildInputs = [
    alsa-lib
    glib-networking
    gtk3
    libayatana-appindicator
    libpulseaudio
    librsvg
    onnxruntime
    sherpa-onnx
    openssl
    sqlite
    webkitgtk_4_1
  ];

  # cmake is only for the -sys crates. Do not let its setup hook take over
  # the configure phase.
  dontUseCmakeConfigure = true;

  env = {
    NEXT_TELEMETRY_DISABLED = "1";
    # ort-sys downloads a prebuilt ONNX Runtime unless told to use this one.
    ORT_STRATEGY = "system";
    ORT_LIB_LOCATION = "${lib.getLib onnxruntime}/lib";
    ORT_PREFER_DYNAMIC_LINK = "1";
    # Patch 0002 links libsherpa-onnx-c-api from here.
    SHERPA_ONNX_LIB_DIR = "${lib.getLib sherpa-onnx}/lib";
    # Upstream CI sets this for the llama-helper build.
    CMAKE_DISABLE_FIND_PACKAGE_OpenSSL = "TRUE";
  };

  preBuild = ''
    # Tauri needs both external binaries (tauri.conf.json externalBin) before
    # it builds the app. Upstream CI builds llama-helper first, and build.rs
    # downloads ffmpeg if it is missing. Use the ffmpeg from nixpkgs instead.
    mkdir -p frontend/src-tauri/binaries
    install -m755 ${lib.getExe ffmpeg-headless} frontend/src-tauri/binaries/ffmpeg-${triple}

    cargo build -j "$NIX_BUILD_CORES" --offline --profile release \
      --target ${triple} -p llama-helper
    install -m755 target/${triple}/release/llama-helper \
      frontend/src-tauri/binaries/llama-helper-${triple}
  '';

  # Most upstream tests need audio devices and model files. Run only the
  # tests of the patches: their names contain "openai_compatible" or
  # "diarization". They use a local fake HTTP server on 127.0.0.1, an
  # in-memory SQLite database, the diarization models and fixture, and a
  # real audiocpp_server on 127.0.0.1 for the remote diarization engine.
  doCheck = true;
  nativeCheckInputs = [ bun ];
  cargoTestFlags = [ "--lib" ];
  checkFlags = [ "openai_compatible" "diarization" ];
  preCheck = ''
    export MEETILY_DIARIZATION_SEGMENTATION_MODEL=${diarizationModels.segmentation}
    export MEETILY_DIARIZATION_EMBEDDING_MODEL=${diarizationModels.embedding}
    export MEETILY_DIARIZATION_TEST_WAV=${diarizationFixture}/two-speakers.wav
    export MEETILY_DIARIZATION_TEST_TRUTH=${diarizationFixture}/truth.txt
    export MEETILY_DIARIZATION_TEST_AUDIOCPP=${lib.getExe audioCpp}
    export MEETILY_DIARIZATION_TEST_AUDIOCPP_MODEL=${audioCpp.models.nemotron-3-diar}
    export MEETILY_DIARIZATION_TEST_REQUIRED=1

    # The frontend part of patch 0002: the request of the speakers dialog.
    (cd "$NIX_BUILD_TOP/$sourceRoot/frontend" && HOME=$TMPDIR bun test ./tests/lib/speaker-renames.test.ts)
  '';

  # Keep the app and its two sidecars together outside bin/. Meetily looks
  # for ffmpeg and llama-helper next to its own executable, and bin/ffmpeg
  # would collide with a user's ffmpeg in a profile.
  postInstall = ''
    mkdir -p $out/libexec/meetily
    mv $out/bin/meetily $out/bin/ffmpeg $out/bin/llama-helper $out/libexec/meetily/
    rmdir $out/bin
  '';

  dontWrapGApps = true;
  postFixup = ''
    makeWrapper $out/libexec/meetily/meetily $out/bin/meetily \
      "''${gappsWrapperArgs[@]}" \
      --set MEETILY_LLAMA_HELPER $out/libexec/meetily/llama-helper \
      --set MEETILY_TEMPLATES_DIR $out/lib/meetily/templates \
      --set MEETILY_DIARIZATION_SEGMENTATION_MODEL ${diarizationModels.segmentation} \
      --set MEETILY_DIARIZATION_EMBEDDING_MODEL ${diarizationModels.embedding} \
      --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath [ libayatana-appindicator ]}
  '';

  meta = {
    description = "Privacy-first AI meeting assistant (community edition)";
    homepage = "https://github.com/Zackriya-Solutions/meetily";
    license = lib.licenses.mit;
    mainProgram = "meetily";
    platforms = [ "x86_64-linux" ];
  };
})
