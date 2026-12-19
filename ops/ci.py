import json
import subprocess
import time
import urllib.request

repo = "Saviyowilson/opsdesk-aws-devsecops"
sha = subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip()
url = (f"https://api.github.com/repos/{repo}/actions/workflows/ci.yml/runs"
       f"?branch=main&event=push&head_sha={sha}&per_page=10")
for attempt in range(12):
    with urllib.request.urlopen(url, timeout=15) as response:
        runs = json.load(response)["workflow_runs"]
    matches = [r for r in runs if r["head_sha"] == sha and r["event"] == "push"
               and r["head_branch"] == "main" and r["head_repository"]
               and r["head_repository"]["full_name"].lower() == repo.lower()]
    if matches:
        run = max(matches, key=lambda r: r["id"])
        if run["status"] == "completed":
            print(run["html_url"], run["conclusion"])
            if run["conclusion"] != "success":
                raise SystemExit("CI did not pass")
            break
    time.sleep(20)
else:
    raise SystemExit("No completed main CI run for this exact commit")
