#!/usr/bin/env bash
# What a run of windows.yml or mac.yml found, asked of GitHub's public API once, with no sign-in. Version 3.
#
#	result.sh <owner>/<repository> <commit> [mac]	exit 0 green, 1 red, 75 no answer yet
#	API=<address> names another API, for a trial
[ $# = 2 ] || [ "$#$3" = 3mac ] || { sed -n '2,5p' "$0"; exit 2; }
exec python3 -I - "$@" <<'PY'
import json, os, subprocess, sys

repo, commit, which = (sys.argv[1:] + ["windows"])[:3]
api = os.environ.get("API", "https://api.github.com")
WINDOWS = [
    "check: the installer runs in a window",
    "check: the entry is whole",
    "check: the window is closed and Kimberlite stays up",
    "check: a daimon runs a command",
    "check: a daimon runs powershell.exe",
    "check: a terminal opens",
    "check: the entry alone starts Kimberlite",
]
MAC = [
    "check: the installer runs",
    "check: Kimberlite runs and answers",
    "check: the user is told from a daimon",
    "check: commands run and stop",
    "check: heavy commands wait for the Mac's memory",
    "check: a terminal opens",
    "check: a crash leaves nothing running",
    "check: a browser opens",
    "check: a new build comes and a bad one goes",
]
# Each job a run must have, and the checks it must hold.
jobs = {
    "windows": {"check (Ubuntu-24.04)": WINDOWS, "check (Ubuntu)": WINDOWS},
    "mac": {"check (macos-26)": MAC, "check (macos-15)": MAC, "library": ["check: the library's own tests pass"]},
}[which]

def get(path):
    asked = ["curl", "-sSf", "--max-time", "30", f"{api}/repos/{repo}/{path}"]
    return json.loads(subprocess.run(asked, stdout=subprocess.PIPE, check=True).stdout)

def judge():
    runs = get(f"actions/workflows/{which}.yml/runs?head_sha={commit}")["workflow_runs"]
    if not runs or runs[0]["status"] != "completed":
        return 75, "no answer yet: " + (f"the run is {runs[0]['status']}" if runs else "no run is there")
    red, whole = False, set()
    for job in get(f"actions/runs/{runs[0]['id']}/jobs")["jobs"]:
        ended = {s["name"]: s["conclusion"] for s in job["steps"]}
        checks = jobs.get(job["name"], [])
        print(f"{job['name']}: {job['conclusion']}")
        for n in [n for n in ended if n.startswith("set up:")] + checks:
            if ended.get(n) != "success":
                print(f"  {ended.get(n, 'not there')}: {n}")
        for a in get(f"check-runs/{job['id']}/annotations"):
            if a["annotation_level"] in ("notice", "failure"):
                print(f"  {a['annotation_level']}: {a['title']}: {a['message']}")
        failed = [n for n in ended if ended[n] == "failure"]
        if not any(n.startswith("set up:") for n in failed):  # after one, the checks say nothing of Kimberlite
            red |= any(n.startswith("check:") for n in failed)
        if job["conclusion"] == "success" and all(ended.get(c) == "success" for c in checks):
            whole.add(job["name"])
    if red:
        return 1, "red: a check failed"
    if whole == set(jobs):
        return 0, "green: every check in every job"
    return 75, "no answer yet: what is short is named above, and it does not say that Kimberlite failed"

try:
    code, words = judge()
except Exception as e:  # a refusal, or an answer in another shape, is never a red
    code, words = 75, f"no answer yet: {type(e).__name__}: {e}"
print(words)
sys.exit(code)
PY
