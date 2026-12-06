# Term Project: NoteBox (multi-cloud ders notu paylaşımı)

Bu dosya projenin ortak planı. Her oturumda önce bunu oku, sonra `docs/team/` altında **kiminle çalışıyorsan onun görev dosyasını** oku:
- Özkan Damdelen → `docs/team/OZKAN.md`
- Muhammed İkbal Ceyhan → `docs/team/IKBAL.md`

Kullanıcı kim olduğunu ilk mesajında söyler. Söylemezse sor.

İki kişi de Türkçe konuşur ve kısa, net cevap ister. Repodaki kod, yorumlar, README ve commit mesajları İngilizce olacak çünkü ders İngilizce.

Teslim: **13 Aralık 2026, 23:59** (Teams). Uygulama küçük kalsın. Not bulut mimarisinden geliyor ve aşağıdaki zorunlu bileşenlerden biri eksik kalırsa o bileşenin puanı tamamen gidiyor. Önce her parçayı en basit haliyle uçtan uca çalıştır, süsü sonra ekle.

## Ekip ve sahiplik

| Kişi | Bulut | Sahibi olduğu klasör ve dosyalar |
|---|---|---|
| **Özkan Damdelen** | Google Cloud + Entra ID | `backend/`, `infra/bootstrap/gcp/`, `infra/gcp/`, `infra/entra/`, `.github/workflows/gcp.yml`, `.github/workflows/checks.yml`, `docs/architecture.md` |
| **Muhammed İkbal Ceyhan** (20220808037) | AWS + GA4 | `frontend/`, `functions/pdf_processor/`, `infra/bootstrap/aws/`, `infra/aws/`, `.github/workflows/aws.yml` |
| Ortak | | `README.md` (herkes kendi bölümünü yazar), `CLAUDE.md`, `docs/team/` |

**Karışıklık çıkmaması için kurallar:**
1. Sadece kendi klasörlerinde değişiklik yap. Diğer kişinin klasöründe bir değişiklik gerekiyorsa kodu değiştirme, kullanıcıya "şunu arkadaşına ilet" diye yaz.
2. Ortak dosyalarda (README, CLAUDE.md, docs/team) sadece kendi bölümünü düzenle.
3. "Sözleşme" bölümündeki isimler, endpoint'ler ve formatlar ikisinin ortak kararıdır. Biri değiştirmek isterse önce diğerine haber verir, değişiklik ayrı bir PR ile yapılır.
4. Branch isimleri: `ozkan/<konu>` ve `ikbal/<konu>`. `main`'e doğrudan push yok. Her PR'ı diğer kişi onaylar.
5. Commit'ler küçük ve sık olsun. Katkı tablosu commit geçmişiyle uyuşmalı, herkes kendi GitHub hesabından commit atsın.

## Kesin kurallar

1. **Hiçbir secret repoya girmeyecek.** Commit geçmişi de buna dahil. `.env`, `*.tfvars` (`*.tfvars.example` hariç), `*.tfstate`, `.terraform/`, key dosyaları `.gitignore`'da olsun. Her commit'ten önce `git diff --staged` çıktısında anahtar gibi duran bir şey var mı bak. CI'da gitleaks çalışsın.
2. **`terraform apply`, `terraform destroy`, bulutta kaynak silme ve `git push --force` komutlarını kullanıcı onay vermeden çalıştırma.** `plan`, `validate`, `fmt` serbest.
3. Bulut girişlerini (`aws configure sso` / `aws configure`, `gcloud auth login`, `gcloud auth application-default login`, `az login --allow-no-subscriptions`) kullanıcı kendisi yapar. Sen sadece hangi komutu çalıştıracağını söyle.
4. Commit mesajlarına ve PR açıklamalarına **"Co-Authored-By: Claude" ya da Claude'a dair başka bir satır ekleme.**
5. Ücret çıkarabilecek kaynak kurma: NAT gateway, VM, Kubernetes, sürekli açık veritabanı, provisioned concurrency, Cloud Run min instances > 0 olmayacak.
6. Bir aşama bitince dur. Kullanıcıya neyin çalıştığını, nasıl test edeceğini, arkadaşına neyi iletmesi gerektiğini ve sıradaki adımı 3-5 satırda söyle.

## Durum ve kısıtlar

- Azure aboneliği yok (öğrenci onayı alınamadı, normal free trial kullanılmış). İki bulut **AWS ve Google Cloud**.
- Entra ID için Azure aboneliği gerekmiyor. Özkan'ın eski Azure hesabıyla gelen dizin (tenant) duruyor, app registration ücretsiz.
- Multi-cloud şartı ("en az iki sağlayıcı, her biri gerçek bir bileşen barındırır ve birbirleriyle konuşur") AWS + GCP ile karşılanıyor. Entra kimlik sağlayıcı olarak ayrıca kullanılıyor.
- GCP hesabı Özkan'da, AWS hesabı İkbal'de. Böylece free tier ikiye bölünüyor ve herkes kendi bulutunu yönetiyor.

## Uygulama fikri

**NoteBox:** Öğrenciler Microsoft hesabıyla giriş yapar, ders notu PDF'i yükler, yüklenen notları listeler ve indirir. PDF yüklenince AWS Lambda tetiklenir. Lambda sayfa sayısını, dosya boyutunu ve ilk sayfadan kısa bir metin önizlemesini çıkarır, sonucu GCP'deki API'ye bildirir. Not kartı "processing" durumundan "ready" durumuna geçer.

## Mimari

| Bileşen | Bulut | Servis | Sahibi |
|---|---|---|---|
| Web arayüzü | AWS | S3 (private) + CloudFront (OAC), Vite + React + `@azure/msal-browser` | İkbal |
| Backend API | GCP | Cloud Run (min 0), Python 3.12, FastAPI | Özkan |
| Veritabanı | GCP | Firestore Native, `(default)` DB, `notes` koleksiyonu | Özkan |
| Object storage | AWS | Private S3, `uploads/` ve `processed/` | İkbal |
| Event fonksiyonu | AWS | Lambda (Python 3.12), S3 `ObjectCreated` tetiklemesi | İkbal |
| Secrets | GCP + AWS | Google Secret Manager + AWS Secrets Manager | ikisi |
| Kimlik | Microsoft | Entra ID app registration, backend JWT doğrular | Özkan |
| Analitik | Google | GA4, custom event `upload_note` | İkbal |
| IaC | ikisi | Terraform, remote state (GCS + S3) | ikisi |
| CI/CD | GitHub | Actions + OIDC | ikisi |

Bölge: GCP `us-central1`, AWS `eu-north-1` (İkbal'in AWS hesabı yeni hesap modelinde, sadece home region `eu-north-1`'e izin veriyor).

### Bulutlar arası iletişim

1. **GCP → AWS:** Cloud Run, S3 presigned URL üretmek için AWS'ye uzun ömürlü anahtar olmadan erişir. Cloud Run servis hesabı metadata server'dan Google ID token alır (audience: `notebox-aws`), `sts:AssumeRoleWithWebIdentity` ile `notebox-gcp-uploader` rolüne geçer. Rolün trust policy'si `accounts.google.com` federated principal'ını kabul eder; koşul olarak servis hesabının unique ID'si (`accounts.google.com:sub`) ve audience (`accounts.google.com:oaud`) kontrol edilir. Koşul anahtarlarını AWS dokümanından teyit et.
   - 1 günde çalışmazsa yedek plan: sadece uploads bucket'ında `PutObject/GetObject` izni olan IAM user, access key'i GCP Secret Manager'da (`notebox-aws-uploader-key`). README'de nedeniyle yaz. Bu karar ikisinin ortak kararıdır.
2. **AWS → GCP:** Lambda işi bitirince `POST /internal/processed` çağırır, istek HMAC-SHA256 ile imzalıdır. Anahtar Lambda tarafında AWS Secrets Manager'dan, Cloud Run tarafında Google Secret Manager'dan okunur.

## Sözleşme (ikisinin ortak kararı, tek taraflı değişmez)

### İsimler

| Şey | Değer |
|---|---|
| GCP proje ID | `notebox-516612` |
| AWS hesap ID | `279160393084` |
| GitHub repo | `Ozkan177/notebox` (Özkan açar, İkbal collaborator) |
| Cloud Run servisi | `notebox-api` |
| Cloud Run servis hesabı | `notebox-api@notebox-516612.iam.gserviceaccount.com` |
| Servis hesabı unique ID | `112188711984406241192` |
| Cloud Run URL | `https://notebox-api-qnvglmdz2a-uc.a.run.app` |
| Uploads bucket | `notebox-uploads-279160393084` |
| Web bucket | `notebox-web-279160393084` |
| CloudFront domain | `d1isej2f66ltvd.cloudfront.net` |
| Cloud Run'ın üstlendiği AWS rolü | `arn:aws:iam::279160393084:role/notebox-gcp-uploader` |
| Callback secret (GCP) | `notebox-callback-key` |
| Callback secret (AWS) | `notebox/callback-key` |
| Entra tenant ID | `8373201c-b53f-4f69-9404-48f5cc68945b` |
| Entra client ID | `3503af23-c1cb-4d42-b501-2132293caf76` |
| API scope | `api://3503af23-c1cb-4d42-b501-2132293caf76/access_as_user` |
| GA4 measurement ID | `G-XDVVVBNTVT` |

**Callback anahtarı:** Özkan `openssl rand -hex 32` ile bir değer üretir, Google Secret Manager'a kendisi girer (Terraform sadece secret'ı oluşturur, değeri `gcloud secrets versions add` ile elle eklenir). Aynı değeri İkbal'e WhatsApp gibi özel bir kanaldan iletir, İkbal de AWS Secrets Manager'a `aws secretsmanager put-secret-value` ile girer. Değer hiçbir dosyaya, issue'ya, PR'a yazılmaz. README'de "secret değerleri elle girildi" diye listelenir.

### API (base: Cloud Run URL)

Tüm JSON alanları camelCase. Not nesnesi:
```json
{ "id": "string", "title": "string", "course": "string", "ownerName": "string",
  "status": "pending | ready | failed", "sizeBytes": 0, "pageCount": 0,
  "preview": "string", "createdAt": "ISO-8601", "processedAt": "ISO-8601 | null" }
```

| Endpoint | Auth | İstek | Cevap |
|---|---|---|---|
| `GET /health` | yok | | `{"status":"ok"}` |
| `GET /notes` | Bearer | | `{"notes":[Note]}` yeni → eski |
| `POST /notes` | Bearer | `{"title","course","filename"}` | `{"note":Note,"upload":{"url","fields"}}` (presigned POST, `application/pdf`, en fazla 10 MB, 5 dk) |
| `GET /notes/{id}/download` | Bearer | | `{"url"}` (presigned GET, 5 dk) |
| `POST /internal/processed` | HMAC | aşağıda | `{"ok":true}` |

- Frontend yüklemeyi `upload.url` adresine `multipart/form-data` POST ile yapar: önce `upload.fields` alanları, en son `file`.
- S3 nesne anahtarı: `uploads/{noteId}.pdf`. Lambda `noteId`'yi buradan çıkarır.
- Bearer token: Entra v2 access token, scope `access_as_user`. Backend kontrol eder: imza (JWKS), `iss`, `aud = <client-id>`, `exp`, `scp`.
- CORS (API ve uploads bucket): CloudFront domain'i ve `http://localhost:5173`.

### Lambda → API callback formatı

```
POST /internal/processed
Content-Type: application/json
X-Timestamp: <unix saniye>
X-Signature: hex(HMAC_SHA256(key, "<X-Timestamp>.<ham body>"))

{"noteId":"...","status":"ready|failed","pageCount":12,"sizeBytes":123456,"preview":"ilk 300 karakter","error":null}
```
API, 300 saniyeden eski timestamp'i ve hatalı imzayı 401 ile reddeder. Lambda ayrıca `processed/{noteId}.json` dosyasını S3'e yazar.

### GitHub Actions variables (secret değil, repo ayarlarına Özkan girer)

`GCP_PROJECT_ID`, `GCP_REGION`, `GCP_WIF_PROVIDER`, `GCP_CI_SERVICE_ACCOUNT`, `AWS_ACCOUNT_ID`, `AWS_REGION`, `AWS_CI_ROLE_ARN`, `ENTRA_TENANT_ID`, `ENTRA_CLIENT_ID`, `API_URL`, `GA_MEASUREMENT_ID`, `WEB_BUCKET`, `CLOUDFRONT_DISTRIBUTION_ID`. GitHub **secrets** içinde hiçbir şey olmamalı.

## Terraform

- Sürüm >= 1.10. AWS backend: S3, `use_lockfile = true`. GCP backend: GCS.
- **Bootstrap** (`infra/bootstrap/*`): state bucket ve GitHub OIDC güveni. Önce lokal state ile uygulanır, sonra `terraform init -migrate-state` ile kendi bucket'ına taşınır. README'de "applied once from a laptop because CI cannot authenticate before the OIDC trust exists" diye açıklanır.
- **Stack sırası:** `gcp` → `aws` → `entra`.
  - `gcp`: servis hesabı unique ID'sini ve Cloud Run URL'ini output verir. AWS rol ARN'i ve bucket adı değişken olarak verilir (isimler deterministik, döngü yok).
  - `aws`: gcp state'ini `terraform_remote_state` (gcs) ile okur. Bunun için Özkan, İkbal'in Google hesabına ve AWS CI'ın kullandığı GCP servis hesabına state bucket'ı üzerinde `roles/storage.objectViewer` verir.
  - `entra`: CloudFront domain'ini değişken olarak alır (İkbal'in ilettiği değer).
- Cloud Run Terraform'da placeholder image ile kurulur (`us-docker.pkg.dev/cloudrun/container/hello`), `lifecycle { ignore_changes = [template[0].containers[0].image] }`. Gerçek image'ı CI basar.
- Her kaynakta `project = "notebox"` etiketi/label'ı.

## CI/CD

Her bulutun kendi workflow'u var, böylece ikiniz aynı dosyayı düzenlemiyorsunuz.

- `checks.yml` (Özkan) — pull_request: gitleaks, backend ve Lambda `pytest`, frontend `npm ci && npm run build`, tüm stack'lerde `terraform fmt -check`.
- `gcp.yml` (Özkan) — `infra/gcp/**` veya `backend/**` değişince. PR'da: OIDC, `terraform plan`, plan çıktısı PR yorumu. main'de: `terraform apply`, image build + Artifact Registry push + `gcloud run deploy`, `/health` smoke testi.
- `aws.yml` (İkbal) — `infra/aws/**`, `functions/**`, `frontend/**` değişince. PR'da: OIDC (AWS + gcp state'i okumak için GCP), Lambda paketleme, `terraform plan`, plan yorumu. main'de: `workflow_run` ile `gcp.yml` başarıyla bitince ya da kendi dosyaları değişince çalışır; `terraform apply`, frontend build (`vars.*` ile), `aws s3 sync`, CloudFront invalidation.
- OIDC: AWS rol trust'ında `sub` sadece bu repo (`repo:Ozkan177/notebox:pull_request` ve `repo:Ozkan177/notebox:ref:refs/heads/main`). GCP WIF'te `attribute_condition = "assertion.repository == 'Ozkan177/notebox'"`.

## Takvim ve buluşma noktaları

| Tarih | Özkan | İkbal | Birlikte |
|---|---|---|---|
| 3-4 Ara | GCP budget alert, Entra kontrolü, repo + iskelet + `.gitignore` + `checks.yml`, `bootstrap/gcp` | AWS budget alert, `bootstrap/aws`, GA4 property | **3-4 Ara: 30 dk görüşme.** Sözleşme tablosunu doldurun. |
| 5-7 Ara | `infra/gcp`, API (`/health`, `/notes` GET/POST), JWT doğrulama, testler, `infra/entra` | `infra/aws` (web + CloudFront, uploads bucket + CORS, uploader rolü), frontend: MSAL giriş + liste + yükleme formu (API hazır olana kadar mock) | Özkan → İkbal: Cloud Run URL, client/tenant ID, SA unique ID. İkbal → Özkan: CloudFront domain, AWS hesap ID. |
| **8 Ara** | | | **Entegrasyon 1:** buluttaki sitede giriş yapılıp liste görülüyor. |
| 8-9 Ara | presigned POST/GET (rol geçişi), `/internal/processed` + HMAC, `gcp.yml` | Lambda + S3 tetiği + Secrets Manager + imzalı callback, GA4 event'leri, `aws.yml` | Callback anahtarı özel kanaldan paylaşılır. |
| **10 Ara** | | | **Entegrasyon 2:** yükleme → Lambda → `ready` → GA4 Realtime. Deneme PR'ı: plan yorumu, merge sonrası deploy. |
| 11 Ara | README: mimari diyagram, GCP + Entra bölümleri, deploy adımları, güvenlik; README'yi birleştirir | README: AWS bölümü, maliyet tahmini; videonun kurgusu | Maliyet ekran görüntüleri (herkes kendi hesabından; veri ~24 saat gecikmeli) |
| 12 Ara | Videonun uygulama demo bölümü | Videonun Terraform + pipeline bölümü, kurgu ve YouTube unlisted | Ara sürüm Teams'e yüklenir. |
| 13 Ara | `terraform destroy` gcp (video sonrası, onaylı) | `terraform destroy` aws (video sonrası, onaylı) | Final teslim |

## README içeriği

1. Proje fikri (Özkan)
2. Mimari diyagram, Mermaid + PNG (Özkan)
3. Hangi bileşen hangi bulutta ve neden; Azure aboneliği olmadığı için AWS + GCP, Entra'nın abonelik gerektirmediği (GCP/Entra kısmı Özkan, AWS kısmı İkbal)
4. Bulutlar arası iki iletişim yolu (her biri kendi tarafını)
5. Deploy adımları: ön koşullar, bootstrap, stack sırası, GitHub variables (Özkan; AWS adımlarını İkbal ekler)
6. Elle oluşturulanlar ve gerekçesi: budget alert'ler, bootstrap'ın ilk çalıştırması, secret değerleri, gerekirse Entra kaydı (ikisi)
7. Maliyet tahmini + gerçek maliyet ekran görüntüleri (İkbal birleştirir)
8. Katkı tablosu (aşağıdaki)
9. Demo videosu linki (İkbal)
10. Güvenlik: secret'lar nerede, OIDC, gitleaks (Özkan)

Katkı tablosu:

| Member | Student No | Contribution |
|---|---|---|
| Özkan Damdelen | 20220808057 | GCP (Cloud Run API, Firestore, Secret Manager), Entra ID, GCP Terraform and workflow, checks workflow, architecture diagram |
| Muhammed İkbal Ceyhan | 20220808037 | AWS (S3, CloudFront, Lambda, Secrets Manager), frontend with MSAL and GA4, AWS Terraform and workflow, demo video |

## Video akışı (en fazla 10 dakika)

1. 1 dk (Özkan): fikir ve mimari diyagram
2. 4 dk (Özkan): Entra girişi → liste (Firestore) → PDF yükleme → CloudWatch'ta Lambda logu → not `ready` → GA4 Realtime'da `upload_note`
3. 4 dk (İkbal): Terraform turu → PR'da plan yorumu → merge sonrası deploy → iki vault'taki secret'lar → OIDC
4. 1 dk (İkbal): maliyet ekranları ve geliştirme fikirleri
