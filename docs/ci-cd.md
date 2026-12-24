# CI/CD (GitHub Actions + Amazon ECR)

This repository uses two workflows:

| Workflow | File                                                      | Trigger        |
| -------- | --------------------------------------------------------- | -------------- |
| **CI**   | [`.github/workflows/ci.yml`](../.github/workflows/ci.yml) | Pull requests  |
| **CD**   | [`.github/workflows/cd.yml`](../.github/workflows/cd.yml) | Push to `master` |

## CI (pull requests)

On every PR:

1. **ESLint** and **Vitest** with coverage (HTML + `coverage-summary.json` uploaded as an artifact).
2. **Hadolint** on [`Dockerfile`](../Dockerfile).
3. **ShellCheck** on [`.github/scripts/`](../.github/scripts/).
4. **Docker build** (linux/amd64) and **Trivy** image scan; the job **fails on CRITICAL** vulnerabilities.

## CD (master branch)

On push to `master`:

1. **OIDC** authentication to AWS (no long-lived access keys).
2. **Multi-arch** image build (`linux/amd64`, `linux/arm64`) with **GitHub Actions cache**.
3. Push to **ECR** with tags:
   - `${GITHUB_SHA}` (full commit)
   - `${package.json version}` (semver)
   - `${version}-${shortSha}` (e.g. `1.0.0-a1b2c3d`)
4. If `EC2_INSTANCE_ID` is set, **SSM deploy** runs [`.github/scripts/deploy.sh`](../.github/scripts/deploy.sh): pull image, replace container, smoke test `/health`, **rollback** to the previous tag on failure.

Provision AWS with [`docs/terraform.md`](terraform.md), then set GitHub variables from `terraform output`. Until `EC2_INSTANCE_ID` is set, CD still pushes images to ECR only.

## GitHub configuration

### Secrets

| Name           | Description                                                    |
| -------------- | -------------------------------------------------------------- |
| `AWS_ROLE_ARN` | IAM role ARN for GitHub OIDC (`sts:AssumeRoleWithWebIdentity`) |

### Variables

| Name              | Required | Description                                                            |
| ----------------- | -------- | ---------------------------------------------------------------------- |
| `AWS_REGION`      | Yes      | e.g. `us-east-1`                                                       |
| `ECR_REGISTRY`    | Yes      | `{account_id}.dkr.ecr.{region}.amazonaws.com`                          |
| `ECR_REPOSITORY`  | Yes      | ECR repository name (e.g. `devops-assessment-api`)                     |
| `EC2_INSTANCE_ID` | No       | EC2 instance ID for SSM deploy (after Step 3)                          |
| `APP_ENV`                | No       | Passed to the container on EC2 (default `production` in deploy script) |
| `CLOUDWATCH_LOG_GROUP`   | No       | From `terraform output cloudwatch_log_group`; enables awslogs on CD deploy |

Configure under **Settings → Secrets and variables → Actions**.

### IAM for GitHub OIDC

Terraform in [`terraform/`](../terraform/) creates the OIDC provider (optional if it already exists), ECR repository, EC2 instance profile, and GitHub Actions role. Reference trust policy shape:

```json
{
  "Effect": "Allow",
  "Principal": {
    "Federated": "arn:aws:iam::ACCOUNT_ID:oidc-provider/token.actions.githubusercontent.com"
  },
  "Action": "sts:AssumeRoleWithWebIdentity",
  "Condition": {
    "StringEquals": {
      "token.actions.githubusercontent.com:aud": "sts.amazonaws.com"
    },
    "StringLike": {
      "token.actions.githubusercontent.com:sub": "repo:OWNER/REPO:*"
    }
  }
}
```

**CI/CD role policy (minimum):**

- **ECR push:** `ecr:GetAuthorizationToken` (on `*`); on the repository ARN: `ecr:BatchCheckLayerAvailability`, `ecr:PutImage`, `ecr:InitiateLayerUpload`, `ecr:UploadLayerPart`, `ecr:CompleteLayerUpload`, `ecr:BatchGetImage`, `ecr:CreateRepository`, `ecr:DescribeRepositories`
- **SSM deploy:** `ssm:SendCommand`, `ssm:GetCommandInvocation` on the target instance; `ssm:DescribeInstanceInformation` if needed

**EC2 instance profile (Step 3):**

- ECR pull: `ecr:GetAuthorizationToken`; on repository: `ecr:BatchGetImage`, `ecr:GetDownloadUrlForLayer`
- CloudWatch Logs (app logs): as defined in Terraform
- SSM agent managed instance core policy for Run Command

No static AWS access keys in the repository or workflows.

## Local checks (match CI)

```bash
npm ci
npm run lint
npm run test:coverage
```

```bash
docker build -t devops-assessment-api:local .
```

## Evidence after destroy

If AWS resources are destroyed after testing, workflow run logs showing a successful ECR push and/or SSM deploy are sufficient for the assessment.
