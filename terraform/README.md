# Wishlist Infrastructure (Terraform)

Production-grade AWS infrastructure for the Wishlist application using reusable Terraform modules.

## Directory Structure

```
Wishlist-infra/
├── modules/
│   ├── networking/     # VPC data sources + Security Groups
│   ├── compute/        # Launch Template + Auto Scaling Group
│   ├── database/       # RDS MySQL + Subnet Group
│   ├── alb/            # ALB, Target Group, Listeners
│   └── iam/            # IAM Role, Instance Profile, Policies
├── environments/
│   ├── dev/
│   ├── staging/
│   └── prod/
└── scripts/
    └── user-data.sh    # EC2 bootstrap (passed via Launch Template)
```

## Usage

```bash
cd environments/prod
terraform init
terraform plan -var-file="prod.tfvars"
terraform apply -var-file="prod.tfvars"
```

## Security Notes

- **Never commit `*.tfvars` with secrets** — use AWS Secrets Manager / SSM for `db_password`
- **Remote state** must be configured (S3 + DynamoDB lock) before first apply in any env
- SSH (port 22) is scoped to `allowed_ssh_cidr` — set a real CIDR, not `0.0.0.0/0`
- `deletion_protection = true` is enforced in prod
