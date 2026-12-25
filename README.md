# OpenSora

**Reklamsız, açık kaynaklı YouTube Music alternatifi.** Android, Linux ve Windows için tek bir Flutter kod tabanından geliştirilir.

![OpenSora ana sayfa](docs/screenshot-home.png)

> OpenSora YouTube'un resmi bir ürünü değildir; YouTube, Google veya herhangi bir iştirakiyle bağlantılı değildir. Kişisel kullanım için geliştirilmiş deneysel bir istemcidir.

## Özellikler

- **Reklamsız müzik akışı** — YouTube Music kataloğunda arama, ana sayfa, sanatçı, albüm, çalma listesi ve radyo.
- **Kesintisiz çalma** — sıra yönetimi (yeniden sıralama, silme), karıştır, tekrar, sonraki/önceki, sürükleyerek ileri/geri sarma.
- **Arka planda çalma** — Android'de medya bildirimi ve kilit ekranı kontrolleri (`audio_service`), masaüstünde mini oynatıcı ve tam ekran oynatıcı.
- **Şarkı sözleri** — zaman damgalı (senkron) veya düz metin; LRCLIB ve YouTube Music Musicans kaynaklarından.
- **Otomatik radyo** — sıradaki parçalar azalınca benzer şarkılarla sıra kendiliğinden devam eder.
- **Kitaplık** — beğenilenler, yerel çalma listeleri (oluşturma, ad değiştirme, silme, şarkı ekleme/çıkarma), son çalınanlar, arama geçmişi.
- **Çevrimdışı indirme** — parçaları cihaza indir, internet olmadan çal; indirme ilerlemesi ve boyut takibi.
- **Kişiselleştirme** — açık/koyu/sistem teması, arayüz ve içerik dili (TR/EN ve daha fazlası), bölge, ses kalitesi seçimi.
- **Duyarlı arayüz** — telefonda alt gezinme çubuğu, masaüstünde yan gezinme rayı.

![OpenSora oynatıcı](docs/screenshot-player.png)

## Platformlar

| Platform | Durum | Paket |
| --- | --- | --- |
| Android (7.0+, API 24+) | ✅ Derleniyor ve test edildi | `app-release.apk` |
| Linux (x64) | ✅ Derleniyor ve test edildi | `.tar.gz` paketi |
| Windows (x64) | ⚙️ Kaynak ve CI hazır, Windows üzerinde derlenir | `.zip` paketi |

## Nasıl çalışır?

OpenSora hesap gerektirmez, reklam veya izleme gömmez:

- **Gözatma, arama ve radyo:** YouTube Music'in genel InnerTube `WEB_REMIX` uç noktaları.
- **Akış adresleri:** `VISIONOS` istemcisi birincil, `IOS` istemcisi yedek; masaüstünde isteğe bağlı **yt-dlp** yedeği.
- **Sınırlı aralık proxy'si:** googlevideo bazen açık uçlu (`Range: bytes=0-`) ve 1 MB'tan büyük istekleri 403 ile reddeder. OpenSora, oynatıcıya yerel bir döngü (loopback) HTTP sunucusu üzerinden kesintisiz akış sunar ve arka planda 1.000.000 baytlık sınırlı aralıklarla parça parça indirir. İndirmeler de aynı yöntemi kullanır.
- **Yereldepolama:** kitaplık ve ayarlar uygulama destek dizininde JSON/SharedPreferences olarak tutulur.

## Kurulum

### Hazır paketler

Etiketli sürümlerin (`v*`) derlenmiş paketleri GitHub Actions iş akışıyla üretilip Releases sayfasına eklenir:

- **Android:** `opensora-android.apk` dosyasını telefona kopyalayıp "Bilinmeyen kaynaklara izin ver" ile kurun.
- **Linux:** Arşivi açıp `./opensora` çalıştırın. Sistemde `libmpv` (ör. Fedora'da `mpv-libs`, Ubuntu'da `libmpv2` / `mpv`) kurulu olmalıdır.
- **Windows:** Arşivi açıp `opensora.exe` çalıştırın (Visual C++ çalışma zamanı gerekebilir).

### Kaynaktan derleme

Gereksinimler: Flutter **3.50.4** (Dart 3.14) veya uyumlu kararlı sürüm, Android için Java 17 ve Android SDK/NDK.

```bash
flutter pub get

# Linux
flutter build linux --release
./build/linux/x64/release/bundle/opensora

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
flutter test             # birim testleri (biçimlendirme, LRC ayrıştırma)
dart run tool/smoke.dart # canlı API uçtan uca duman testi (ağ gerektirir)

# Uygulama simgesini yeniden üret
python3 tool/make_icon.py
dart run flutter_launcher_icons
```

### Proje yapısı

```
lib/
  core/      # modeller, InnerTube istemcisi, akış çözücü, parçalı medya proxy'si, sözler
  data/      # kitaplık, ayarlar, indirmeler denetleyicileri
  player/    # audio_service / just_audio oynatma işleyicisi
  ui/        # ekranlar, bileşenler, tema
tool/        # duman testi ve simge üretici
linux/ android/ windows/  # platform başlatıcıları
```

## Lisans

[GPL-3.0](LICENSE) lisansı altında dağıtılır.
