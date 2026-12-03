# NoteBox

Multi-cloud lecture-note sharing app (term project).

> Work in progress. Sections below are filled in by the owner noted in brackets.

## 1. Project idea
<!-- Özkan -->

## 2. Architecture
<!-- Özkan: Mermaid diagram + PNG, see docs/architecture.md -->

## 3. Which component runs where, and why
<!-- GCP + Entra: Özkan. AWS: İkbal. -->

## 4. Cross-cloud communication
### 4.1 GCP → AWS (Cloud Run → S3 presigned URLs via web identity federation)
<!-- Özkan -->
### 4.2 AWS → GCP (Lambda → signed callback to Cloud Run)
<!-- İkbal -->

## 5. Deployment
### 5.1 Prerequisites
### 5.2 Bootstrap
### 5.3 Stack order: gcp → aws → entra
### 5.4 GitHub Actions variables
<!-- Özkan; AWS steps: İkbal -->

## 6. Created manually (and why)
<!-- Both: budget alerts, first bootstrap run, secret values, Entra registration if needed -->

## 7. Cost
<!-- İkbal merges: estimate table + real cost screenshots from both accounts -->

## 8. Contributions

| Member | Student No | Contribution |
|---|---|---|
| Özkan Damdelen | TBD | GCP (Cloud Run API, Firestore, Secret Manager), Entra ID, GCP Terraform and workflow, checks workflow, architecture diagram |
| Muhammed İkbal Ceyhan | 20220808037 | AWS (S3, CloudFront, Lambda, Secrets Manager), frontend with MSAL and GA4, AWS Terraform and workflow, demo video |

## 9. Demo video
<!-- İkbal -->

## 10. Security
<!-- Özkan: where secrets live, OIDC, gitleaks -->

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
