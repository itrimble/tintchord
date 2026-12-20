#!/bin/bash
# The signature check can leave the verification image briefly busy. Never
# force-detach or touch other volumes. Report a persistent failure to the caller.
detach_verification_volume() {
  local path="$1" attempt
  [[ "$path" == /*/volume ]] || return 1
  for attempt in 1 2 3 4 5; do
    if hdiutil detach "$path"; then return 0; fi
    if [[ "$attempt" -lt 5 ]]; then sleep 1; fi
  done
  echo "Still busy. Eject the verification disk at $path before removing the workspace." >&2
  return 1
}
