#!/bin/zsh
# --install-only reuses the V1 build; --install-from APP selects an explicitly approved bundle.
# --cleanup-backups archives verified legacy copies only.
set -euo pipefail
repo_dir=${0:A:h:h}
cd "$repo_dir"
installed_app=/Applications/DocVault.app
rollback_dir="$HOME/Library/Application Support/DocVault Installer/Rollback"
rollback_zip="$rollback_dir/DocVault-previous.zip"
lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
install_tmp=$(/usr/bin/mktemp -d "${TMPDIR:-/private/tmp}/DocVault-install.XXXXXX")
previous_app="$install_tmp/previous/DocVault.app"
installation_started=0
installation_complete=0
cleanup() {
  local code=$?
  if (( installation_started && !installation_complete )) && [[ -d "$previous_app" ]]; then
    [[ ! -e "$installed_app" ]] || /bin/mv "$installed_app" "$install_tmp/failed.app"
    if ! /bin/mv "$previous_app" "$installed_app"; then
      print -u2 "Restore failed; original app retained at $previous_app"; return 1
    fi
  fi
  /bin/rm -rf "$install_tmp"
  return $code
}
trap cleanup EXIT
verify_app() {
  [[ -d "$1" && ! -L "$1" ]] || { print -u2 'Expected a real application bundle.'; return 1; }
  [[ $(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$1/Contents/Info.plist") == local.docvault.app ]]
  [[ $(/usr/libexec/PlistBuddy -c 'Print CFBundleExecutable' "$1/Contents/Info.plist") == DocVault ]]
  /usr/bin/codesign --verify --deep --strict "$1"
}
check_not_running() {
  local process_status
  set +e
  /usr/bin/pgrep -f '/DocVault[^/]*[.]app/Contents/MacOS/DocVault' >/dev/null
  process_status=$?
  set -e
  if [[ $process_status == 0 ]]; then print -u2 'Quit DocVault before installation or backup cleanup.'; return 1
  elif [[ $process_status != 1 ]]; then print -u2 'Could not check running apps; stopped.'; return 1; fi
}
archive_previous() {
  verify_app "$1"
  /bin/mkdir -p "$install_tmp/archive-source"
  /usr/bin/ditto "$1" "$install_tmp/archive-source/DocVault.app"
  /usr/bin/ditto -c -k --sequesterRsrc --keepParent "$install_tmp/archive-source/DocVault.app" "$install_tmp/previous.zip"
  /usr/bin/unzip -tq "$install_tmp/previous.zip" >/dev/null
  /usr/bin/ditto -x -k "$install_tmp/previous.zip" "$install_tmp/archive-check"
  verify_app "$install_tmp/archive-check/DocVault.app"
  /usr/bin/diff -qr "$1" "$install_tmp/archive-check/DocVault.app"
}
publish_archive() {
  /bin/mkdir -p "$rollback_dir"
  /bin/chmod 700 "$rollback_dir"
  /bin/mv -f "$install_tmp/previous.zip" "$rollback_zip"
}
if [[ ${1:-} == --cleanup-backups ]]; then
  check_not_running
  verify_app "$installed_app"
  legacy=(/Applications/DocVault-previous-*.app(N))
  # Trash listing may be restricted while known item paths remain accessible.
  # Use only registered, exact DocVault backup paths; never enumerate unrelated Trash data.
  "$lsregister" -dump > "$install_tmp/registrations.txt"
  /usr/bin/awk '
    /^[[:space:]]*path:/ { path=$0; sub(/^[[:space:]]*path:[[:space:]]*/,"",path); sub(/ \(0x[0-9a-fA-F]+\)$/, "",path) }
    /^[[:space:]]*identifier:[[:space:]]*local[.]docvault[.]app[[:space:]]*$/ { printf "%s%c",path,0 }
  ' "$install_tmp/registrations.txt" > "$install_tmp/registered-paths"
  while IFS= read -r -d '' app; do
    if [[ ( "${app:h}" == /Applications || "${app:h}" == "$HOME/.Trash" ) && "${app:t}" == DocVault-previous-*.app && -e "$app" ]]; then legacy+=("$app"); fi
  done < "$install_tmp/registered-paths"
  legacy=("${(@u)legacy}")
  latest=''
  for app in "${legacy[@]}"; do
    verify_app "$app"
    if [[ -z "$latest" || "${app:t}" > "${latest:t}" ]]; then latest="$app"; fi
  done
  if [[ -n "$latest" ]]; then
    if [[ -e "$rollback_zip" ]]; then
      print -u2 'A rollback ZIP already exists; retain it and review versions before replacing it during legacy cleanup.'; exit 1
    fi
    archive_previous "$latest"
    publish_archive
    for app in "${legacy[@]}"; do
      verify_app "$app" # Never remove an unverified or renamed non-DocVault bundle.
      "$lsregister" -u "$app" >/dev/null 2>&1 || true
      if ! /bin/rm -rf "$app" > "$install_tmp/removal-errors" 2>&1; then
        print -u2 "macOS denied removal of $app. Verified rollback ZIP retained at $rollback_zip. Remove only the named legacy DocVault apps using Finder; do not empty unrelated Trash."
        exit 1
      fi
    done
    print "Legacy application copies archived; one rollback retained: $rollback_zip"
  else print 'No legacy DocVault backups found in Applications or registered Trash paths.'; fi
  "$lsregister" -f "$installed_app"
  exit 0
fi
build_dir="$repo_dir/.local/V1Release"
if [[ ${1:-} == --install-from ]]; then
  [[ $# == 2 ]] || { print -u2 'Usage: release-install.sh --install-from /absolute/path/DocVault.app'; exit 1; }
  source_app=${2:A}
  [[ "$source_app" != "$installed_app" ]] || { print -u2 'Source must be a separate verified build.'; exit 1; }
else
  if [[ ${1:-} != --install-only ]]; then
    xcodebuild -project DocVault.xcodeproj -scheme DocVault -configuration Release -derivedDataPath "$build_dir" build
  fi
  source_app="$build_dir/Build/Products/Release/DocVault.app"
fi
verify_app "$source_app"
check_not_running
if [[ -d "$installed_app" ]] && /usr/bin/diff -qr "$source_app" "$installed_app" >/dev/null; then
  verify_app "$installed_app"
  "$lsregister" -u "$source_app" >/dev/null 2>&1 || true
  "$lsregister" -f "$installed_app"
  print 'Latest Release already installed; no replacement or rollback rotation needed.'
  exit 0
fi
/usr/bin/ditto "$source_app" "$install_tmp/DocVault.app"
verify_app "$install_tmp/DocVault.app"
if [[ -e "$installed_app" ]]; then archive_previous "$installed_app"; fi
/bin/mkdir -p "$install_tmp/previous"
if [[ -e "$installed_app" ]]; then /bin/mv "$installed_app" "$previous_app"; fi
installation_started=1
/bin/mv "$install_tmp/DocVault.app" "$installed_app"
verify_app "$installed_app"
/usr/bin/diff -qr "$source_app" "$installed_app"
if [[ -e "$install_tmp/previous.zip" ]]; then publish_archive; fi
installation_complete=1
"$lsregister" -u "$source_app" >/dev/null 2>&1 || true
"$lsregister" -u "$previous_app" >/dev/null 2>&1 || true
"$lsregister" -f "$installed_app"
print "Installed $installed_app. Libraries and settings unchanged."
[[ ! -e "$rollback_zip" ]] || print "One verified rollback ZIP retained: $rollback_zip"
