# Step 3: AWS infrastructure (Terraform)

Terraform provisions the EC2 deployment target, ECR repository, GitHub OIDC role for CI/CD, and CloudWatch Logs for container output. The same code supports **staging** and **production** via separate tfvars and remote state keys.

## Layout

| Path | Purpose |
|------|---------|
| [`terraform/bootstrap/`](../terraform/bootstrap/) | One-time S3 + DynamoDB for remote state and locking |
| [`terraform/`](../terraform/) | Application infrastructure (EC2, ECR, IAM, security group, logs) |
| [`terraform/env/`](../terraform/env/) | Example `*.tfvars` per environment |
| [`terraform/backend-config/`](../terraform/backend-config/) | Example S3 backend config per environment |

## Prerequisites

- [Terraform](https://www.terraform.io/downloads) `>= 1.5`
- AWS CLI configured (`aws sts get-caller-identity`)
- Permissions to create EC2, IAM, ECR, S3, DynamoDB, CloudWatch Logs

## 1. Bootstrap remote state (once per AWS account)

```bash
cd terraform/bootstrap
terraform init
terraform plan
terraform apply
```

Note the outputs `state_bucket_name` and `dynamodb_table_name`. Copy the example backend files and fill them in:

```bash
cp ../backend-config/staging.hcl.example ../backend-config/staging.hcl
# Edit bucket, dynamodb_table, region
```

Repeat for `production.hcl` if you use both environments.

## 2. Configure environment variables

```bash
cp env/staging.tfvars.example env/staging.tfvars
```

Set **`github_repository`** to `OWNER/REPO` (must match the GitHub repo used for OIDC).

Optional:

- **`app_image_tag`** — ECR tag to run on first boot (e.g. after you push an image). Leave empty to install Docker only; CD deploys via SSM later.
- **`allowed_ingress_cidr`** — who may reach port `8080` (tighter in production).

## 3. Plan and apply

```bash
cd terraform
terraform init -backend-config=backend-config/staging.hcl
terraform plan -var-file=env/staging.tfvars
terraform apply -var-file=env/staging.tfvars
```

For production:

```bash
terraform init -reconfigure -backend-config=backend-config/production.hcl
terraform plan -var-file=env/production.tfvars
terraform apply -var-file=env/production.tfvars
```

## 4. Wire GitHub Actions

After `terraform apply`, set repository configuration from outputs:

```bash
terraform output -json
```

| Terraform output | GitHub configuration |
|------------------|----------------------|
| `github_actions_role_arn` | Secret `AWS_ROLE_ARN` |
| `aws_region` | Variable `AWS_REGION` |
| `ecr_registry` | Variable `ECR_REGISTRY` |
| `ecr_repository_name` | Variable `ECR_REPOSITORY` |
| `ec2_instance_id` | Variable `EC2_INSTANCE_ID` |
| `application_url` | Smoke test in browser |

Set GitHub variable **`APP_ENV`** to `staging` or `production` to match the environment.

If the account already has a GitHub OIDC provider, add to tfvars:

```hcl
create_github_oidc_provider = false
```

## 5. Logs

Application containers use the **awslogs** driver to [`cloudwatch_log_group`](terraform/cloudwatch.tf). Retention is controlled by `cloudwatch_log_retention_days` (default 7).

View logs:

```bash
aws logs tail "$(terraform output -raw cloudwatch_log_group)" --follow
```

## 6. Destroy (after testing)

```bash
cd terraform
terraform destroy -var-file=env/staging.tfvars
```

ECR images may remain if `force_delete` is blocked; empty the repository in the console if needed. Bootstrap bucket/table are separate:

```bash
cd terraform/bootstrap
terraform destroy
```

## Design notes

- **Default VPC** and first default subnet — acceptable per the assessment; production would use dedicated subnets and possibly no public IP.
- **No SSH** — Session Manager (`AmazonSSMManagedInstanceCore`) for access and CD deploys.
- **Security group** — ingress only on `app_port` (8080); egress for ECR, SSM, and CloudWatch.
- **EC2 instance profile** — ECR pull + CloudWatch Logs only (no static keys).
- **GitHub OIDC role** — ECR push and SSM `RunShellScript` on instances tagged `Project=<project_name>`.

See also [`docs/ci-cd.md`](ci-cd.md) for workflow behavior.