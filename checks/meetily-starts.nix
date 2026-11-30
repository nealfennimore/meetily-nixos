# Start Meetily under a virtual X server and check that it reaches its main
# loop:
# - The process must still run at the end of the timeout.
# - It must not print a panic.
# - The Tauri setup hook must have run. The setup hook creates the database
#   (meeting_minutes.sqlite) and writes the startup log in the app data
#   directory, so both files must exist.
{
  runCommand,
  meetily,
  xvfb-run,
  dbus,
  coreutils,
  gnugrep,
  findutils,
}:

runCommand "meetily-starts"
  {
    nativeBuildInputs = [ xvfb-run dbus coreutils gnugrep findutils ];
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
      ${meetily}/bin/meetily > stdout.txt 2>&1 || rc=$?
    echo "meetily exit code: $rc (124 means that it ran until the timeout)"
    tail -n 30 stdout.txt

    datadir=$HOME/.local/share/com.meetily.ai
    echo "Files in $datadir:"
    find "$datadir" -maxdepth 2 | sort

    mkdir -p $out
    cp stdout.txt $out/
    find "$datadir" -name '*.log*' -type f -exec cp {} $out/ \;

    if [ "$rc" -ne 124 ]; then
      echo "FAIL: meetily stopped before the timeout"
      exit 1
    fi
    if grep -q -E "panicked at|Segmentation fault" stdout.txt $out/*.log* 2>/dev/null; then
      echo "FAIL: meetily printed a panic"
      exit 1
    fi
    if [ ! -f "$datadir/meeting_minutes.sqlite" ]; then
      echo "FAIL: the setup hook did not create meeting_minutes.sqlite"
      exit 1
    fi
    if ! ls $out/*.log* > /dev/null 2>&1; then
      echo "FAIL: no Meetily log file in $datadir"
      exit 1
    fi
    echo "Template directory lines from the app log:"
    grep -h -i "templates directory" $out/*.log* || true
    tdir=$(grep -h -o 'Setting bundled templates directory to: "[^"]*"' $out/*.log* | head -n 1 | sed 's/.*: "\(.*\)"/\1/')
    if [ -z "$tdir" ] || [ ! -d "$tdir" ]; then
      echo "FAIL: the bundled templates directory '$tdir' does not exist"
      exit 1
    fi
    n=$(find "$tdir" -maxdepth 1 -name '*.json' | wc -l)
    if [ "$n" -ne 6 ]; then
      echo "FAIL: expected 6 templates in $tdir, found $n"
      exit 1
    fi
    echo "OK: $n templates in $tdir"
  ''
