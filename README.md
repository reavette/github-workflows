# GitHub Workflows

Reusable GitHub Actions workflows and setup actions. Pin each caller to a published version, such as `v0.1.0`, or to its full commit SHA.

| Component | What it provides |
| --- | --- |
| `.github/workflows/release-please.yml` | Release PRs, tags, and GitHub releases using the caller’s Release Please config and manifest |
| `.github/workflows/automerge.yml` | Opt-in squash merge for eligible Release Please PRs |
| `.github/workflows/conventional-commits.yml` | Conventional Commit checks for the PR title and first commit |
| `actions/setup-go` | Go from `go.mod` with module caching |
| `actions/setup-python` | Python from `.python-version` |
| `actions/setup-task` | Task with a pinned default version |
| `actions/setup-actionlint` | Checksum-verified actionlint for Linux x64 |

## Release workflow

Add a caller under `.github/workflows/` and keep `release-please-config.json` and `.release-please-manifest.json` in the caller. Release Please reads both files from the caller’s default branch. An existing application can keep its release strategy, version history, and package-specific version files.

```yaml
name: Release

on:
  push:
    branches: [main]
  workflow_dispatch:

permissions: {}

jobs:
  release:
    permissions:
      contents: write
      issues: write
      pull-requests: write
    uses: reavette/github-workflows/.github/workflows/release-please.yml@v0.1.0
```

For this mode, enable **Allow GitHub Actions to create and approve pull requests** in the caller’s Actions settings. A release PR opened with `GITHUB_TOKEN` can require approval to run CI. A release published with this token will not trigger another workflow through a release or tag event. [GitHub token behavior](https://docs.github.com/en/actions/concepts/security/github_token)

For App authentication, give the App Contents, Issues, and Pull requests read/write permissions and install it on the caller. Replace the job above with the following. The token is scoped to the caller repository.

```yaml
jobs:
  release:
    permissions: {}
    uses: reavette/github-workflows/.github/workflows/release-please.yml@v0.1.0
    with:
      app-client-id: ${{ vars.RELEASE_APP_CLIENT_ID }}
    secrets:
      app-private-key: ${{ secrets.RELEASE_APP_PRIVATE_KEY }}
```

The reusable workflow serializes releases for the default branch. Remove any caller concurrency group that uses the same `release-please-<branch>` name.

## CI and linting

Keep application checks in the caller’s Taskfile or scripts. Use setup actions as steps so each caller can keep its own runners, database services, test suites, build steps, and artifacts.

```yaml
steps:
  - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
    with:
      persist-credentials: false
  - uses: reavette/github-workflows/actions/setup-go@v0.1.0
  - uses: reavette/github-workflows/actions/setup-task@v0.1.0
    with:
      version: '3.44.1'
  - run: task validate
```

Setup Task defaults to `3.54.0`. Set `version` when the caller requires a different version, as in the example above.

For a Python job that uses uv and Task, add these steps after checkout. Add `reavette/github-workflows/actions/setup-actionlint@v0.1.0` before any checks that run `actionlint`.

```yaml
steps:
  - uses: reavette/github-workflows/actions/setup-python@v0.1.0
  - uses: astral-sh/setup-uv@37802adc94f370d6bfd71619e3f0bf239e1f3b78 # v7.6.0
    with:
      version: '0.13.10'
      enable-cache: true
  - uses: reavette/github-workflows/actions/setup-task@v0.1.0
  - run: task install
  - run: task check
```

To add PR subject checks, grant `contents: read` and add this job. Include `edited` alongside `opened`, `reopened`, and `synchronize` in the `pull_request` activity types so a title correction reruns the check. Configure squash merges to use the PR title as the commit subject if the title is your release convention.

```yaml
jobs:
  conventional-commits:
    uses: reavette/github-workflows/.github/workflows/conventional-commits.yml@v0.1.0
```

### Choose a runner

Both reusable workflows default to `ubuntu-latest`. To select a different runner, pass a JSON array of labels as the `runner-labels` input. In this example, `self-hosted-runner` is a custom label assigned to a runner available to the private caller repository.

If both calls live in one file, a YAML anchor can reuse the list. Each reusable workflow also works as an independent call from a separate file.

```yaml
jobs:
  release:
    if: github.event_name == 'push'
    permissions:
      contents: write
      issues: write
      pull-requests: write
    uses: reavette/github-workflows/.github/workflows/release-please.yml@v0.1.0
    with:
      runner-labels: &runner_labels '["self-hosted","self-hosted-runner"]'

  conventional-commits:
    if: github.event_name == 'pull_request'
    permissions:
      contents: read
    uses: reavette/github-workflows/.github/workflows/conventional-commits.yml@v0.1.0
    with:
      runner-labels: *runner_labels
```

Only route trusted workloads to a persistent self-hosted runner. Public callers should use GitHub-hosted runners for PR checks. [GitHub runner security guidance](https://docs.github.com/en/actions/reference/security/secure-use#hardening-for-self-hosted-runners)

If this repository is private, enable cross-repository access in **Settings → Actions → General → Access**. Private callers under the same owner can then use its workflows. Public callers require a public shared repository. [Sharing private workflows](https://docs.github.com/en/actions/how-tos/reuse-automations/share-across-private-repositories) · [Reusable workflow access rules](https://docs.github.com/en/actions/reference/workflows-and-actions/reusing-workflow-configurations)

## Update action dependencies

Dependabot checks public action references in workflows and setup actions weekly. Its update PRs include the matching lockfile changes for locked workflows. Tool versions passed as inputs and checksummed shell downloads are maintained separately.

The workflow lockfile records the GitHub Actions commits that run in this repository's workflows. After changing an action reference or adding a workflow, regenerate and verify the lockfile from the repository root.

```sh
gh extension install github/gh-actions-lock --pin v0.5.1
gh actions-lock
gh actions-lock --verify
```

Review the locked commits alongside the workflow changes. When an application calls one of these reusable workflows, pin the workflow itself by its full commit SHA if you need an immutable reference. If the application uses an exported composite action directly, its own lockfile covers that call. [GitHub workflow dependency lockfiles](https://docs.github.com/en/actions/concepts/security/workflow-dependency-lockfiles)

## Versioning this repository

Merge a releasable Conventional Commit to `main`. Release Please opens or updates a release PR and maintains the manifest, changelog, and `version.txt`. Once that PR is squash-merged, Release Please publishes the versioned tag and GitHub release. The first planned release is `v0.1.0`.

Run `actionlint` from the repository root to check the workflows locally.

### Automatic release PR merges

**Automerge** uses the release GitHub App, such as Rocky Automation, to squash-merge an eligible Release Please PR. The caller specifies the exact release files and the CI checks that must pass on the PR's current commit.

Install the release App on this repository and set `RELEASE_APP_CLIENT_ID` and `RELEASE_APP_PRIVATE_KEY`. Run **Release** on `main` and wait for its release PR to pass CI. Run **Automerge** on `main` with `dry_run` enabled. Once the run reports the PR is eligible, set `RELEASE_AUTOMERGE=true` to enable live merges. Clear the variable to pause them.

Other repositories can call `.github/workflows/automerge.yml` from a workflow that listens for their required CI workflows to complete on the Release Please branch. Grant the caller Actions, Contents, and Pull requests read access. Pass the App client ID and the named `app-private-key` secret. The App token used for merging needs Contents write access.

Pass `release-files` as a JSON array. Pass `required-checks` as a JSON object keyed by workflow filename. Each workflow maps required job names to arrays of required step names. Use an empty array when the job's success is sufficient. For example, `{"ci.yml":{"test":[],"swift":["Test full iOS simulator suite"]}}` requires both jobs and that specific Swift step. Use the optional `runner-labels` input to select a runner with Bash, `gh`, and `jq`.
