# GitHub Workflows

Shared GitHub Actions workflows and setup actions. Pin callers to a [published version](https://github.com/reavette/github-workflows/releases) or a full commit SHA.

## Reusable workflows

Call these at the job level using `reavette/github-workflows/.github/workflows/<file>@<version>`.

| Workflow | Purpose |
| --- | --- |
| [Autorelease](.github/workflows/autorelease.yml) | Runs Release Please or Automerge based on the caller's event |
| [Release Please](.github/workflows/release-please.yml) | Creates release PRs, tags, and GitHub releases using the caller’s Release Please config and manifest |
| [Conventional Commits](.github/workflows/conventional-commits.yml) | Checks the PR title and first commit subject |
| [Automerge](.github/workflows/automerge.yml) | Opt-in squash merge for release PRs that pass the caller’s required checks |

Workflows default to `ubuntu-latest`. Pass `runner-labels` as a JSON array, such as `'["self-hosted","self-hosted-runner"]'`, to use a runner available to the caller.

Define Autorelease triggers in the caller. Grant the calling job permissions for its authentication mode.

- **GitHub App**. Pass `app-client-id` and `app-private-key`, and grant `actions: read`, `contents: read`, and `pull-requests: read`. Release Please and Automerge use scoped App tokens for writes.
- **Repository token**. Leave `app-client-id` empty and grant `actions: read`, `contents: write`, `issues: write`, and `pull-requests: write`. The Release Please fallback inherits these permissions.

See the repository caller below for merge checks and manual dry runs.

## Setup actions

Use these as job steps with `reavette/github-workflows/actions/<action>@<version>`.

| Action | Purpose |
| --- | --- |
| [setup-go](actions/setup-go/action.yml) | Sets up Go from `go.mod` with module caching |
| [setup-python](actions/setup-python/action.yml) | Sets up Python from `.python-version` |
| [setup-task](actions/setup-task/action.yml) | Installs a pinned Task version with an optional override |
| [setup-actionlint](actions/setup-actionlint/action.yml) | Installs checksum-verified actionlint on Linux x64 |
| [setup-atlas](actions/setup-atlas/action.yml) | Installs checksum-verified Atlas on macOS and Linux (x64 and ARM64) |

Run `gh actions-lock` in each calling repository and commit `.github/workflows/actions.lock` to pin the setup actions and their nested dependencies.

## Repository workflows

A leading `_` marks workflows for this repository. These files also show how to call the shared workflows.

- [`_ci.yml`](.github/workflows/_ci.yml) checks workflow syntax, locked dependencies, and PR subjects.
- [`_autorelease.yml`](.github/workflows/_autorelease.yml) updates releases on pushes to main and checks release PRs for automerge when CI completes.

Run `actionlint` to check workflow changes. Regenerate the lockfile with `gh actions-lock` and check it with `gh actions-lock --verify`. Dependabot updates public action references weekly.

## macOS self-hosted runner startup

Run these tools from the dedicated runner account's graphical login session.
Register each runner and install its GitHub service with `./svc.sh install` first.
Use one directory per runner, for example
`~/actions-runner-project-a` and `~/actions-runner-project-b`.

```sh
./scripts/macos-ci/install-startup.sh "$HOME/actions-runner-project-a" "$HOME/actions-runner-project-b"
```

The installer loads a per-user LaunchAgent immediately and at future logins.
It uses the existing default Colima profile, waits for the Docker context, and
checks the selected GitHub services every minute. Check
`~/Library/Logs/github-actions-ci/stderr.log` if a runner stays offline. After a
reboot, log in to the runner account to make the graphical session available to
Xcode simulators and launchd.

To normalize an older path, wait for all runner jobs to finish, unload the
startup helper if installed, and stop the registered services. Then relocate
the existing directory and rerun the installer with the new paths:

```sh
launchctl bootout "gui/$(id -u)/io.github.reavette.ci-startup"
./scripts/macos-ci/relocate-runner.sh project-a-actions-runner actions-runner-project-a
./scripts/macos-ci/install-startup.sh "$HOME/actions-runner-project-a" "$HOME/actions-runner-project-b"
```

The relocation script preserves the registration, updates the runner's
LaunchAgent and any old mount path in the default Colima profile, and stops
the idle VM so it can reopen with the new mount. Use the installed runner
service's `./svc.sh stop` and `./svc.sh start` for a manual stop or start.
