# NotchForge

**Modüler macOS menü çubuğu araç takımı (Vorssaint benzeri) + MacBook Dinamik Ada (Dynamic Island)**

Tamamen Swift, SwiftUI ve AppKit ile yerel (local-first) olarak geliştirilmiştir. Hesap gerektirmez, telemetri toplamaz. Türkçe (`TR`) ve İngilizce (`EN`) arayüz desteği vardır.

## Özellikler

### MacBook Dinamik Ada (`DynamicIsland`)
- Gerçek çentikli (Notched) MacBook ekranlarında çentiğin içine oturan konkav kulaklı yüzey (`NotchShape`); çentiksiz / harici ekranlarda üstte yüzen ada görünümü.
- Kapalıyken fiziksel çentik içinde tamamen gizlidir (isteğe bağlı **canlı etkinlik kanatları** Ayarlar'dan açılabilir); üzerine gelince ayarlanabilir açılma/kapanma gecikmesiyle yay animasyonuyla genişler.
- Dosya sürüklerken otomatik **Raf (Shelf)** sekmesine geçer; tam ekranda gizleme seçeneği vardır.
- **Medya**: Spotify / Apple Music ve arka plan tarayıcı medyası (Chrome, Safari, Brave, Arc, Edge, Firefox — YouTube kapak görseli dahil) + evrensel medya tuşları.
- **Dosya Rafı (Shelf)**: Dosya, görsel, URL veya metin sürükle-bırak ve tekrar dışarı sürükleme, Finder'da göster, paylaş.
- **Hızlı Kontrol Merkezi**: Canlı CPU/RAM/Pil göstergeleri, Mikrofon Susturma, Uyanık Tut, Önbellek Temizle, URL Temizle, Ekran OCR ve **Odak / Pomodoro Sayacı**.
- **Kamera Aynası**: Yalnızca Ayna sekmesi açıkken çalışan gizlilik odaklı canlı önizleme.
- **Canlı HUD Bildirimleri**: Şarj/pil, mikrofon, ses cihazı, pencere yaslama, URL temizleme, önbellek temizliği, OCR ve sistem eşik uyarıları.

### 8 Modüler Araç Kategorisi
Modüllerin herhangi birini **Modül Yöneticisi**'nden veya hazır profillerle (*Tam Paket, Minimal, Geliştirici, İçerik Üretici, Sadece Ada*) açıp kapatabilirsiniz. Kapatılan modül tamamen durdurulur (`0 CPU`) ve arayüzden kaldırılır.

1. **Dinamik Ada**: Çentik çevresinde medya, raf, hızlı kontrol merkezi, kamera aynası ve HUD.
2. **Sistem İzleyici & Güç Kartı**: Koyu kart arayüzünde canlı CPU/RAM/Güç/Pil **alan grafikleri (sparkline)**, pil sıcaklığı, sistem & pil güç tüketimi (`W`), kalan pil süresi, pil sağlığı/döngü sayısı, önemli enerji kullanan uygulamalar ve ağ hızı.
3. **Ses & Mikser**: Çıkış/giriş cihazı seçimi, ana ses, mikrofon susturma, canlı ses çıkış göstergesi, Music/Spotify doğrudan ses kontrolü ve Apple Music otomatik açılış engelleyici.
4. **Pencere & Dock**:
   - **Birebir Rectangle kısayolları**: Yarımlar (`⌥⌘←/→/↑/↓`), Çeyrekler (`⌃⌘←/→`, `⌃⇧⌘←/→`), Üçte birler, Tamamını Kapla (`⌥⌘F`), Azami Yükseklik / Büyüt / Küçült (`⌃⌥⇧↑/→/←`), Orta (`⌥⌘C`), Önceki Boyuta Getir (`⌃⌥⌫`), Sonraki/Önceki Ekran (`⌃⌥⌘→/←`).
   - **`⌘Tab` Pencere Değiştirici** *(açılıp kapanabilir)*: Açık ve simge durumundaki tüm pencereleri önizleme kartlarıyla listeler (`Tab`/`←→` seç, `W` kapat, `M` küçült, `Esc` iptal).
   - **Dock Hover Önizleme** *(açılıp kapanabilir)*: `autohide` Dock dahil uygulama pencerelerini ve Safari/Chrome/Brave/Arc/Edge sekmelerini önizler.
   - Çoklu Space & tam ekran pencere algılama, kenara sürükleyerek yaslama ve son pencere kapanınca uygulamayı kapatma seçeneği.
5. **Fare, Klavye & Güç**: Harici fare için ters kaydırma, yumuşak kaydırma (dikey + yatay), fare ivmesini kapatma, yan tuş atamaları, dinamik metin kısaltmaları (`;date`, `;iso`, `;time`, `;shrug`) ve **Uyanık Tut (Keep Awake)**.
6. **Pano & URL Araçları**: Şifre yöneticilerini atlayan gizlilik odaklı pano geçmişi, düz metin yapıştırma ve otomatik takip parametresi (`utm_*`, `fbclid`, `gclid`, `si`, vb.) temizleyici.
7. **Ekran Yakalama & OCR**: Alan/pencere/tam ekran çekimi, Dinamik Ada rafına otomatik gönderme ve yerel Apple **Vision** OCR (`tr-TR`, `en-US`).
8. **Önbellek & RAM Temizleyici**: Canlı RAM dosya/temizlenebilir/serbest bellek dökümü, `/usr/sbin/purge` + DNS temizliği (Touch ID / yönetici onaylı) ve korumalı iCloud/sistem klasörlerini atlayan güvenli disk önbelleği temizleyici.

## Gereksinimler
- Apple Silicon veya Intel Mac, **macOS 14 Sonoma** veya üzeri
- Kaynaktan derlemek için Swift 6 / Command Line Tools (tam Xcode gerekmez)

## Kurulum

### Hazır Uygulama (Releases)
GitHub Releases sayfasından `NotchForge-v1.0.0-macos.zip` dosyasını indirip açın, `NotchForge.app` paketini `/Applications` klasörüne taşıyın ve çalıştırın.

### Kaynaktan Derleme ve Kurulum
```bash
git clone https://github.com/furkan11ceyhan-lang/NotchForge.git
cd NotchForge

# Birim testlerini çalıştır (Command Line Tools ile)
swift test --disable-sandbox -Xswiftc -plugin-path -Xswiftc /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing

# Release .app paketini oluştur ve imzala
./scripts/build_app.sh

# Headless sağlık testi
build/NotchForge.app/Contents/MacOS/NotchForge --self-test

# /Applications klasörüne kur ve başlat
./scripts/install_app.sh
```

## İzinler (İsteğe Bağlı & Modül Bazlı)
- **Erişilebilirlik**: Rectangle pencere kısayolları, `⌘Tab` pencere değiştirici, Dock hover önizleme, fare kaydırma kuralları ve metin kısaltmaları. *(Uygulama güncellendikten sonra Sistem Ayarları'nda NotchForge anahtarını bir kez kapatıp açmanız gerekebilir.)*
- **Ekran Kaydı**: Ekran görüntüsü, OCR ve canlı pencere küçük resimleri.
- **Kamera**: Dinamik Ada kamera aynası (sadece sekme açıkken çalışır).
- **Mikrofon**: Mikrofon susturma durumu ve ses girişi kontrolü.
- **Otomasyon (İsteğe Bağlı)**: Spotify / Apple Music ve tarayıcı medya sekmeleri / sekme önizleme.
