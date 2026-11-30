{
  lib,
  stdenv,
  rustPlatform,
  fetchFromGitHub,
  fetchPnpmDeps,
  nodejs,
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
  webkitgtk_4_1,
}:

let
  pnpm = pnpm_10;
  triple = stdenv.hostPlatform.rust.rustcTarget;
in
rustPlatform.buildRustPackage (finalAttrs: {
  pname = "meetily";
  version = "0.5.0";

  src = fetchFromGitHub {
    owner = "Zackriya-Solutions";
    repo = "meetily";
    tag = "v${finalAttrs.version}";
    hash = "sha256-+KXjH/+xiyLNrHoB30nNp0UMrfeHNTH4mBRHPXMIohk=";
  };

  cargoHash = lib.fakeHash;

  pnpmDeps = fetchPnpmDeps {
    inherit (finalAttrs) pname version src;
    inherit pnpm;
    sourceRoot = "${finalAttrs.src.name}/frontend";
    fetcherVersion = 5;
    hash = "sha256-/aurBfH4nQ6Kmq+OcgEqbhjvnYsKw7+xelnGYF2QsuY=";
  };
  pnpmRoot = "frontend";

  buildAndTestSubdir = "frontend/src-tauri";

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
    openssl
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

  # The tests need audio devices and model files.
  doCheck = false;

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
