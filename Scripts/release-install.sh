#!/bin/zsh
# Run from any directory. --install-only reuses an already validated Release build.
set -euo pipefail
repo_dir=${0:A:h:h}
cd "$repo_dir"
build_dir="$repo_dir/.local/V1Release"
if [[ ${1:-} != --install-only ]]; then
  xcodebuild -project DocVault.xcodeproj -scheme DocVault -configuration Release -derivedDataPath "$build_dir" build
fi
source_app="$build_dir/Build/Products/Release/DocVault.app"
[[ -d "$source_app" ]] || { print -u2 'Release application missing.'; exit 1; }
/usr/bin/codesign --verify --deep --strict "$source_app"
set +e
/usr/bin/pgrep -f '^/Applications/DocVault.app/Contents/MacOS/DocVault' >/dev/null
process_status=$?
set -e
if [[ $process_status == 0 ]]; then
  print -u2 'Quit the installed DocVault before updating.'; exit 1
elif [[ $process_status != 1 ]]; then
  print -u2 'Could not verify whether DocVault is running; installation stopped.'; exit 1
fi
stage_app="/Applications/.DocVault-install-$(uuidgen).app"
previous_app="/Applications/DocVault-previous-$(date +%Y%m%d-%H%M%S)-$(uuidgen).app"
/usr/bin/ditto "$source_app" "$stage_app"
/usr/bin/codesign --verify --deep --strict "$stage_app"
if [[ -e /Applications/DocVault.app ]]; then /bin/mv /Applications/DocVault.app "$previous_app"; fi
if ! /bin/mv "$stage_app" /Applications/DocVault.app; then
  [[ ! -e "$previous_app" ]] || /bin/mv "$previous_app" /Applications/DocVault.app
  exit 1
fi
print 'Installed /Applications/DocVault.app. Existing libraries and preferences were not removed.'
[[ ! -e "$previous_app" ]] || print "Previous app retained: $previous_app"
