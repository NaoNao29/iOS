#!/usr/bin/env python3
"""Poll GitHub Actions for the DouyinHelper v1.9-5 build (commit 1acaa8d7).

Uses the stored custom.github-pat credential via the same surrogate
mechanism as github_pat_push.py. Prints the run number, run id,
conclusion, artifact id/size/digest as JSON when the run completes.
If a run is cancelled (Mac runner scarcity, seen in v1.7-19), re-runs
it via the API up to 2 times instead of touching the code.
"""
import json
import sys
import time
import urllib.request
import urllib.error

sys.path.insert(0, "/opt/muse/skills/custom-connector-setup/bin")
from dynamic_credentials import add_surrogate_to_request, read_json_response

API = "https://api.github.com"
CONNECTOR = "custom.github-pat"
ALLOWED_HOSTS = ["api.github.com"]
HEAD_SHA = "1acaa8d7b14af910a733719c6f7bcedab490f75a"
OWNER, REPO = "NaoNao29", "iOS"


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args):
        raise RuntimeError("redirect refused, verify the endpoint")


def call(method, url, body=None):
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(url, data=data, method=method)
    req.add_header("Accept", "application/vnd.github+json")
    req.add_header("X-GitHub-Api-Version", "2022-11-28")
    if data:
        req.add_header("Content-Type", "application/json")
    add_surrogate_to_request(req, CONNECTOR, allowed_hosts=ALLOWED_HOSTS)
    opener = urllib.request.build_opener(NoRedirect())
    try:
        with opener.open(req, timeout=30) as resp:
            return resp.status, read_json_response(resp)
    except urllib.error.HTTPError as e:
        try:
            detail = e.read().decode("utf-8", "replace")
        except Exception:
            detail = ""
        return e.code, {"error": detail[:500]}


def list_runs():
    status, data = call(
        "GET",
        f"{API}/repos/{OWNER}/{REPO}/actions/runs?head_sha={HEAD_SHA}&per_page=5")
    if status != 200:
        print(json.dumps({"step": "list_runs", "status": status,
                          "body": data}, ensure_ascii=False), flush=True)
        return None
    return data.get("workflow_runs", [])


def main():
    deadline = time.time() + 2400  # 40 min: runner scarcity may cancel + re-run
    reruns = 0
    run = None
    while time.time() < deadline:
        runs = list_runs()
        if runs is None:
            return 1
        if runs:
            run = runs[0]
            print(f"run {run.get('id')} #{run.get('run_number')} "
                  f"status={run.get('status')} conclusion={run.get('conclusion')} "
                  f"created={run.get('created_at')}", flush=True)
            if run.get("status") == "completed":
                if run.get("conclusion") == "cancelled" and reruns < 2:
                    reruns += 1
                    print(f"run cancelled (runner scarcity), re-run #{reruns}",
                          flush=True)
                    status, body = call(
                        "POST",
                        f"{API}/repos/{OWNER}/{REPO}/actions/runs/{run['id']}/rerun",
                        {})
                    print(f"rerun status {status} {str(body)[:300]}", flush=True)
                    run = None
                    time.sleep(60)
                    continue
                break
        else:
            print("no run yet for this head sha", flush=True)
        time.sleep(100)
    if not run or run.get("status") != "completed":
        print(json.dumps({"step": "timeout", "run": run}, ensure_ascii=False))
        return 1
    status, arts = call(
        "GET",
        f"{API}/repos/{OWNER}/{REPO}/actions/runs/{run['id']}/artifacts")
    if status != 200:
        print(json.dumps({"step": "list_artifacts", "status": status,
                          "body": arts}, ensure_ascii=False))
        return 1
    out = {
        "run_id": run["id"],
        "run_number": run.get("run_number"),
        "conclusion": run.get("conclusion"),
        "created_at": run.get("created_at"),
        "updated_at": run.get("updated_at"),
        "html_url": run.get("html_url"),
        "artifacts": [
            {"id": a.get("id"), "name": a.get("name"),
             "size_in_bytes": a.get("size_in_bytes"),
             "digest": a.get("digest"), "expired": a.get("expired")}
            for a in arts.get("artifacts", [])
        ],
    }
    print(json.dumps(out, ensure_ascii=False))
    return 0 if run.get("conclusion") == "success" else 1


if __name__ == "__main__":
    sys.exit(main())
