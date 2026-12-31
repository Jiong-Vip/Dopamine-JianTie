#!/usr/bin/env python3
"""Push changed JianTie files to Jiong-Vip/JianTie as ONE commit via
the Git Data API (single CI run), then poll the workflow run and
download the deb artifact.

Usage:
  ci_push.py compare          # list local-vs-remote diffs, change nothing
  ci_push.py push <msg> <file>...   # one commit with listed files
  ci_push.py wait <commit-sha>      # poll run until done, print result
  ci_push.py artifact <run-id> <out-dir>
"""
import base64
import hashlib
import io
import json
import os
import sys
import time
import urllib.error
import urllib.request
import zipfile

sys.path.insert(0, os.path.expanduser("~/workspace/custom-connectors/custom.github-pat/bin"))
sys.path.insert(0, "/opt/muse/skills/custom-connector-setup/bin")
import github_pat
from dynamic_credentials import add_surrogate_to_request

OWNER, REPO = "Jiong-Vip", "JianTie"
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
call = github_pat.call


def blob_sha(data):
    h = hashlib.sha1()
    h.update(b"blob %d\0" % len(data))
    h.update(data)
    return h.hexdigest()


def remote_tree():
    status, repo = call("GET", f"/repos/{OWNER}/{REPO}")
    assert status == 200, (status, repo)
    branch = repo["default_branch"]
    status, ref = call("GET", f"/repos/{OWNER}/{REPO}/git/ref/heads/{branch}")
    assert status == 200, (status, ref)
    head = ref["object"]["sha"]
    status, commit = call("GET", f"/repos/{OWNER}/{REPO}/git/commits/{head}")
    assert status == 200, (status, commit)
    status, tree = call("GET", f"/repos/{OWNER}/{REPO}/git/trees/{commit['tree']['sha']}?recursive=1")
    assert status == 200, (status, tree)
    remote = {i["path"]: i["sha"] for i in tree["tree"] if i["type"] == "blob"}
    return branch, head, commit["tree"]["sha"], remote


def compare():
    _, head, _, remote = remote_tree()
    print("remote head", head)
    for path in sorted(remote):
        local = os.path.join(ROOT, path)
        if not os.path.isfile(local):
            print("REMOTE-ONLY", path)
            continue
        with open(local, "rb") as f:
            data = f.read()
        if blob_sha(data) != remote[path]:
            print("DIFF", path)
    for dirpath, dirnames, filenames in os.walk(ROOT):
        dirnames[:] = [d for d in dirnames if d not in ("dist", "build")]
        for name in filenames:
            rel = os.path.relpath(os.path.join(dirpath, name), ROOT)
            if rel not in remote and not rel.startswith("session01"):
                print("LOCAL-ONLY", rel)


def push(message, files):
    branch, head, base_tree, remote = remote_tree()
    entries = []
    for path in files:
        with open(os.path.join(ROOT, path), "rb") as f:
            data = f.read()
        if remote.get(path) == blob_sha(data):
            print("unchanged", path)
            continue
        status, blob = call("POST", f"/repos/{OWNER}/{REPO}/git/blobs",
                            {"content": base64.b64encode(data).decode(), "encoding": "base64"})
        assert status == 201, (path, status, blob)
        entries.append({"path": path, "mode": "100644", "type": "blob", "sha": blob["sha"]})
        print("blob", path, blob["sha"][:12])
    if not entries:
        print("nothing to push")
        return
    status, tree = call("POST", f"/repos/{OWNER}/{REPO}/git/trees",
                        {"base_tree": base_tree, "tree": entries})
    assert status == 201, (status, tree)
    status, commit = call("POST", f"/repos/{OWNER}/{REPO}/git/commits",
                          {"message": message, "tree": tree["sha"], "parents": [head]})
    assert status == 201, (status, commit)
    status, ref = call("PATCH", f"/repos/{OWNER}/{REPO}/git/refs/heads/{branch}",
                       {"sha": commit["sha"]})
    assert status == 200, (status, ref)
    print("COMMIT", commit["sha"])


def wait(commit_sha, timeout=1200):
    deadline = time.time() + timeout
    run_id = None
    while time.time() < deadline:
        status, body = call("GET", f"/repos/{OWNER}/{REPO}/actions/runs?head_sha={commit_sha}&per_page=5")
        assert status == 200, (status, body)
        runs = body.get("workflow_runs", [])
        if runs:
            run = runs[0]
            run_id = run["id"]
            print("run", run_id, run["status"], run.get("conclusion"), flush=True)
            if run["status"] == "completed":
                print("RESULT", run_id, run.get("conclusion"))
                return run_id, run.get("conclusion")
        else:
            print("run not visible yet", flush=True)
        time.sleep(20)
    print("RESULT", run_id, "timeout")
    return run_id, "timeout"


def artifact(run_id, out_dir):
    status, body = call("GET", f"/repos/{OWNER}/{REPO}/actions/runs/{run_id}/artifacts")
    assert status == 200, (status, body)
    arts = body.get("artifacts", [])
    assert arts, "no artifacts"
    art = arts[0]
    print("artifact", art["name"], art["size_in_bytes"])
    url = f"https://api.github.com/repos/{OWNER}/{REPO}/actions/artifacts/{art['id']}/zip"
    req = urllib.request.Request(url)
    req.add_header("Accept", "application/vnd.github+json")
    add_surrogate_to_request(req, "custom.github-pat", allowed_hosts=["api.github.com"])

    class NoRedirect(urllib.request.HTTPRedirectHandler):
        def redirect_request(self, *args):
            return None  # opener raises HTTPError 302 carrying headers

    try:
        with urllib.request.build_opener(NoRedirect()).open(req, timeout=60) as resp:
            data = resp.read()
    except urllib.error.HTTPError as e:
        location = e.headers.get("Location")
        assert location, f"no redirect location: {e.code}"
        # Signed URL: download without credentials.
        with urllib.request.urlopen(location, timeout=120) as resp:
            data = resp.read()
    os.makedirs(out_dir, exist_ok=True)
    with zipfile.ZipFile(io.BytesIO(data)) as zf:
        for name in zf.namelist():
            print("extract", name)
            zf.extract(name, out_dir)


if __name__ == "__main__":
    cmd = sys.argv[1]
    if cmd == "compare":
        compare()
    elif cmd == "push":
        push(sys.argv[2], sys.argv[3:])
    elif cmd == "wait":
        wait(sys.argv[2])
    elif cmd == "artifact":
        artifact(sys.argv[2], sys.argv[3])
