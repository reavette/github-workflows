"""Merge a release pull request after its current head passes CI."""

import json
import os
import subprocess
from urllib.parse import urlencode


RELEASE_BRANCH = "release-please--branches--main"
RELEASE_FILES = {".release-please-manifest.json", "CHANGELOG.md", "version.txt"}
CI_JOBS = {"Workflow lint", "conventional-commits / Conventional Commit subjects"}


def eligible_release(get, repository, app_slug, event_sha):
    root = f"repos/{repository}"
    owner = repository.split("/", 1)[0]
    query = urlencode({"state": "open", "base": "main", "head": f"{owner}:{RELEASE_BRANCH}"})
    pull_requests = get(f"{root}/pulls?{query}")
    if len(pull_requests) != 1:
        return None, "Waiting for one open release PR."

    pr = pull_requests[0]
    head = pr["head"]
    sha = head["sha"]
    number = pr["number"]
    if (
        pr["draft"]
        or pr["user"]["login"] != f"{app_slug}[bot]"
        or pr["user"]["type"] != "Bot"
        or (head["repo"] or {}).get("full_name") != repository
        or head["ref"] != RELEASE_BRANCH
        or pr["base"]["repo"]["full_name"] != repository
        or pr["base"]["ref"] != "main"
        or "autorelease: pending" not in {label["name"] for label in pr["labels"]}
    ):
        return None, "Waiting for a ready release PR from the configured App."
    if event_sha and event_sha != sha:
        return None, "The triggering CI run was for a different release commit."

    files = get(f"{root}/pulls/{number}/files")
    if {file["filename"] for file in files} != RELEASE_FILES or any(
        file["status"] not in {"added", "modified"} for file in files
    ):
        return None, "The release PR changes unexpected files."

    query = urlencode({
        "branch": RELEASE_BRANCH,
        "head_sha": sha,
        "event": "pull_request",
        "per_page": 1,
    })
    runs = get(f"{root}/actions/workflows/ci.yml/runs?{query}")["workflow_runs"]
    if not runs:
        return None, "Waiting for CI on the current release commit."
    run = runs[0]
    if (
        run["head_sha"] != sha
        or (run["head_repository"] or {}).get("full_name") != repository
        or run["status"] != "completed"
        or run["conclusion"] != "success"
    ):
        return None, "Waiting for the current release CI run to pass."

    jobs = get(f"{root}/actions/runs/{run['id']}/jobs?filter=latest")["jobs"]
    if not CI_JOBS <= {job["name"] for job in jobs if job["conclusion"] == "success"}:
        return None, "Waiting for both release CI jobs to pass."

    base_endpoint = f"{root}/git/ref/heads/main"
    base = get(base_endpoint)["object"]["sha"]
    if get(f"{root}/compare/{base}...{sha}?per_page=1")["status"] != "ahead":
        return None, "Waiting for the release PR to catch up to main."
    if get(base_endpoint)["object"]["sha"] != base:
        return None, "Main advanced during validation."

    return (number, sha, pr["title"]), None


def api(endpoint, *options, token=None):
    env = dict(os.environ, GH_PROMPT_DISABLED="1")
    if token is not None:
        env["GH_TOKEN"] = token
    return json.loads(subprocess.check_output(["gh", "api", endpoint, *options], env=env))


def main():
    repository = os.environ["GITHUB_REPOSITORY"]
    token = os.environ["RELEASE_MERGE_TOKEN"]
    app_slug = os.environ["RELEASE_APP_SLUG"]
    if not token or not app_slug:
        raise RuntimeError("The release App token and slug are required.")

    release, reason = eligible_release(api, repository, app_slug, os.environ.get("RELEASE_EVENT_SHA"))
    if reason:
        print(reason)
        return
    number, sha, title = release
    if os.environ.get("RELEASE_DRY_RUN") == "true":
        print(f"Release PR #{number} at {sha} is eligible to merge.")
        return

    response = api(
        f"repos/{repository}/pulls/{number}/merge",
        "--method", "PUT", "-f", "merge_method=squash", "-f", f"sha={sha}",
        "-f", f"commit_title={title}", token=token,
    )
    if not response["merged"]:
        raise RuntimeError("GitHub did not merge the release PR.")
    print(f"Squash-merged release PR #{number} as {response['sha']}.")


if __name__ == "__main__":
    main()
