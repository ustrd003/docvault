#!/bin/zsh
# Local Release smoke testing only; never select production through this launcher.
set -euo pipefail
repo_dir=${0:A:h:h}
bundle="$repo_dir/.local/V2ReleaseCandidate/Build/Build/Products/Release/DocVault.app"
[[ -x "$bundle/Contents/MacOS/DocVault" ]] || { print -u2 'Build the staged V2 Release candidate first.'; exit 1; }
if /usr/bin/pgrep -f '/DocVault[^/]*[.]app/Contents/MacOS/DocVault' >/dev/null; then
  print -u2 'Quit the current DocVault instance normally before launching the isolated Release candidate.'
  exit 1
fi
exec /usr/bin/env DOCVAULT_UI_TEST_LIBRARY=9EBF22C5-D1D2-4547-A67F-C625E1A51D51 "$bundle/Contents/MacOS/DocVault"
