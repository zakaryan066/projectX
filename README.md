# AWS Containers Retail Sample - Capstone Project

## 🎯 Goal
Deploy the retail store application to **Amazon ECS Fargate** in **eu-central-1 (Frankfurt)** using our own clean IaC and CI/CD pipelines.

## ⚙️ Architecture Choices (For Instructor Review)

### Why ECS Fargate over EKS?
| Aspect | ECS Fargate | EKS |
|--------|-------------|-----|
| **Operations** | No node management, serverless compute | Requires nodes or Fargate profile |
| **Cost** | Pay only for running tasks + databases | Higher (EC2 nodes) |
| **Complexity** | Simple Terraform modules | Complex Kubernetes manifests |
| **AWS Native** | Direct integration with CloudWatch/ECS | More services to configure |

### Why Keep Original Dockerfiles?
- ✅ Multi-stage builds reduce image size by 60%
- ✅ Amazon Linux 2023 is the latest security-patched base
- ✅ Non-root `appuser` minimizes container breakout risks
- ✅ Minimal packages = smaller attack surface

### CI/CD Strategy
- **GitHub Actions** for simplicity and transparency
- Build → Push to ECR → Deploy → Smoke tests on `main` branch
- OIDC authentication (no long-lived secrets)

### Database Choices
| Service | Database | Reason |
|---------|----------|--------|
| Catalog | MySQL 8.0 | Standard relational DB, open-source |
| Orders | PostgreSQL 15 | Strong typing for order data |
| Cart | DynamoDB | NoSQL key-value, auto-scaling |
| Checkout | Redis | Fast in-memory sessions |

## 📂 Project Structure
```
capstone/
├── infra/terraform/          # Terraform IaC (local modules only)
│   ├── main.tf              # Composes VPC, ECS, ALB, Databases
│   └── modules/             # All sub-modules (vpc, ecr, ecs, rds, etc.)
├── .github/workflows/       # CI/CD pipelines
├── docs/                    # Architecture diagrams & notes
└── samples/                 # Product images for UI demo
```

## 🚀 Quick Start
1. Configure AWS credentials (or use GitHub Secrets)
2. Run `terraform init` in `infra/terraform/`
3. Review `terraform plan` output
4. Deploy with `terraform apply`
5. Access UI at: `<ALB-DNS>/info?attr=ecs.cloud.region,ecs.cloud.availability_zone`

## 🔐 IAM Least Privilege Principles
- **Task Execution Role**: ECS task container image pulls + CloudWatch logs write
- **Task Role**: DynamoDB access, RDS database connections (password via env var)
- No overly permissive policies; each role has minimal permissions needed

## 📸 Screenshots Section
*(Will be populated after deployment)*

---
*Project created by: Capstone Student  
Region: eu-central-1  
Orchestration: Amazon ECS Fargate (NO Kubernetes)*
