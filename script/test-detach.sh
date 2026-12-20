#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source script/detach.sh

# No real disks or timers in this test.
path_under_test="/private/tmp/verification drive/volume"
attempts=0
delays=0
accept_after=0
hdiutil() {
  [[ "$#" == 2 && "$1" == detach && "$2" == "$path_under_test" ]] || exit 64
  attempts=$((attempts + 1))
  [[ $attempts -gt $accept_after ]]
}
sleep() {
  [[ "$*" == 1 ]] || exit 65
  delays=$((delays + 1))
}

if detach_verification_volume "/"; then exit 1; fi
[[ $attempts == 0 ]]
detach_verification_volume "$path_under_test"
[[ $attempts == 1 && $delays == 0 ]]
attempts=0
accept_after=2
detach_verification_volume "$path_under_test"
[[ $attempts == 3 && $delays == 2 ]]
attempts=0
delays=0
accept_after=5
if detach_verification_volume "$path_under_test" 2>/dev/null; then exit 1; fi
[[ $attempts == 5 && $delays == 4 ]]
echo "Installer detach tests passed."
