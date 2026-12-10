# Retail Store on AWS — Capstone Project

A microservices online shop (based on the open-source **AWS Containers Retail Sample**) deployed to **Amazon ECS on Fargate** in **eu-central-1 (Frankfurt)**, with all infrastructure written as **Terraform** code and built/deployed by **GitHub Actions**.

This README explains not only *what* is in the repository, but **why each tool was chosen** and **why each file exists**.

---

## Table of contents

1. [What the application does](#1-what-the-application-does)
2. [Architecture overview](#2-architecture-overview)
3. [Tools used and why](#3-tools-used-and-why)
4. [Kubernetes vs ECS — why both appear in this repo](#4-kubernetes-vs-ecs--why-both-appear-in-this-repo)
5. [Repository walkthrough — why every folder/file is here](#5-repository-walkthrough--why-every-folderfile-is-here)
6. [How to run it](#6-how-to-run-it)
7. [Security decisions](#7-security-decisions)
8. [Known limitations and next steps](#8-known-limitations-and-next-steps)

---

## 1. What the application does

It is a small e-commerce store. A user browses products, adds them to a cart, and checks out to create an order. Instead of one big application, the shop is split into **five independent services**, each written in the language/framework best suited to it:

| Service | Language / framework | Responsibility | Data store |
|---|---|---|---|
| **ui** | Java 21 · Spring Boot · Thymeleaf | Web front-end; calls all other services | none (stateless) |
| **catalog** | Go · Gin | Product list, tags, search | MariaDB (Compose) / MySQL (Helm) / PostgreSQL RDS (Terraform) |
| **cart** | Java 21 · Spring Boot | Shopping carts | Amazon DynamoDB |
| **checkout** | TypeScript · NestJS | Checkout session, shipping options | Redis |
| **orders** | Java 21 · Spring Boot | Creates orders, publishes order events | PostgreSQL + RabbitMQ |

**Why microservices?** Each service can be built, scaled and deployed on its own. If the catalog gets heavy traffic, only the catalog needs more replicas. It also shows a realistic "polyglot" system (Java, Go, Node.js) — the type of system containers and orchestrators were invented for.

---

## 2. Architecture overview

```
                        Internet
                           │  HTTP :80
                ┌──────────▼───────────┐
                │ Application Load     │   public subnets (eu-central-1a / 1b)
                │ Balancer (ALB)       │
                └──────────┬───────────┘
                           │  :8080 (only from ALB security group)
   ┌───────────────────────▼────────────────────────────┐
   │ ECS Cluster (Fargate)            private subnets   │
   │   ui-service  ×2 tasks                             │
   └───────┬──────────────┬───────────────┬─────────────┘
           │              │               │
     ┌─────▼─────┐  ┌─────▼──────┐  ┌─────▼──────┐
     │ RDS        │  │ ElastiCache│  │ DynamoDB   │
     │ PostgreSQL │  │ Redis      │  │ cart table │
     │ catalog +  │  │            │  │            │
     │ orders     │  │            │  │            │
     └────────────┘  └────────────┘  └────────────┘
           ▲ private subnets; outbound internet via NAT Gateway
```

Container images are stored in **Amazon ECR**, logs go to **CloudWatch Logs**.

---

## 3. Tools used and why

### Docker — packaging every service the same way
**Where:** `src/*/Dockerfile`, `src/*/.dockerignore`

Five services in three languages each need a different runtime (JVM, Go binary, Node.js). Docker hides that difference: every service becomes a **container image** that runs the same on a laptop, in CI, and on AWS.

Why the Dockerfiles look the way they do:
- **Multi-stage builds** — the first stage has Maven / Go / Yarn to compile; the final stage only contains the runtime and the built artifact. The image is much smaller and has no compilers inside.
- **Amazon Linux 2023 base** (`public.ecr.aws/amazonlinux/amazonlinux:2023`) — AWS-maintained and pulled from public ECR, so no Docker Hub rate limits. `dnf --releasever=latest upgrade` installs the latest security patches at build time.
- **`install_weak_deps=False`** — installs only required packages → smaller attack surface.
- **Non-root `appuser` (UID 1000)** — if the app is compromised, the attacker is not root inside the container.
- **`.dockerignore`** — keeps `target/`, `node_modules/` and other junk out of the build context so builds are faster and reproducible.

### Docker Compose — running the whole shop locally
**Where:** `src/app/docker-compose.yml` (includes every `src/*/docker-compose.yml`), `src/app/docker-compose.tracing.yml`, `src/app/compose.override.yaml`

To develop or test we need all five services plus MariaDB, OpenSearch, PostgreSQL, RabbitMQ, Redis and DynamoDB Local. Compose starts all of that with **one command** and wires the hostnames (`orders-db`, `rabbitmq`, …) together. It is the fastest feedback loop and needs no cloud account.

Each service owns its own compose file so it can also be run alone; `src/app/docker-compose.yml` just `include:`s them all. The compose files also harden containers (`cap_drop: ALL`, `read_only: true`, `no-new-privileges`) and define health checks so dependants wait until the database is ready.

### Terraform — Infrastructure as Code
**Where:** `infra/terraform/`

Clicking resources together in the AWS Console is slow, not repeatable, and not reviewable. With Terraform the whole environment (network, load balancer, databases, cluster) is **code**:
- It can be reviewed in a pull request like any other code.
- `terraform plan` shows exactly what will change *before* it changes.
- The same code can create `dev`, `staging` and `prod` just by changing `environment_name`.
- `terraform destroy` removes everything — important for a student account to avoid costs.

The code is split into **local modules** (`modules/vpc`, `modules/alb`, …) so each piece is small, has a single job, and can be reused. No third-party modules are used, so every resource is visible and explainable.

### Amazon ECS on Fargate — running the containers
**Where:** `infra/terraform/modules/ecs/`

ECS is AWS's own container orchestrator; **Fargate** means AWS runs the servers underneath. We only describe *what* to run (a task definition: image, CPU, memory, port, env vars, health check) and *how many* copies (`desired_count = 2`), and AWS keeps them running, replacing failed tasks automatically.

See [section 4](#4-kubernetes-vs-ecs--why-both-appear-in-this-repo) for why this was chosen over Kubernetes.

### Amazon ECR — private image registry
**Where:** `infra/terraform/modules/ecr/`

CI needs somewhere to push images and ECS needs somewhere to pull them from. ECR lives in the same AWS account and region, so pulls are fast, private, and authorised with IAM — no extra registry passwords.

### Application Load Balancer — single public entry point
**Where:** `infra/terraform/modules/alb/`

The containers run in **private** subnets with no public IP. The ALB is the only public component: it receives HTTP on port 80 and forwards to healthy tasks on port 8080. Its health check (`/`, 200-399) removes broken tasks from rotation automatically. Target type is `ip` because Fargate tasks get their own network interface (`awsvpc` mode).

### VPC with public + private subnets and a NAT Gateway
**Where:** `infra/terraform/modules/vpc/`

- **Two Availability Zones** (`eu-central-1a`, `1b`) — if one data centre fails, the other keeps serving. ALB and RDS both require at least two AZs.
- **Public subnets** — only the ALB and the NAT Gateway live here.
- **Private subnets** — ECS tasks, RDS and Redis. Nothing here is reachable from the internet.
- **NAT Gateway** — private tasks still need *outbound* internet (to pull images from ECR, send logs to CloudWatch). NAT allows outbound traffic without allowing inbound.

### Managed databases: RDS, ElastiCache, DynamoDB
**Where:** `infra/terraform/modules/rds/`, `modules/redis/`, `modules/dynamodb/`

Locally the databases run as containers, but in the cloud we use **managed services**, because running a database in a container on Fargate means losing data when the task stops, and handling backups/patching ourselves.

| Service | AWS service | Why |
|---|---|---|
| catalog, orders | **RDS PostgreSQL** (`db.t3.micro`) | Relational data with relations (orders → items). AWS handles backups, patching, failover. Smallest instance to keep costs low. |
| checkout | **ElastiCache Redis** | Checkout sessions are short-lived and read often — an in-memory store is the fastest fit. |
| cart | **DynamoDB** (on-demand) | A cart is a simple key → value lookup by `cart_id`. DynamoDB is serverless, scales automatically, `PAY_PER_REQUEST` costs nothing when idle. **TTL** (`expires_at`) deletes abandoned carts automatically; **point-in-time recovery** protects against accidental deletion. |

### CloudWatch Logs
**Where:** `aws_cloudwatch_log_group` in `modules/ecs/main.tf`

Fargate has no server to SSH into, so container stdout/stderr is shipped to CloudWatch using the `awslogs` driver. Retention is set to **7 days** to keep storage costs low.

### IAM roles — least privilege
**Where:** `modules/ecs/main.tf`

Two separate roles, each with only what it needs:
- **Task execution role** — used by ECS itself to pull the image from ECR and write logs (AWS-managed `AmazonECSTaskExecutionRolePolicy`).
- **Task role** — used by the application code. It can only do `Get/Put/Update/Delete/Query/Scan` on **the one cart DynamoDB table**, nothing else.

### GitHub Actions — CI/CD
**Where:** `.github/workflows/`

The code already lives on GitHub, so GitHub Actions needs no extra server (unlike Jenkins), is free for public repos, and the pipeline is versioned in the same repo as the code.

| Workflow | Trigger | What it does | Why |
|---|---|---|---|
| `build-and-push.yml` | push to `main`/`develop` touching `src/**`, PRs to `main` | Builds the UI image, tags it with `latest` **and the commit SHA**, pushes to ECR | The SHA tag makes every deployment traceable to an exact commit and makes rollback easy. |
| `deploy-e2e.yml` | push to `main` touching `infra/**`, or manual run | `terraform init` → `validate` → `plan` with the new image, then checks the ECS service status | Every infrastructure change is validated and planned automatically before anyone applies it. |

The `paths:` filters mean app changes don't trigger infra pipelines and vice versa, which saves CI minutes.

### Helm, Helmfile, Tilt, Istio — Kubernetes tooling (from the upstream sample)
**Where:** `src/*/chart/`, `src/app/chart/`, `src/app/helmfile*.yaml`, `src/app/Tiltfile`, `src/ui/chart/templates/istio-*.yml`

These are explained in the next section.

### OpenTelemetry + Jaeger — distributed tracing (local)
**Where:** `src/app/otel-collector-config.yml`, `src/app/docker-compose.tracing.yml`, `src/checkout/src/tracing.ts`

One click in the UI calls several services. Tracing shows the whole chain and how long each hop took. The OTel collector receives traces over OTLP (port 4318) and forwards them to Jaeger for viewing. In Terraform this is behind the `enable_opentelemetry` flag (off by default).

### Cypress and Artillery — testing
**Where:** `src/e2e/`, `src/load-generator/`

- **Cypress** (`src/e2e`) — end-to-end browser tests that click through home → catalog → cart → checkout like a real user. Uses the Page Object pattern (`cypress/pages/*.js`) so tests stay readable.
- **Artillery** (`src/load-generator`) — generates synthetic traffic (`scenario.yml`) to test autoscaling and see how the system behaves under load.

### OpenAPI specs — API contracts
**Where:** `src/*/openapi.yml`, `src/checkout/src/clients/orders/`

Every service publishes its REST API as an OpenAPI file. The checkout service's TypeScript client for the orders API is **generated** from it (`scripts/generate-clients.sh`), so the two services can't silently drift apart.

### Chaos endpoints — resilience testing
**Where:** `src/*/chaos/` (cart, checkout, orders)

Each service can be told to inject latency, errors or report itself unhealthy. This is used to prove that health checks, the ALB and ECS really replace broken tasks.

### Nx `project.json`
Each `src/*/project.json` describes the service to the Nx monorepo tool (build/test targets, tags). It comes from the upstream sample and allows building only what changed.

---

## 4. Kubernetes vs ECS — why both appear in this repo

The application source in `src/` comes from the AWS sample, which ships with full **Kubernetes** support. Those files were **kept on purpose**, but the **actual deployment uses ECS Fargate**.

### What the Kubernetes files do

| File / folder | Tool | Purpose |
|---|---|---|
| `src/<service>/chart/` | **Helm** | A Helm chart = a template package for one service. `templates/` contains the Kubernetes objects; `values.yaml` holds the settings you can change. |
| `chart/templates/deployment.yaml` | Kubernetes | Runs N copies (pods) of the service, restarts them if they crash. |
| `chart/templates/service.yaml` | Kubernetes | Gives the pods a stable internal DNS name (`http://catalog`) and load-balances between them. |
| `chart/templates/hpa.yaml` | Kubernetes | **Horizontal Pod Autoscaler** — adds pods when CPU > 80%, removes them when idle (`autoscaling.enabled`). |
| `chart/templates/pdb.yaml` | Kubernetes | **PodDisruptionBudget** — makes sure at least some pods stay up during node maintenance. |
| `chart/templates/configmap.yaml`, `secret*.yaml` | Kubernetes | Configuration and passwords passed to the containers, kept out of the image. |
| `chart/templates/serviceaccount.yaml` | Kubernetes | Identity for the pod (can be linked to an AWS IAM role on EKS). |
| `chart/templates/security-group.yaml` | EKS | Security Groups for Pods — network firewall per pod on EKS. |
| `chart/templates/*-statefulset.yaml` | Kubernetes | Runs databases (MySQL, PostgreSQL, RabbitMQ, OpenSearch) **inside** the cluster for testing. |
| `chart/templates/tests/test-connection.yaml` | Helm | `helm test` — checks the service answers after install. |
| `ui/chart/templates/ingress.yaml` | Kubernetes | Exposes the UI to the internet through an ingress controller. |
| `ui/chart/templates/istio-*.yml` | **Istio** | Optional service mesh gateway/routing (`istio.enabled`). |
| `src/app/chart/` | Helm | "Umbrella" chart that installs all five services together. |
| `src/app/helmfile.yaml` | **Helmfile** | Installs all charts in the right order with the right values (e.g. catalog → MySQL, cart → DynamoDB, orders → PostgreSQL + RabbitMQ). |
| `src/app/Tiltfile` | **Tilt** | Local K8s dev loop: rebuilds images and redeploys to a local cluster automatically on every code change. |

Security settings in the charts are strong: `runAsNonRoot`, `readOnlyRootFilesystem`, `capabilities: drop ALL`.

### Why the project deploys to ECS Fargate instead of Kubernetes (EKS)

| | ECS Fargate (chosen) | Kubernetes on EKS |
|---|---|---|
| **Control plane cost** | Free | ~$0.10/hour (~$73/month) per cluster before any workload |
| **Servers to manage** | None | Node groups (EC2) to patch and scale, or Fargate profiles |
| **What you must learn/write** | One task definition + one service in Terraform | Deployments, Services, Ingress controller, Helm, kubectl, RBAC, IRSA… |
| **AWS integration** | Native: IAM task roles, ALB, CloudWatch work directly | Needs add-ons: AWS Load Balancer Controller, CloudWatch agent, etc. |
| **Portability** | AWS only | Runs on any cloud / on-prem |
| **Ecosystem** | Smaller | Huge (Helm, Istio, operators) |

For a 5-service app, one region, and a team of one, **ECS Fargate gives the same result (containers, replicas, self-healing, load balancing) with far less to operate and lower cost**. Kubernetes is the better choice when you need multi-cloud portability, many teams, or its large ecosystem.

### Why keep the Kubernetes files then?
1. They are part of the upstream application and keep it **portable** — the same images can be moved to EKS later with `helmfile apply` without rewriting anything.
2. They document how the services are meant to be configured (ports, env vars, resources, health checks); these were used as the reference for the ECS task definitions.
3. The Docker images are identical for both platforms — only the "how to run" layer differs.

**Mapping between the two worlds:**

| Kubernetes | ECS equivalent used here |
|---|---|
| Deployment `replicas` | ECS Service `desired_count` |
| Pod spec | Task definition |
| Service / Ingress | ALB + target group |
| ConfigMap env | `environment` in container definition |
| ServiceAccount + IRSA | ECS task role |
| liveness/readiness probe | container `healthCheck` + ALB health check |
| `kubectl logs` | CloudWatch Logs (`/ecs/<env>`) |

---

## 5. Repository walkthrough — why every folder/file is here

```
projectX/
├── .github/workflows/
│   ├── build-and-push.yml   # CI: build UI image → push to ECR (tag = commit SHA)
│   └── deploy-e2e.yml       # CD: terraform validate/plan + check ECS service
├── infra/terraform/
│   ├── versions.tf          # Pins Terraform ≥1.0 and AWS provider ~>5.0 so upgrades don't break the code
│   ├── backend.tf           # Where Terraform state is stored (local for now; S3 planned)
│   ├── variables.tf         # All tunable inputs (region, CIDRs, replica count, image…) with safe defaults
│   ├── main.tf              # Wires the modules together and passes outputs between them
│   ├── output.tf            # Values printed after apply (URLs)
│   ├── .terraform.lock.hcl  # Locks exact provider versions → same result on every machine
│   ├── deploy-vpc.sh        # Helper: runs terraform plan step-by-step
│   └── modules/
│       ├── vpc/             # Network: VPC, 2 public + 2 private subnets, IGW, NAT, route tables
│       ├── alb/             # Public load balancer, target group, health check, ALB security group
│       ├── ecs/             # Cluster, task definition, service, IAM roles, logs, task security group
│       │   └── services/    # Draft of a reusable per-service module (with CloudWatch agent sidecar)
│       ├── ecr/             # One image repository per service
│       ├── rds/             # PostgreSQL instances for catalog and orders
│       ├── redis/           # ElastiCache Redis for checkout
│       └── dynamodb/        # Cart table with TTL and point-in-time recovery
├── src/
│   ├── ui/ catalog/ cart/ checkout/ orders/
│   │   ├── Dockerfile           # How to build the image (multi-stage, non-root)
│   │   ├── docker-compose.yml   # Run this service + its database locally
│   │   ├── chart/               # Helm chart for Kubernetes (see section 4)
│   │   ├── openapi.yml          # API contract
│   │   ├── project.json         # Nx build targets
│   │   ├── ATTRIBUTION.md       # Open-source licences of dependencies (legal requirement)
│   │   └── src/ …               # Application code
│   ├── app/                 # Glue for running everything together (compose, helmfile, Tilt, umbrella chart, OTel)
│   ├── e2e/                 # Cypress end-to-end tests
│   └── load-generator/      # Artillery load tests
├── screenshots/             # Evidence of the running deployment
├── .env.example             # Template of required env vars (real .env is git-ignored)
└── .gitignore               # Keeps state files, .env, build output and IDE files out of git
```

Why some small files matter:
- **`.gitignore`** — `*.tfstate` can contain database passwords in plain text; `.env` holds secrets. Neither must ever be committed.
- **`.env.example`** — tells a new developer *which* variables to set without leaking the values.
- **`.terraform.lock.hcl`** — committed on purpose, like `package-lock.json`, so CI and laptops use the same provider version.
- **`mvnw` / `.mvn/`** — Maven wrapper: builds work without installing Maven.
- **`.yarnrc.yml` / `yarn.lock`** — exact Node dependency versions for checkout, e2e and load-generator.

---

## 6. How to run it

### Locally with Docker Compose (no AWS needed)
```bash
cd src/app
DB_PASSWORD=localpass docker compose up --build
# open http://localhost:8888
```
With tracing:
```bash
DB_PASSWORD=localpass docker compose -f docker-compose.yml -f docker-compose.tracing.yml up --build
```

### On a local Kubernetes cluster (optional)
```bash
cd src/app
tilt up          # or: helmfile apply
# UI is port-forwarded to http://localhost:8888
```

### On AWS with Terraform
Prerequisites: AWS CLI configured, Terraform ≥ 1.6.
```bash
cd infra/terraform
terraform init
terraform plan  -var="db_password=<strong-password>"
terraform apply -var="db_password=<strong-password>"
terraform output alb_dns_name     # open http://<alb-dns-name>
```
Destroy when finished, to stop paying for NAT Gateway, RDS and ElastiCache:
```bash
terraform destroy -var="db_password=<strong-password>"
```

### Through CI/CD
1. Add `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY` to the repository secrets.
2. Push a change under `src/` → image is built and pushed to ECR.
3. Push a change under `infra/` (or run **Deploy to ECS E2E** manually) → Terraform validates and plans with the new image.

---

## 7. Security decisions

| Decision | Why |
|---|---|
| Tasks, RDS and Redis in **private subnets**, `assign_public_ip = false`, `publicly_accessible = false` | Nothing except the ALB can be reached from the internet. |
| ECS security group only accepts **port 8080 from the ALB security group** | Even inside the VPC, only the load balancer can talk to the app. |
| DB / Redis security groups only allow the **VPC CIDR** | Databases accept connections only from inside the network. |
| Separate **execution role** and **task role**, task role limited to one DynamoDB table | Least privilege — a compromised app can't touch other AWS resources. |
| Non-root containers, minimal packages, patched base image | Reduces the impact of a container compromise. |
| `db_password` marked `sensitive = true` | Terraform hides it in plan/apply output. |
| State and `.env` git-ignored | Secrets never land in git history. |
| Images tagged with commit SHA | Every running version is traceable and can be rolled back. |

---

## 8. Known limitations and next steps

To be transparent about the current state:

- **Only the UI service is deployed to ECS** right now. The other four images and their managed databases are defined but not yet wired as ECS services; the UI uses its built-in in-memory/mock mode. Next step: turn `modules/ecs/services` into a reusable module and create one ECS service per microservice, connected via **ECS Service Connect / Cloud Map**.
- **Catalog uses PostgreSQL in Terraform** while the sample code expects **MySQL** by default — either switch the RDS engine to `mysql` or configure catalog for Postgres.
- **Terraform state is local** (`backend.tf`). Next step: S3 bucket + DynamoDB lock table, so CI and teammates share one state.
- **CI uses access keys stored as secrets.** Next step: GitHub **OIDC** role (`AWS_ROLE_ARN` is already in `.env.example`) so no long-lived keys exist.
- **The deploy workflow runs `plan` only, not `apply`** — deliberate for now so nothing changes in AWS without review; add a manual-approval `apply` job.
- **Only the UI image is built in CI** — extend the workflow with a matrix over all five services.
- **The default `db_password`** in `variables.tf` must always be overridden; better: generate it and store it in **AWS Secrets Manager**, and inject it into tasks via `secrets`.
- **HTTP only** — add an ACM certificate and an HTTPS listener (`al_domain_name` variable is prepared for this).
- **Autoscaling** — add `aws_appautoscaling_policy` (the ECS equivalent of the Helm `hpa.yaml`).

---

*Region: eu-central-1 (Frankfurt) · Orchestration: Amazon ECS Fargate · IaC: Terraform · CI/CD: GitHub Actions*
*Application source based on [aws-containers/retail-store-sample-app](https://github.com/aws-containers/retail-store-sample-app) (MIT-0).*
