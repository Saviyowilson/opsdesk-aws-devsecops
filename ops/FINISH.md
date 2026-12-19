# OpsDesk finish guide

Use this with the existing public Saviyowilson/opsdesk-aws-devsecops repo, workflow ci.yml, Oregon ECR repository opsdesk and running opsdesk-app container. These are lab templates. The AWS account, repo contents and live deployment have not been inspected. Keep the current v4 container until verification passes.

## 1. Prepare the DevOps server

If you uploaded the extracted files via GitHub, sync first. Stop if Git reports a conflict. These commands assume the project directory belongs to the same user as before.

~~~bash
cd /home/ec2-user/opsdesk-aws-devsecops
git status --short
git pull --ff-only origin main
git diff -- app/db.py terraform/rds.tf
cat Dockerfile.alpine
sudo -u jenkins docker ps
sudo -u jenkins aws sts get-caller-identity --region us-west-2
sudo -u jenkins /usr/local/bin/trivy --version
aws ssm describe-instance-information --region us-west-2 --query 'InstanceInformationList[].[InstanceId,PingStatus]' --output table
~~~

If Trivy has a working directory permission error, run that check from /var/lib/jenkins. Check the app instance ID against Terraform output. It must be Online. Confirm the application server has Bash, jq, curl, flock, AWS CLI, Docker and the RDS certificate from Step 16. If the master password was disclosed earlier, rotate it through RDS and confirm the app instance role can only read the restricted application secret.

Confirm app/db.py contains ssl_verify_identity=True and the RDS CA path /etc/ssl/certs/rds-global-bundle.pem. Confirm terraform/rds.tf uses the application secret for the app policy. The original Dockerfile may still use Debian. This pipeline explicitly uses Dockerfile.alpine. Keep state, secrets, tfvars and plans out of Git. Review the complete staged contents before committing.

~~~bash
git add Dockerfile.alpine app/db.py terraform/rds.tf
git diff --cached
~~~

If there are changes and they are correct, run:

~~~bash
git commit -m "Use Alpine image, verified RDS TLS and scoped application secret"
git push
~~~

Wait for Actions on the latest main commit. Keep ci.yml enabled for pushes to main. CI checks Ruff, Bandit and three application tests. They do not cover MySQL writes. Change the repo slug in ops/ci.py if necessary.

## 2. Jenkins deployment

Use a trusted single-project build agent. This lab uses agent any assuming only your dedicated DevOps machine can run jobs. Restrict Jenkins network access and protect main before enabling automatic builds. A Jenkinsfile or shell script from an untrusted branch could run with the agent's privileges. Do not configure fork or PR builds here. Docker group membership gives powerful host access. Keep Terraform admin access separate from the build agent. Replace the DevOps host administrator role before automatic builds. The deployment needs EC2 DescribeInstances, ECR authorization and scoped OpsDesk push and describe permissions, SSM SendCommand for AWS-RunShellScript on the app instance only and ListCommandInvocations. It needs no database password access. Use a separate provisioning identity for future Terraform runs.

In Jenkins select New Item, OpsDesk-CD, Pipeline. Under Pipeline choose Pipeline script from SCM, Git, https://github.com/Saviyowilson/opsdesk-aws-devsecops.git, no credentials for public clone, branch */main, script path Jenkinsfile. Save and select Build Now. Install Pipeline and Git plugins if unavailable. The initial build configures five-minute change polling. No inbound GitHub webhook is needed. Public GitHub API limits may delay checks. If CI fails or takes over four minutes, wait for it to pass and retry Build Now.

The release tag is the 12-character Git SHA plus Jenkins build number. Jenkins waits for the exact commit's main push CI, builds, scans HIGH and CRITICAL without ignoring unfixed findings, then pushes. ECR scanning runs independently. This Jenkinsfile does not wait for ECR findings. SSM runs the script on the application server using an immutable digest. The candidate listens only on localhost port 15001. It checks /health and the database-backed homepage before switching. The final switch briefly interrupts service. If the new container fails its startup checks the script attempts to restore the previous one. The next successful candidate removes the older stopped backup. Review SSM history privately if the job fails. Never paste passwords into Jenkins. Docker administrators can inspect runtime environment variables.

Verify on the application server:

~~~bash
docker ps --format 'table {{.Names}}\t{{.Status}}'
curl -fsS localhost:5000/health
curl -fsS localhost:5000/ | grep 'Incident Dashboard'
~~~

Create, edit and remove a sample incident. Confirm an earlier sample survived deployment. Check the new ECR scan. Save screenshots 26 Jenkins stages, 27 ECR tag and 28 deployed dashboard. Hide AWS identifiers. Commit a harmless README change to test automated polling and verify the second deployment.

## 3. Monitoring

For CloudWatch, on the DevOps server copy ops/cloudwatch.tf.example to terraform/cloudwatch.tf. Use the original Terraform identity and state. Run terraform -chdir=terraform fmt, validate and plan separately. Expect only one dashboard addition. Review any replacement or deletion before proceeding. Apply only the reviewed plan. Open CloudWatch Dashboards, OpsDesk and wait for EC2 CPU and RDS connection data.

For Prometheus and Grafana copy only ops/monitor.yml and ops/prometheus.yml into the same directory on the application server. Use Docker Compose v2. Check free -h and df -h first. The small app server may need a temporary upgrade. These are external HTTP probes. They do not collect Flask internals. Use reviewed image tags and pin to tested digests before long-term use.

~~~bash
docker compose -f monitor.yml config
docker compose -f monitor.yml up -d
curl -fsS http://127.0.0.1:9090/-/ready
~~~

In PuTTY add local SSH tunnels 3000 to 127.0.0.1:3000 and 9090 to 127.0.0.1:9090 on the app server. Leave the AWS inbound rules unchanged. At localhost:3000 sign in to Grafana, change the initial admin password, add Prometheus at http://prometheus:9090 and create panels using these queries:

~~~promql
probe_success{job="opsdesk"}
probe_duration_seconds{job="opsdesk"}
~~~

Both targets should report 1 for success. Test a Grafana alert when probe_success is below 1 for two minutes. Set No Data to alert and configure a contact point if notifications are needed. Capture 29 Grafana and 30 CloudWatch. Stop the lab stack with docker compose -f monitor.yml down. The Grafana named volume remains.

## 4. Kubernetes lab

This is a separate manual lab, not a Jenkins Kubernetes deployment. It requires a working kubeadm cluster, kubeconfig and a network route to the private database. It does not create nodes. Use an isolated practice cluster in the OpsDesk VPC and allow TCP 3306 only from the appropriate worker or pod security group. Keep RDS private. Use sample data only. Keep cluster access restricted and enable Secret encryption at rest. On a trusted terminal with kubectl, jq, curl, Docker CLI and AWS permissions to read the application secret and ECR, verify the intended context first.

~~~bash
kubectl config current-context
kubectl get nodes
export RELEASE=replace-with-jenkins-image-tag
bash ops/kube-install.sh
kubectl -n opsdesk port-forward svc/opsdesk 8081:80
~~~

Test localhost:8081/health and localhost:8081/ in another terminal on that machine. The service stays internal. The ECR login expires, so refresh it by rerunning the installer with the current release before later pulls. Repeat with a second working Jenkins tag to create another revision. Then test:

~~~bash
kubectl -n opsdesk rollout history deployment/opsdesk
kubectl -n opsdesk rollout undo deployment/opsdesk
kubectl -n opsdesk rollout status deployment/opsdesk
~~~

Save 31 pods and service and 32 rollback. Keep the practice namespace dedicated to this project. Remove only lab resources after capturing results. The cluster, any extra nodes and any manually created secrets need separate cleanup.

## 5. Portfolio and cleanup

Add a README section with the project goal, architecture, rollout checks, dashboard evidence and limitations. Use relative links to redacted screenshots. A suitable project bullet after verifying Jenkins is:

- Automated OpsDesk deployments on EC2 with Jenkins, GitHub Actions, Trivy, ECR and Systems Manager. Reduced the Docker image from 149 MB to 80.9 MB (45.7%) by migrating to Alpine.

Only claim monitoring and Kubernetes after running those labs. Record the date and scanner for results. Zero reported findings is not a guarantee of security.

Disable Jenkins polling after the lab. Check AWS billing and credits. Stop idle compute and review storage charges. Back up wanted data and inspect terraform plan -destroy before teardown. Your RDS configuration skips the final snapshot and ECR allows deletion of stored images. Never destroy the infrastructure while you still need that data. Preserve Terraform state privately until cleanup is complete.
