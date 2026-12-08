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
| Web front end | AWS | CloudFront + private S3 bucket `notebox-web-279160393084` (Origin Access Control) | Static React build; CloudFront gives HTTPS on a default domain and has an always-free allowance; the bucket is never public |
| File storage | AWS | Private S3 bucket `notebox-uploads-279160393084` (`uploads/`, `processed/`) | Browser uploads and downloads go straight to S3 with presigned URLs, so files never pass through the API |
| Event-driven function | AWS | Lambda `notebox-pdf-processor`, Python 3.12, arm64, triggered by S3 `ObjectCreated` on `uploads/*.pdf` | Runs only when a PDF arrives (not an HTTP call); always-free monthly allowance; reads page count, size and a text preview with `pypdf` |
| Lambda secret | AWS | Secrets Manager (`notebox/callback-key`) | Holds the HMAC key for the callback to the API; read only by the Lambda role, cached per container |
| Analytics | Google | Google Analytics 4 (`G-XDVVVBNTVT`) on the front end | Page views plus the custom events `upload_note` (`course`, `size_kb`) and `download_note` (`course`) |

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

1. The browser's presigned POST puts the PDF at `uploads/{noteId}.pdf`. The S3 bucket notification (prefix `uploads/`,
   suffix `.pdf`) invokes `notebox-pdf-processor` asynchronously.
2. The Lambda reads the object and extracts the page count, the size in bytes and the first 300 characters of the first
   page's text. A PDF that cannot be read is reported as `status: "failed"` with the error message instead of being retried
   forever.
3. It serialises the result **once** (`{"noteId","status","pageCount","sizeBytes","preview","error"}`, compact JSON),
   writes these bytes to `processed/{noteId}.json` and POSTs the same bytes to `<API_URL>/internal/processed` with the
   headers `X-Timestamp` (Unix seconds) and `X-Signature` = `hex(HMAC_SHA256(key, "<timestamp>.<body>"))`.
4. The key is read from AWS Secrets Manager (`notebox/callback-key`) on the first invocation, stripped of whitespace and
   cached for the life of the container. If the API answers `401` (for example after a key rotation), the Lambda reloads
   the key from Secrets Manager and retries once, so a rotation needs no restart.
5. A non-2xx answer raises an error, so S3's asynchronous invocation retries it (up to two more times).

The Lambda role can only read `uploads/*`, write `processed/*`, read that one secret and write its own log group, so the
function cannot write to `uploads/` and trigger itself. Code: [`functions/pdf_processor/handler.py`](functions/pdf_processor/handler.py);
the unit tests use a test vector shared with the API tests, so both sides provably sign the same bytes.

The API side ([`backend/app/callback.py`](backend/app/callback.py)) recomputes
`hex(HMAC_SHA256(key, "<X-Timestamp>.<raw body>"))` with the key from Secret Manager, compares it in constant time,
and rejects missing headers, bad signatures and timestamps more than 300 s away with `401`.

## 5. Deployment

### 5.1 Prerequisites

- Terraform >= 1.10, Google Cloud SDK, Azure CLI, AWS CLI, Docker, Python 3.12, Node 20+
- A GCP project with billing (`notebox-516612`), an AWS account (`279160393084`), an Entra tenant
- Logins (done by a person, never by CI):
  `gcloud auth login`, `gcloud auth application-default login`, `az login --tenant <tenant-id> --allow-no-subscriptions`, `aws login`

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

```sh
cd infra/bootstrap/aws
cp terraform.tfvars.example terraform.tfvars                          # budget_email (git-ignored)
terraform init && terraform apply                                     # local state
cp backend.tf.example backend.tf                                      # fill in the account ID
terraform init -migrate-state                                         # state -> s3://notebox-tfstate-279160393084/bootstrap/aws
```

It creates the versioned, encrypted, private state bucket `notebox-tfstate-279160393084` (locking with `use_lockfile`,
no DynamoDB table), the GitHub OIDC provider, the IAM role `notebox-github-ci` and the `notebox-monthly` budget (USD 5).

- **Trust policy.** It accepts only `aud = sts.amazonaws.com` and a `sub` for this repository's pull requests or `main`.
  Repositories created after 15 July 2026 receive GitHub's *immutable* subject claim
  (`repo:Ozkan177@167239510/notebox@1482121476:...`), so the trust policy lists both that format and the classic one.
  Our first CI run failed with `Not authorized to perform sts:AssumeRoleWithWebIdentity` until this was added.
- **Permissions.** Limited to `notebox-*` resources where AWS supports resource-level scoping.
- **Deny statements.** The role cannot change itself, the OIDC provider or the state bucket's policy, versioning and
  lifecycle.

The AWS account is on the new Free plan and its home region is `eu-north-1`; other regions are denied, so every AWS stack
uses `eu-north-1` (CloudFront, IAM and Budgets are global).

### 5.3 Stack order: gcp → aws → entra

| Stack | State | What it creates | Inputs from other stacks |
|---|---|---|---|
| `infra/gcp` | `gs://notebox-tfstate-notebox-516612/gcp` | Firestore, Artifact Registry, `notebox-api` service account, Cloud Run (placeholder image), Secret Manager secret (no value), IAM | AWS account ID (bucket and role names are deterministic), Entra IDs, CloudFront domain |
| `infra/aws` | `s3://notebox-tfstate-279160393084/aws/terraform.tfstate` | CloudFront + web bucket, uploads bucket (CORS), `notebox-gcp-uploader` role, Lambda + S3 trigger, Secrets Manager secret (no value) | Service account unique ID, Cloud Run URL |
| `infra/entra` | `gs://notebox-tfstate-notebox-516612/entra` | App registration, `access_as_user` scope, SPA redirect URIs, admin consent | CloudFront domain |

Cross-stack values are plain variable defaults (they are not secrets and they do not change), so there is no dependency
cycle. Order for a fresh setup:

```sh
cd infra/gcp   && terraform init && terraform apply   # outputs api_url, api_service_account_unique_id
bash functions/pdf_processor/build.sh                 # Lambda package (handler + pypdf) for archive_file
cd infra/aws   && terraform init && terraform apply   # outputs cloudfront_domain, cloudfront_distribution_id, web_bucket
cd infra/entra && terraform init && terraform apply   # outputs client_id
# put client_id and cloudfront_domain into infra/gcp/variables.tf and apply infra/gcp again (CORS + JWT audience)
gcloud secrets versions add notebox-callback-key --data-file=<file with the key>   # see section 6
aws secretsmanager put-secret-value --secret-id notebox/callback-key --secret-string "$KEY"   # same key, see section 6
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
| `AWS_ACCOUNT_ID` | `279160393084` |
| `AWS_REGION` | `eu-north-1` |
| `AWS_CI_ROLE_ARN` | `arn:aws:iam::279160393084:role/notebox-github-ci` |
| `WEB_BUCKET` | `notebox-web-279160393084` |
| `CLOUDFRONT_DISTRIBUTION_ID` | `E2FJ2J0DYZJAWF` |
| `GA_MEASUREMENT_ID` | `G-XDVVVBNTVT` |

### 5.5 CI/CD

| Workflow | Trigger | What it does |
|---|---|---|
| [`checks.yml`](.github/workflows/checks.yml) | every pull request | gitleaks over the full history, backend and Lambda `pytest`, frontend `npm ci && npm run build`, `terraform fmt -check` on all stacks. Steps for folders that do not exist are skipped. All five checks are required by the `main` ruleset. |
| [`gcp.yml`](.github/workflows/gcp.yml) | PR or push to `main` touching `infra/gcp/**`, `backend/**` | PR: OIDC → Workload Identity Federation, `terraform plan`, plan posted as a PR comment. `main`: `terraform apply`, Docker build, push to Artifact Registry, `gcloud run deploy`, `/health` smoke test. |
| [`aws.yml`](.github/workflows/aws.yml) | PR or push to `main` touching `infra/aws/**`, `functions/**`, `frontend/**`; after `gcp` succeeds on `main` (`workflow_run`) | PR: package the Lambda, OIDC → `notebox-github-ci`, `terraform plan`, plan posted as a PR comment. `main`: `terraform apply`, front-end build with the repository variables, S3 upload (hashed assets cached for a year, `index.html` with `no-cache`), CloudFront invalidation, smoke test of the site. No `environment:` key, because it would change the OIDC `sub` claim. |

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
| AWS budget alert `manual-5usd-alert` (USD 5, 85/100 % actual, 100 % forecast) | İkbal | Required before building anything; created in the console before Terraform existed. The bootstrap later added `notebox-monthly`, so the account has two USD 5 budgets |
| First apply of `infra/bootstrap/aws`, state migration, and the trust-policy update for the immutable `sub` claim | İkbal | The CI role cannot authenticate before it exists, and it is denied changes to itself |
| `notebox/callback-key` secret **value** in AWS | İkbal | Added with `aws secretsmanager put-secret-value`, typed with `read -s` so it is neither shown nor kept in the shell history. After the rotation on 6 Dec 2026 the Lambda was restarted by hand to drop the cached old key; since then it reloads the key by itself after a `401` |
| GA4 property `NoteBox` and web data stream | İkbal | GA4 has no official Terraform provider; the measurement ID is public and is passed to the build as a variable |
| First front-end upload to S3 + CloudFront invalidation | İkbal | Done once from a laptop so the site worked before `aws.yml` existed; every later deploy is done by CI |

## 7. Cost

Everything scales to zero or is static, so idle cost is close to nothing. Both accounts have a USD 5 budget alert.

**Estimate for the project period (December 2026)**

| Cloud | Item | Expected cost | Why |
|---|---|---|---|
| AWS | CloudFront, Lambda, CloudWatch Logs | USD 0 | Within the always-free monthly allowances (a few hundred requests, a few Lambda seconds, 7-day log retention) |
| AWS | S3 (web build + test PDFs, a few MB) | < USD 0.01 | Storage and requests are tiny |
| AWS | Secrets Manager, 1 secret | ≈ USD 0.40 / month | USD 0.40 per secret per month, prorated hourly; the only AWS item with a fixed price |
| AWS | Budgets | USD 0 | Budget alerts are free |
| GCP | Cloud Run, Firestore, Artifact Registry, Secret Manager, state bucket | ≈ USD 0 | Free tiers; Cloud Run has min 0 instances, and Artifact Registry keeps only the latest images |
| | **Total** | **< USD 1** | Far below the USD 30 limit |

The AWS account is on the Free plan, so the few cents that are not always-free are paid from the account's Free Tier
credits, not billed.

**Actual cost** (screenshots taken on 11–12 Dec 2026, because billing data arrives about a day late):

| AWS (Billing → Cost Explorer) | GCP (Billing → Reports, project `notebox-516612`) |
|---|---|
| ![AWS cost](docs/cost-aws.png) | ![GCP cost](docs/cost-gcp.png) |

## 8. Contributions

| Member | Student No | Contribution |
|---|---|---|
| Özkan Damdelen | 20220808057 | GCP (Cloud Run API, Firestore, Secret Manager), Entra ID, GCP Terraform and workflow, checks workflow, architecture diagram |
| Muhammed İkbal Ceyhan | 20220808037 | AWS (S3, CloudFront, Lambda, Secrets Manager), frontend with MSAL and GA4, AWS Terraform and workflow, demo video |

## 9. Demo video

**Link:** _added after recording (YouTube, unlisted)_

| Time | Content |
|---|---|
| 0:00–1:00 | Idea and architecture diagram |
| 1:00–5:00 | Running app: Entra sign-in, notes list from Firestore, PDF upload that triggers the Lambda, *ready* card, download, `upload_note` in GA4 Realtime |
| 5:00–9:00 | Terraform code for both clouds, one pipeline run (plan comment on a PR, deploy after merge), secrets in Google Secret Manager and AWS Secrets Manager (names only, never values) |
| 9:00–10:00 | Costs and what we would improve |

## 10. Security

**Where the secrets are.** The only shared secret is the HMAC callback key. It lives in Google Secret Manager
(`notebox-callback-key`, read by the `notebox-api` service account only, injected into Cloud Run as an env var) and in
AWS Secrets Manager (`notebox/callback-key`, read by the Lambda role only). It is not in the repository, in Terraform
code or state, in GitHub, or in any issue or PR. GitHub repository secrets are empty.

**No long-lived cloud credentials.**
- GitHub Actions → GCP: GitHub OIDC token → Workload Identity Federation → `notebox-github-ci`. The provider's
  `attribute_condition` only accepts `assertion.repository == 'Ozkan177/notebox'`. No JSON key exists.
- GitHub Actions → AWS: GitHub OIDC → IAM role `notebox-github-ci`, trust limited to this repository's pull requests
  and `main` (both the classic and the immutable `sub` format, section 5.2).
- Lambda → Cloud Run: HMAC-signed request with a timestamp (section 4.2); the Lambda has no Google credentials.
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
- The AWS CI role may manage any `notebox-*` IAM role and policy (needed for the Lambda and uploader roles). It is
  explicitly denied changes to itself, to the GitHub OIDC provider and to the state bucket's policy, versioning and lifecycle.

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
