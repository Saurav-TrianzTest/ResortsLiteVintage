# ResortsLite — Deployment Guide (AWS EKS)

ResortsLite is a Java 8 / Spring Boot 2.7.x resort booking REST API built with Maven
(one module). This guide covers building and pushing the Docker image and deploying
it to Amazon EKS (Elastic Kubernetes Service) with kubectl.

Deployment names: image `resortslite`, compose service `resortslite`, Kubernetes
namespace `resortslite`, Deployment/Service/Ingress named `resortslite`,
`resortslite-service` and `resortslite-ingress`, Secret `resortslite-secrets`.

---

## Prerequisites and system requirements

- Java 8 (Temurin/OpenJDK) and Maven 3.8+ for local builds, or Docker (the multi-stage
  Dockerfile uses `maven:3.8.6-openjdk-8-slim` for the build stage).
- Docker — the daemon must be running and accessible to the caller.
- AWS CLI v2 and credentials/IAM access for the target AWS account (ECR + EKS).
- `kubectl` configured for the target cluster (see "Cluster setup" below).
- `eksctl` (optional but handy for creating the cluster).
- For AWS_EKS: an IAM principal with `ecr:*` and `eks:DescribeCluster`,
  `eks:AccessKubernetesApi` permissions; the cluster must run Kubernetes 1.20+.

## Local setup with Docker Compose

`docker-compose.yml` defines a single service, `resortslite`, built from the
repository root:

```bash
# Export the credential the app reads (or keep your own password)
export SPRING_DATASOURCE_PASSWORD='your-password'

# Optional: endpoint overrides (defaults come from the image defaults)
export APP_PAYMENT_ENDPOINT='http://payment-svc.internal:9090/charge'
export APP_INVENTORY_ENDPOINT='http://inventory-svc.internal:8081/rooms'
export APP_NOTIFICATION_ENDPOINT='http://notify.internal:7070/send'
export REPORT_BASE_PATH='/app/reports/'
export BACKUP_PATH='/app/backups/'

docker compose up --build
```

The app serves the REST API on http://localhost:8080 and the health endpoint on
http://localhost:8080/actuator/health. Compose creates named volumes
`resortslite-reports` and `resortslite-backups` for the writable report/backup
directories. No database, cache or message broker is started: the stack is
unchanged and each external service is reached through environment variables.

## How to build and push

`scripts/build-push.sh` (Linux/macOS) and `scripts/build-push.bat` (Windows) both
build the image and push it to the registry you choose at run time.

```bash
./scripts/build-push.sh      # or: scripts\build-push.bat
```

The script asks for:
1. The registry: `1) AWS ECR` or `2) Docker Hub` — only the chosen one's details
   are requested.
2. For AWS ECR: the AWS region (default `us-east-1`) and the ECR repository name
   (defaults to the sanitized project name). The registry URL is derived from the
   AWS account (`<account>.dkr.ecr.<region>.amazonaws.com`).
3. For Docker Hub: username and password/token.
4. `IMAGE_TAG` (defaults to `latest`).

The project name is derived from `pom.xml` and sanitized
(`tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-'` — lower-cased, runs of other
characters collapsed to single hyphens, no leading/trailing hyphens).
The full image name `<registry>/<repo>:<tag>` is built with
`docker build -f Dockerfile -t <image> .` and pushed after logging in:

- AWS ECR: `aws ecr get-login-password --region <region> | docker login --username AWS --password-stdin <registry-url>`,
  then the repository is created if missing
  (`aws ecr describe-repositories ... || aws ecr create-repository ...`).
- Docker Hub: `echo "$DOCKER_PASSWORD" | docker login --username "$DOCKER_USERNAME" --password-stdin`.

Both scripts need `docker`; the AWS ECR path additionally needs the AWS CLI with
registry permissions.

## Deployment to AWS EKS

### Cluster setup and kubectl configuration

Create the cluster (for example with eksctl) and point kubectl at it:

```bash
export AWS_REGION=us-east-1
export CLUSTER_NAME=resortslite-cluster
aws eks update-kubeconfig --region $AWS_REGION --name $CLUSTER_NAME
kubectl cluster-info
```

The deploy script performs the same configuration for you — it asks for the AWS
region and the cluster name, runs `aws eks update-kubeconfig`, then checks
connectivity with `kubectl cluster-info` (aborting if the cluster is unreachable).

### The manifests

| File | Purpose |
|---|---|
| `kubernetes/namespace.yaml` | Namespace `resortslite` with label `name: resortslite` |
| `kubernetes/deployment.yaml` | Deployment `resortslite` (2 replicas) in namespace `resortslite`, container port 8080, readiness/liveness on `/actuator/health`, resources requests (250m / 512Mi) and limits (500m / 1Gi) |
| `kubernetes/service.yaml` | ClusterIP service `resortslite-service`, port 80 → container port 8080, selector `app: resortslite` |
| `kubernetes/ingress.yaml` | Ingress `resortslite-ingress` for host `resortslite.example.com`, AWS Load Balancer Controller annotations, path `/` (Prefix) → `resortslite-service:80` |

The deployment references image `{{IMAGE_URI}}` (substituted at deploy time) and
env vars `{{SPRING_DATASOURCE_URL}}`, `{{SPRING_DATASOURCE_USERNAME}}`,
`{{APP_PAYMENT_ENDPOINT}}`, `{{APP_INVENTORY_ENDPOINT}}` and
`{{APP_NOTIFICATION_ENDPOINT}}` (each substituted at deploy time). The credential
`SPRING_DATASOURCE_PASSWORD` is never placed in a manifest: it comes from
`valueFrom.secretKeyRef` of Secret `resortslite-secrets`.

### Deploy a pushed image

```bash
./scripts/deploy-image.sh     # or: scripts\deploy-image.bat
```

The script asks for the AWS region, the EKS cluster name and the full image URI
(`<account>.dkr.ecr.<region>.amazonaws.com/<repo>:<tag>`), then asks for each
environment variable the app reads (`SPRING_DATASOURCE_URL`,
`SPRING_DATASOURCE_USERNAME`, `APP_PAYMENT_ENDPOINT`, `APP_INVENTORY_ENDPOINT`,
`APP_NOTIFICATION_ENDPOINT`) and the credential `SPRING_DATASOURCE_PASSWORD`
(entered without echo). Pressing Enter keeps the application's own default.

It then:

1. Configures kubectl (`aws eks update-kubeconfig ...`) and verifies connectivity
   (`kubectl cluster-info`).
2. Applies `kubernetes/namespace.yaml`.
3. Creates the Secret `resortslite-secrets` (`kubectl create secret generic ...
   --from-literal=SPRING_DATASOURCE_PASSWORD="$VALUE" --dry-run=client -o yaml |
   kubectl apply -f -`). Any additional credential can be added the same way.
4. Substitutes `{{IMAGE_URI}}`, `{{NAMESPACE}}` and the variable placeholders in the
   manifests (sed with a `|` delimiter, `-i.bak` form, `.bak` files removed).
5. Applies `kubernetes/deployment.yaml`, `kubernetes/service.yaml` and
   `kubernetes/ingress.yaml` in that order.
6. Waits with `kubectl rollout status deployment/resortslite -n resortslite`,
   lists `kubectl get pods,svc,ingress -n resortslite` and prints the ingress URL.
7. On a failed rollout it prints the rollback command:
   `kubectl rollout undo deployment/resortslite -n resortslite`.

## Configuration management and the environment variables

The application reads each external value from the environment (Spring Boot relaxed
binding maps the variables below to the properties in `application.properties`):

| Variable | Property | Notes |
|---|---|---|
| `SPRING_PROFILES_ACTIVE` | `spring.profiles.active` | `prod` in the container image |
| `SPRING_DATASOURCE_URL` | `spring.datasource.url` | database URL |
| `SPRING_DATASOURCE_USERNAME` | `spring.datasource.username` | database username |
| `SPRING_DATASOURCE_PASSWORD` | `spring.datasource.password` | credential — from Secret, never a plain value |
| `APP_PAYMENT_ENDPOINT` | `app.payment.endpoint` | payment API endpoint |
| `APP_INVENTORY_ENDPOINT` | `app.inventory.endpoint` | inventory API endpoint |
| `APP_NOTIFICATION_ENDPOINT` | `app.notification.endpoint` | notification API endpoint |
| `REPORT_BASE_PATH` | — | directory for generated reports (default `/app/reports/`) |
| `BACKUP_PATH` | — | directory for backups (default `/app/backups/`) |

`REPORT_BASE_PATH` and `BACKUP_PATH` are configuration consumed by the code
(see `BookingController` and `ReportService`) and are read with
`System.getenv()`; the deploy script and the Kubernetes manifests inject the same
names. Configuration files under `src/main/resources/` stay tracked in the repo
and carry no credentials.

## Security considerations and best practices

- No plain credential values reach the image: the datasource password is read from
  the environment (Kubernetes Secret in EKS, shell environment in Compose) and no
  value is baked into the Dockerfile or compose file.
- The runtime container runs as a non-root user (`appuser`, uid 1001) with only
  `/app/reports` and `/app/backups` writable.
- EKS RBAC: scope the deployer to `eks:DescribeCluster`, `eks:AccessKubernetesApi`,
  `ecr:GetAuthorizationToken` and namespace-scoped secret/deployment/ingress
  management — nothing more.
- The ingress is `internet-facing` (AWS LB Controller); restrict
  `resortslite.example.com` at the ALB/WAF level, and keep the H2 console (dev,
  not enabled in prod) out of production deployments.
- Keep `/actuator/health` private behind cluster traffic; the manifests do not
  expose additional actuator endpoints.
- Rotate credentials through external secrets (Kubernetes Secrets, AWS Secrets
  Manager or Parameter Store), not through the manifests.

## Troubleshooting

Pod failures:
```bash
kubectl get pods -n resortslite
kubectl logs -n resortslite <pod>
kubectl describe pod -n resortslite <pod>
```
Check readiness/liveness probe failures (`/actuator/health` on port 8080): the
probes use `initialDelaySeconds` 45/10 — raise `initialDelaySeconds` if startup is
slower in your environment. If the container exits immediately, check the
environment variables (missing `SPRING_DATASOURCE_PASSWORD` secret causes the
container to fail at start).

Service issues:
```bash
kubectl get svc -n resortslite
kubectl describe svc resortslite-service -n resortslite
```
The service maps port 80 to the container port 8080 with selector `app: resortslite` —
verified against the pod template labels.

Ingress problems:
```bash
kubectl describe ingress resortslite-ingress -n resortslite
kubectl get ingress resortslite-ingress -n resortslite
```
The ingress requires the AWS Load Balancer Controller to be installed in the
cluster; after it is, the ingress provisioning completes and the load balancer
address appears as the ingress URL.

## Scaling and management (EKS)

- HPA: `kubectl autoscale deployment resortslite --min=2 --max=6 --cpu-percent=70 -n resortslite`
  (requires the metrics-server to be installed in the cluster).
- Rolling updates: `kubectl set image deployment/resortslite resortslite=<new-image> -n resortslite`
  or re-run `scripts/deploy-image.sh` with the new tag.
- Rollbacks: `kubectl rollout undo deployment/resortslite -n resortslite` or
  `kubectl rollout undo deployment/resortslite -n resortslite --to-revision=<n>`.
- Quick health: `kubectl get pods,svc,ingress -n resortslite`; the application URL
  comes from the ingress as printed by the deploy script.

## Java notes

- JVM settings in the image: `JAVA_OPTS="-Xmx512m -Xms256m -XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0"`.
  The container memory limit is 1Gi; `-Xmx512m` and `MaxRAMPercentage=75.0` keep the
  heap inside that budget (about 75% of 1Gi = 750MB, capped at 512m).
- Spring profiles: the image sets `SPRING_PROFILES_ACTIVE=prod` (no profile file
  ships in the project, so the variable activates the prod profile only). The
  application itself loads `application.properties` from the classpath.
- Health endpoint: `/actuator/health` (via `spring-boot-starter-actuator`) is used
  by both the liveness and readiness probes (httpGet, port 8080) on the container,
  and is the only endpoint exposed by the deployment. The app starts on port 8080
  (`server.port=8080`, default for Spring Boot when unset).
- The app serves the REST API (`/api/bookings/...`), the actuator health endpoint
  and the H2 console (`/h2-console`, dev-only) from the same process, so the
  single port 8080 is probed by the platform.
