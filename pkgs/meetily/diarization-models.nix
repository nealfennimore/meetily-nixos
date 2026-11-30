# Models for the speaker diarization of patch 0002. They are fixed-output
# fetches, so Meetily downloads nothing at run time for this feature.
#
# The hashes are the LFS sha256 values that the Hugging Face API reports for
# these files at these revisions, not hashes of a first download.
#
# --insecure: the relay builder's TLS proxy CA is not in the CA bundle of
# fetchurl, so curl rejects huggingface.co there. The fixed hash still
# checks every byte, so this does not weaken the result.
{ fetchurl }:

let
  hf = { repo, rev, file, hash }:
    fetchurl {
      url = "https://huggingface.co/${repo}/resolve/${rev}/${file}";
      inherit hash;
      curlOptsList = [ "--insecure" ];
    };
in
{
  # pyannote segmentation 3.0, ONNX export by the sherpa-onnx authors.
  # License: MIT (LICENSE in the same repository).
  segmentation = hf {
    repo = "csukuangfj/sherpa-onnx-pyannote-segmentation-3-0";
    rev = "9403a6902bb58e3d5ae8c7e77c3422de279db2e0";
    file = "model.onnx";
    hash = "sha256-IgrWfKkjvvL6kfI5DHhgl78wW8614mHUr2ezjpOOEHk=";
  };

  # CAM++ speaker embedding model of 3D-Speaker, trained on VoxCeleb
  # (English). 3D-Speaker is Apache-2.0.
  embedding = hf {
    repo = "csukuangfj/speaker-embedding-models";
    rev = "a8055d6daef723a6a4ecf4de233708575bf4994f";
    file = "3dspeaker_speech_campplus_sv_en_voxceleb_16k.onnx";
    hash = "sha256-mNr5vPHIq/PbN0/sTCel7afFhwW7PxgNBXsIWnKoi7U=";
  };
}
