# Retail Store on AWS — Capstone Project

Live store: https://projectx.c-loud.am (HTTP requests are automatically redirected to HTTPS).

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
| **catalog** | Go · Gin | Product list, tags, search | MariaDB (Compose) / MySQL (Helm) / MySQL RDS (Terraform) |
| **cart** | Java 21 · Spring Boot | Shopping carts | Amazon DynamoDB |
| **checkout** | TypeScript · NestJS | Checkout session, shipping options | Redis |
| **orders** | Java 21 · Spring Boot | Creates orders, publishes order events | PostgreSQL + SQS |

**Why microservices?** Each service can be built, scaled and deployed on its own. If the catalog gets heavy traffic, only the catalog needs more replicas. It also shows a realistic "polyglot" system (Java, Go, Node.js) — the type of system containers and orchestrators were invented for.

---

## 2. Architecture overview

```
Internet
   |  HTTPS :443 (HTTP :80 redirects to HTTPS)
   v
Application Load Balancer          public subnets (eu-central-1a / 1b)
   |  :8080 (ALB security group to ECS task security group)
   v
ECS cluster (Fargate)              private subnets, outbound via NAT Gateway
   ui x2  --- Cloud Map DNS (projectx.local) --->  catalog x2 -> RDS MySQL
                                                    cart x2    -> DynamoDB
                                                    checkout x2 -> ElastiCache Redis, calls orders
                                                    orders x2  -> RDS PostgreSQL, SQS queue
```

All five services run as separate ECS services. The ui service is the only one behind the load balancer; the others are reachable only inside the VPC through Cloud Map names (catalog.projectx.local, cart.projectx.local, orders.projectx.local, checkout.projectx.local).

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
- Local modules can be reused across environments, but separate environments require their own backend configuration, domain and environment-specific settings.
- `terraform destroy` removes Terraform-managed resources — important for a student account to avoid costs.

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

The containers run in **private** subnets with no public IP. The ALB is the only public component: it terminates HTTPS on port 443 using an ACM certificate and forwards requests to healthy tasks on port 8080. HTTP requests on port 80 receive a permanent 301 redirect to HTTPS. Its health check (`/`, 200-399) removes broken tasks from rotation automatically. Target type is `ip` because Fargate tasks get their own network interface (`awsvpc` mode).

### VPC with public + private subnets and a NAT Gateway
**Where:** `infra/terraform/modules/vpc/`

- **Two Availability Zones** (`eu-central-1a`, `1b`) — ALB and ECS are distributed across two AZs, but the single NAT Gateway and single-instance databases limit overall availability.
- **Public subnets** — only the ALB and the NAT Gateway live here.
- **Private subnets** — ECS tasks, RDS and Redis. Nothing here is reachable from the internet.
- **NAT Gateway** — private tasks still need *outbound* internet (to pull images from ECR, send logs to CloudWatch). NAT allows outbound traffic without allowing inbound.

### Managed data services: RDS, ElastiCache, DynamoDB, SQS
**Where:** `infra/terraform/modules/rds/`, `modules/redis/`, `modules/dynamodb/`, `sqs.tf`

Locally the data stores run as containers, but in the cloud we use **managed services**, because a database inside a Fargate task loses its data when the task stops and we would have to handle backups and patching ourselves.

| Service | AWS service | Why |
|---|---|---|
| catalog | **RDS MySQL** (`db.t3.micro`) | The catalog service supports only MySQL or in-memory storage. |
| orders | **RDS PostgreSQL** (`db.t3.micro`) | The orders service stores orders in PostgreSQL. |
| checkout | **ElastiCache Redis** | Checkout sessions are short-lived and read often. |
| cart | **DynamoDB** (on-demand) | Table schema matches the cart code: partition key `id` and a global index `idx_global_customerId` on `customerId`. Point-in-time recovery is enabled. |
| orders events | **SQS** queue `projectx-orders-events` | The orders service publishes order events to SQS; the queue is encrypted with SQS-managed keys. |

Database passwords are generated by Terraform (`random_password`). They are stored in encrypted remote state and passed to ECS containers through environment variables. AWS Secrets Manager integration is a future improvement.

### CloudWatch Logs
**Where:** `aws_cloudwatch_log_group` in `modules/ecs/main.tf`

Fargate has no server to SSH into, so container stdout/stderr is shipped to CloudWatch using the `awslogs` driver. Retention is set to **7 days** to keep storage costs low.

### IAM roles
**Where:** `modules/ecs/main.tf`, `sqs.tf`, `github_oidc.tf`

- **Task execution role**: used by ECS to pull images from ECR and write logs (AWS-managed `AmazonECSTaskExecutionRolePolicy`).
- **Task role** (ui, catalog, cart, checkout): application permissions limited to the cart DynamoDB table.
- **Orders task role**: only `SendMessage`, `GetQueueUrl` and `GetQueueAttributes` on the orders SQS queue.
- **GitHub Actions role** (`projectx-github-actions`): assumed through GitHub OIDC, only by this repository from the main branch. GitHub Actions uses temporary AWS credentials instead of stored long-lived AWS access keys.

### GitHub Actions - CI/CD
**Where:** `.github/workflows/`

The code lives on GitHub, so GitHub Actions needs no extra server and the pipelines are versioned with the code. AWS deployment steps authenticate through OIDC only on the main branch. Pull request checks run without AWS authentication. Each workflow has its own branch-based concurrency group with cancel-in-progress disabled.

| Workflow | Trigger | What it does |
|---|---|---|
| `build-and-push.yml` | push to `main`, pull requests to `main`, manual run | Builds the five images in parallel and pushes them to ECR with the `latest` and commit SHA tags (pull requests build without AWS authentication or pushing). After a push it forces a new deployment of all five ECS services and waits until they are stable. |
| `terraform.yml` | changes under `infra/` | `fmt`, `init -backend=false` and `validate` without AWS access; authenticated `plan` and `apply` of the saved plan only on push to `main`. |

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
│   ├── build-and-push.yml   # Builds 5 images, pushes to ECR (latest + commit SHA tags), rolls out the ECS services
│   └── terraform.yml        # offline validation on PRs, plan and apply on main (OIDC role)
├── infra/terraform/
│   ├── versions.tf          # Pins Terraform ≥1.11, AWS provider ~>5.0 and the random provider
│   ├── backend.tf           # Remote state in S3 with lockfile
│   ├── variables.tf         # All tunable inputs (region, CIDRs, replica count, image…) with safe defaults
│   ├── main.tf              # Wires the modules together and passes outputs between them
│   ├── output.tf            # Values printed after apply (store URL)
│   ├── terraform.tfvars     # environment_name and the ui image
│   ├── services_extra.tf    # ECS task definitions and services for catalog, cart, checkout, orders
│   ├── service_discovery.tf # Cloud Map namespace projectx.local and task-to-task security group rule
│   ├── sqs.tf               # SQS queue for order events and the orders task role
│   ├── github_oidc.tf       # IAM role for GitHub Actions (OIDC)
│   ├── db_password.tf       # Generated database password
│   ├── https.tf             # ACM certificate, HTTPS listener and Route53 record for projectx.c-loud.am
│   ├── .terraform.lock.hcl  # Locks exact provider versions → same result on every machine
│   ├── deploy-vpc.sh        # Helper: runs terraform plan step-by-step
│   └── modules/
│       ├── vpc/             # Network: VPC, 2 public + 2 private subnets, IGW, NAT, route tables
│       ├── alb/             # Public load balancer, HTTP redirect, target group, health check, ALB security group
│       ├── ecs/             # Cluster, ui task definition and service, IAM roles, logs, task security group
│       ├── ecr/             # One image repository per service
│       ├── rds/             # PostgreSQL for orders, MySQL for catalog
│       ├── redis/           # ElastiCache Redis for checkout
│       └── dynamodb/        # Cart table (key id, index on customerId) with point-in-time recovery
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
├── screenshots/             # Reserved for screenshots; the running store is linked at the top of this file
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

Prerequisites:

- AWS CLI configured with sufficient infrastructure permissions.
- Terraform 1.11 or newer (CI uses 1.12.2).
- Docker with Buildx support.
- An existing GitHub OIDC provider in the AWS account.
- A private, encrypted and versioned S3 state bucket configured in `backend.tf`.
- A delegated public Route53 hosted zone for `projectx.c-loud.am`.
- AWS account, repository identity, domain and image settings matching the Terraform configuration.

#### Initial deployment

Initialize Terraform and bootstrap the ECR repositories and GitHub Actions IAM role:

~~~bash
cd infra/terraform
terraform init
terraform apply -target=module.ecr -target=aws_iam_role_policy.github_actions
~~~

Build and push all five container images to their configured ECR repositories before creating the ECS services. Use the Docker build contexts, repository names and image tags defined in `.github/workflows/build-and-push.yml`.

Create the remaining infrastructure:

~~~bash
terraform plan -out=tfplan
terraform apply tfplan
terraform output application_url
~~~

Verify the application:

~~~bash
curl -I http://projectx.c-loud.am
curl -I https://projectx.c-loud.am
~~~

Expected responses: HTTP 301 redirect and HTTPS 200 OK.

Targeted Terraform operations are used only for the initial bootstrap. Subsequent infrastructure changes should use a full plan and apply.

This bootstrap procedure is documented from the current configuration but has not been tested in a completely empty AWS environment.

#### Cleanup

Review the destroy plan before removing the environment:

~~~bash
terraform plan -destroy
terraform destroy
~~~

Externally managed resources, including the state bucket, OIDC provider and hosted zone, are not removed by this configuration. Non-empty ECR repositories may require image cleanup before destruction.

### Through CI/CD

1. Pull requests to `main` build application images without pushing and validate Terraform without AWS credentials, according to workflow path filters.
2. Changes under `src/` pushed to `main` build and push images to ECR, trigger ECS deployments and wait for service stability.
3. Changes under `infra/` pushed to `main` trigger Terraform validation, plan and apply.
4. Changes to the corresponding workflow files also trigger their pipelines.
5. The Docker workflow supports manual execution for all services or a selected service. AWS deployment is restricted to `main`.
6. Each workflow uses its own concurrency group to prevent overlapping executions on the same Git ref.


---

## 7. Security decisions

| Decision | Why |
|---|---|
| Tasks, RDS and Redis in **private subnets**, `assign_public_ip = false`, `publicly_accessible = false` | Nothing except the ALB can be reached from the internet. |
| ALB security group allows ports 80 and 443 from the internet; tasks accept **8080 only from the ALB** and from other tasks | Only the load balancer is public; services talk to each other inside the VPC. |
| DB and Redis security groups only allow the **VPC CIDR** | Data stores accept connections only from inside the network. |
| Separate execution role, task role and orders task role | Execution and application permissions are separated, although some services still share a task role. |
| GitHub Actions uses an **OIDC role**, no stored AWS keys | Temporary AWS credentials are issued through OIDC, restricted to this repository's main branch. |
| Database passwords generated by Terraform, state in a private, versioned, encrypted S3 bucket | No passwords in git. |
| Local state files, plans and `.env` git-ignored | Reduces the risk of accidentally committing sensitive files. |
| Images tagged with the commit SHA | Commit SHA tags identify built images. ECS currently deploys the latest tag; immutable deployments and automated rollback are future improvements. |

---

## 8. Known limitations and next steps

- **The GitHub role is broad** (for example `ec2:*`, `rds:*`); it is limited by resource only for IAM, ECR and the state bucket. It can be narrowed to the exact actions Terraform needs.
- **ui, catalog and checkout share one task role** that can access the cart table; separate roles per service would be stricter.
- **Nothing consumes the SQS queue**: order events accumulate there.
- **One NAT Gateway** and small single-instance databases: not highly available.
- **No autoscaling**: services run with a fixed number of tasks.
- **External prerequisites**: the state bucket, GitHub OIDC provider and delegated Route53 hosted zone are created outside this Terraform configuration.
- **Database resilience**: RDS automated backups, RDS storage encryption and Redis encryption are not currently enabled.
- **Deployment resilience**: ECS deployment circuit breakers and automated rollback are not enabled.
- **Image security**: ECR repository-level scan-on-push is not enabled.
- **Secrets management**: database credentials are passed through ECS environment variables instead of AWS Secrets Manager.
- **CI/CD concurrency**: each workflow is serialized independently; Docker and Terraform workflows can still run simultaneously.
- **Initial deployment**: a complete deployment into an empty AWS environment has not been independently tested.

---

*Region: eu-central-1 (Frankfurt) · Orchestration: Amazon ECS Fargate · IaC: Terraform · CI/CD: GitHub Actions*
*Application source based on [aws-containers/retail-store-sample-app](https://github.com/aws-containers/retail-store-sample-app) (MIT-0).*
