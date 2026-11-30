# Start Meetily under a virtual X server and check that it reaches its main
# loop: the process must still run after the start timeout, and it must not
# print a panic.
{
  runCommand,
  meetily,
  xvfb-run,
  dbus,
  coreutils,
  gnugrep,
}:

runCommand "meetily-starts"
  {
    nativeBuildInputs = [ xvfb-run dbus coreutils gnugrep ];
  }
  ''
    export HOME=$TMPDIR/home
    export XDG_RUNTIME_DIR=$TMPDIR/run
    mkdir -p "$HOME" "$XDG_RUNTIME_DIR"
    chmod 700 "$XDG_RUNTIME_DIR"
    # The sandbox has no GPU. WebKitGTK must use software rendering.
    export WEBKIT_DISABLE_COMPOSITING_MODE=1
    export WEBKIT_DISABLE_DMABUF_RENDERER=1
    export LIBGL_ALWAYS_SOFTWARE=1

    rc=0
    timeout 40 xvfb-run -a -s "-screen 0 1280x800x24" \
      dbus-run-session --config-file=${dbus}/share/dbus-1/session.conf \
      ${meetily}/bin/meetily > log.txt 2>&1 || rc=$?
    echo "meetily exit code: $rc (124 means that it ran until the timeout)"
    tail -n 60 log.txt

    if [ "$rc" -ne 124 ]; then
      echo "FAIL: meetily stopped before the timeout"
      exit 1
    fi
    if grep -q -E "panicked at|Segmentation fault" log.txt; then
      echo "FAIL: meetily printed a panic"
      exit 1
    fi
    mkdir -p $out
    cp log.txt $out/
  ''
