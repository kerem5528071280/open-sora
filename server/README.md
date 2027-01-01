# OpenSora Sync Server

OpenSora'nın telefon ↔ PC senkronu için sıfır bağımlılıklı küçük bir Node.js sunucusu.
Node.js **22.5+** (yerleşik `node:sqlite`) gerekir.

## Çalıştırma

```bash
PORT=8787 HOST=0.0.0.0 DATA_FILE=./server/data/opensora.sqlite node server/server.mjs
```

Üretimde önüne HTTPS sonlandıran bir reverse proxy (Caddy, nginx vb.) koyun; uygulamada
`OPENSORA_API_URL` olarak HTTPS adresini verin:

```bash
flutter build linux --release --dart-define=OPENSORA_API_URL=https://sync.example.com
flutter build apk --release --dart-define=OPENSORA_API_URL=https://sync.example.com
```

## Uç noktalar

| Metot | Yol | Açıklama |
| --- | --- | --- |
| GET | `/api/health` | Sağlık kontrolü |
| POST | `/api/auth/register` | `{email, password, deviceName?, platform?}` → `{token, user}` |
| POST | `/api/auth/login` | `{email, password, deviceName?, platform?}` → `{token, user}` |
| GET | `/api/auth/me` | Bearer token ile kullanıcı bilgisi |
| POST | `/api/auth/logout` | Geçerli oturumu kapatır |
| GET | `/api/account/devices` | Bağlı cihazları listeler |
| DELETE | `/api/account/devices/:id` | Cihaz oturumunu iptal eder |
| POST | `/api/pair/start` | PC eşleştirme oturumu başlatır → `{code, secret, expiresAt}` |
| POST | `/api/pair/approve` | Telefon (Bearer) `{code}` ile PC'yi onaylar |
| POST | `/api/pair/poll` | PC `{secret}` ile onay bekler; onaylanınca token döner |
| GET | `/api/sync` | Kullanıcının birleştirilmiş kütüphane durumunu döner |
| POST | `/api/sync` | `{state}` gönderir, son yazanın kazandığı birleştirme sonucunu döner |

Sunucu yalnızca meta veri saklar: beğenilen şarkılar, çalma listeleri ve son çalınanlar.
Ses dosyaları, şarkı sözleri ve indirilen medya yüklenmez.

## Test

```bash
node --test server/server.test.mjs
```
