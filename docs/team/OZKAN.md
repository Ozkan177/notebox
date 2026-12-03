# Özkan'ın görevleri (Google Cloud + Entra ID)

Önce `CLAUDE.md`'yi oku. Bu dosya sadece Özkan'ın işlerini listeler. Sahibi olduğun yerler: `backend/`, `infra/bootstrap/gcp/`, `infra/gcp/`, `infra/entra/`, `.github/workflows/gcp.yml`, `.github/workflows/checks.yml`, `docs/architecture.md`. İkbal'in klasörlerine (`frontend/`, `functions/`, `infra/aws/`, `infra/bootstrap/aws/`, `aws.yml`) dokunma.

Bir aşama bitince dur ve Özkan'a şunları söyle: ne çalışıyor, nasıl test eder, **İkbal'e neyi iletmesi gerekiyor**, sırada ne var.

## Aşama 0: Hazırlık (3 Aralık)

Özkan'ın elle yapacakları (adım adım anlat):
- [ ] GCP projesi aç, billing bağla, **Billing → Budgets: 5 USD** uyarısı kur
- [ ] `entra.microsoft.com` → App registrations sayfasında "New registration" açılabiliyor mu bak. Açılmıyorsa hemen söyle, plan B konuşulacak.
- [ ] GitHub'da `Ozkan177/notebox` reposunu aç, İkbal'i collaborator ekle, branch protection: main'e PR zorunlu, 1 onay
- [ ] Lokal araçlar: `terraform`, `gcloud`, `az`, `docker`, `python 3.12`, `node 20+`, `git`. Eksik olanları `winget` ile kurdur.
- [ ] `gcloud auth login` ve `gcloud auth application-default login`

Senin yapacakların:
- [ ] Repo iskeleti: CLAUDE.md'deki klasör yapısı, boş README başlıkları, `.gitignore` (Terraform, Python, Node, `.env`), `docs/team/` dosyaları
- [ ] `checks.yml`: gitleaks + `pytest` + `npm run build` + `terraform fmt -check`. Henüz olmayan klasörler için adımlar `if: hashFiles(...)` ile atlansın.
- [ ] İlk commit, push, İkbal'in klonlayabildiğini kontrol et

**İkbal'e ilet:** repo daveti, GCP proje ID'si.

## Aşama 1: Bootstrap (3-4 Aralık)

- [ ] `infra/bootstrap/gcp`: gerekli API'leri aç (run, firestore, artifactregistry, secretmanager, iamcredentials, sts), state bucket `notebox-tfstate-<proje-id>` (versioning açık, public access kapalı), Workload Identity pool + GitHub provider (`attribute_condition` sadece bu repo), CI servis hesabı ve rolleri
- [ ] Lokal state ile `plan` → Özkan onayı → `apply` → `terraform init -migrate-state` ile state'i bucket'a taşı
- [ ] GitHub variables: `GCP_PROJECT_ID`, `GCP_REGION`, `GCP_WIF_PROVIDER`, `GCP_CI_SERVICE_ACCOUNT`

**İkbal ile 30 dk görüşme:** CLAUDE.md'deki sözleşme tablosunu birlikte doldurun, PR ile commit'le.

## Aşama 2: GCP çekirdek ve Entra (5-7 Aralık)

- [ ] `infra/gcp`: Firestore (Native, `(default)`), Artifact Registry, `notebox-api` servis hesabı, Cloud Run (placeholder image, min 0, max 2, unauthenticated invoke açık çünkü auth uygulama içinde), Secret Manager'da `notebox-callback-key` (değer yok), servis hesabına secret accessor ve Firestore user rolleri
- [ ] State bucket'ında İkbal'in Google hesabına ve AWS workflow'unun kullanacağı CI servis hesabına `roles/storage.objectViewer`
- [ ] Output: `api_url`, `api_service_account_unique_id`
- [ ] `backend/`: FastAPI. `/health`, `GET /notes`, `POST /notes` (presigned kısmı Aşama 3'te; şimdilik Firestore'a yazsın), JWT doğrulama (PyJWT + JWKS cache), CORS. Sözleşmedeki JSON formatına birebir uy.
- [ ] Testler: JWT doğrulama (sahte anahtarla imzalanmış token), endpoint'ler (Firestore mock'lu)
- [ ] `Dockerfile` (python:3.12-slim, uvicorn, port `$PORT`), ilk image'ı lokalden push edip Cloud Run'a deploy et
- [ ] `infra/entra` (azuread provider, `az login --allow-no-subscriptions`): tek app registration, SPA redirect URI'leri (`http://localhost:5173` + CloudFront domain değişkeni), `access_as_user` scope, `requested_access_token_version = 2`. State: GCS bucket'ında `entra/` prefix. azuread çalışmazsa portaldan elle oluştur ve README'ye yaz.
- [ ] İkbal'i tenant'a kullanıcı ya da guest olarak ekle, demo için bir test kullanıcısı aç
- [ ] GitHub variables: `ENTRA_TENANT_ID`, `ENTRA_CLIENT_ID`, `API_URL`

**İkbal'e ilet:** Cloud Run URL, Entra tenant ID ve client ID, servis hesabı unique ID, giriş yapacağı kullanıcı bilgisi.
**İkbal'den al:** CloudFront domain (Entra redirect URI için), AWS hesap ID.

**8 Aralık, Entegrasyon 1:** CloudFront'taki sitede giriş yapılıp boş liste görülüyor mu? Görülmüyorsa önce CORS ve token `aud` değerine bak.

## Aşama 3: Upload ve callback (8-9 Aralık)

- [ ] `POST /notes`: Google ID token al (audience `notebox-aws`), `sts.assume_role_with_web_identity` ile `notebox-gcp-uploader` rolüne geç, `generate_presigned_post` (koşullar sözleşmede). Rol credential'ını süresi dolana kadar cache'le.
- [ ] `GET /notes/{id}/download`: presigned GET
- [ ] `POST /internal/processed`: HMAC ve timestamp doğrulama, notu güncelle. Anahtar Secret Manager'dan env olarak bağlansın (`secret_key_ref`).
- [ ] Callback anahtarını üret: `openssl rand -hex 32` → `gcloud secrets versions add notebox-callback-key --data-file=-`. Değeri hiçbir dosyaya yazma.
- [ ] Testler: HMAC doğru/yanlış/eski timestamp
- [ ] `gcp.yml`: PR'da plan + yorum, main'de apply + image build/push + `gcloud run deploy` + `/health` smoke testi

**İkbal'e ilet:** callback anahtarı (sadece özel kanaldan), rol geçişinde hata varsa AWS tarafındaki trust policy için tam hata mesajı.

**10 Aralık, Entegrasyon 2:** PDF yükle → Lambda → not `ready`. Ardından deneme PR'ı açıp plan yorumunu ve merge sonrası deploy'u görün.

## Aşama 4: Teslim (11-13 Aralık)

- [ ] `docs/architecture.md`: Mermaid diyagramı, PNG'si README'de
- [ ] README: proje fikri, diyagram, GCP + Entra bölümleri, deploy adımları, güvenlik, elle oluşturulanlar. İkbal'in bölümlerini birleştir.
- [ ] GCP Billing raporundan maliyet ekran görüntüsü
- [ ] Videonun 1. ve 2. bölümü (fikir + diyagram, canlı demo). Demo sırasında reklam engelleyiciyi kapat, yoksa GA4 event'i görünmez.
- [ ] Teams'e ara sürüm yükle (12 Aralık), final teslim (13 Aralık)
- [ ] Video sonrası `terraform destroy` (`infra/gcp` ve `infra/entra`). Bootstrap ve state bucket kalabilir.
