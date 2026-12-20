#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/dist/TintChord.app"
# Restrict relaunch to this checkout. Never stop an installed copy.
if pgrep -x TintChord >/dev/null; then
    /usr/bin/swift - "$app" <<'SWIFT'
import AppKit
let own = URL(fileURLWithPath: CommandLine.arguments[1]).resolvingSymlinksInPath()
for running in NSRunningApplication.runningApplications(withBundleIdentifier: "com.remnantsecurity.TintChord") {
    guard running.bundleURL?.resolvingSymlinksInPath().path == own.path else {
        print("Quit your installed copy of TintChord before running this build.")
        exit(2)
    }
    guard running.terminate() else { exit(3) }
    for _ in 0..<60 where !running.isTerminated { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1)) }
    guard running.isTerminated else { exit(4) }
}
SWIFT
fi
./script/bundle.sh
case "${1:-run}" in
  run) open -n "$app" ;;
  --sample) open -n "$app" --args --sample ;;
  --verify) open -n "$app"; sleep 2; pgrep -fx "$app/Contents/MacOS/TintChord" >/dev/null ;;
  --debug) lldb -- "$app/Contents/MacOS/TintChord" ;;
  --logs) open -n "$app"; /usr/bin/log stream --info --style compact --predicate 'process == "TintChord"' ;;
  --telemetry) open -n "$app"; /usr/bin/log stream --info --style compact --predicate 'subsystem == "com.remnantsecurity.TintChord"' ;;
  *) echo "usage: $0 [--sample|--verify|--debug|--logs|--telemetry]" >&2; exit 2 ;;
esac
