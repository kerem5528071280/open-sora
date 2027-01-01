# OpenSora

**Reklamsız, açık kaynaklı YouTube Music alternatifi.** Android, Linux ve Windows için tek bir Flutter kod tabanından geliştirilir.

![OpenSora ana sayfa](docs/screenshot-home.png)

> OpenSora YouTube'un resmi bir ürünü değildir; YouTube, Google veya herhangi bir iştirakiyle bağlantılı değildir. Kişisel kullanım için geliştirilmiş deneysel bir istemcidir.

## Özellikler

- **Reklamsız müzik akışı** — YouTube Music kataloğunda arama, ana sayfa, sanatçı, albüm, çalma listesi ve radyo.
- **Kesintisiz çalma** — sıra yönetimi (yeniden sıralama, silme), karıştır, tekrar, sonraki/önceki, sürükleyerek ileri/geri sarma.
- **Yerel akış önbelleği** — uzak parçalar oynatılmadan önce parçalı indirme, otomatik yeniden deneme ve taze akış adresiyle tamamen yerel önbelleğe alınır; googlevideo'nun geçici 403/5xx yanıtları veya bağlantı kopmaları şarkı ortasında donmaya yol açmaz. Sonraki parça arka planda önceden indirilir ve önbellek 512 MB'a kadar tutulur.
- **Arka planda çalma** — Android'de medya bildirimi ve kilit ekranı kontrolleri (`audio_service`), masaüstünde mini oynatıcı ve tam ekran oynatıcı.
- **Canlı şarkı sözleri** — karaoke tarzı kelime/hece kelime akan sözler, otomatik yükseltilen kaynaklar, söz kayması ayarı, enstrümantal ara göstergesi ve tam ekran söz ekranı.
- **Otomatik radyo** — sıradaki parçalar azalınca benzer şarkılarla sıra kendiliğinden devam eder.
- **Çalma listesi içe aktarma** — Spotify, YouTube Music ve Liner bağlantılarını yapıştırarak Kitaplığa yerel çalma listesi olarak ekleme; Liner'da YouTube kimlikleri doğrudan alınır, Spotify parçaları başlık/sanatçı/süreye göre YouTube Music kataloğunda otomatik eşleştirilir.
- **Google Drive ile cihaz senkronu** — telefonda ve bilgisayarda aynı Google hesabına bağlan; beğeniler, çalma listeleri ve son çalınanlar Drive'daki `OpenSora` klasöründe saklanır. Ekstra sunucu, QR veya şifre yok.
- **Dışa aktarma** — yerel çalma listelerini resmi OAuth ile Spotify veya YouTube Music'te özel bir listeye aktarma; eşleşmeyen/eklenemeyen şarkıların raporu.
- **Çalma listesi kapakları ve kalıcı oynatıcı** — yerel listeler ilk dört şarkının kapaklarından 2×2 kolaj kapak alır; çalma listesi, albüm ve sanatçı sayfalarında masaüstünde alt oynatıcı çubuğu görünmeye devam eder.
- **Kulaklık ve medya tuşları (Linux)** — uygulama MPRIS oynatıcısı olarak masaüstüne kaydolur; kulaklık düğmeleri, klavye medya tuşları ve `playerctl` üzerinden oynat/duraklat, sonraki/önceki, sarma ve ses denetimi çalışır.
- **Kitaplık** — beğenilenler, yerel çalma listeleri (oluşturma, ad değiştirme, silme, şarkı ekleme/çıkarma), son çalınanlar, arama geçmişi.
- **Çevrimdışı indirme** — parçaları cihaza indir, internet olmadan çal; indirme ilerlemesi ve boyut takibi. Çalma listesi, albüm ve sanatçı sayfalarındaki **Tümünü indir** ile tüm listeyi tek seferde indir.
- **Kişiselleştirme** — açık/koyu/sistem teması, arayüz ve içerik dili (TR/EN ve daha fazlası), bölge, ses kalitesi seçimi.
- **Duyarlı arayüz** — telefonda alt gezinme çubuğu, masaüstünde yan gezinme rayı.
- **Akıcı animasyonlar** — yumuşak sayfa geçişleri, sekmeler arası kayma/solma, mini oynatıcının yukarı süzülerek açılması, albüm kapağının mini oynatıcıdan tam oynatıcıya Hero uçuşu, kartlarda hover/basma geri bildirimi ve parlama, çalan parçada hareketli ekolayzer, yumuşatılmış ilerleme çubuğu ve tema geçişi.
- **Masaüstüne özel hareket (Linux & Windows)** — imlece tepki veren aurora/ışık noktası, 3B eğilen kartlar ve albüm kapağı, derinlikli sayfa/oynatıcı geçişleri ve düğmelerde hover yükselmesi; mobilde bu ek katman kapalıdır.
- **Liner tarzı ana sayfa ve kişisel mixler** — "My Wave" kahraman alanı, üretken nokta-matris kapaklı **Günlük Mixler**, dinleme geçmişine/beğenilere göre otomatik oluşan mixler ve "Senin için seçilenler / Son dinlediklerin" rafları.
- **Masaüstü arayüzü (Linux & Windows)** — ikon kenar çubuğu + kısayol kutucukları (beğenilenler, son çalınanlar, listeler), tam genişlikte alt oynatıcı çubuğu (kapak, kontroller, ilerleme, sıra, sözler, ses), koyu temada Liner esintili derin yeşil + nane vurgusu, açık temada GNOME Adwaita mavisi; Android önceki Material tasarımında kalır.

![OpenSora oynatıcı](docs/screenshot-player.png)

## Oynatıcı efektleri

- **Albüm kapağından renk paleti:** kapak görseli küçük çözünürlükte çözümlenip baskın renk ve vurgular çıkarılır (URL başına önbelleklenir); arka plan, ışıklar ve yörünge bu paletten türetilir.
- **Canlı ortam:** kapak paletiyle yavaşça süzülen aurora ışık kütleleri, parıldayan parçacıklar ve alt kısımda akan dalga şeritleri. Çalarken yumuşak bir nabızla hareket eder, duraklatınca donar.
- **Kapak sahnesi:** nefes alıp yüzen albüm kapağı, arkada paletten ışık halesi ve yavaşça dönen yörünge yayları.
- **Buzlu cam panel:** geniş düzende sıra/söz paneli arkasındaki ortamı bulanıklaştıran cam efekti.
- **Açma/kapatma:** tam oynatıcı ve tam ekran sözlerin sağ üstündeki **✨ (Efektleri kapat/aç)** düğmesi ya da **Ayarlar → Görünüm → Canlı efektler**. Kapatınca hareketli tüm efektler durur, yalnızca durgun palet gradyanı ve okunabilirlik katmanı kalır; tercih kalıcıdır ve sistemin "animasyonları azalt" ayarına da uyulur.
- **Masaüstü (Linux/Windows) derinliği:** Bu sürümlerde ortam sahnesi imleç konumuna tepki verir — aurora ve parçacıklar hafif paralaks yapar, imlecin çevresinde palet renkli yumuşak bir ışık noktası belirir, parçacık sayısı artar ve üçüncü bir dalga şeridi eklenir. Oynatıcı ve tam ekran sözlerdeki albüm kapağı ile ana sayfa kartları imlece göre 3B eğilir; kartlarda ayrıca yüzey parlaması oluşur. Sayfa ve oynatıcı geçişleri daha derin bir yakınlaşma/uzaklaşma hissiyle çalışır, düğmeler hover'da hafifçe büyür. Android bu ek hareket katmanını kullanmaz.

## Canlı şarkı sözleri

![OpenSora canlı sözler](docs/screenshot-live-lyrics.png)

- **60 fps akış:** oynatıcının seyrek konum güncellemeleri arasında bir `Ticker` 60 fps enterpolasyon yapar; kare başına yalnızca aktif satır yeniden çizilir, satır düzeni ve metin çizicileri önbelleklenir.
- **Karaoke akışı (Liner tarzı):** etkin kelimenin üzerinden soldan sağa yumuşak kenarlı (%10) bir süpürme geçer; süpürme kelime başında hafif önden başlayıp bitiminden hemen sonra tamamlanır, uzun kelimelerde sönümlenen bir parlama oluşur. Aktif satır aşağıdan yumuşakça belirir, liste üst/alt kenarlarda buğulanır.
- **Kelime/hece seviyesi:** TTML ve zenginleştirilmiş LRC'deki gerçek kelime/hece zamanlamaları kullanılır. Yalnızca satır zamanlaması olan sözlerde bile kelimeler satır süresine oranlanarak kelime kelime akar.
- **Otomatik yükseltme:** önce hızlı satır-senkron kaynak (LRCLIB) gösterilir; LiriQo (video kimliğine göre kelime/hece) ve Better Lyrics (TTML, hece) arka planda yanıt verirse sözler kendiliğinden daha ayrıntılı zamanlamaya yükseltilir. Son çare YouTube Music'in düz sözleridir. Sağlayıcıların başına eklediği "Lyrics by / Composed by" gibi kredi satırları ayıklanır.
- **Senkron rozeti ve kaynak:** araç çubuğunda gerçek zamanlama seviyesi (`Düz metin`, `Satır satır`, `Kelime kelime`, `Hece hece`) ve aktif kaynak görünür.
- **Akış takibi:** aktif satır ekranın ~%36 hizasına yumuşakça kaydırılır. Kullanıcı listeyi kaydırınca takip duraklar; 4 saniye sonra ya da **Canlı akışa dön** düğmesiyle devam eder.
- **Dokunarak atlama:** herhangi bir satıra, aktif satırda ise kelimeye dokunmak o ana atlar.
- **Enstrümantal aralar:** giriş ve satır aralarındaki uzun boşluklarda hareketli ekolayzer çubuklarıyla `Enstrümantal giriş` / `Enstrümantal ara` göstergesi çıkar.
- **Söz kayması:** araç çubuğundaki `−` / `+` düğmeleri sözleri 0,2 saniyelik adımlarla öne/geriye alır (en fazla ±10 sn); değere dokunmak sıfırlar. Ayar oturumlar arasında korunur.
- **Tam ekran canlı sözler:** Geniş ekranda Liner tarzı sade, koyu tonlu iki sütunlu sahne — solda albüm kapağı (Hero uçuşu), başlık/sanatçı, köşeli cam beğeni düğmesi, ince ilerleme çubuğu, çizgi ikonlu minimal oynatma kontrolleri (karıştır, önceki, oynat/duraklat, sonraki, tekrar) ve ses düzeyi; sağda çok büyük, ferah aralıklı ve kelime kelime akan karaoke sözleri. Üst ortada koyu cam "OpenSora" hapı ve kompakt söz kayması (`−` / `+` / sıfırla), sağda efekt düğmesi bulunur. Arka plandaki albüm paletli aurora, parçacıklar ve yumuşak ışık geçişleri sade kalacak şekilde karartılmıştır; efektler kapatılınca tamamen durur. Telefon/portre düzeninde büyütülmüş tek sütunlu söz görünümü korunur.

![OpenSora tam ekran sözler](docs/screenshot-lyrics.png)

Söz sağlayıcıları ve atıflar: [LRCLIB](https://lrclib.net), [LiriQo](https://github.com/AlFarrizi-Studio/LiriQo) ve [Better Lyrics](https://better-lyrics.boidu.dev/) (TTML). Canlı söz akışı fikri [Liner](https://tryliner.fun)'dan esinlenmiştir; bu projedeki uygulama özgün Flutter koduyla yazılmıştır. Söz isteklerinde yalnızca parça başlığı/sanatçısı/süresi veya YouTube video kimliği ilgili sağlayıcıya gönderilir; hesap gerekmez.

## Çalma listesi içe aktarma

![OpenSora çalma listesi içe aktarma](docs/screenshot-import.png)

Kitaplık ekranının sağ üstündeki **liste ekle** simgesine (veya boş kitaplıktaki "Spotify / YouTube Music / Liner içe aktar" düğmesine) bas, bağlantıyı yapıştır (panodan yapıştırma düğmesi de var) ve **İçe aktar**'a dokun. İçe aktarma ilerlemesi diyalogda gösterilir; işlem sırasında vazgeçebilirsin.

Desteklenen bağlantılar:

- **Spotify:** `https://open.spotify.com/playlist/...`, `https://open.spotify.com/intl-tr/playlist/...`, `spotify:playlist:...` veya paylaşım metni. Liste herkese açık olmalıdır; Spotify'ın genel embed sayfası kullanıldığı için **ilk 100 şarkı** alınır. Her parça başlık, sanatçı ve süre benzerliğine göre YouTube Music arama sonuçlarıyla eşleştirilir (kapak/remix/canlı sürüm cezaları uygulanır). Eşleşmeyen şarkılar atlanır ve işlem sonunda liste hâlinde gösterilir.
- **YouTube Music:** `https://music.youtube.com/playlist?list=...`, `https://www.youtube.com/playlist?list=...` veya `PL...` / `OLAK5uy_...` gibi liste kimliği. Liste herkese açık veya bağlantıya sahip olmalıdır; tüm sayfalar devam belirteçleriyle sonuna kadar alınır. **Özel listeler** Google hesabı girişi gerektirdiğinden içe aktarılamaz.
- **Liner:** `https://liner.wtf/p/<id>`, eski `https://link.tryliner.fun/playlist?id=<id>` veya `liner://playlist?id=<id>` bağlantıları. Liste **herkese açık paylaşılmış** olmalıdır (Liner → Paylaş → Bağlantıyı kopyala). Liner paylaşım sayfası YouTube video kimlikleriyle birlikte başlık, sanatçı, süre ve kapağı içerdiği için şarkılar doğrudan alınır; SoundCloud gibi YouTube dışı kaynaklar başlık/sanatçı/süreyle YouTube Music'te aranır. Liner'ın kendi hesabına giriş gerekmez. Liner paylaşım sayfası listenin en fazla **ilk 100 şarkısını** gösterir; daha uzun listelerde ilk 100 şarkı alınır ve kalanlar için uyarı gösterilir. Sayfa yapısı değişirse içe aktarma güncellenmelidir.

İçe aktarılan liste, diğer yerel listeler gibi Kitaplık'ta saklanır (JSON), oynatılabilir, sıraya alınabilir ve çevrimdışı indirilebilir. Spotify veya Google hesabı/çerezi kullanılmaz; herkese açık liste sayfası ve InnerTube aramaları kullanılır. Liner içe aktarma yalnızca herkese açık paylaşım sayfasını okur.

## Google Drive senkronu ve dışa aktarma

### Telefon ↔ PC senkronu (Google Drive)

Hesap tamamen isteğe bağlıdır; bağlanmadan da tüm yerel özellikler çalışır. OpenSora'nın kendi sunucusu veya veritabanı yoktur; veriler kullanıcının kendi Google Drive'ında tutulur.

1. Telefonda ve bilgisayarda **Ayarlar → Google Drive senkronu → Google hesabıyla bağlan** de.
2. İki cihazda da **aynı Google hesabını** seç. Ekstra QR/kod veya şifre gerekmez.
3. Uygulama, Drive'da yalnızca kendi oluşturduğu **`OpenSora`** klasörüne şunları yazar:
   - `.opensora-sync.json` → beğeniler, çalma listeleri, son çalınanlar; öğe bazlı `updatedAt` ve silme kayıtları (tombstone) içerir.
   - `OpenSora Çalma Listelerim.xlsx` → Excel kopyası. Sayfalar: **Beğenilenler**, **Çalma Listeleri**, **Son Çalınanlar**.
4. Bir cihazdaki değişiklik 3 saniye içinde otomatik olarak Drive'a yazılır; diğer cihaz açıldığında veya senkronladığında birleştirilir. Çakışmalarda öğe bazında son değiştiren kazanır, silinenler tombstone sayesinde geri gelmez.

Drive'da saklanan veriler yalnızca meta veridir: ses dosyaları, indirilen medya ve arama geçmişi yüklenmez. Şu an kullanılan tek Google izni **`https://www.googleapis.com/auth/drive.file`** olup Google tarafından **non-sensitive** sınıflandırılır; uygulama Drive'daki diğer dosyaları göremez.

Geliştirme sırasında Google Cloud'da:
- **Google Drive API**'yi etkinleştir.
- OAuth consent screen → External → test kullanıcılarını ekle.
- **Desktop app** türünde OAuth client oluştur (scope: `drive.file`).
- Derlerken `--dart-define=GOOGLE_CLIENT_ID=...` ve (varsa) `--dart-define=GOOGLE_CLIENT_SECRET=...` ver.

`drive.file` non-sensitive olduğu için zorunlu Google doğrulaması gerekmez; isim/logo görünmesi için istenirse brand verification yapılabilir. Geliştirme modunda (Testing) en fazla 100 test kullanıcısı ve 7 günlük refresh token süresi vardır; herkese açık sürüm için OAuth uygulamasını In production yapmak gerekir.

### Spotify / YouTube Music'e aktarma

Kitaplıktaki bir çalma listesinde **paylaş** simgesine veya ⋮ menüsündeki **Dışa aktar** seçeneğine bas. Aktarım resmi OAuth (PKCE) ile sistem tarayıcısında açılır; şifre OpenSora'ya girilmez.

**Spotify**
- [Spotify Developer Dashboard](https://developer.spotify.com/dashboard)'da uygulama oluştur ve **Redirect URI** olarak `http://127.0.0.1:43821/callback` ekle.
- Derleme sırasında `--dart-define=SPOTIFY_CLIENT_ID=<client-id>` ver (client secret gerekmez).
- Uygulama Development Mode'daysa yalnızca izin verdiğin Spotify hesapları bağlanabilir; kullanıcı listesini ekle veya kota artırımı iste.
- Listeler özel oluşturulur; eşleştirme başlık/sanatçı/süre benzerliğiyle yapılır, eşleşmeyenler raporlanır. Farklı port için `--dart-define=SPOTIFY_REDIRECT_PORT=...` kullanıp Redirect URI'yi de güncelle.

**YouTube Music**
- [Google Cloud Console](https://console.cloud.google.com/)'da **YouTube Data API v3**'ü etkinleştir; Drive senkronuyla aynı Google OAuth client'ı kullanılabilir.
- Derleme sırasında `--dart-define=GOOGLE_CLIENT_ID=<client-id>` (ve istemci için verildiyse `--dart-define=GOOGLE_CLIENT_SECRET=<secret>`) ver.
- Google OAuth **Desktop app** client'ı loopback IP yönlendirmesini kabul eder: `http://127.0.0.1:43822` (isteğe bağlı `--dart-define=GOOGLE_REDIRECT_PORT=...`).
- `youtube` scope'u **sensitive** olduğu için herkese açık dağıtımda Google sensitive-scope doğrulaması gerekir (homepage, privacy policy, doğrulanmış alan adı, demo videosu). Test kullanıcılarıyla doğrulama öncesi de denenebilir.
- OpenSora parçaları zaten YouTube video kimliği taşıdığı için doğrudan eklenir; liste özel (private) oluşturulur. Google API günlük kotası (varsayılan 10.000 birim; liste oluşturma 50, şarkı ekleme 50 birim) sınırına takılırsa işlem kalan şarkılarla raporlanır; geniş kullanım için Google'dan kota artırımı gerekir.

GitHub Actions ile derlerken bu değerleri depo **Settings → Secrets and variables → Actions** altında tanımlayabilirsin:

| Ad | Tür | Açıklama |
| --- | --- | --- |
| `SPOTIFY_CLIENT_ID` | Variable | Spotify uygulama client id |
| `GOOGLE_CLIENT_ID` | Variable | Google OAuth client id (Drive + YouTube) |
| `GOOGLE_CLIENT_SECRET` | Secret | Google istemci anahtarı (varsa) |

## Platformlar

| Platform | Durum | Paket |
| --- | --- | --- |
| Android (7.0+, API 24+) | ✅ Derleniyor ve test edildi | `app-release.apk` |
| Linux (x64) | ✅ Derleniyor ve test edildi | `.tar.gz` paketi |
| Windows (x64) | ⚙️ Kaynak ve CI hazır, Windows üzerinde derlenir | `.zip` paketi |

## Nasıl çalışır?

OpenSora hesap gerektirmez; reklam veya izleme gömmez (hesap ve senkron isteğe bağlıdır):

- **Gözatma, arama ve radyo:** YouTube Music'in genel InnerTube `WEB_REMIX` uç noktaları.
- **Akış adresleri:** `VISIONOS` istemcisi birincil, `IOS` istemcisi yedek; masaüstünde isteğe bağlı **yt-dlp** yedeği.
- **Sınırlı aralık proxy'si:** googlevideo bazen açık uçlu (`Range: bytes=0-`) ve 1 MB'tan büyük istekleri 403 ile reddeder. OpenSora, oynatıcıya yerel bir döngü (loopback) HTTP sunucusu üzerinden kesintisiz akış sunar ve arka planda 1.000.000 baytlık sınırlı aralıklarla parça parça indirir. İndirmeler de aynı yöntemi kullanır.
- **Sözler:** LRCLIB hızlı yol; LiriQo `/v1/lyrics?v=<videoId>` ve Better Lyrics `/getLyrics` zengin (kelime/hece) kaynaklar; YouTube Music düz metin yedeği. Yanıtlar LRCLIB için 1 saat, kelime/hece seviyesi için 6 saat bellekte önbelleklenir.
- **Drive senkronu:** Google OAuth + Drive API (`drive.file`); Drive'da `.opensora-sync.json` (öğe bazlı son-yazan-kazanır + tombstone) ve `OpenSora Çalma Listelerim.xlsx` (Excel kopyası) tutulur. Cihazlar arası birleştirme istemci tarafında yapılır; OpenSora sunucusu yoktur.
- **Dışa aktarma:** Spotify Web API (PKCE) ve YouTube Data API v3 (OAuth) ile özel çalma listesi oluşturma; tarayıcı dönüşü `127.0.0.1` üzerindeki geçici loopback sunucusuyla alınır.
- **Yerel depolama:** kitaplık ve ayarlar uygulama destek dizininde JSON/SharedPreferences olarak tutulur; oturum ve OAuth belirteçleri aynı dizinde uygulamaya özel dosyalarda saklanır.

## Kurulum

### Hazır paketler

Etiketli sürümlerin (`v*`) derlenmiş paketleri GitHub Actions iş akışıyla üretilip Releases sayfasına eklenir:

- **Android:** `opensora-android.apk` dosyasını telefona kopyalayıp "Bilinmeyen kaynaklara izin ver" ile kurun.
- **Linux (Debian/Ubuntu):** `opensora_0.1.6_amd64.deb` paketini indirip `sudo apt install ./opensora_0.1.6_amd64.deb` ile kurun; uygulama menüsünde **OpenSora** olarak görünür, terminalden `opensora` ile de açılır. Gerekli sistem kütüphaneleri (`libgtk-3-0`, `libmpv2` vb.) paket bağımlılığı olarak otomatik kurulur.
- **Linux (Fedora/RHEL/openSUSE):** `opensora-0.1.6-1.x86_64.rpm` paketini indirip `sudo dnf install ./opensora-0.1.6-1.x86_64.rpm` (openSUSE'de `sudo zypper install ./opensora-0.1.6-1.x86_64.rpm`) ile kurun. Gerekli sistem paketleri: `gtk3`, `libepoxy`, `libwayland-client`, `libwayland-egl`, `fontconfig`, `libblkid`, `xz-libs` ve `mpv-libs` (veya `libmpv2`).
- **Linux (AppImage):** `opensora-0.1.6-x86_64.AppImage` dosyasını indirip `chmod +x opensora-0.1.6-x86_64.AppImage` ve `./opensora-0.1.6-x86_64.AppImage` ile çalıştırın; kurulum gerektirmez. Sistemde GTK3 ve `libmpv` (`mpv-libs` / `libmpv2`) kurulu olmalıdır. FUSE yoksa veya çalışmıyorsa AppImage otomatik olarak `extract-and-run` moduna geçer; istersen `APPIMAGE_EXTRACT_AND_RUN=1 ./opensora-0.1.6-x86_64.AppImage` ile de zorlayabilirsin. GitHub'dan indirilen dosyalar çalıştırma izni olmadan gelebilir; bir kez `chmod +x` gerekir.
- **Linux (taşınabilir):** `opensora-linux-x64.tar.gz` arşivini açıp `./opensora` çalıştırın; sistemde `libmpv` kurulu olmalıdır.
- **Windows:** Arşivi açıp `opensora.exe` çalıştırın (Visual C++ çalışma zamanı gerekebilir).

### Kaynaktan derleme

Gereksinimler: Flutter **3.50.4** (Dart 3.14) veya uyumlu kararlı sürüm, Android için Java 17 ve Android SDK/NDK.

```bash
flutter pub get

# Linux
flutter build linux --release
./build/linux/x64/release/bundle/opensora

# Linux paketleri (dist/ içine tar.gz, .deb, .rpm ve .AppImage üretir)
bash tool/package_linux.sh

# Android
flutter build apk --release
# çıktı: build/app/outputs/flutter-apk/app-release.apk

# Windows (Windows makinesinde)
flutter build windows --release
```

Linux derleme bağımlılıkları (Fedora/RHEL):

```bash
sudo dnf install clang cmake ninja-build pkg-config gtk3-devel lzma-devel mpv-libs-devel alsa-lib-devel
```

Ubuntu/Debian karşılığı:

```bash
sudo apt-get install clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev libmpv-dev mpv libasound2-dev
```

## Linux notları

- **libgcc_s / LuaJIT çakışması:** Flutter'ın Linux motor kütüphanesi (`libflutter_linux_gtk.so`) kendi `_Unwind_RaiseException` sembolünü dışa aktarır ve bu, libmpv'nin kullandığı LuaJIT'in beklediği `libgcc_s` sembolünün önüne geçer. Bir parça çalınırken LuaJIT hata fırlattığında uygulama çökebilir (SIGSEGV). `linux/runner/main.cc` içindeki başlatıcı, uygulamayı `LD_PRELOAD=/usr/lib/libgcc_s.so.1` (glibc sistemlerinde `libgcc_s.so.1`) ile kendini yeniden başlatarak bu çakışmayı önler. Elle müdahale gerekmez.
- **Medya motoru:** Masaüstünde oynatma `just_audio` + `just_audio_media_kit` + sistem libmpv'si üzerinden yürür. `libmpv` kurulu değilse oynatma başlamaz.
- İlk kare yakalanırken `MPV: [error] mkv: Failed to create file cache.` günlüğü görülebilir; oynatmayı etkilemez.

## Geliştirme

```bash
flutter analyze          # statik analiz
flutter test             # birim + widget testleri (biçimlendirme, LRC/enhanced LRC/TTML ayrıştırma, canlı söz görünümü, Drive senkronu/Excel, OAuth/dışa aktarma)
dart run tool/smoke.dart # canlı API uçtan uca duman testi (ağ gerektirir)

# Uygulama simgesini yeniden üret
python3 tool/make_icon.py
dart run flutter_launcher_icons
```

### Proje yapısı

```
lib/
  core/      # modeller, InnerTube istemcisi, akış çözücü, parçalı medya proxy'si, söz ayrıştırıcıları/servisi, OAuth loopback
  data/      # kitaplık, ayarlar, Google Drive senkronu, playlist içe/dışa aktarma, indirmeler denetleyicileri
  player/    # audio_service / just_audio oynatma işleyicisi
  ui/        # ekranlar (Drive senkronu, tam ekran canlı sözler dahil), bileşenler, tema
tool/        # duman testi, simge üretici ve Linux paketleme betiği
test/        # birim ve widget testleri
packaging/   # Linux paketleme dosyaları (launcher, .desktop, ikon, AppImage runtime, telif)
linux/ android/ windows/  # platform başlatıcıları
```

## Lisans

[GPL-3.0](LICENSE) lisansı altında dağıtılır.
