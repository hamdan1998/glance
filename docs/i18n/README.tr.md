<div align="center">

<img src="../images/logo-mark.png" alt="Glance Logosu" width="96" height="96" />

# Glance

**Android cihazınız, doğal olarak Mac'te.**

**USB-C** veya **Wi-Fi** üzerinden **herhangi bir Android telefon veya tablet** için harici bağımlılık gerektirmeyen, 120 Hz çerçevesiz ekran yansıtma, ultra düşük gecikmeli kontrol, Opus ses aktarımı, çevrimdışı OCR ve sürükle-bırak dosya aktarımı sunan yerel bir macOS SwiftUI ve Metal uygulaması.

![macOS 14+](https://img.shields.io/badge/macOS-14.0%2B-0A84FF?style=flat-square&logo=apple&logoColor=white)
![Universal Binary](https://img.shields.io/badge/Arch-Apple%20Silicon%20%26%20Intel-1F6FEB?style=flat-square)
![Swift 5.10](https://img.shields.io/badge/Swift-5.10%20%7C%20Metal%20%7C%20CoreAudio-F05138?style=flat-square&logo=swift&logoColor=white)
![License: MIT](https://img.shields.io/badge/License-MIT-2EA043?style=flat-square)

<br />

[English](../../README.md) · [العربية](README.ar.md) · **Türkçe** · [简体中文](README.zh-CN.md) · [Русский](README.ru.md) · [Українська](README.uk.md) · [Español](README.es.md) · [Deutsch](README.de.md)

<br />

<img src="../images/hero.png" alt="Glance Genel Görünüm" width="100%" />

</div>

---

## Neden Glance?

- **Sıfır Harici Bağımlılık** — Evrensel `adb` ve `scrcpy-server` bileşenlerini doğrudan `Glance.app` içinde paketler. Homebrew yok, Terminal komutu yok, Android tarafında uygulama kurulumu yok.
- **Yerel 120 Hz Metal NV12 Görüntü Hattı** — Donanımsal `VTDecompressionSession` kod çözme çıktısı, 5 noktalı GPU Kontrast Uyarlamalı Keskinleştirme (CAS) ile doğrudan çift arabellekli `CVDisplayLink` eşzamanlı Metal işleyiciye aktarılır.
- **Neredeyse Sıfır Gecikmeli USB-C ve Akıllı Wi-Fi Zamanlaması** — Tıklama, sürükleme, yazma ve kaydırmada anında `0 ms` etkileşimli uyanma (`latency=1, max-bframes=0, complexity=0`) sağlar; yavaş Kablosuz Hata Ayıklama TLS bağlantısını (`~4.5 Mbps`) otomatik olarak yüksek hızlı Doğrudan Wi-Fi TCP'ye (`30+ Mbps`) yükseltir.
- **Yerel MacBook Ses Aktarımı (`Android → Mac`)** — Apple `AudioToolbox` üzerinden 48 kHz stereo Opus kod çözme, uyarlanabilir gecikme tamponu, ton kayması hissedilmeyen kesirli yeniden örnekleme ve `2.67 ms` CoreAudio HAL ayarı. **Yalnız Mac**, **İkisi** veya **Telefon** seçeneklerinden birini seçin.
- **Çerçevesiz, Kenardan Kenara Yüzen Pencere** — Altı farklı boyut seçeneği (`S / M / L / XL / 2XL / 3XL`), sabitlenebilir üst çubuk (`⌥⌘P`) ve tam üst kenardan sürükleme desteğiyle tüm telefon, katlanabilir cihaz ve tablet en-boy oranlarında varsayılan olarak çerçevesiz açılır.
- **Yerleşik Üretkenlik Araçları** — Çevrimdışı Apple Vision **Canlı Ekran OCR** (`⇧⌘T`, 6 haneli 2FA/OTP kodlarını otomatik algılar), **Mac Panosunu Telefona Yaz** (yapıştırmayı engelleyen bankacılık uygulamalarını aşmak için `⌥⌘V`), **Hızlı Uygulama Başlatıcı** (`⌘K`), **Fiziksel Dokunuşla Otomatik Uyanan Telefon Ekranı Kapatma** (`⌥⌘O`), **Sürükle-Bırak Dosya Gönderimi ve `.apk` Kurulumu**, **Tek Tıkla Son Kamera Fotoğrafını Alma** ve **Yeniden Kodlamasız MP4 + AAC Ekran Kaydı** (`⇧⌘E`).
- **8 Dil + Tam Arapça RTL Desteği** — Doğrudan **Ayarlar → Dil** veya **Cihaz → Dil** menüsünden yeniden başlatma gerekmeden **English, العربية, Türkçe, 简体中文, Русский, Українська, Español ve Deutsch** arasında anında canlı arayüz geçişi.
- **%100 Yerel ve Gizli** — Hesap yok, bulut aktarımı yok, telemetri yok. Her şey doğrudan Android cihazınız ile Mac'iniz arasında kalır.

<div align="center">
  <img src="../images/features-overview.png" alt="Glance Özelliklere Genel Bakış" width="100%" />
</div>

---

## İndirme ve Kurulum (macOS 14+)

1. **[Sürümler](https://github.com/hamdan1998/glance/releases/latest)** sayfasını açın ve **`Glance-v1.2.1-macOS-universal.dmg`** dosyasını indirin (hem **Apple Silicon M1–M4** hem de **Intel Mac** bilgisayarlarda doğal olarak çalışır).
2. `.dmg` dosyasına çift tıklayın ve **Glance** uygulamasını **Uygulamalar** klasörüne sürükleyin.
3. **Glance**'i Uygulamalar klasöründen veya Spotlight üzerinden başlatın.

<div align="center">
  <img src="../images/guide-4-macos-install.png" alt="macOS Kurulum ve İlk Açılış Kılavuzu" width="100%" />
</div>

> [!NOTE]
> **İlk Açılışta macOS Gatekeeper Uyarısı**: Glance, ücretli bir Apple Developer sertifikasıyla noter onaylı olmayan, ad-hoc imzalı bağımsız bir açık kaynak uygulamasıdır. İlk açtığınızda macOS *"Apple, Glance uygulamasını doğrulayamadı"* uyarısı gösterebilir. **Bitti** düğmesine tıklayın, ardından **Sistem Ayarları → Gizlilik ve Güvenlik** bölümünü açıp aşağı kaydırın ve **Yine de Aç** düğmesine tıklayın — ya da şu komutu çalıştırın:
> ```bash
> xattr -dr com.apple.quarantine /Applications/Glance.app
> ```
> İndirdiğiniz dosyayı çalıştırmadan önce doğrulayabilmeniz için her sürümde `SHA256SUMS.txt` bulunur.

---

## İlk Kez Android Kurulumu (2 Dakikadan Kısa Sürer)

Glance, **Android 11 ve üzeri tüm cihazlarla** (Samsung Galaxy, Google Pixel, OnePlus, Xiaomi / Redmi / POCO, Nothing, Motorola, Sony, katlanabilir telefonlar ve tabletler) çalışır. Yalnızca Android'in yerleşik hata ayıklama anahtarını bir kez açmanız yeterlidir — telefonunuza herhangi bir uygulama yüklemeniz gerekmez.

### 1. Adım — Geliştirici Seçeneklerini Açın

<div align="center">
  <img src="../images/guide-1-dev-options.png" alt="1. Adım: Android Geliştirici Seçeneklerini Açma" width="100%" />
</div>

| Marka | 7 Kez Dokunulacak Tam Yol |
|---|---|
| **Samsung Galaxy (One UI)** | `Ayarlar` → `Telefon hakkında` → `Yazılım bilgileri` → **`Derleme numarası`** öğesine 7× dokunun |
| **Google Pixel / Saf Android** | `Ayarlar` → `Telefon hakkında` → aşağı kaydırın → **`Derleme numarası`** öğesine 7× dokunun |
| **Xiaomi / Redmi / POCO (HyperOS / MIUI)** | `Ayarlar` → `Telefon hakkında` → **`OS sürümü`** (veya `MIUI sürümü`) öğesine 7× dokunun |
| **OnePlus / OPPO / Realme** | `Ayarlar` → `Cihaz hakkında` → `Sürüm` → **`Sürüm numarası`** öğesine 7× dokunun |
| **Nothing / Motorola / Sony** | `Ayarlar` → `Telefon hakkında` → **`Derleme numarası`** öğesine 7× dokunun |

---

### 2. Adım — USB Hata Ayıklamayı Etkinleştirin ve USB-C ile Bağlayın

<div align="center">
  <img src="../images/guide-2-usb-debugging.png" alt="2. Adım: USB Hata Ayıklamayı Etkinleştirme ve Bağlanma" width="100%" />
</div>

1. **`Ayarlar` → `Geliştirici seçenekleri`** bölümünü açın (Pixel / Saf Android'de: `Ayarlar` → `Sistem` → `Geliştirici seçenekleri`).
2. **`USB hata ayıklama`** seçeneğini **AÇIK** konuma getirin ve **Tamam**'a dokunun.
   - **Xiaomi / Redmi / POCO kullanıcıları**: Fare tıklamaları ve klavye girişlerinin çalışması için hemen altındaki **`USB hata ayıklama (Güvenlik ayarları)`** seçeneğini de etkinleştirin.
3. Android cihazınızı bir **USB-C veri kablosuyla** Mac'inize bağlayın (yalnızca şarj amaçlı kablolar bağlantı kurmaz).
4. Telefonunuzda **`Bu bilgisayardan her zaman izin ver`** kutusunu işaretleyin ve **İzin ver**'e dokunun.
5. Glance telefonunuzu otomatik olarak algılar — **Şimdi Yansıt** düğmesine tıklayın (veya USB otomatik bağlantının anında başlamasına izin verin).

---

### 3. Adım — Wi-Fi ile Kablosuza Geçin (İsteğe Bağlı)

<div align="center">
  <img src="../images/guide-3-wireless-wifi.png" alt="3. Adım: Kablosuz Wi-Fi Kurulumu" width="100%" />
</div>

- **En Hızlı Yol (Tek Tıkla USB → Wi-Fi)**: Mac'inizle aynı Wi-Fi ağındayken USB-C ile bağlı durumdayken **Wi-Fi'ye Geç** düğmesine (veya üst çubuktaki Wi-Fi simgesine) tıklayın. Glance yüksek hızlı Doğrudan Wi-Fi TCP modunu etkinleştirir, cihazınızın IP adresini kaydeder ve kabloyu çıkarmanıza olanak tanır.
- **Kablosuz Eşleştirme (Android 11+, kablo gerekmez)**:
  1. Telefonunuzda **`Ayarlar` → `Geliştirici seçenekleri` → `Kablosuz hata ayıklama`** yoluna gidin ve anahtarı **AÇIK** yapın.
  2. **`Kablosuz hata ayıklama`** → **`Eşleştirme koduyla cihaz eşleştir`** seçeneğine dokunun.
  3. Glance içinde **`⇧⌘W`** kısayoluna basın (veya **Wi-Fi simgesine** tıklayın), **Kablosuz Eşleştirme** sekmesine geçin, Eşleştirme `IP:Port` bilgisi ile 6 haneli kodu girin ve **Cihazı Eşleştir** düğmesine tıklayın.
  4. Ana Kablosuz Hata Ayıklama `IP:Port` bilgisini girin (veya otomatik algılanan mDNS kaydına tıklayın) ve **Yansıt** düğmesine tıklayın.

> Markaya özel yardım veya Wi-Fi iyileştirme ipuçları mı gerekiyor? Ayrıntılı **[Kurulum ve Sorun Giderme Kılavuzu](../SETUP.md)** belgesine göz atın.

---

## Kontroller ve Klavye Kısayolları

- **İzleme Dörtgeni İki Parmakla Kaydırma**: Eksen kilitli 1:1 kapasitif kaydırma (Instagram Reels'te yanlışlıkla yana kaydırmayı ve TikTok'ta birden fazla video atlamayı önler).
- **İzleme Dörtgeni Kıstırarak Yakınlaştırma**: Fotoğraflarda, haritalarda ve tarayıcılarda akıcı iki parmaklı çoklu dokunma yakınlaştırması.
- **Yüzen Pencereyi Taşıma**: Herhangi bir yöne serbestçe sürüklemek için FPS ve pil çubuğunun üstündeki boş alana (veya doğrudan durum çubuğuna) basılı tutup sürükleyin.
- **Sürükle ve Bırak**: Aktarmak (anında Android Galeri dizinleme ile) veya APK yüklemek için herhangi bir fotoğraf, video, PDF veya `.apk` dosyasını doğrudan yansıtılan telefon ekranına bırakın.

| Kısayol | İşlem |
|---|---|
| `↑` / `↓` *(veya `Page Up` / `Page Down`)* | Herhangi bir Android uygulamasında, akışta, Reels veya TikTok'ta yumuşak dikey kaydırma (metin imleci için `⌥↑`/`⌥↓`) |
| Sağ Tık / `Esc` | Android Geri / Ekranı Uyandır |
| `⌘+` / `⌘-` / `⌘0` | Büyüt / Küçült / `2XL` boyutuna sıfırla (`S / M / L / XL / 2XL / 3XL`) |
| `⌥⌘P` | Üst Çubuğu ve Canlı FPS'i her zaman görünür sabitle / çöz |
| `⌘K` | Hızlı Uygulama Başlatıcı (yüklü Android uygulamalarını arayın ve başlatın) |
| `⇧⌘T` | Canlı Çevrimdışı Ekran OCR (ekran metnini kopyalar veya 6 haneli 2FA/OTP kodunu otomatik çıkarır) |
| `⌥⌘V` | Mac Panosunu tuş vuruşu olarak yaz (Yapıştırmayı engelleyen uygulamalarda çalışır) |
| `⇧⌘M` | MacBook'a aktarılan sesi kapat / aç |
| `⇧⌘E` | Yeniden kodlamasız MP4 + AAC ekran kaydını başlat / durdur (`~/Movies/Glance`) |
| `⇧⌘U` | Android'e dosya gönder veya `.apk` yükle (`/sdcard/Download/Glance`) |
| `⇧⌘S` | Kayıpsız PNG ekran görüntüsü al (panoya kopyalanır ve `~/Pictures/Glance` klasörüne kaydedilir) |
| `⌥⌘O` | Fiziksel Android ekranını Kapat / Aç (telefona fiziksel olarak dokunduğunuzda anında otomatik uyanır) |
| `⌘N` / `⇧⌘N` | Bildirimleri / Hızlı Ayarları Genişlet |
| `⌘V` / `⌘C` / `⌘X` | Mac'ten Yapıştır / Android'den Kopyala veya Kes |
| `⌘R` | Ekranı döndür |
| `⇧⌘W` | Kablosuz Wi-Fi Kurulumunu Aç |
| `⌘.` | Yansıtma oturumunun bağlantısını kes |

---

## Hızlı Sorun Giderme Başvurusu

<details>
<summary><strong>Telefonum USB-C ile bağlandığında algılanmıyor</strong></summary>

- **Veri aktarımı destekleyen bir USB-C kablosu** kullandığınızdan emin olun (birçok şarj kablosunda veri hatları bulunmaz).
- Android **Geliştirici seçenekleri** içinde **`USB hata ayıklama`** ayarının açık olduğunu doğrulayın.
- Telefon ekranınızın kilidini açın ve *"USB hata ayıklamaya izin verilsin mi?"* iletişim kutusunda **İzin ver**'e dokunun (kaçırdıysanız Geliştirici seçeneklerinde **USB hata ayıklama yetkilerini iptal et** seçeneğine dokunup kabloyu yeniden takın).
- Bazı telefonlarda USB bildirim modunu *Yalnızca şarj* yerine **Dosya Aktarımı (MTP)** olarak değiştirin.

</details>

<details>
<summary><strong>Xiaomi / Redmi / POCO cihazlarda fare tıklamaları veya kaydırma algılanmıyor</strong></summary>

Xiaomi'nin HyperOS / MIUI arayüzü simüle edilmiş dokunma girişlerini varsayılan olarak engeller. **Ayarlar → Geliştirici seçenekleri** bölümünü açıp **`USB hata ayıklama (Güvenlik ayarları)`** seçeneğini (*USB hata ayıklama* ayarının hemen altında) etkinleştirin ve yeniden bağlanın.

</details>

<details>
<summary><strong>Wi-Fi bağlantısı USB-C'ye kıyasla biraz gecikmeli hissettiriyor</strong></summary>

- Hem Mac'inizi hem de Android cihazınızı **5 GHz veya 6 GHz Wi-Fi** ağına bağlayın (2,4 GHz ağlardan kaçının).
- Sıfır video arabelleği için **Ayarlar → Video Akışı** bölümünde **`Anında (0ms)`** modunu deneyin (yeniden bağlanmadan canlı uygulanır) ya da varsayılan **`Duyarlı`** modunda bırakın (etkileşim sırasında `0 ms`, videolarda akıcı zamanlama).
- Glance cihaz rozetinde `Wi-Fi TLS` gösteriyorsa `Hızlı Wi-Fi` (Doğrudan TCP, ~6× daha hızlı) moduna yükseltmek için üst çubuktaki **⚡ Yükselt** simgesine tıklayın.

</details>

<details>
<summary><strong>MacBook'ta ses yok veya ses her iki cihazda birden çalıyor</strong></summary>

- Ses aktarımı için **Android 11 ve üzeri** gerekir.
- **Ayarlar → Ses Çıkışı** bölümünü açarak **Yalnız Mac** (telefonun sesini kapatır), **İkisi** (Mac + telefon hoparlörleri) veya **Telefon** seçeneğini belirleyin.
- Not: DRM korumalı bazı uygulamalar (Netflix veya belirli bankacılık/arama uygulamaları gibi) işletim sistemi düzeyinde Android ses yakalamasını kısıtlar.

</details>

Daha ayrıntılı kılavuzlar ve cihaza özel notlar için **[docs/SETUP.md](../SETUP.md)** belgesini okuyun.

---

## Kaynak Koddan Derleme

**macOS 14+** ve Swift 5.10+ (Xcode veya Apple Command Line Tools) gerektirir.

```bash
# 1. Depoyu klonlayın
git clone https://github.com/hamdan1998/glance.git
cd glance

# 2. Resmi Android Platform Tools (adb) araçlarını Resources/bin/ klasörüne indirin
./scripts/fetch-tools.sh

# 3. Kendi kendine yeten imzalı Glance.app paketini derleyin (Universal arm64 + x86_64)
./scripts/build-app.sh

# İsteğe bağlı: Uygulamalar'a sürükle-bırak tasarımlı DMG + ZIP + SHA256SUMS.txt oluşturun
./scripts/build-dmg.sh

# Birim testlerini çalıştırın
swift test
```

---

## Mimari

- **`Sources/GlanceCore/`** — Saf Swift çekirdek çerçevesi: `scrcpy v5.1` ikili ağ protokolü, POSIX `TCP_NODELAY` soketleri, donanımsal `VTDecompressionSession` H.264/H.265 NV12 kod çözücüsü, uyarlanabilir `VideoFramePacer` ile `CVDisplayLink` kilitli sıfır kopyalamalı Metal NV12 + CAS işleyicisi, PI kayma yeniden örneklemeli yerel CoreAudio `AudioToolbox` Opus/AAC/PCM oynatıcısı, eksen kilitli `TrackpadGestureEngine` + klavye kaydırma sentezleyicisi, doğrudan geçişli `AVAssetWriter` MP4 kaydedicisi ve çevrimdışı Apple Vision OCR.
- **`Sources/GlanceApp/`** — Yerel macOS SwiftUI arayüzü: çerçevesiz yüzen pencere, üst kenardan sürüklenebilir pencere çubuğu, Menü Çubuğu eşlikçisi, Canlı Ayarlar, Cihaz Araçları, Hızlı Aktarım, Uygulama Başlatıcı, Kablosuz Kurulum ve Hakkında sayfası.
- **`Tests/GlanceCoreTests/`** — İkili protokol serileştirme, Annex-B/CoreMedia kod çözme, Metal gölgelendirici derleme, izleme dörtgeni/klavye hareket fiziği, Opus kod çözme ve halka arabellek yeniden örnekleme, OTP OCR çıkarımı, kare zamanlayıcı gecikme/titreşim garantileri, fiziksel dokunuşla uyanma ayrıştırması ve %100 8 dilli yerelleştirme anahtar & yer tutucu doğrulamasını kapsayan kapsamlı birim testleri.

---

## Lisans ve Emeği Geçenler

Glance, **[MIT Lisansı](../../LICENSE)** altında yayımlanmaktadır.

Glance, olağanüstü açık kaynak yazılımların omuzlarında yükselir — tam lisans metinleri için **[THIRD_PARTY_NOTICES.md](../../THIRD_PARTY_NOTICES.md)** dosyasına bakın:
- **[scrcpy](https://github.com/Genymobile/scrcpy)** — Genymobile (Apache License 2.0) — yüksek performanslı Android yakalama ve kontrol sunucusu.
- **[Android SDK Platform Tools (`adb`)](https://developer.android.com/tools/releases/platform-tools)** — Google LLC (Apache License 2.0).
