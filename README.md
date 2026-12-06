# NoteBox

Multi-cloud lecture-note sharing app (term project).

**Live:** https://d1isej2f66ltvd.cloudfront.net (sign-in limited to our Entra tenant) · **API:** https://notebox-api-qnvglmdz2a-uc.a.run.app/health

## 1. Project idea

Students sign in with their Microsoft account, upload lecture-note PDFs and download notes uploaded by classmates.
When a PDF is uploaded, an AWS Lambda function reads its page count, file size and a short text preview from the
first page and reports the result to the API on Google Cloud. The note card then changes from *processing* to *ready*.

The app is deliberately small. The point of the project is the cloud architecture: two cloud providers that each host
real components and talk to each other, Microsoft Entra ID as identity provider, everything in Terraform, and
deployments through GitHub Actions without long-lived credentials.

## 2. Architecture

![NoteBox architecture](docs/architecture.png)

Mermaid source and the numbered request flow: [docs/architecture.md](docs/architecture.md).

## 3. Which component runs where, and why

| Component | Cloud | Service | Why |
|---|---|---|---|
| Backend API | Google Cloud | Cloud Run (`notebox-api`), Python 3.12, FastAPI | Scales to zero (min 0 instances), so it costs nothing while idle; container image, no servers to manage |
| Database | Google Cloud | Firestore Native, `(default)` database, `notes` collection | Serverless document store with a free tier; fits the small note objects |
| Container images | Google Cloud | Artifact Registry (`notebox`) | Same region as Cloud Run; a cleanup policy keeps only the latest images (0.5 GB free tier) |
| API secret | Google Cloud | Secret Manager (`notebox-callback-key`) | Injected into Cloud Run as an env var from the secret, never stored in code or Terraform |
| Identity | Microsoft | Entra ID app registration `NoteBox` | Students already have Microsoft accounts; the API validates Entra v2 access tokens |
<!-- İkbal: AWS rows (CloudFront + S3 web, S3 uploads, Lambda, Secrets Manager, GA4) -->

**Why AWS + Google Cloud and not Azure:** we could not get an Azure for Students subscription and the normal Azure
free trial had already been used. AWS and Google Cloud both have usable free tiers, and each of us owns one account,
so the free tiers are split and each person manages their own cloud. Entra ID does not need an Azure subscription:
the directory that came with an old Azure account still exists and app registrations are free. Entra is used only as
the identity provider; the two hosting clouds are AWS and Google Cloud.

## 4. Cross-cloud communication

### 4.1 GCP → AWS (Cloud Run → S3 presigned URLs via web identity federation)

Cloud Run needs to sign S3 upload and download URLs, but no AWS access key is stored on GCP.

1. Cloud Run asks the metadata server for a Google-signed ID token of its service account
   `notebox-api@notebox-516612.iam.gserviceaccount.com`, with audience `notebox-aws`.
2. It calls `sts:AssumeRoleWithWebIdentity` (an unsigned call, no AWS credentials needed) for
   `arn:aws:iam::279160393084:role/notebox-gcp-uploader`.
3. The role's trust policy accepts the built-in `accounts.google.com` federated principal only if
   `accounts.google.com:sub` equals the service account's unique ID (`112188711984406241192`) and
   `accounts.google.com:oaud` equals `notebox-aws`.
4. STS returns credentials valid for one hour. The API caches them until five minutes before expiry and uses them to
   create a presigned POST (`uploads/{noteId}.pdf`, `application/pdf`, 1 B to 10 MB, 5 minutes) or a presigned GET
   (5 minutes). The role can only `PutObject`/`GetObject` under `uploads/`.

Code: [`backend/app/storage.py`](backend/app/storage.py). The fallback in the plan (an IAM user key in Secret Manager)
was not needed.

### 4.2 AWS → GCP (Lambda → signed callback to Cloud Run)
<!-- İkbal -->

The API side ([`backend/app/callback.py`](backend/app/callback.py)) recomputes
`hex(HMAC_SHA256(key, "<X-Timestamp>.<raw body>"))` with the key from Secret Manager, compares it in constant time,
and rejects missing headers, bad signatures and timestamps more than 300 s away with `401`.

## 5. Deployment

### 5.1 Prerequisites

- Terraform >= 1.10, Google Cloud SDK, Azure CLI, AWS CLI, Docker, Python 3.12, Node 20+
- A GCP project with billing (`notebox-516612`), an AWS account (`279160393084`), an Entra tenant
- Logins (done by a person, never by CI):
  `gcloud auth login`, `gcloud auth application-default login`, `az login --tenant <tenant-id> --allow-no-subscriptions`, `aws configure sso`

### 5.2 Bootstrap

Each cloud has a small bootstrap stack (`infra/bootstrap/*`) that creates the Terraform state bucket and the GitHub OIDC trust.
It was **applied once from a laptop because CI cannot authenticate before the OIDC trust exists**. After the first apply the
local state was moved into the bucket it had just created.

GCP (`infra/bootstrap/gcp`):

```sh
cd infra/bootstrap/gcp
terraform init && terraform plan -out=tfplan && terraform apply tfplan   # local state
cp backend.tf.example backend.tf
terraform init -migrate-state                                          # state -> gs://notebox-tfstate-notebox-516612/bootstrap/gcp
```

It enables the required APIs, creates the versioned private state bucket, a Workload Identity pool/provider that only
accepts tokens from `Ozkan177/notebox`, and the `notebox-github-ci` service account used by the GCP workflow.

AWS (`infra/bootstrap/aws`):
<!-- İkbal -->

### 5.3 Stack order: gcp → aws → entra

| Stack | State | What it creates | Inputs from other stacks |
|---|---|---|---|
| `infra/gcp` | `gs://notebox-tfstate-notebox-516612/gcp` | Firestore, Artifact Registry, `notebox-api` service account, Cloud Run (placeholder image), Secret Manager secret (no value), IAM | AWS account ID (bucket and role names are deterministic), Entra IDs, CloudFront domain |
| `infra/aws` | S3 (see İkbal's section) | CloudFront + web bucket, uploads bucket, uploader role, Lambda | Service account unique ID, Cloud Run URL |
| `infra/entra` | `gs://notebox-tfstate-notebox-516612/entra` | App registration, `access_as_user` scope, SPA redirect URIs, admin consent | CloudFront domain |

Cross-stack values are plain variable defaults (they are not secrets and they do not change), so there is no dependency
cycle. Order for a fresh setup:

```sh
cd infra/gcp   && terraform init && terraform apply   # outputs api_url, api_service_account_unique_id
cd infra/aws   && terraform init && terraform apply   # outputs cloudfront_domain (see İkbal's section)
cd infra/entra && terraform init && terraform apply   # outputs client_id
# put client_id and cloudfront_domain into infra/gcp/variables.tf and apply infra/gcp again (CORS + JWT audience)
gcloud secrets versions add notebox-callback-key --data-file=<file with the key>   # see section 6
```

Cloud Run is created with Google's placeholder image and `ignore_changes` on the image; the real image is deployed by CI.

### 5.4 GitHub Actions variables

Repository **variables** (not secrets; GitHub secrets are empty):

| Variable | Value |
|---|---|
| `GCP_PROJECT_ID` | `notebox-516612` |
| `GCP_REGION` | `us-central1` |
| `GCP_WIF_PROVIDER` | `projects/240023021978/locations/global/workloadIdentityPools/github/providers/github` |
| `GCP_CI_SERVICE_ACCOUNT` | `notebox-github-ci@notebox-516612.iam.gserviceaccount.com` |
| `ENTRA_TENANT_ID` | `8373201c-b53f-4f69-9404-48f5cc68945b` |
| `ENTRA_CLIENT_ID` | `3503af23-c1cb-4d42-b501-2132293caf76` |
| `API_URL` | `https://notebox-api-qnvglmdz2a-uc.a.run.app` |
| `AWS_ACCOUNT_ID`, `AWS_REGION`, `AWS_CI_ROLE_ARN`, `WEB_BUCKET`, `CLOUDFRONT_DISTRIBUTION_ID`, `GA_MEASUREMENT_ID` | see İkbal's section |

### 5.5 CI/CD

| Workflow | Trigger | What it does |
|---|---|---|
| [`checks.yml`](.github/workflows/checks.yml) | every pull request | gitleaks over the full history, backend and Lambda `pytest`, frontend `npm ci && npm run build`, `terraform fmt -check` on all stacks. Steps for folders that do not exist are skipped. All five checks are required by the `main` ruleset. |
| [`gcp.yml`](.github/workflows/gcp.yml) | PR or push to `main` touching `infra/gcp/**`, `backend/**` | PR: OIDC → Workload Identity Federation, `terraform plan`, plan posted as a PR comment. `main`: `terraform apply`, Docker build, push to Artifact Registry, `gcloud run deploy`, `/health` smoke test. |
| `aws.yml` | see İkbal's section | Runs after `gcp` succeeds on `main` (`workflow_run`) or when AWS files change |

`main` is protected by a ruleset: pull request with one approval from the other member, all checks green, no force
pushes, no deletion, no bypass.

## 6. Created manually (and why)

| What | Who | Why it is not in Terraform |
|---|---|---|
| GCP budget alert (`notebox-budget`, 200 TRY ≈ 5 USD, 50/90/100 %) | Özkan | Created in the console before any Terraform existed; the billing account is in TRY |
| First apply of `infra/bootstrap/gcp` and state migration | Özkan | CI cannot authenticate before the OIDC trust exists |
| `notebox-callback-key` secret **value** | Özkan (GCP), İkbal (AWS) | Terraform only creates the secret; a value in Terraform would end up in the state file. Generated locally, added with `gcloud secrets versions add`, shared over a private channel. Rotated on 6 Dec 2026 after the first value was pasted into a chat; version 1 is disabled. |
| Entra users: `demo@…` (demo account), `e2e@…` (automated browser test) and a guest invitation for İkbal | Özkan | Created with `az ad user create` / Graph invitations; a password in Terraform would be stored in the state. Users must register MFA (tenant security defaults). |
| Read access for İkbal's Google account on the GCP state bucket | Özkan | Granted with `gcloud storage buckets add-iam-policy-binding` so his e-mail address is not published in this public repository |
| GitHub repository, collaborator, `main` ruleset, repository variables | Özkan | Created with `gh`; GitHub itself is not managed by Terraform in this project |
<!-- İkbal: AWS budget, first apply of infra/bootstrap/aws, AWS secret value, GA4 property -->

## 7. Cost
<!-- İkbal merges: estimate table + real cost screenshots from both accounts -->

## 8. Contributions

| Member | Student No | Contribution |
|---|---|---|
| Özkan Damdelen | 20220808057 | GCP (Cloud Run API, Firestore, Secret Manager), Entra ID, GCP Terraform and workflow, checks workflow, architecture diagram |
| Muhammed İkbal Ceyhan | 20220808037 | AWS (S3, CloudFront, Lambda, Secrets Manager), frontend with MSAL and GA4, AWS Terraform and workflow, demo video |

## 9. Demo video
<!-- İkbal -->

## 10. Security

**Where the secrets are.** The only shared secret is the HMAC callback key. It lives in Google Secret Manager
(`notebox-callback-key`, read by the `notebox-api` service account only, injected into Cloud Run as an env var) and in
AWS Secrets Manager (`notebox/callback-key`, read by the Lambda role only). It is not in the repository, in Terraform
code or state, in GitHub, or in any issue or PR. GitHub repository secrets are empty.

**No long-lived cloud credentials.**
- GitHub Actions → GCP: GitHub OIDC token → Workload Identity Federation → `notebox-github-ci`. The provider's
  `attribute_condition` only accepts `assertion.repository == 'Ozkan177/notebox'`. No JSON key exists.
- GitHub Actions → AWS: GitHub OIDC → IAM role `notebox-github-ci`, trust limited to this repository's pull requests
  and `main`.
- Cloud Run → AWS: Google ID token → `AssumeRoleWithWebIdentity` (section 4.1).
- Cloud Run → Firestore / Secret Manager: its own service account; no keys.

**API authentication.**
- `GET/POST /notes` and downloads require an Entra v2 access token. The API checks the signature against the tenant's
  JWKS (cached), `iss`, `aud` (= client ID), `exp` and the `access_as_user` scope.
- `/internal/processed` accepts only HMAC-signed requests with a fresh timestamp.
- Cloud Run allows unauthenticated invocation on purpose, because both checks happen in the app.
- CORS allows only the CloudFront domain and `http://localhost:5173`.
- The Entra app is single-tenant.

**Storage.** Both S3 buckets block public access. The web bucket is readable only by the CloudFront distribution
(OAC). Uploads and downloads use presigned URLs that expire after 5 minutes. Uploads are limited to PDF and 10 MB.

**Repository hygiene.**
- `.gitignore` covers `.env`, `*.tfvars`, state files, `.terraform/` and key files.
- gitleaks scans the full git history on every pull request.
- Every change goes through a reviewed pull request.

**Known trade-offs.** The CI identities are broader than strictly necessary, to keep the project small:
- `notebox-github-ci` on GCP has `projectIamAdmin` and `serviceAccountAdmin` so Terraform can manage IAM.
- The AWS CI role may manage any `notebox-*` IAM role.

Both can only be used from this repository's `main` branch and pull requests.

## Repository layout

| Path | Owner | Content |
|---|---|---|
| `backend/` | Özkan | FastAPI on Cloud Run |
| `frontend/` | İkbal | Vite + React + MSAL |
| `functions/pdf_processor/` | İkbal | Lambda (PDF metadata) |
| `infra/bootstrap/gcp/`, `infra/gcp/`, `infra/entra/` | Özkan | Terraform |
| `infra/bootstrap/aws/`, `infra/aws/` | İkbal | Terraform |
| `.github/workflows/checks.yml`, `gcp.yml` | Özkan | CI/CD |
| `.github/workflows/aws.yml` | İkbal | CI/CD |
| `docs/` | shared | Architecture and team notes |
