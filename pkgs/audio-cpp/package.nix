# audio.cpp, CPU build, with only the speaker diarization model family
# nemotron_3_diar. It serves speaker turns to GoModel (provider audiocpp)
# from fwdesktop (nixos-deploy, ai/services/audiocpp.nix). Here it runs only
# in the test of the remote diarization engine (pkgs/meetily/package.nix).
#
# Copied from the spike S1 of nixos-transcription (branch
# s1-audiocpp-spike, commit 41347b6). Differences from the upstream
# .devops/nix/package.nix:
# - Source is the GitHub archive tarball. The builder cannot fetch git from
#   GitHub. The server frontends submodule is not used by the CMake build.
# - No Python scripts environment (torch). The service uses prebuilt GGUF
#   weights and does not convert models.
# - Only the listed families are built (AUDIOCPP_MODEL_SET=custom).
# - ENGINE_ENABLE_NATIVE_CPU is OFF, so that the binary runs on other CPUs.
# - No GPU backend. The GPUs of the fwdesktops run the LLMs.
#
# Keep rev and the model the same as overlays/audio-cpp of nixos-deploy.
{
  lib,
  stdenv,
  fetchurl,
  cmake,
  ninja,
  pkg-config,
  openssl,
  models ? [ "nemotron_3_diar" ],
}:

let
  rev = "faa792dce568192c8aed386ba7c67916a0fcc315";
in
stdenv.mkDerivation {
  pname = "audio-cpp";
  version = "0-unstable-2026-11-30";

  src = fetchurl {
    url = "https://github.com/0xShug0/audio.cpp/archive/${rev}.tar.gz";
    hash = "sha256-jM9CIBpoQqX78SsPJiT8G/m1k1xK7nn/zFcV53z0Rgo=";
  };

  nativeBuildInputs = [
    cmake
    ninja
    pkg-config
  ];
  buildInputs = [ openssl ];

  cmakeFlags = [
    "-DCMAKE_BUILD_TYPE=Release"
    "-DENGINE_ENABLE_NATIVE_CPU=OFF"
    "-DENGINE_ENABLE_LLAMAFILE=ON"
    # As in the spike build. audiocpp_server links the model installer.
    "-DAUDIOCPP_BUILD_NATIVE_MODEL_MANAGER=ON"
    "-DAUDIOCPP_USE_SYSTEM_OPENSSL=ON"
    "-DAUDIOCPP_MODEL_SET=custom"
    "-DAUDIOCPP_MODELS=${lib.concatStringsSep "," models}"
  ];

  installPhase = ''
    runHook preInstall
    mkdir -p $out/bin
    cp bin/audiocpp_server bin/audiocpp_cli $out/bin/
    # The build runs in source/build. $src is the tarball, not a directory.
    cp -R ../model_specs $out/model_specs
    runHook postInstall
  '';

  passthru.models = {
    # NVIDIA Nemotron 3 Diarization, Q8_0 GGUF packaged by audio.cpp, 107 MB.
    # License: OpenMDW-1.1 (https://openmdw.ai/license/1-1/), permissive.
    #
    # Not the fetchurl of nixpkgs: FortiGate policy 100 decrypts the HTTPS of
    # the builder and re-signs it with Fortinet_CA_SSL. The fetchurl builder
    # of nixpkgs trusts only the cacert of nixpkgs and fails with curl error
    # 60. <nix/fetchurl.nix> runs in the nix daemon, which trusts the system
    # bundle with the FortiGate CA (builder/configuration.nix).
    nemotron-3-diar = import <nix/fetchurl.nix> {
      name = "nemotron-3-diarization-q8_0.gguf";
      url = "https://huggingface.co/audio-cpp/Nemotron-3-Diarization-GGUF/resolve/63058e591d0a8aaa5851527637485a7caf5e9343/nemotron-3-diarization-q8_0.gguf";
      sha256 = "9a737455bd10123bcf1e036d9a0b07b6e8c42e7d0dd1a5ee4141dc386db46d0b";
    };
  };

  meta = {
    description = "C++ audio inference framework (CPU, speaker diarization only)";
    homepage = "https://github.com/0xShug0/audio.cpp";
    license = lib.licenses.asl20;
    platforms = lib.platforms.linux;
    mainProgram = "audiocpp_server";
  };
}
