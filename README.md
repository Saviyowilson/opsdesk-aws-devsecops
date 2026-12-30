# OpsDesk | Incident management on AWS

OpsDesk is a Flask application for recording and tracking incidents. This project follows a release from a GitHub commit to a running container on EC2, then deploys the same image to a two-node Kubernetes cluster. Both deployments use the same private MySQL database on Amazon RDS.

**[Pipeline](#release-pipeline) · [Deployment](#deployment-guide) · [Monitoring](#monitoring) · [Project screenshots](screenshots/)**

![OpsDesk incident dashboard](screenshots/opsdesk-application.png)

## Architecture

The lab runs in AWS Oregon (`us-west-2`). Jenkins automates the Docker deployment. The Kubernetes rollout is a separate manual step that uses the image digest published to Amazon ECR.

```mermaid
flowchart TD
    Git[GitHub main] --> CI[GitHub Actions]
    Git -->|SCM polling| J[Jenkins on DevOps EC2]
    CI -->|Same commit passed| J
    J --> Build[Docker build and Trivy scan]
    Build -->|Scan passes| ECR[Amazon ECR]
    J -->|Deployment command| SSM[AWS Systems Manager]
    SSM --> App[Docker on App EC2]
    ECR -->|Pull by digest| App
    SM[AWS Secrets Manager] -->|Application credentials| App
    subgraph K8s[Self-managed Kubernetes on EC2]
        K[kubeadm control plane] -->|Manual rollout| Pods[Two pods on one worker]
        Svc[ClusterIP Service] --> Pods
        Secret[Kubernetes Secret] --> Pods
    end
    ECR -->|Same digest| Pods
    App --> DB[(Private RDS MySQL)]
    Pods --> DB
    Prom[Prometheus] -->|Scrape| BB[Blackbox Exporter]
    BB -->|HTTP checks| App
    Graf[Grafana] -->|Query| Prom
    CW[CloudWatch CPU alarms] --> SNS[SNS email]
```

The two pods share one worker. They provide replica redundancy within that node, but a worker outage takes both replicas offline.

## Release pipeline

1. **Check the commit.** GitHub Actions runs Ruff, Bandit and application tests. Jenkins polls `main` every five minutes. [The CI check](ops/ci.py) verifies that the successful workflow run belongs to the exact commit Jenkins checked out.
2. **Build and scan.** Jenkins uses [Dockerfile.alpine](Dockerfile.alpine), tags the image with the short commit SHA and build number, and stops if Trivy reports HIGH or CRITICAL vulnerabilities.
3. **Publish.** [The push script](ops/push.sh) uploads the image to ECR. [The deployment script](ops/deploy.py) resolves its digest and selects the running EC2 instance tagged `opsdesk-app-server`.
4. **Verify and switch.** Systems Manager runs [remote.sh](ops/remote.sh) on the application host. It tests a candidate on localhost port 15001 before replacing the live container on port 5000. If startup checks fail after the switch, the script attempts to restore the previous container. The switch can briefly interrupt requests.

[GitHub Actions run](screenshots/GitHub%20Actions%20success.png) · [Jenkins deployment](screenshots/Jenkins-Automated-Deployment.png) · [Trivy scan](screenshots/trivy-v4-security-scan.png) · [ECR images](screenshots/ecr-repository.png)

## Deployment guide

This guide describes the lab setup. Reproducing it requires an AWS account, an EC2 key pair, Terraform, AWS CLI, Docker, Jenkins, Trivy and kubectl. AWS resources can incur charges.

### 1. Provision infrastructure

```bash
git clone https://github.com/Saviyowilson/opsdesk-aws-devsecops.git
cd opsdesk-aws-devsecops
```

Each directory below has its own Terraform state. Start with the core infrastructure. For an existing environment, use its original state before planning changes.

| Terraform directory | Purpose | Inputs to review |
| --- | --- | --- |
| [terraform](terraform/) | VPC, subnets, security groups, application EC2, IAM, ECR and RDS | Key pair, SSH source CIDR and application secret |
| [terraform/kubernetes](terraform/kubernetes/) | Control plane and worker EC2 instances | Key pair, SSH CIDR and existing network tags |
| [terraform/monitoring](terraform/monitoring/) | CloudWatch dashboard, four CPU alarms and SNS topic | EC2 instance IDs and RDS identifier |

In each directory, review the variables and copy the example inputs to a private `terraform.tfvars` where provided. Run the following commands one directory at a time.

```bash
terraform init
terraform validate
terraform plan -out=reviewed.tfplan
```

Review all planned changes before running `terraform apply reviewed.tfplan`. Keep state, plans, private keys and real variable files out of Git. The monitoring directory manages the dashboard, so avoid installing the older dashboard example in the core directory.

### 2. Prepare the database and application host

- Create the `opsdesk` database, initialize its tables and grant the application account `opsdesk_app` only the access it needs. Permit MySQL traffic on port 3306 from the application host and Kubernetes workload network as appropriate.
- Store `host`, `dbname`, `username` and `password` under `opsdesk/app/database` in Secrets Manager. Use the RDS endpoint and application credentials.
- Configure the application host with Docker, AWS CLI, jq, curl, flock and Systems Manager. Place the RDS certificate bundle at `/etc/pki/tls/certs/rds-global-bundle.pem`. The application role needs ECR pull access and permission to read the application secret.
- Bootstrap a running container named `opsdesk-app` before the first automated replacement. The deployment script checks that this container exists.

### 3. Configure Jenkins

Use a trusted Jenkins agent with Docker, Git, Python 3, AWS CLI and Trivy. Configure a Pipeline from SCM using branch `*/main` and [Jenkinsfile](Jenkinsfile). For a fork, update the repository name in [ops/ci.py](ops/ci.py). The Jenkins role needs deployment permissions for ECR, EC2 instance discovery and Systems Manager. Keep Terraform provisioning permissions separate.

Run the first build and verify both routes on the application server.

```bash
curl -fsS http://localhost:5000/health
curl -fsS http://localhost:5000/ | grep 'Incident Dashboard'
```

### 4. Deploy the same release to Kubernetes

Prepare the two EC2 nodes with containerd, kubeadm and Flannel. Confirm both nodes are Ready. In the `opsdesk` namespace, prepare these resources before applying [the manifest](ops/kube.yaml).

| Resource | Required contents |
| --- | --- |
| Secret `ecr-login` | Valid ECR image pull credentials |
| Secret `opsdesk-db` | `DB_HOST`, `DB_NAME`, `DB_USER` and `DB_PASSWORD` |
| ConfigMap `rds-ca` | RDS CA bundle under the key `rds-global-bundle.pem` |

From the repository root on a machine with cluster access, paste the full ECR image URI including its SHA256 digest when prompted.

```bash
kubectl get nodes
read -r -p "ECR image URI with digest: " IMAGE
sed "s|IMAGE_PLACEHOLDER|${IMAGE}|g" ops/kube.yaml | kubectl apply -n opsdesk -f -
kubectl rollout status deployment/opsdesk -n opsdesk
kubectl get pods,svc -n opsdesk -o wide
```

The ClusterIP Service forwards port 80 to port 5000. For local testing, run the following command on a workstation with kubectl access and open [OpsDesk](http://localhost:8500) while it runs.

```bash
kubectl port-forward -n opsdesk svc/opsdesk 8500:80
```

The lab used a PuTTY tunnel through the control plane to the Service IP on port 80. Refresh ECR pull credentials when they expire. Database credential changes require updating the Kubernetes Secret and restarting the deployment.

[Cluster nodes](screenshots/Kubernetes-Cluster-Success.png) · [Running pods](screenshots/kubernetes-running-pods.png) · [Persistent incident data](screenshots/OpsDesk-RDS-Data-Verification.png)

## Monitoring

On the application host, run the following from the repository root with Docker Compose installed.

```bash
docker compose -f ops/monitor.yml up -d
curl -fsS http://localhost:9090/-/ready
curl -fsS http://localhost:3000/api/health
```

Forward local port 3000 through SSH to `127.0.0.1:3000` on the application host. Open [Grafana](http://localhost:3000) and set the Prometheus data source URL to `http://prometheus:9090`.

Prometheus collects Blackbox Exporter checks every 30 seconds for the Docker application's homepage and health endpoint. These checks measure the EC2 deployment independently of Kubernetes.

| Grafana panel | PromQL |
| --- | --- |
| Current status | `probe_success{job="opsdesk"}` |
| Probe duration in milliseconds | `probe_duration_seconds{job="opsdesk"} * 1000` |
| Successful checks over the last hour | `avg_over_time(probe_success{job="opsdesk"}[1h]) * 100` |
| HTTP status code | `probe_http_status_code{job="opsdesk"}` |

![OpsDesk availability and response times](screenshots/grafana-dashboard.png)

CloudWatch tracks CPU utilization on the DevOps, application, control-plane and worker instances, plus RDS connection counts. Each CPU alarm uses two consecutive five-minute averages above 80%. Subscribe an email address to the `opsdesk-alerts` SNS topic and confirm the subscription. A direct SNS test verified email delivery. The lab did not deliberately trigger a CPU alarm.

[CloudWatch dashboard](screenshots/cloudwatch-dashboard.png) · [Alarm states](screenshots/cloudwatch-alarms.png)

## Troubleshooting the deployment

Both pods initially showed `Running` with `0/1` ready. The logs showed MySQL error 1045. The database Secret paired the master username with the application password. Correcting `DB_USER` to `opsdesk_app` and restarting the deployment brought both pods to `1/1` ready.

The distinction mattered because the liveness probe calls `/health`, while readiness checks the database-backed homepage. Verifying both caught a credential mismatch that a process check alone could miss.

## Repository guide

| Path | Contents |
| --- | --- |
| [app](app/) and [tests](tests/) | Flask application and automated tests |
| [.github/workflows](.github/workflows/) | GitHub Actions workflows |
| [ops](ops/) | Deployment scripts, Kubernetes manifest and monitoring configuration |
| [terraform](terraform/) | Core AWS infrastructure and independent Terraform configurations |
| [screenshots](screenshots/) | Lab results and deployment evidence |

## Cleanup

Back up any incident data you want to keep. Review a destroy plan for each Terraform state, starting with monitoring, then Kubernetes, then core infrastructure. Check separately for manually created resources, retained snapshots and running instances outside those states.
