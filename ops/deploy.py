import json
import os
import re
import subprocess
import time
from pathlib import Path


def aws(*args):
    return json.loads(subprocess.check_output(["aws", *args, "--output", "json"]))


ids = aws("ec2", "describe-instances", "--filters",
          "Name=tag:Name,Values=opsdesk-app-server", "Name=instance-state-name,Values=running",
          "--query", "Reservations[].Instances[].InstanceId")
if len(ids) != 1:
    raise SystemExit("Expected exactly one running application server")
tag = os.environ["RELEASE"]
if not re.fullmatch(r"[a-f0-9]{12}-[0-9]+", tag):
    raise SystemExit("Invalid tag")
repository = aws("ecr", "describe-repositories", "--repository-names", "opsdesk")["repositories"][0]["repositoryUri"]
digest = aws("ecr", "describe-images", "--repository-name", "opsdesk",
             "--image-ids", "imageTag=" + tag)["imageDetails"][0]["imageDigest"]
image = repository + "@" + digest
if not re.fullmatch(r"[0-9]{12}\.dkr\.ecr\.us-west-2\.amazonaws\.com/opsdesk@sha256:[0-9a-f]{64}", image):
    raise SystemExit("Unexpected image reference")
script = Path("ops/remote.sh").read_text()
payload = {"commands": ["bash -s -- " + image + " <<'OPS_END'\n" + script + "\nOPS_END"]}
cid = aws("ssm", "send-command", "--instance-ids", ids[0], "--document-name",
          "AWS-RunShellScript", "--parameters", json.dumps(payload))["Command"]["CommandId"]
print("SSM command", cid, flush=True)
for _ in range(90):
    time.sleep(5)
    results = aws("ssm", "list-command-invocations", "--command-id", cid,
                  "--instance-id", ids[0])["CommandInvocations"]
    if not results or results[0]["Status"] in ("Pending", "InProgress", "Delayed", "Cancelling"):
        continue
    if results[0]["Status"] != "Success":
        raise SystemExit("Deployment failed. Review SSM command history privately")
    print("Deployed", tag, digest)
    break
else:
    raise SystemExit("Status unknown. Check SSM before retrying")
