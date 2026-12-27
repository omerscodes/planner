#!/usr/bin/env python3
"""Resolve a prior, completed CI producer, never an arbitrary APK."""
import json
import os
import re
import subprocess
import sys


def api(route):
    return json.loads(subprocess.check_output(["gh", "api", "repos/" + os.environ["GITHUB_REPOSITORY"] + "/" + route]))


def eligible(run, jobs, artifacts, current, ancestor, exact=False):
    sha = run.get("head_sha", "")
    # PR runs check out a synthetic merge commit, unlike their head_sha field.
    return (run.get("status") == "completed" and
            run.get("path") == ".github/workflows/ci.yml" and
            run.get("event") in ("push", "workflow_dispatch") and
            isinstance(sha, str) and re.fullmatch(r"[0-9a-f]{40}", sha) and
            (sha == current if exact else sha != current and ancestor(sha, current)) and
            any(j.get("name") == "flutter" and j.get("conclusion") == "success" for j in jobs) and
            any(a.get("name") == "planner-debug-apk" and a.get("expired") is False for a in artifacts))


def ancestor(old, new):
    return subprocess.call(["git", "merge-base", "--is-ancestor", old, new],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL) == 0


def resolve(requested="", exact=False):
    head = os.environ["GITHUB_SHA"]
    if subprocess.check_output(["git", "rev-parse", "HEAD"]).decode().strip() != head:
        raise ValueError("CI checkout does not match source SHA")
    if requested:
        if not re.fullmatch(r"[0-9]+", requested):
            raise ValueError("Invalid requested run ID")
        ids = [int(requested)]
    else:
        data = api("actions/artifacts?name=planner-debug-apk&per_page=100")
        rows = sorted(data["artifacts"], key=lambda a: a["created_at"], reverse=True)
        ids = list(dict.fromkeys(a["workflow_run"]["id"] for a in rows
                                 if not a["expired"] and a.get("workflow_run")
                                 and a["workflow_run"].get("head_sha") != head
                                 and ancestor(a["workflow_run"].get("head_sha", ""), head)))
        # Known verified physical-QA baseline; still validate its provenance and availability.
        if 52034207763 not in ids:
            ids.append(52034207763)
    for ident in ids:
        if str(ident) == os.environ["GITHUB_RUN_ID"]:
            continue
        try:
            run = api(f"actions/runs/{ident}")
            if run.get("status") != "completed" or run.get("path") != ".github/workflows/ci.yml":
                continue
            jobs = api(f"actions/runs/{ident}/jobs?per_page=100")["jobs"]
            artifacts = api(f"actions/runs/{ident}/artifacts?per_page=100")["artifacts"]
        except subprocess.CalledProcessError:
            if requested:
                raise
            continue
        if eligible(run, jobs, artifacts, head, ancestor, exact):
            print(f"Verified CI producer {ident}, source {run['head_sha']}")
            return ident
    raise ValueError("No eligible, unexpired CI APK from a successful flutter job. "
                     "Provide an appropriate completed push/manual CI baseline; do not waive upgrade testing.")


if __name__ == "__main__":
    run_id = resolve(os.environ.get("REQUESTED_RUN", ""), "--exact" in sys.argv)
    with open(os.environ["GITHUB_OUTPUT"], "a") as out:
        out.write(f"run_id={run_id}\n")
