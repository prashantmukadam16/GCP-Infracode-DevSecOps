# GCP Infrastructure as Code & DevSecOps – Three-Tier Application Platform

[![Terraform](https://img.shields.io/badge/Terraform-1.5%2B-7B42BC?logo=terraform)](https://developer.hashicorp.com/terraform)
[![Google Cloud](https://img.shields.io/badge/Google%20Cloud-GCP-4285F4?logo=googlecloud)](https://cloud.google.com/)
[![Jenkins](https://img.shields.io/badge/CI-Jenkins-D24939?logo=jenkins)](https://www.jenkins.io/)
[![Security](https://img.shields.io/badge/DevSecOps-Trivy%20%7C%20SonarQube-0A7B83)](https://trivy.dev/)
[![GitOps](https://img.shields.io/badge/GitOps-Argo%20CD-EF7B4D?logo=argo)](https://argo-cd.readthedocs.io/)

**Repository:** [prashantmukadam16/GCP-Infracode-DevSecOps](https://github.com/prashantmukadam16/GCP-Infracode-DevSecOps)

An Infrastructure-as-Code and DevSecOps learning/reference implementation that provisions Google Cloud infrastructure with Terraform, performs security and code-quality checks in Jenkins, and uses Argo CD to reconcile Kubernetes manifests on Google Kubernetes Engine (GKE).

> **Implementation status and production disclaimer**
>
> This repository is a production-style reference project, not a certified or fully production-ready application platform. The checked-in Terraform currently provisions a custom VPC/subnets, private-IP Cloud SQL for MySQL, a regional Compute Engine managed instance group (MIG), and a GKE cluster. The checked-in Kubernetes deployment is an NGINX demonstration workload. The repository does **not** currently provide a complete business application with separate frontend and backend services, an application-to-Cloud-SQL integration, a production external HTTPS load balancer/WAF, or a complete HA/DR/observability stack. The three-tier design below is the target logical architecture; the implementation matrix identifies what the current code actually creates.

---

## Contents

- [1. Project overview](#1-project-overview)
- [2. Architecture at a glance](#2-architecture-at-a-glance)
- [3. High-level design](#3-high-level-design-hld)
- [4. Current implementation versus production target](#4-current-implementation-versus-production-target)
- [5. End-to-end DevSecOps workflow](#5-end-to-end-devsecops-workflow)
- [6. Repository structure](#6-repository-structure)
- [7. Technology stack](#7-technology-stack)
- [8. Prerequisites](#8-prerequisites)
- [9. GCP preparation](#9-gcp-preparation)
- [10. Jenkins configuration – Pipeline script](#10-jenkins-configuration--pipeline-script)
- [11. Deployment procedure](#11-deployment-procedure)
- [12. Validation and operational checks](#12-validation-and-operational-checks)
- [13. Security controls](#13-security-controls)
- [14. Terraform state and secrets](#14-terraform-state-and-secrets)
- [15. Destroy procedure](#15-destroy-procedure)
- [16. Production hardening roadmap](#16-production-hardening-roadmap)
- [17. Troubleshooting](#17-troubleshooting)
- [18. Contributions](#18-contributions)

---

## 1. Project overview

The project demonstrates an automated infrastructure and application-delivery lifecycle on Google Cloud:

1. A developer commits code and infrastructure changes to GitHub.
2. Jenkins checks out the repository and verifies the required command-line tools and GCP authentication.
3. Terraform initializes and validates the infrastructure configuration.
4. Trivy scans Infrastructure as Code (IaC) and repository files for high/critical misconfigurations and secrets.
5. SonarQube performs static code analysis and enforces its configured Quality Gate.
6. Terraform creates an execution plan. Additional `jq` assertions validate key Cloud SQL private-network and TLS settings.
7. Trivy scans the generated Terraform plan. The current pipeline records plan-scan findings for review; this stage is configured with `--exit-code 0`, so it is **reporting**, not a blocking security gate.
8. A human approver authorizes infrastructure deployment.
9. Terraform applies the approved plan.
10. Jenkins obtains GKE credentials, installs/updates Argo CD, and applies the Argo CD `Application` resource.
11. Argo CD reconciles Kubernetes resources from the configured Git repository/path.
12. Jenkins waits for Argo CD sync/health and verifies the Kubernetes deployment and services.

### Project goals

- Repeatable, version-controlled GCP infrastructure provisioning.
- Modular Terraform design.
- Private Cloud SQL connectivity and encrypted database connections.
- GKE-based container orchestration.
- Shift-left IaC, secret, and code-quality checks.
- Human approval before infrastructure changes.
- GitOps-style Kubernetes deployment with Argo CD.
- Clear separation between CI orchestration (Jenkins) and continuous reconciliation (Argo CD).

## 2. Architecture at a glance

### Target three-tier application architecture

![GCP DevSecOps three-tier high-level architecture](docs/architecture/gcp-devsecops-three-tier-hld.png)

**Logical request path**

`Users → HTTPS Load Balancer / WAF → Web tier → Application/API tier → Private Cloud SQL`

The target design places the web and application workloads on GKE and the database on Cloud SQL for MySQL using private IP connectivity. The CI/CD control path is separate:

`Developer → GitHub → Jenkins → Terraform + security gates → GKE → Argo CD → Kubernetes workloads`

### Architecture diagram files

- **PNG:** [`docs/architecture/gcp-devsecops-three-tier-hld.png`](docs/architecture/gcp-devsecops-three-tier-hld.png) – suitable for README previews and presentations.
- **SVG:** [`docs/architecture/gcp-devsecops-three-tier-hld.svg`](docs/architecture/gcp-devsecops-three-tier-hld.svg) – vector diagram; open/import in Microsoft Visio and save as `.vsdx` if an editable Visio drawing is required.

## 3. High-level design (HLD)

### 3.1 Network and infrastructure layer

The Terraform root configuration composes four modules:

| Module | Responsibility |
|---|---|
| `network` | Custom VPC and web/application subnet resources |
| `mysql` | Cloud SQL for MySQL with private IP connectivity through the VPC |
| `autoscaling` | Compute Engine instance template, regional MIG and autoscaling components |
| `gke` | GKE cluster and dedicated subnet/secondary IP ranges |

Current Terraform defaults include:

| Setting | Current repository default |
|---|---|
| Region | `us-central1` |
| Environment | `uat` |
| GKE node subnet | `10.11.0.0/20` |
| GKE Pod secondary range | `10.32.0.0/16` |
| GKE Service secondary range | `10.48.0.0/20` |
| Compute zones | `us-central1-a`, `us-central1-b` |
| Cloud SQL tier | `db-custom-2-7680` |
| Terraform | `>= 1.5.0` |
| Google provider | `~> 7.0` |

Treat these values as examples. Confirm that all CIDRs are non-overlapping and that the selected machine tier, region, zones, quotas, and enabled APIs are suitable before deployment.

### 3.2 Web tier

**Target design:** HTTPS ingress through a Google Cloud external Application Load Balancer, with Cloud Armor/WAF policy and TLS termination. Requests are routed to healthy web/frontend pods in GKE.

**Current repository:** the checked-in GitOps workload deploys NGINX as a demonstration workload. A production external HTTPS load balancer, WAF policy, managed certificate, and separate frontend service are not delivered as a complete configuration in this repository.

### 3.3 Application tier

**Target design:** stateless API/business-logic containers running as Kubernetes Deployments behind internal Kubernetes Services. Use readiness/liveness probes, resource requests/limits, autoscaling, and network policies.

**Current repository:** the deployment pipeline verifies the `nginx-deployment` in namespace `devops-demo`. A distinct backend/API tier and application-specific container build are not currently part of the checked-in end-to-end flow.

### 3.4 Data tier

**Current infrastructure:** Terraform provisions Cloud SQL for MySQL and connects it to the VPC using private networking. The Jenkins plan-validation stage asserts that public IPv4 is disabled, SSL mode is `ENCRYPTED_ONLY`, and no authorized public networks are configured.

**Target production controls:** private IP only, TLS, least-privilege database identities, secret-manager integration, automated backups, point-in-time recovery, HA configuration, maintenance windows, database auditing, and tested restore procedures. The application must be explicitly configured to connect to the Cloud SQL private address; this integration is not demonstrated by the NGINX sample.

### 3.5 CI/CD and GitOps control plane

- **GitHub:** source of truth for Terraform and Kubernetes/Argo CD configuration.
- **Jenkins:** executes the pipeline from a job-level Pipeline script pasted into the Jenkins UI; the pipeline itself checks out GitHub.
- **Trivy:** scans IaC, secrets, and the Terraform plan.
- **SonarQube:** static analysis and Quality Gate.
- **Terraform:** provisions and updates GCP resources.
- **GKE:** Kubernetes runtime.
- **Argo CD:** continuously reconciles the Kubernetes desired state from Git.

## 4. Current implementation versus production target

| Capability | In repository / pipeline | Production extension required |
|---|---|---|
| Terraform modular infrastructure | Yes | Add remote state, policy checks, module tests and release controls |
| Custom VPC and subnets | Yes | Finalize segmentation, firewall rules, routes and egress design |
| Private Cloud SQL MySQL | Yes | Confirm HA, backups/PITR, CMEK and restore testing |
| Compute Engine regional MIG | Yes | Confirm whether it is required alongside GKE; avoid duplicate app platforms without a clear use case |
| GKE cluster | Yes | Private control plane/nodes, release channel, maintenance and workload identity review |
| Trivy IaC scan | Yes; HIGH/CRITICAL findings fail the stage | Add documented exception expiry and remediation SLA |
| Trivy secret scan | Yes; HIGH/CRITICAL findings fail the stage | Add pre-commit and GitHub secret protection |
| SonarQube Quality Gate | Yes; configured to abort on failure | Define project-specific quality thresholds |
| Terraform plan scan | Yes; report-only (`--exit-code 0`) | Change to a blocking policy after findings are triaged |
| Manual infrastructure approval | Yes | Restrict approvers and use environment/change controls |
| Argo CD installation and app sync | Yes | Harden Argo CD access, RBAC, SSO, TLS, repo credentials and HA |
| NGINX demo workload | Yes | Replace/extend with separately maintained frontend and API workloads |
| HTTPS LB / WAF | Not delivered as complete configuration | Add external Application Load Balancer, Cloud Armor and managed TLS |
| Production monitoring/alerting | Not delivered as complete stack | Cloud Monitoring, Logging, dashboards, SLOs and alert policies |
| DR and multi-region failover | Not delivered | Define RTO/RPO, backup replication, runbooks and failover tests |

## 5. End-to-end DevSecOps workflow

```mermaid
flowchart TD
    A[Developer changes code / Terraform / manifests] --> B[Push to GitHub main]
    B --> C[Jenkins job: Pipeline script]
    C --> D[Git checkout]
    D --> E[Preflight: Terraform, Trivy, gcloud, kubectl]
    E --> F[Terraform init and validate]
    F --> G[Trivy IaC scan]
    G --> H[Trivy secret scan]
    H --> I[SonarQube analysis]
    I --> J[SonarQube Quality Gate]
    J --> K[Terraform plan]
    K --> L[Cloud SQL and network assertions]
    L --> M[Trivy plan report]
    M --> N{Manual approval}
    N -- Reject / timeout --> X[Stop pipeline]
    N -- Approve --> O[Terraform apply]
    O --> P[GKE authentication]
    P --> Q[Install / update Argo CD]
    Q --> R[Apply Argo CD Application]
    R --> S[Argo CD sync and health]
    S --> T[Verify Kubernetes deployment and service]
    T --> U[Archive scan reports and finish]
```

### Pipeline stages in the checked-in Jenkinsfile

| Order | Stage | What it does | Gate behavior |
|---:|---|---|---|
| 1 | Git Checkout | Checks out `main` from this GitHub repository | Fails if checkout fails |
| 2 | Preflight Check | Prints tool versions, sets GCP project, checks active gcloud identity | Fails on command/auth errors |
| 3 | Terraform Validate | `terraform init -input=false` and `terraform validate` | Blocking |
| 4 | Trivy IaC Scan | Scans repository configuration for HIGH/CRITICAL misconfigurations | Blocking (`--exit-code 1`) |
| 5 | Trivy Secret Scan | Scans files for HIGH/CRITICAL secrets | Blocking (`--exit-code 1`) |
| 6 | SonarQube Analysis | Runs configured `sonar-scanner` | Blocking |
| 7 | SonarQube Quality Gate | Waits up to 30 minutes for Quality Gate | Blocking |
| 8 | Terraform Plan | Creates saved plan and validates Cloud SQL private IP/TLS/network wiring with `jq` | Blocking |
| 9 | Trivy Plan Scan | Scans JSON plan for HIGH/CRITICAL issues | Report-only currently (`--exit-code 0`) |
| 10 | Infrastructure Approval | Waits up to 30 minutes for manual approval | Approval required |
| 11 | Terraform Apply | Applies the saved plan | Blocking |
| 12 | GKE Authentication | Gets cluster credentials and checks nodes | Blocking |
| 13 | Install Argo CD | Creates namespace if missing and applies Argo CD v3.2.0 install manifest | Blocking |
| 14 | Argo CD GitOps Deployment | Applies `argocd/application.yaml`, waits for Synced and Healthy | Blocking |
| 15 | Deployment Verification | Checks nodes, deployments, services and Argo CD applications | Review output |

The exact stage labels and commands are defined in [`Jenkinsfile`](Jenkinsfile). The pipeline currently uses `PROJECT_ID`, `REGION`, `TF_DIR`, `GKE_CLUSTER`, `SCANNER_HOME`, and `MASTER_AUTHORIZED_CIDR` environment values. Review these values before using the pipeline in another project/environment.

## 6. Repository structure

The repository is organized around infrastructure modules, Kubernetes manifests, Argo CD configuration, and Jenkins pipeline definitions. The following is the logical layout; module files may evolve as the project is extended.

```text
GCP-Infracode-DevSecOps/
├── Jenkinsfile                  # Main Jenkins CI/CD pipeline
├── Jenkinsfile.destroy          # Separate infrastructure destroy pipeline
├── Jenkinsfile_old              # Historical pipeline; not the active pipeline
├── .gitignore
├── .trivyignore                 # Trivy exception configuration (review exceptions)
├── sonar-project.properties     # SonarQube project configuration
├── terraform/
│   ├── versions.tf              # Terraform/provider version constraints
│   ├── providers.tf             # Provider configuration, if present
│   ├── main.tf                  # Root module composition
│   ├── variables.tf             # Input variables
│   ├── outputs.tf               # Infrastructure outputs
│   ├── terraform.tfvars         # Local environment values; do not commit secrets
│   └── modules/
│       ├── network/             # VPC and subnet resources
│       ├── mysql/               # Private Cloud SQL for MySQL
│       ├── autoscaling/         # Compute Engine regional MIG
│       └── gke/                 # GKE cluster and subnet ranges
├── kubernetes/                  # Kubernetes workload manifests
└── argocd/
    └── application.yaml         # Argo CD Application definition
```

> Always confirm the live tree with `find . -maxdepth 4 -type f | sort`. Do not create a file merely because it appears in this illustrative tree. The Terraform root `main.tf` currently references `network`, `mysql`, `autoscaling`, and `gke` modules.

## 7. Technology stack

| Layer | Technology | Purpose |
|---|---|---|
| Source control | GitHub | Version control and collaboration |
| CI orchestration | Jenkins | Pipeline execution and approval |
| IaC | Terraform / Google provider | GCP resource provisioning |
| Cloud | Google Cloud Platform | Network, compute, database and Kubernetes |
| Container platform | GKE | Kubernetes workload runtime |
| IaC/secret scanning | Trivy | Misconfiguration and secret detection |
| Code quality | SonarQube | Static analysis and Quality Gate |
| Plan inspection | `jq` | Assertions against Terraform plan JSON |
| GitOps | Argo CD | Kubernetes desired-state reconciliation |
| CLI | gcloud, kubectl | GCP and Kubernetes operations |

## 8. Prerequisites

### GCP

- A Google Cloud project with billing enabled.
- Permissions to enable APIs and create VPC, subnet, Compute Engine, Cloud SQL, GKE, and IAM resources.
- Quotas available in the selected region.
- A dedicated Jenkins service account or an approved Workload Identity Federation setup.
- A GCS bucket for Terraform remote state is strongly recommended.

### Jenkins agent

Install and verify:

```bash
terraform version
gcloud version
kubectl version --client
trivy --version
jq --version
git --version
```

Also configure:

- SonarQube server in **Manage Jenkins → System** with the name `sonar`.
- Sonar Scanner tool in **Manage Jenkins → Tools** with the name `sonar-scanner`.
- SonarQube webhook to Jenkins: `https://<jenkins-url>/sonarqube-webhook/`.
- GCP authentication available to the Jenkins agent.
- Network access from Jenkins to GitHub, GCP APIs, SonarQube, and the GKE API endpoint.

### Jenkins identity permissions

Grant only the permissions required by the Terraform resources and deployment workflow. Avoid Owner/Editor for routine pipeline execution. Separate infrastructure provisioning permissions from application deployment permissions where practical. Prefer short-lived credentials and Workload Identity Federation; do not store service-account private keys in the repository.

## 9. GCP preparation

Set shell variables (replace placeholders):

```bash
export PROJECT_ID="YOUR_GCP_PROJECT_ID"
export REGION="us-central1"

gcloud auth login
gcloud config set project "$PROJECT_ID"
gcloud config get-value project
gcloud auth list
```

Enable the APIs required by the resources in this project. Review the module contents and add/remove APIs as required:

```bash
gcloud services enable \
  compute.googleapis.com \
  container.googleapis.com \
  sqladmin.googleapis.com \
  servicenetworking.googleapis.com \
  iam.googleapis.com \
  cloudresourcemanager.googleapis.com \
  --project "$PROJECT_ID"
```

### Terraform variables

Review the defaults in `terraform/variables.tf`. Supply environment-specific values using a protected Jenkins credential, a non-secret variable file, or approved pipeline parameters. Do not commit passwords, service-account keys, database credentials, or production secrets.

Example local-only variable file:

```hcl
project_id             = "YOUR_GCP_PROJECT_ID"
region                 = "us-central1"
environment            = "uat"
master_authorized_cidr = "YOUR_JENKINS_EGRESS_IP/32"
```

The checked-in Jenkinsfile currently supplies `project_id` and `master_authorized_cidr` on the Terraform plan command line. Ensure the value is the actual Jenkins egress IP and restrict the GKE control-plane authorized network accordingly.

## 10. Jenkins configuration – Pipeline script

**Important: this project uses the Jenkins job's inline Pipeline script. Do not select “Pipeline script from SCM”.**

1. Sign in to Jenkins.
2. Select **New Item**.
3. Enter a job name, for example `GCP-Infracode-DevSecOps-Pipeline`.
4. Select **Pipeline**, then select **OK**.
5. Scroll to the **Pipeline** section.
6. For **Definition**, select **Pipeline script**.
7. Open the repository's [`Jenkinsfile`](Jenkinsfile) in GitHub.
8. Copy the complete contents of the Jenkinsfile.
9. Paste the contents into the Jenkins **Script** editor.
10. Save the job.
11. Select **Build Now** and open **Console Output**.

Do **not** choose **Pipeline script from SCM**. In this setup Jenkins stores and executes the Groovy pipeline definition from the job configuration. The `Git Checkout` stage inside that script separately clones the GitHub repository so the Terraform, Kubernetes, and Argo CD files are available in the workspace.

### Jenkins configuration checklist

| Setting | Value |
|---|---|
| Item type | Pipeline |
| Definition | **Pipeline script** |
| Script | Full contents of repository `Jenkinsfile` |
| Pipeline script from SCM | **Do not select** |
| Git branch checked out by pipeline | `main` |
| Repository URL | `https://github.com/prashantmukadam16/GCP-Infracode-DevSecOps.git` |
| SonarQube installation name | `sonar` |
| Sonar Scanner tool name | `sonar-scanner` |

### Before the first build

- Confirm the Jenkins agent can run Terraform, Trivy, gcloud, kubectl, jq and Git.
- Confirm `gcloud auth list` shows the intended automation identity.
- Confirm the project ID, region, cluster name and authorized CIDR are correct.
- Confirm SonarQube analysis and webhook integration work.
- Confirm `argocd/application.yaml` points to the intended repository, revision, and manifest path.
- Review Terraform plan and cost estimates before approving.

## 11. Deployment procedure

### Phase A – Clone and inspect the repository

```bash
git clone https://github.com/prashantmukadam16/GCP-Infracode-DevSecOps.git
cd GCP-Infracode-DevSecOps

git checkout main
git pull --ff-only origin main

find . -maxdepth 4 -type f | sort
```

Inspect the root Terraform configuration and all module resources before deployment:

```bash
sed -n '1,240p' terraform/main.tf
find terraform/modules -maxdepth 3 -type f -print | sort
```

### Phase B – Configure GCP authentication

Authenticate the Jenkins execution environment using the approved service account or Workload Identity Federation method. Validate:

```bash
gcloud auth list
gcloud config set project YOUR_GCP_PROJECT_ID
gcloud config get-value project
```

Do not paste credentials into the Jenkinsfile or commit them to Git.

### Phase C – Configure Terraform

From the repository root:

```bash
cd terraform
terraform init -input=false
terraform fmt -recursive -check
terraform validate
```

If using a remote GCS backend, create the bucket separately, enable versioning, apply least-privilege IAM, and configure the backend before the first shared deployment. Never store state files in a public repository.

### Phase D – Run Jenkins pipeline

1. Open the inline Pipeline job.
2. Confirm the saved script is the intended current `Jenkinsfile`.
3. Select **Build Now**.
4. Review the Git Checkout and Preflight stages.
5. Confirm Terraform validation passes.
6. Review Trivy IaC and secret scan results.
7. Confirm SonarQube Quality Gate passes.
8. Review the Terraform plan and Cloud SQL security assertions.
9. Review Trivy plan-scan report. Note that this stage is report-only in the current script.
10. Review the plan for resource replacements, deletions, public exposure, and estimated cost.
11. Approve **Infrastructure Approval** only after review.
12. Monitor Terraform Apply, GKE authentication, Argo CD installation, GitOps sync, and final verification.

### Phase E – Verify GCP resources

```bash
gcloud container clusters list --region us-central1
gcloud sql instances list
gcloud compute networks list
gcloud compute instances list
```

Review Terraform outputs:

```bash
cd terraform
terraform output
```

### Phase F – Verify GKE and Argo CD

```bash
gcloud container clusters get-credentials gke-uat \
  --region us-central1 \
  --project YOUR_GCP_PROJECT_ID

kubectl get nodes
kubectl get namespaces
kubectl get applications -n argocd
kubectl get deployments -n devops-demo
kubectl get pods -n devops-demo
kubectl get services -n devops-demo
```

Check Argo CD application details:

```bash
kubectl describe application gcp-infracode-app -n argocd
```

Expected conditions are `Synced` and `Healthy`, and the demo `nginx-deployment` should complete its rollout. Actual names and values must match the checked-in manifests and current Jenkinsfile.

### Phase G – Validate application reachability

The current NGINX demonstration service may be internal/ClusterIP depending on the Kubernetes service manifest. Do not assume it has a public IP. Inspect:

```bash
kubectl get svc -n devops-demo -o wide
kubectl get ingress -A
```

For a temporary test only, use port forwarding if appropriate:

```bash
kubectl port-forward -n devops-demo deployment/nginx-deployment 8080:80
```

Then test from the machine running the port-forward:

```bash
curl -I http://127.0.0.1:8080
```

Do not expose a production workload through an ad-hoc NodePort or unauthenticated public endpoint.

## 12. Validation and operational checks

### Terraform

```bash
cd terraform
terraform fmt -recursive -check
terraform validate
terraform plan -input=false
terraform output
```

### Kubernetes

```bash
kubectl get nodes -o wide
kubectl get pods -A
kubectl get deployments -n devops-demo
kubectl rollout status deployment/nginx-deployment -n devops-demo
kubectl get events -n devops-demo --sort-by=.lastTimestamp
```

### Argo CD

```bash
kubectl get applications -n argocd
kubectl describe application gcp-infracode-app -n argocd
kubectl logs -n argocd deployment/argocd-server --tail=100
```

### Security reports

The pipeline archives `trivy-*.json` reports where generated. Review reports before treating a green build as proof of security. A successful pipeline only means the configured gates passed; it is not a substitute for threat modeling, penetration testing, policy review, or production readiness assessment.

## 13. Security controls

- **Least privilege:** dedicated automation identities; avoid broad project Owner/Editor roles.
- **Private database:** Cloud SQL public IPv4 disabled and private VPC connectivity asserted in the Terraform plan.
- **Encrypted DB connections:** enforce `ENCRYPTED_ONLY` SSL mode in the plan validation.
- **GKE API access:** restrict authorized networks to approved administration/automation egress addresses; a single Jenkins IP is not a substitute for a complete private-cluster design.
- **IaC scanning:** Trivy scans Terraform and configuration files for HIGH/CRITICAL findings.
- **Secret scanning:** Trivy secret scanner blocks detected HIGH/CRITICAL findings.
- **Code quality:** SonarQube Quality Gate must pass.
- **Change approval:** manual approval before Terraform apply.
- **GitOps:** Kubernetes desired state is version controlled and reconciled by Argo CD.
- **Sensitive artifacts:** Terraform state and plan JSON can contain sensitive values. Restrict access, avoid public artifact retention, and remove local plan artifacts after use.
- **Supply chain:** production extension should include immutable image digests, image scanning, SBOM generation, provenance/attestation, and admission policy enforcement.

## 14. Terraform state and secrets

For a team or production-like environment:

1. Use a dedicated GCS bucket for Terraform state.
2. Enable object versioning and uniform bucket-level access.
3. Grant state access only to the Terraform automation identity and approved operators.
4. Use state locking supported by the configured backend/provider workflow.
5. Keep state, plan files, credentials, and `terraform.tfvars` out of Git.
6. Store application and database secrets in Secret Manager.
7. Prefer Workload Identity Federation or short-lived credentials over long-lived service-account keys.
8. Rotate credentials and audit access.

Terraform state and plan files may contain sensitive resource attributes even when the source configuration does not contain plaintext secrets.

## 15. Destroy procedure

**Destroying infrastructure is destructive and may cause data loss and service interruption.** Cloud SQL deletion protection, backups, state location, and environment scope must be checked before any destroy operation.

Recommended controlled process:

1. Confirm the target GCP project, Terraform workspace, environment, and backend state.
2. Notify stakeholders and obtain a separate destroy approval.
3. Take and verify database backups/exports required by the retention policy.
4. Review dependencies and identify persistent data that must be retained.
5. Inspect the destroy pipeline (`Jenkinsfile.destroy`) before executing it.
6. If Cloud SQL deletion protection is enabled, disable it through a reviewed Terraform change and apply that change first.
7. Generate and review a destroy plan.
8. Obtain explicit approval for the exact destroy plan.
9. Execute destroy in the intended environment only.
10. Verify remaining GCP resources, disks, IP addresses, snapshots, state objects, and billing.
11. Preserve or securely retire Terraform state according to policy.

Never run `terraform destroy -auto-approve` against a shared or production environment without a reviewed plan and an explicit change authorization.

## 16. Production hardening roadmap

Before describing this as a production-ready three-tier platform, implement and test the following:

### Edge and web tier
- Global/regional external Application Load Balancer as required by availability objectives.
- Cloud Armor WAF, rate limiting, TLS policy and managed certificates.
- Separate frontend deployment/service, secure headers and content security policy.
- Cloud DNS and domain ownership/validation.

### Application tier
- A real API/backend service with health probes and resource requests/limits.
- Horizontal Pod Autoscaler and cluster autoscaling.
- Workload Identity for GKE workloads.
- Kubernetes NetworkPolicy and Pod Security Admission.
- Non-root containers, read-only root filesystem, dropped Linux capabilities.
- Image pinning by digest and signed image verification.

### Data tier
- Cloud SQL HA, automated backups and point-in-time recovery.
- Private Service Access or an appropriately designed private connectivity model.
- Secret Manager and database credential rotation.
- Database IAM/authentication where supported and least-privilege SQL grants.
- Restore drills and documented RPO/RTO.

### Platform, security and operations
- Private GKE nodes/control plane and controlled egress.
- Cloud NAT or private package/artifact access where required.
- Artifact Registry with vulnerability scanning and immutable release tags.
- Cloud Logging, Cloud Monitoring, alerting, dashboards and SLOs.
- Centralized audit logs and retention policies.
- Binary Authorization/admission controls and policy-as-code.
- Argo CD RBAC, SSO, TLS, repository credential management and HA.
- Separate dev/UAT/prod projects and isolated state backends.
- Backup, regional DR, failover and rollback exercises.
- Cost budgets, quota monitoring and lifecycle policies.

## 17. Troubleshooting

| Symptom | Checks |
|---|---|
| `terraform init` fails | Check provider registry connectivity, backend configuration, Terraform version and credentials |
| API not enabled | Confirm required Google APIs are enabled in the intended project |
| Permission denied | Check the Jenkins identity and grant only the missing required permissions |
| Trivy IaC stage fails | Review `trivy-iac.json`, remediate the finding, and document any approved exception |
| Trivy secret scan fails | Remove the secret from source/history, rotate it, and use Secret Manager/Jenkins credentials |
| SonarQube Quality Gate times out | Check Jenkins webhook URL, SonarQube server configuration, scanner tool name and network connectivity |
| Terraform plan assertion fails | Inspect Cloud SQL public IP, SSL mode, authorized networks and VPC reference in plan JSON |
| GKE credentials fail | Check cluster name, region, project, IAM permissions and authorized control-plane CIDR |
| Argo CD app is OutOfSync | Check repository URL, revision, path, manifest validity and Argo CD repo access |
| Argo CD app is Degraded | Inspect application events, pod status, image pulls, probes, quotas and logs |
| NGINX rollout fails | Run `kubectl describe deployment`, `kubectl get pods`, and inspect container logs/events |

## 18. Contributions

Contributions are welcome. Please:

1. Create a feature branch.
2. Make focused changes and include documentation.
3. Run Terraform formatting and validation.
4. Review Trivy and SonarQube findings.
5. Open a pull request with a summary, testing evidence, and any infrastructure/cost impact.

---

## Author

**Prashant Mukadam**  
GCP | DevSecOps | Terraform | Jenkins | Kubernetes | GKE | Argo CD

If this project helps your learning or implementation, consider giving the repository a ⭐ on GitHub.

## License

Add a license file before presenting this repository as open source. Until a license is added, the repository's reuse and redistribution terms are not explicitly granted.
