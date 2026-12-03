# İkbal'in görevleri (AWS + Frontend + GA4)

Önce `CLAUDE.md`'yi oku. Bu dosya sadece Muhammed İkbal Ceyhan'ın işlerini listeler. Sahibi olduğun yerler: `frontend/`, `functions/pdf_processor/`, `infra/bootstrap/aws/`, `infra/aws/`, `.github/workflows/aws.yml`. Özkan'ın klasörlerine (`backend/`, `infra/gcp/`, `infra/entra/`, `infra/bootstrap/gcp/`, `gcp.yml`, `checks.yml`) dokunma.

Bir aşama bitince dur ve İkbal'e şunları söyle: ne çalışıyor, nasıl test eder, **Özkan'a neyi iletmesi gerekiyor**, sırada ne var.

## Aşama 0: Hazırlık (3 Aralık)

İkbal'in elle yapacakları (adım adım anlat):
- [ ] AWS hesabı. Root kullanıcıyla sadece şunlar yapılır: MFA aç, **Billing → Budgets: 5 USD** uyarısı kur, IAM Identity Center ya da admin yetkili bir IAM kullanıcısı oluştur. Root için access key açılmaz.
- [ ] `aws configure sso` (ya da `aws configure`) ile lokal giriş, bölge `eu-central-1`
- [ ] Özkan'ın repo davetini kabul et, `git clone`
- [ ] Lokal araçlar: `terraform`, `aws`, `gcloud` (sadece gcp state'ini okumak için), `node 20+`, `python 3.12`, `git`. Eksik olanları `winget` ile kurdur.
- [ ] `gcloud auth application-default login` (Özkan state bucket'ına okuma izni verdikten sonra lazım olacak)
- [ ] GA4: analytics.google.com'da property ve web data stream aç, measurement ID'yi (`G-...`) not et

**Özkan'a ilet:** AWS hesap ID, GA4 measurement ID.

## Aşama 1: Bootstrap (3-4 Aralık)

- [ ] `infra/bootstrap/aws`: state bucket `notebox-tfstate-<hesap-id>` (versioning, public access block, şifreleme), GitHub OIDC provider (`token.actions.githubusercontent.com`), CI rolü `notebox-github-ci` (trust: sadece `repo:Ozkan177/notebox:pull_request` ve `repo:Ozkan177/notebox:ref:refs/heads/main`). Yetkiler projeye yetecek kadar; zaman kısaysa geniş tut ama README'de belirt.
- [ ] `aws_budgets_budget` da burada olsun (5 USD)
- [ ] Lokal state ile `plan` → İkbal onayı → `apply` → `terraform init -migrate-state`

**Özkan'a ilet:** `AWS_CI_ROLE_ARN`, `AWS_ACCOUNT_ID`, `AWS_REGION` (GitHub variables'a Özkan girecek).

**Özkan ile 30 dk görüşme:** sözleşme tablosunu birlikte doldurun.

## Aşama 2: AWS çekirdek ve frontend (5-7 Aralık)

- [ ] `infra/aws`:
  - `notebox-web-<hesap-id>` private bucket + CloudFront (OAC, default root `index.html`, SPA için 403/404 → `/index.html`)
  - `notebox-uploads-<hesap-id>` private bucket, public access block, CORS (POST/GET; origin CloudFront domain + `http://localhost:5173`)
  - `notebox-gcp-uploader` rolü: trust `accounts.google.com`, `sts:AssumeRoleWithWebIdentity`, koşul servis hesabı unique ID'si ve audience `notebox-aws` (değerler gcp state'inden `terraform_remote_state` ile). İzin: uploads bucket'ında sadece `s3:PutObject` ve `s3:GetObject`.
  - Output: `cloudfront_domain`, `cloudfront_distribution_id`, `web_bucket`, `uploads_bucket`
- [ ] `frontend/`: Vite + React + TypeScript.
  - MSAL ile giriş/çıkış, `acquireTokenSilent`, scope `api://<client-id>/access_as_user`
  - Not listesi (durum rozeti; `pending` notlar için 3 sn'de bir yenile), yükleme formu (başlık, ders, PDF, 10 MB kontrolü), indirme butonu
  - API hazır olana kadar küçük bir mock kullan, sözleşmedeki JSON formatına birebir uy
  - Env: `VITE_API_URL`, `VITE_ENTRA_CLIENT_ID`, `VITE_ENTRA_TENANT_ID`, `VITE_GA_MEASUREMENT_ID`, `.env.example` ile
- [ ] İlk deploy'u lokalden yap: `npm run build` → `aws s3 sync dist/ s3://...` → invalidation

**Özkan'a ilet:** CloudFront domain, distribution ID, web bucket adı.
**Özkan'dan al:** Cloud Run URL, Entra tenant ID ve client ID, servis hesabı unique ID, giriş kullanıcısı.

**8 Aralık, Entegrasyon 1:** CloudFront'taki sitede giriş yapılıp liste görülüyor mu?

## Aşama 3: Lambda, secrets, GA4, CI (8-9 Aralık)

- [ ] `functions/pdf_processor/`: Python 3.12, `pypdf`. Sözleşmedeki adımlar: dosyayı indir, sayfa sayısı + boyut + ilk 300 karakter, `processed/{noteId}.json` yaz, HMAC imzalı callback gönder, hata olursa `status=failed`. Secret'ı ilk çağrıda Secrets Manager'dan al ve cache'le.
- [ ] Testler: örnek bir PDF ile metadata çıkarma, HMAC imzasının sözleşmedeki formata uyduğunu kontrol eden test (Özkan'ın backend testiyle aynı örnek değerleri kullanın)
- [ ] `infra/aws`: Lambda (zip CI'da `pip install -t build/` ile hazırlanır, `archive_file`), S3 bildirimi (`ObjectCreated`, prefix `uploads/`, suffix `.pdf`), `aws_lambda_permission`, Secrets Manager'da `notebox/callback-key` (değer yok), Lambda rolüne bu secret'ı okuma + bucket okuma/yazma + CloudWatch log izni, Lambda env: `API_URL`, `SECRET_ID`. Timeout 30 sn, memory 256 MB.
- [ ] Callback anahtarını Özkan'dan özel kanaldan al: `aws secretsmanager put-secret-value --secret-id notebox/callback-key --secret-string ...`. Değeri hiçbir dosyaya yazma. Komutu çalıştırdıktan sonra terminal geçmişinden sil.
- [ ] GA4: `gtag.js`, başarılı yüklemede `upload_note` (`course`, `size_kb`), indirmede `download_note`
- [ ] `aws.yml`: PR'da OIDC (AWS + gcp state okuma için GCP), Lambda paketleme, plan + yorum. main'de `workflow_run` (gcp.yml başarılı) veya kendi dosyaları değişince: apply, frontend build (`vars.*`), `s3 sync`, invalidation.
- [ ] GitHub variables için Özkan'a ilet: `WEB_BUCKET`, `CLOUDFRONT_DISTRIBUTION_ID`, `GA_MEASUREMENT_ID`

**10 Aralık, Entegrasyon 2:** PDF yükle → CloudWatch'ta Lambda logu → not `ready` → GA4 Realtime'da `upload_note`. Deneme PR'ı: plan yorumu, merge sonrası deploy.

## Aşama 4: Teslim (11-13 Aralık)

- [ ] README: AWS bölümü, bulutlar arası iletişimin AWS tarafı, maliyet tahmini tablosu (iki bulut), maliyet ekran görüntülerini birleştir
- [ ] AWS Billing → Cost Explorer ekran görüntüsü
- [ ] Videonun 3. ve 4. bölümü (Terraform + pipeline + secrets + OIDC, maliyet ve geliştirmeler)
- [ ] Videonun kurgusu, YouTube'a unlisted yükleme, linki README'ye ekleme
- [ ] Video sonrası `terraform destroy` (`infra/aws`). Bootstrap ve state bucket kalabilir.
