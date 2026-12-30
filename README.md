# GitHub Workflows

Shared GitHub Actions workflows and setup actions.

## Reusable workflows

| Workflow | Purpose |
| --- | --- |
| [Autorelease](.github/workflows/autorelease.yml) | Runs Release Please or Automerge based on the caller's event |
| [Release Please](.github/workflows/release-please.yml) | Creates release PRs, tags, and GitHub releases using the caller’s Release Please config and manifest |
| [Conventional Commits](.github/workflows/conventional-commits.yml) | Checks the PR title and first commit subject |
| [Automerge](.github/workflows/automerge.yml) | Opt-in squash merge for release PRs that pass the caller’s required checks |

## Setup actions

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
