#!/bin/bash
# Install a login agent for the GitHub runner services registered to the CI account.
set -eu

export PATH="$PATH:/opt/homebrew/bin"

fail() {
  printf '%s\n' "$*" >&2
  exit 1
}

[[ $(uname -s) == Darwin && $(id -u) -ne 0 ]] ||
  fail "Run this script as the dedicated runner account on the Mac without sudo."

domain="gui/$(id -u)"
label=io.github.reavette.ci-startup
agents="$HOME/Library/LaunchAgents"
support="$HOME/Library/Application Support/github-actions-ci"
log_dir="$HOME/Library/Logs/github-actions-ci"

runner_label() {
  local runner_dir=$1 plist service_label
  [[ -x "$runner_dir/svc.sh" && -r "$runner_dir/.service" ]] || {
    printf 'Install the GitHub runner service in %s first.\n' "$runner_dir" >&2
    return 1
  }

  plist=$(cat "$runner_dir/.service")
  service_label=$(plutil -extract Label raw -o - "$plist") || return 1
  case "$service_label" in
    actions.runner.*) ;;
    *)
      printf 'Unexpected runner service label in %s.\n' "$plist" >&2
      return 1
      ;;
  esac
  [[ "$plist" == "$agents/$service_label.plist" ]] || {
    printf 'Expected a runner LaunchAgent in %s.\n' "$agents" >&2
    return 1
  }
  printf '%s\n' "$service_label"
}

start_runner() {
  local runner_dir=$1 service target current
  service=$(runner_label "$runner_dir") || return 1
  target="$domain/$service"

  if current=$(launchctl print "$target" 2>/dev/null); then
    if printf '%s\n' "$current" | grep -qE '^[[:space:]]*state = running$'; then
      return 0
    fi
    launchctl kickstart "$target"
  else
    (cd "$runner_dir" && ./svc.sh start)
  fi
}

docker_ready() {
  docker --context colima info --format '{{.ServerVersion}}' >/dev/null 2>&1
}

start_runners() {
  local runner_dir attempt failed=0

  if ! docker_ready; then
    if ! colima status >/dev/null 2>&1; then
      colima start
    fi
    for attempt in {1..15}; do
      docker_ready && break
      sleep 2
    done
    docker_ready || fail "Docker is not ready on the colima context. launchd will retry."
  fi

  for runner_dir in "$@"; do
    if ! start_runner "$runner_dir"; then
      printf 'Could not start %s. launchd will retry.\n' "$runner_dir" >&2
      failed=1
    fi
  done
  return "$failed"
}

if [[ ${1:-} == --start ]]; then
  shift
  start_runners "$@"
  exit
fi

[[ $# -gt 0 ]] || fail "Usage: $0 RUNNER_DIRECTORY [RUNNER_DIRECTORY ...]"
launchctl print "$domain" >/dev/null 2>&1 || fail "Log in to the runner account’s desktop session before installing."
runner_dirs=()
for runner_dir in "$@"; do
  runner_dir=$(cd -- "$runner_dir" && pwd -P) || fail "Could not open runner directory."
  runner_label "$runner_dir" >/dev/null || exit 1
  runner_dirs+=("$runner_dir")
done

mkdir -p "$agents" "$support" "$log_dir"
temporary=$(mktemp -d "$support/install.XXXXXX")
trap 'rm -f "$temporary/start-runners" "$temporary/agent.plist"; rmdir "$temporary"' EXIT

helper="$support/start-runners"
plist="$agents/$label.plist"
install -m 700 "$0" "$temporary/start-runners"
plutil -create xml1 "$temporary/agent.plist"
plutil -insert Label -string "$label" "$temporary/agent.plist"
plutil -insert ProgramArguments -array "$temporary/agent.plist"
for argument in /bin/bash "$helper" --start "${runner_dirs[@]}"; do
  plutil -insert ProgramArguments -string "$argument" -append "$temporary/agent.plist"
done
plutil -insert RunAtLoad -bool true "$temporary/agent.plist"
plutil -insert StartInterval -integer 60 "$temporary/agent.plist"
# Colima may leave its VM monitor running after the startup helper exits.
plutil -insert AbandonProcessGroup -bool true "$temporary/agent.plist"
plutil -insert StandardOutPath -string "$log_dir/stdout.log" "$temporary/agent.plist"
plutil -insert StandardErrorPath -string "$log_dir/stderr.log" "$temporary/agent.plist"
plutil -lint "$temporary/agent.plist"

if launchctl print "$domain/$label" >/dev/null 2>&1; then
  launchctl bootout "$domain/$label"
fi
mv "$temporary/start-runners" "$helper"
mv "$temporary/agent.plist" "$plist"
launchctl enable "$domain/$label"
launchctl bootstrap "$domain" "$plist"
printf 'Installed %s. Startup logs are in %s.\n' "$label" "$log_dir"
