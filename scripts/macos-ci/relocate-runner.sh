#!/bin/bash
# Move an installed macOS runner without changing its GitHub registration.
set -eu

export PATH="$PATH:/opt/homebrew/bin"

fail() {
  printf '%s\n' "$*" >&2
  exit 1
}

[[ $(uname -s) == Darwin && $(id -u) -ne 0 ]] ||
  fail "Run this script as the dedicated runner account on the Mac without sudo."
[[ $# == 2 ]] || fail "Usage: $0 OLD_DIRECTORY_NAME NEW_DIRECTORY_NAME"
for name in "$@"; do
  case "$name" in
    ''|.*|*[!a-zA-Z0-9._-]*) fail "Use directory names relative to the runner account's home." ;;
  esac
done

old_dir="$HOME/$1"
new_dir="$HOME/$2"
domain="gui/$(id -u)"
launchctl print "$domain" >/dev/null 2>&1 ||
  fail "Log in to the runner account's desktop session before relocating."

runner_dir=$old_dir
if [[ ! -e "$old_dir" && -d "$new_dir" ]]; then
  runner_dir=$new_dir
fi
[[ -O "$runner_dir" && -r "$runner_dir/.service" && -r "$runner_dir/.runner" ]] ||
  fail "Expected an installed GitHub runner at $runner_dir."
plist=$(cat "$runner_dir/.service")
case "$plist" in
  "$HOME/Library/LaunchAgents/actions.runner."*.plist) ;;
  *) fail "Unexpected runner LaunchAgent location in $runner_dir/.service." ;;
esac
[[ -f "$plist" && -O "$plist" ]] || fail "The existing runner LaunchAgent must be owned by this account."
service=$(plutil -extract Label raw -o - "$plist")
working_dir=$(plutil -extract WorkingDirectory raw -o - "$plist")
program=$(plutil -extract ProgramArguments.0 raw -o - "$plist")
[[ "$working_dir" == "$runner_dir" && "$program" == "$runner_dir/runsvc.sh" ]] ||
  fail "The registered service does not match $runner_dir. Check $plist before relocating."
if [[ "$runner_dir" == "$new_dir" ]]; then
  printf 'Already installed at %s.\n' "$new_dir"
  exit 0
fi
[[ ! -e "$new_dir" && ! -L "$new_dir" ]] || fail "Destination already exists: $new_dir."
work_folder=$(jq -er '.workFolder' "$old_dir/.runner")
[[ "$work_folder" != /* ]] || fail "This runner uses a custom absolute workFolder. Update it separately."

# An active listener may accept another job while the shared Docker VM stops.
if pgrep -u "$(id -u)" -x Runner.Listener >/dev/null 2>&1 ||
   pgrep -u "$(id -u)" -x Runner.Worker >/dev/null 2>&1; then
  fail "Wait for jobs to finish and stop the runner services before moving the directory."
fi

config="${COLIMA_HOME:-$HOME/.colima}/default/colima.yaml"
temporary=$(mktemp -d "$HOME/.ci-relocate.XXXXXX")
moved=false
complete=false
cleanup() {
  if [[ "$moved" == true && "$complete" == false ]]; then
    printf 'Relocation interrupted. Restoring the original directory and configuration.\n' >&2
    mv "$new_dir" "$old_dir"
    cp -p "$temporary/service-original.plist" "$plist"
    if [[ -f "$temporary/colima-original.yaml" ]]; then
      cp -p "$temporary/colima-original.yaml" "$config"
    fi
  fi
  rm -f "$temporary/"{service,service-original}.plist "$temporary/"{colima,colima-original}.yaml
  rmdir "$temporary"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

cp -p "$plist" "$temporary/service-original.plist"
cp -p "$plist" "$temporary/service.plist"
plutil -replace WorkingDirectory -string "$new_dir" "$temporary/service.plist"
plutil -replace ProgramArguments.0 -string "$new_dir/runsvc.sh" "$temporary/service.plist"
plutil -lint "$temporary/service.plist"

if [[ -f "$config" ]]; then
  cp -p "$config" "$temporary/colima-original.yaml"
  cp -p "$config" "$temporary/colima.yaml"
  RUNNER_OLD_PATH="$old_dir" RUNNER_NEW_PATH="$new_dir" RUNNER_OLD_NAME="$1" RUNNER_NEW_NAME="$2" \
    /usr/bin/perl -0pi -e '
      for my $pair ([$ENV{RUNNER_OLD_PATH}, $ENV{RUNNER_NEW_PATH}],
                    ["~/$ENV{RUNNER_OLD_NAME}", "~/$ENV{RUNNER_NEW_NAME}"]) {
        my ($from, $to) = @$pair;
        s{\Q$from\E(?=/|\s|["\x27]|\z)}{$to}g;
      }' "$temporary/colima.yaml"
fi

if colima status >/dev/null 2>&1; then
  containers=$(docker --context colima ps --quiet) || fail "Could not verify that Colima is idle."
  [[ -z "$containers" ]] || fail "Stop the CI containers before relocating a runner."
  colima stop
fi
if launchctl print "$domain/$service" >/dev/null 2>&1; then
  launchctl bootout "$domain/$service"
fi

mv "$old_dir" "$new_dir"
moved=true
mv "$temporary/service.plist" "$plist"
if [[ -f "$temporary/colima.yaml" ]] && ! cmp -s "$temporary/colima.yaml" "$config"; then
  mv "$temporary/colima.yaml" "$config"
fi
complete=true
printf 'Moved the registered runner to %s.\n' "$new_dir"
