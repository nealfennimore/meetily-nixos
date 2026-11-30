# Test fixture for the diarization test of patch 0002: four turns of two
# synthetic voices (espeak-ng, male and female), A B A B, with 0.7 s of
# silence between turns. truth.txt has "<turn> <start s> <end s>" per turn.
{ runCommand, espeak-ng, sox, bc }:

runCommand "meetily-diarization-fixture" {
  nativeBuildInputs = [ espeak-ng sox bc ];
} ''
  mkdir $out
  cd $out
  say() {
    espeak-ng -v "$1" -s 150 -w raw.wav "$2"
    sox raw.wav -r 16000 -c 1 -b 16 "$3"
    rm raw.wav
  }
  say en-us "Good morning everyone. Thank you for joining the planning meeting today. We need to review the budget for the next quarter and decide on the hiring plan." a1.wav
  say en-us+f3 "Thanks. I looked at the numbers yesterday. The marketing costs are higher than we expected, so I think we should delay two of the new positions until spring." b1.wav
  say en-us "That makes sense to me. Can you send the updated spreadsheet to the whole team before Friday, so that everyone can read it before the next call?" a2.wav
  say en-us+f3 "Yes, I will send it tomorrow morning. I will also add a short summary of the risks and a list of the open questions from the finance group." b2.wav
  sox -n -r 16000 -c 1 -b 16 gap.wav trim 0 0.7
  sox a1.wav gap.wav b1.wav gap.wav a2.wav gap.wav b2.wav two-speakers.wav
  t=0
  for f in a1 b1 a2 b2; do
    d=$(soxi -D $f.wav)
    echo "$f $t $(echo "$t + $d" | bc -l)" >> truth.txt
    t=$(echo "$t + $d + 0.7" | bc -l)
  done
  rm a1.wav b1.wav a2.wav b2.wav gap.wav
''
