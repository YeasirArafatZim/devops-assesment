# DevOps Engineer Assessment — DevOps Assessment API

Small Node.js web service with containerization, CI/CD (GitHub Actions → ECR → EC2 via SSM), Terraform on AWS, local Kubernetes (kind), observability (Prometheus, Grafana, Loki, Alloy, Node Exporter, cAdvisor), and host health automation.

**Production Docker image size (linux/amd64, uncompressed): ~264 MiB**

## Prerequisites

- Node.js 24+, npm
- Docker Desktop (or Docker Engine) with Compose v2
- [kind](https://kind.sigs.k8s.io/) and `kubectl`
- Terraform ≥ 1.5 and AWS CLI (for Step 3)
- Git

## Quick start — application only

```bash
cp .env.example .env
npm ci
npm test
docker compose up --build
```

- App: http://localhost:8080/
- Health: http://localhost:8080/health
- Metrics: http://localhost:8080/metrics

## Quick start — observability stack

Set Grafana credentials in `.env` (see `.env.example`).

```bash
docker compose -f docker-compose.yml -f docker-compose.observability.yml up -d --build
```

| URL | Default login |
|-----|----------------|
| http://localhost:3000 | user `admin` / password from `GRAFANA_ADMIN_PASSWORD` |

Provisioned dashboards (folder **DevOps Assessment**):

- **Application** — request rate, errors, latency p50/p95/p99, Loki logs panel
- **Host** — CPU, memory, disk, network (Node Exporter)
- **Containers** — per-container CPU/memory and usage vs limit (cAdvisor)

Capture screenshots into [`docs/images/`](docs/images/) (`dashboard-app.png`, `dashboard-host.png`, `dashboard-containers.png`) for submission.

### Investigating an error spike (Application dashboard)

1. Open **Application**, set the time range around the spike.
2. Confirm the **Error rate** panel climbed; note **Request rate** and **Latency** panels in the same row.
3. Scroll to **Application logs** (Loki): filter `{service="devops-assessment-api"} | json | level=~"error|warn"`.
4. Correlate log `msg` and timestamps with the metric spike; check **Containers** for memory/CPU pressure and **Host** for disk or CPU saturation.

**Log labels in Alloy:** only `level` and `service` are promoted to Loki labels to keep cardinality low. Request paths and IDs stay in the JSON line and are queried with `| json` in LogQL, not as labels.

**Retention:** Prometheus TSDB 15d; Loki 168h (7d) via `limits_config.retention_period`.

**Network exposure:** only **Grafana :3000** and **app :8080** are published on the host; Prometheus, Loki, Alloy, Node Exporter, and cAdvisor are on the internal `devops-observability` network.

**Privileges / mounts:** Node Exporter uses `pid: host` and read-only `/proc`, `/sys`, `/`; cAdvisor mounts Docker state and rootfs read-only for container metrics; Alloy mounts `/var/run/docker.sock` read-only for log shipping.

## Tests and linting

```bash
npm run lint
npm run test:coverage
```

CI runs the same checks on pull requests (see [`docs/ci-cd.md`](docs/ci-cd.md)).

## Terraform (AWS)

Detailed steps: [`docs/terraform.md`](docs/terraform.md).

```bash
cd terraform/bootstrap && terraform init && terraform apply
# Configure backend-config/*.hcl and env/*.tfvars (from examples)
cd ..
terraform init -backend-config=backend-config/staging.hcl
terraform plan -var-file=env/staging.tfvars
terraform apply -var-file=env/staging.tfvars
terraform output
```

Wire `terraform output` values to GitHub Actions (secret `AWS_ROLE_ARN`, variables `AWS_REGION`, `ECR_*`, `EC2_INSTANCE_ID`, `CLOUDWATCH_LOG_GROUP`).

Destroy when finished:

```bash
terraform destroy -var-file=env/staging.tfvars
```

## CI/CD

Push to **`master`** builds multi-arch images to ECR and optionally deploys via SSM. See [`docs/ci-cd.md`](docs/ci-cd.md).

## Kubernetes (kind)

```bash
kind create cluster --name devops-assessment
docker build -t devops-assessment-api:1.0.0 .
kind load docker-image devops-assessment-api:1.0.0 --name devops-assessment
kubectl apply -k k8s/
kubectl rollout status deployment/devops-assessment-api -n devops-assessment
```

**Port forward (simplest local access):**

```bash
kubectl port-forward svc/devops-assessment-api 8080:8080 -n devops-assessment
```

**Ingress (optional):** install [ingress-nginx](https://kind.sigs.k8s.io/docs/user/loadbalancer/) for kind, add `127.0.0.1 devops-assessment.local` to hosts, open http://devops-assessment.local/

**HPA:** requires [metrics-server](https://github.com/kubernetes-sigs/metrics-server) on the cluster.

**Secrets:** do not commit real secrets. Copy `k8s/secret.example.env` to `k8s/secret.local.env` and:

```bash
kubectl create secret generic devops-assessment-api \
  --from-env-file=k8s/secret.local.env \
  -n devops-assessment --dry-run=client -o yaml | kubectl apply -f -
```

### Rolling update and rollback

```bash
docker build -t devops-assessment-api:1.0.1 .
kind load docker-image devops-assessment-api:1.0.1 --name devops-assessment
kubectl set image deployment/devops-assessment-api \
  app=devops-assessment-api:1.0.1 -n devops-assessment
kubectl rollout status deployment/devops-assessment-api -n devops-assessment
```

Example successful rollout excerpt:

```text
Waiting for deployment "devops-assessment-api" rollout to finish: 1 out of 2 new replicas have been updated...
deployment "devops-assessment-api" successfully rolled out
```

Rollback:

```bash
kubectl rollout undo deployment/devops-assessment-api -n devops-assessment
kubectl rollout status deployment/devops-assessment-api -n devops-assessment
```

### Production on EKS (summary)

- **Ingress:** AWS Load Balancer Controller + ACM TLS instead of nginx on kind.
- **Secrets:** AWS Secrets Manager or External Secrets Operator instead of plain Kubernetes Secrets in Git.
- **Identity:** IRSA for pod-level AWS access; no instance profiles on nodes for app calls.
- **Scaling:** Cluster Autoscaler or Karpenter plus HPA/VPA; multi-AZ node groups.
- **Observability:** Amazon Managed Prometheus/Grafana or the same stack via Helm (e.g. kube-prometheus-stack).

## Host health script

```bash
chmod +x scripts/system_health.sh
./scripts/system_health.sh
./scripts/system_health.sh --json
./scripts/system_health.sh --disk 85 --cpu 85 --mem 80
```

| Exit code | Meaning |
|-----------|---------|
| 0 | Healthy |
| 1 | Warning (threshold exceeded) |
| 2 | Critical (e.g. disk ≥95%, CPU ≥98%, memory ≥95%) |

Appends human-readable and JSON lines to `health_log.txt` (rotates near 1 MiB).

**Cron (every 5 minutes):**

```cron
*/5 * * * * /opt/devops-assesment/scripts/system_health.sh >> /var/log/system-health.cron.log 2>&1
```

**systemd:** copy [`scripts/systemd/`](scripts/systemd/) unit and timer, adjust paths, then `systemctl enable --now system-health.timer`.

## Architecture

```mermaid
flowchart LR
  subgraph dev [Developer]
    Code[Git push PR]
  end
  subgraph gh [GitHub Actions]
    CI[Lint test scan]
    CD[Build push ECR]
    Deploy[SSM deploy.sh]
  end
  subgraph aws [AWS]
    ECR[ECR]
    EC2[EC2 Docker]
    CW[CloudWatch Logs]
  end
  subgraph local [Local]
    Kind[kind cluster]
    Obs[Prometheus Grafana Loki]
  end
  Code --> CI
  Code --> CD
  CD --> ECR
  ECR --> Deploy
  Deploy --> EC2
  EC2 --> CW
  Code --> Kind
  EC2 --> Obs
```

## Design decisions

- **Alpine Node image** instead of distroless: simpler `HEALTHCHECK` via Node `fetch`, easier debugging; trade-off is larger attack surface vs distroless.
- **EC2 + Docker** for the assessment deployment target: minimal cost and aligns with SSM-based CD; ECS/EKS would add control-plane complexity for a single service.
- **`APP_ENV` vs `NODE_ENV`:** runtime stays `NODE_ENV=production` while `APP_ENV` names staging/production in logs and `/health`.
- **Image tags:** full git SHA plus semver on CD; never deploy `latest` alone.
- **OIDC to AWS:** no long-lived AWS keys in GitHub.

## Deployment and rollback

1. PR merges to `master` → image built and pushed to ECR (SHA + semver tags).
2. CD runs `deploy.sh` over SSM: pull, recreate container, smoke `/health`.
3. On smoke failure, script rolls back to the previous tag stored on the instance.
4. On Kubernetes, use `kubectl rollout undo` for a failed deployment.

## Security considerations

- Container image scanning (Trivy) fails PRs on **CRITICAL** CVEs.
- Hadolint and ShellCheck in CI.
- EC2: SSM-only management, security group limited to app port, instance profile least privilege.
- Grafana admin password from environment variables.
- Kubernetes: non-root, read-only root filesystem, dropped capabilities.

## Rough AWS monthly cost (single staging EC2)

| Item | Estimate USD/month |
|------|-------------------|
| EC2 t3.micro (on 24/7) | ~8–10 |
| ECR storage (few images) | <1 |
| CloudWatch Logs (low volume) | 1–3 |
| S3 state + DynamoDB locks | <1 |
| **Total** | **~10–15** |

Free Tier may cover the first year for new accounts. Destroy resources after testing.

## What I would improve with more time

- Alertmanager routing to Slack/PagerDuty.
- Cosign image signing and SBOM in CD.
- Helm chart with staging/production values for Kubernetes.
- Deploy kube-prometheus-stack on kind/EKS.
- Ansible hardening playbook for EC2.
- Distroless image variant and comparative benchmarking.

## AI tools

AI assistants (Cursor) were used to scaffold boilerplate (Terraform layout, Compose observability files, README structure) and to speed up YAML/ShellCheck iterations. All configs and scripts were reviewed and adjusted manually; I can explain each file and design choice in a review.

## Repository map

| Path | Step |
|------|------|
| `src/`, `Dockerfile`, `docker-compose.yml` | 1 |
| `.github/workflows/` | 2 |
| `terraform/` | 3 |
| `k8s/` | 4 |
| `observability/`, `docker-compose.observability.yml` | 5 |
| `scripts/system_health.sh` | 6 |
| This README | 7 |