import Foundation

public enum AppLanguage: String, CaseIterable, Codable, Identifiable {
    case tr
    case en

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .tr: return "Türkçe"
        case .en: return "English"
        }
    }
}

public enum L10n {
    public static func t(_ key: String, lang: AppLanguage) -> String {
        guard let pair = strings[key] else { return key }
        return lang == .tr ? pair.tr : pair.en
    }

    public static var allKeys: [String] {
        Array(strings.keys).sorted()
    }

    public static func hasBothTranslations(for key: String) -> Bool {
        guard let pair = strings[key] else { return false }
        return !pair.tr.isEmpty && !pair.en.isEmpty
    }

    private static let strings: [String: (tr: String, en: String)] = [
        // App general
        "app.name": ("NotchForge", "NotchForge"),
        "app.tagline": ("Modüler macOS araç takımı & Dinamik Ada", "Modular macOS toolkit & Dynamic Island"),
        "app.privacy_badge": ("%100 Yerel · Telemetri Yok · Hesap Yok", "100% Local · No Telemetry · No Account"),
        "app.settings": ("Ayarlar...", "Settings..."),
        "app.settings_short": ("Ayarlar", "Settings"),
        "app.module_manager": ("Modül Yöneticisi", "Module Manager"),
        "app.quit": ("Çıkış", "Quit"),
        "app.enabled": ("Açık", "On"),
        "app.disabled": ("Kapalı", "Off"),
        "app.active": ("Aktif", "Active"),
        "app.unloaded": ("Yüklü değil (0 CPU)", "Unloaded (0 CPU)"),
        "app.search_modules": ("Modül veya araç ara...", "Search modules or tools..."),
        "app.apply": ("Uygula", "Apply"),
        "app.reset": ("Sıfırla", "Reset"),
        "app.add": ("Ekle", "Add"),
        "app.delete": ("Sil", "Delete"),
        "app.clear": ("Temizle", "Clear"),
        "app.copy": ("Kopyala", "Copy"),
        "app.copied": ("Kopyalandı", "Copied"),
        "app.done": ("Tamam", "Done"),
        "app.cancel": ("İptal", "Cancel"),
        "app.open_settings": ("Sistem Ayarlarını Aç", "Open System Settings"),
        "app.request_permission": ("İzin İste", "Request"),
        "app.granted": ("Verildi", "Granted"),
        "app.missing": ("Eksik", "Missing"),
        "app.language": ("Arayüz Dili", "Interface Language"),
        "app.launch_at_login": ("Girişte başlat", "Launch at login"),
        "app.version": ("Sürüm", "Version"),

        // Tabs / Sidebar
        "tab.dashboard": ("Özet", "Overview"),
        "tab.modules": ("Modüller", "Modules"),
        "tab.island": ("Dinamik Ada", "Dynamic Island"),
        "tab.system": ("Sistem", "System"),
        "tab.power": ("Güç", "Power"),
        "tab.tools": ("Araçlar", "Tools"),
        "tab.audio": ("Ses", "Audio"),
        "tab.windows": ("Pencere", "Windows"),
        "tab.input": ("Fare & Klavye", "Input"),
        "tab.productivity": ("Pano & URL", "Clipboard & URL"),
        "tab.capture": ("Ekran & OCR", "Capture & OCR"),
        "tab.cleaner": ("Temizleyici", "Cleaner"),
        "tab.permissions": ("İzinler", "Permissions"),
        "tab.general": ("Genel", "General"),

        // Dynamic Island tabs
        "island.tab.media": ("Medya", "Media"),
        "island.tab.shelf": ("Raf", "Shelf"),
        "island.tab.controls": ("Kontrol", "Controls"),
        "island.tab.mirror": ("Ayna", "Mirror"),

        // Dynamic Island settings & states
        "island.title": ("MacBook Dinamik Ada", "MacBook Dynamic Island"),
        "island.desc": ("Çentik çevresinde canlı medya, dosya rafı, hızlı kontroller, kamera aynası ve HUD bildirimleri.", "Live media, drop shelf, quick controls, camera mirror, and HUD notifications around the notch."),
        "island.hover_expand": ("Üzerine gelince genişlet", "Expand on hover"),
        "island.drag_expand": ("Dosya sürüklerken Raf'ı aç", "Open Shelf when dragging files"),
        "island.hide_fullscreen": ("Tam ekranda gizle", "Hide in fullscreen"),
        "island.compact_wings": ("Kapalıyken çentik yanında canlı etkinlik kanatlarını göster", "Show compact Live Activity wings next to notch when collapsed"),
        "island.hover_delay": ("Açılma gecikmesi", "Open delay"),
        "island.close_delay": ("Kapanma gecikmesi", "Auto-close delay"),
        "island.width_offset": ("Genişlik ayarı", "Width offset"),
        "island.height_offset": ("Yükseklik ayarı", "Height offset"),
        "island.screen_mode": ("Gösterim ekranı", "Display target"),
        "island.screen.builtin": ("Yerleşik MacBook ekranı", "Built-in MacBook display"),
        "island.screen.main": ("Aktif ekran", "Active display"),
        "island.screen.all": ("Birincil ekran", "Primary display"),
        "island.active_tabs": ("Etkin sekmeler", "Enabled tabs"),
        "island.test_hud": ("Test HUD Göster", "Show Test HUD"),
        "island.toggle_expand": ("Ada'yı Aç/Kapat", "Toggle Island"),
        "island.pin": ("Sabitle", "Pin"),
        "island.unpin": ("Sabitlemeyi kaldır", "Unpin"),
        "island.drop_hint": ("Dosya, görsel veya metni buraya bırakın", "Drop files, images, or text here"),
        "island.shelf_empty": ("Raf boş — dosya sürükleyip bırakın", "Shelf is empty — drag & drop items here"),
        "island.reveal_finder": ("Finder'da Göster", "Reveal in Finder"),
        "island.share": ("Paylaş", "Share"),
        "island.no_media": ("Şu an medya çalmıyor", "Nothing playing"),
        "island.media_hint": ("Spotify, Müzik veya tarayıcıdan bir şey oynatın", "Play something in Spotify, Music, or your browser"),
        "island.camera_needed": ("Kamera izni gerekli", "Camera permission required"),
        "island.camera_privacy": ("Kamera yalnızca bu sekme açıkken çalışır.", "Camera only runs while this tab is visible."),
        "island.mirror_unavailable": ("Kamera bulunamadı", "No camera available"),
        "island.test_hud_title": ("Dinamik Ada Hazır", "Dynamic Island Ready"),
        "island.test_hud_sub": ("Bildirimler burada canlı olarak görünür", "Live notifications appear right here"),

        // Timer
        "timer.title": ("Odak Sayacı", "Focus Timer"),
        "timer.start": ("Başlat", "Start"),
        "timer.pause": ("Duraklat", "Pause"),
        "timer.reset": ("Sıfırla", "Reset"),
        "timer.finished": ("Süre doldu!", "Time's up!"),
        "timer.sound_settings": ("Sayaç Sesi", "Timer Sound"),
        "timer.sound_enabled": ("Bitiş sesi çal", "Play completion sound"),
        "timer.sound_choice": ("Uyarı sesi", "Alert sound"),
        "timer.sound_volume": ("Ses seviyesi", "Volume"),
        "timer.sound_repeat": ("Tekrar sayısı", "Repeat count"),
        "timer.sound_preview": ("Test Et", "Preview"),
        "timer.sound_stop": ("Durdur", "Stop"),
        "timer.sound.pomodoroBell": ("Pomodoro Zili", "Pomodoro Bell"),
        "timer.sound.zenChime": ("Zen Çanı", "Zen Chime"),
        "timer.sound.digitalAlarm": ("Dijital Alarm", "Digital Alarm"),
        "timer.sound.crystalArpeggio": ("Kristal Arpej", "Crystal Arpeggio"),
        "timer.sound.systemGlass": ("Glass (macOS)", "Glass (macOS)"),
        "timer.sound.systemHero": ("Hero (macOS)", "Hero (macOS)"),
        "timer.sound.systemPing": ("Ping (macOS)", "Ping (macOS)"),
        "timer.sound.systemSubmarine": ("Submarine (macOS)", "Submarine (macOS)"),
        "timer.sound.systemTink": ("Tink (macOS)", "Tink (macOS)"),

        // Modules
        "module.dynamicIsland.name": ("Dinamik Ada", "Dynamic Island"),
        "module.dynamicIsland.desc": ("MacBook çentiği için animasyonlu ada: medya, raf, kontrol merkezi, kamera aynası ve HUD.", "Animated notch companion: media, drop shelf, quick controls, camera mirror, and HUD."),
        "module.systemMonitor.name": ("Sistem İzleyici", "System Monitor"),
        "module.systemMonitor.desc": ("Canlı CPU, GPU, bellek, pil sağlığı, güç tüketimi, sıcaklık ve ağ hızı göstergesi.", "Live CPU, GPU, memory, battery health, power, thermal state, and network monitor."),
        "module.audio.name": ("Ses & Mikser", "Audio & Mixer"),
        "module.audio.desc": ("Ses cihazı değiştirici, mikrofon susturma, uygulama bazlı ses mikseri ve Apple Music engelleyici.", "Output/input switcher, mic mute, per-app volume mixer, and Apple Music launch blocker."),
        "module.windowManager.name": ("Pencere & Dock", "Windows & Dock"),
        "module.windowManager.desc": ("Pencere yaslama kısayolları, kenara sürükleyerek hizalama ve uygulama değiştirici.", "Window snapping shortcuts, edge drag snapping, and quick app/window switcher."),
        "module.input.name": ("Fare, Klavye & Güç", "Mouse, Keyboard & Power"),
        "module.input.desc": ("Ters/yumuşak fare kaydırma, ivme kapatma, yan tuşlar, metin kısaltmaları ve uyanık tutma.", "Invert/smooth scroll, disable acceleration, side buttons, text snippets, and Keep Awake."),
        "module.productivity.name": ("Pano & URL Araçları", "Clipboard & URL Tools"),
        "module.productivity.desc": ("Yerel pano geçmişi, düz metin yapıştırma ve takip parametresi temizleyici.", "Local clipboard history, paste as plain text, and tracking parameter cleaner."),
        "module.capture.name": ("Ekran Yakalama & OCR", "Capture & OCR"),
        "module.capture.desc": ("Hızlı ekran görüntüsü, Dinamik Ada rafına gönderme ve yerel Vision OCR metin tanıma.", "Quick screenshots, send to Island Shelf, and local Vision OCR text extraction."),
        "module.cacheCleaner.name": ("Önbellek & RAM", "Cache & RAM Cleaner"),
        "module.cacheCleaner.desc": ("RAM dosya önbelleğini boşaltır, kullanıcı/tarayıcı/geliştirici/DNS sistem önbelleklerini güvenle tarayıp temizler.", "Flushes RAM file cache and safely scans & cleans user, browser, developer, and DNS system caches."),

        // Presets
        "preset.fullSuite": ("Tam Paket", "Full Suite"),
        "preset.minimal": ("Minimal", "Minimal"),
        "preset.developer": ("Geliştirici", "Developer"),
        "preset.creator": ("İçerik Üretici", "Creator"),
        "preset.islandOnly": ("Sadece Ada", "Island Only"),
        "preset.title": ("Hazır Profiller", "Presets"),

        // Permissions
        "perm.accessibility.name": ("Erişilebilirlik", "Accessibility"),
        "perm.accessibility.desc": ("Pencere yaslama, fare kaydırma kuralları, yan tuşlar ve metin kısaltmaları için gereklidir.", "Needed for window snapping, scroll rules, side buttons, and text snippets."),
        "perm.screenRecording.name": ("Ekran Kaydı", "Screen Recording"),
        "perm.screenRecording.desc": ("Pencere listesi önizleme, ekran yakalama ve OCR için gereklidir.", "Needed for window previews, screenshots, and screen OCR."),
        "perm.camera.name": ("Kamera", "Camera"),
        "perm.camera.desc": ("Dinamik Ada içindeki hızlı kamera aynası için gereklidir.", "Needed for the quick camera mirror inside Dynamic Island."),
        "perm.microphone.name": ("Mikrofon", "Microphone"),
        "perm.microphone.desc": ("Mikrofon susturma durumu ve ses girişi kontrolü için gereklidir.", "Needed for microphone mute state and input control."),

        // System Monitor
        "sys.cpu": ("CPU", "CPU"),
        "sys.gpu": ("GPU", "GPU"),
        "sys.memory": ("Bellek", "Memory"),
        "sys.battery": ("Pil", "Battery"),
        "sys.network": ("Ağ", "Network"),
        "sys.thermal": ("Termal", "Thermal"),
        "sys.charging": ("Şarj Oluyor", "Charging"),
        "sys.on_battery": ("Pilde", "On Battery"),
        "sys.plugged_in": ("Prize Takılı", "Plugged In"),
        "sys.cycles": ("Döngü", "Cycles"),
        "sys.health": ("Sağlık", "Health"),
        "sys.menubar_show": ("Menü çubuğunda göster", "Show in menu bar"),
        "sys.alerts": ("Uyarı eşikleri", "Alert thresholds"),
        "sys.thermal.nominal": ("Normal", "Nominal"),
        "sys.thermal.fair": ("Ilık", "Fair"),
        "sys.thermal.serious": ("Sıcak", "Serious"),
        "sys.thermal.critical": ("Kritik", "Critical"),

        // Power & Battery Card
        "pwr.section": ("GÜÇ", "POWER"),
        "pwr.significant_energy": ("Önemli enerji kullanan uygulamalar", "Apps using significant energy"),
        "pwr.no_high_energy": ("Şu an yüksek enerji tüketen uygulama yok", "No apps using significant energy"),
        "pwr.battery_temp": ("Pil sıcaklığı", "Battery temperature"),
        "pwr.system_power": ("Sistem", "System"),
        "pwr.remaining_time": ("Kalan pil süresi", "Remaining battery time"),
        "pwr.system_estimate": ("Sistem tahmini", "System estimate"),
        "pwr.battery_health": ("Pil sağlığı", "Battery health"),
        "pwr.cycles_suffix": ("döngü", "cycles"),
        "pwr.calculating": ("Hesaplanıyor...", "Calculating..."),
        "pwr.full": ("Tam dolu", "Fully charged"),
        "media.playing_in_browser": ("Tarayıcıda medya oynatılıyor", "Playing media in browser"),

        // Audio
        "audio.output": ("Çıkış Cihazı", "Output Device"),
        "audio.input": ("Giriş Cihazı", "Input Device"),
        "audio.master_volume": ("Ana Ses", "Master Volume"),
        "audio.mic_mute": ("Mikrofonu Sustur", "Mute Mic"),
        "audio.mic_muted": ("Mikrofon Sessiz", "Mic Muted"),
        "audio.mic_live": ("Mikrofon Açık", "Mic Live"),
        "audio.mixer": ("Uygulama Bazlı Ses Mikseri", "Per-App Volume Mixer"),
        "audio.mixer_note": ("CoreAudio Process Tap ile tüm uygulamalar için %0–%200 arası bağımsız ses ve susturma kontrolü.", "Independent 0%–200% volume and mute control for all apps via CoreAudio Process Tap."),
        "audio.tap_permission_error": ("Uygulama bazlı ses kontrolü için Sistem Ses Kaydı izni gerekiyor.", "System Audio Recording permission is required for per-app volume control."),
        "audio.tap_silent_permission_error": ("macOS uygulama sesine sessiz akış gönderiyor. Sistem Ayarları → Gizlilik ve Güvenlik → Ekran ve Sistem Ses Kaydı → Yalnızca Sistem Ses Kaydı bölümünde NotchForge'u açın (güncelleme sonrası kapatıp tekrar açın).", "macOS is sending silence to the app audio tap. Enable NotchForge under System Settings → Privacy & Security → Screen & System Audio Recording → System Audio Recording Only (toggle off and back on after updating)."),
        "audio.request_audio_privacy": ("İzin İste", "Request Permission"),
        "audio.open_audio_privacy": ("Ses Kaydı İznini Aç", "Open Audio Recording Settings"),
        "audio.block_apple_music": ("Apple Music otomatik açılışını engelle", "Block Apple Music auto-launch"),
        "audio.blocked_toast": ("Apple Music engellendi", "Apple Music blocked"),
        "audio.focus_app": ("Aç", "Focus"),

        // Windows
        "win.snap_actions": ("Pencere Yaslama", "Window Snapping"),
        "win.left": ("Sol Yarım", "Left Half"),
        "win.right": ("Sağ Yarım", "Right Half"),
        "win.center_half": ("Orta Yarım", "Center Half"),
        "win.top": ("Üst Yarım", "Top Half"),
        "win.bottom": ("Alt Yarım", "Bottom Half"),
        "win.center": ("Orta", "Center"),
        "win.maximize": ("Tamamını Kapla", "Maximize"),
        "win.almost_maximize": ("Neredeyse Tamamı", "Almost Maximize"),
        "win.max_height": ("Azami Yükseklik", "Maximize Height"),
        "win.make_larger": ("Büyüt", "Make Larger"),
        "win.make_smaller": ("Küçült", "Make Smaller"),
        "win.restore": ("Önceki Boyuta Getir", "Restore"),
        "win.next_display": ("Sonraki Ekran", "Next Display"),
        "win.prev_display": ("Önceki Ekran", "Previous Display"),
        "win.left_third": ("İlk Üçte Bir", "First Third"),
        "win.center_third": ("Orta Üçte Bir", "Center Third"),
        "win.right_third": ("Son Üçte Bir", "Last Third"),
        "win.left_two_thirds": ("İlk İki Üçte Bir", "First Two Thirds"),
        "win.center_two_thirds": ("Ortadaki Üçte İki", "Center Two Thirds"),
        "win.right_two_thirds": ("Son İki Üçte Bir", "Last Two Thirds"),
        "win.top_left": ("Sol Üst", "Top Left"),
        "win.top_right": ("Sağ Üst", "Top Right"),
        "win.bottom_left": ("Sol Alt", "Bottom Left"),
        "win.bottom_right": ("Sağ Alt", "Bottom Right"),
        "win.group.halves": ("Yarımlar", "Halves"),
        "win.group.quarters": ("Çeyrekler", "Quarters"),
        "win.group.thirds": ("Üçte Birler", "Thirds"),
        "win.group.size": ("Boyut & Ekran", "Size & Display"),
        "win.shortcuts": ("Rectangle kısayolları (⌥⌘, ⌃⌘, ⌃⌥⇧)", "Rectangle shortcuts (⌥⌘, ⌃⌘, ⌃⌥⇧)"),
        "win.cmd_tab_switcher": ("⌘Tab Pencere Değiştirici", "⌘Tab Window Switcher"),
        "win.cmd_tab_desc": ("⌘Tab ile uygulamalar yerine tüm açık ve simge durumundaki pencereleri önizlemeyle gösterir.", "Replaces ⌘Tab with a visual switcher showing every open and minimized window."),
        "win.dock_preview": ("Dock Hover Önizleme", "Dock Hover Previews"),
        "win.dock_preview_desc": ("Dock'ta bir uygulamanın üzerine gelince açık pencerelerini ve tarayıcı sekmelerini gösterir.", "Shows open windows and browser tabs when hovering an app icon in the Dock."),
        "win.dock_hover_delay": ("Dock hover gecikmesi", "Dock hover delay"),
        "win.ax_missing_banner": ("Dock önizleme, ⌘Tab ve kısayollar için Erişilebilirlik izni gerekli. Güncelleme sonrası çalışmıyorsa Sistem Ayarları'ndan NotchForge'u kapatıp tekrar açın.", "Accessibility permission is required for Dock previews, ⌘Tab, and shortcuts. After updating, toggle NotchForge off and back on in System Settings."),
        "win.grant_ax": ("Erişilebilirlik İzni Ver", "Grant Accessibility"),
        "win.minimized": ("Küçültüldü", "Minimized"),
        "win.tabs": ("Sekmeler", "Tabs"),
        "win.no_windows": ("Açık pencere yok", "No open windows"),
        "win.switcher_hint": ("Tab / ←→ Seç · W Kapat · M Küçült · Esc İptal", "Tab / ←→ Select · W Close · M Minimize · Esc Cancel"),
        "win.edge_snap": ("Ekran kenarına sürükleyerek yasla", "Snap by dragging to screen edges"),
        "win.switcher": ("Açık Pencereler", "Open Windows"),
        "win.quit_last_window": ("Son pencere kapanınca uygulamayı kapat", "Quit app on last window close"),
        "win.refresh": ("Yenile", "Refresh"),

        // Input & Power
        "input.invert_scroll": ("Harici fare kaydırmasını ters çevir", "Invert external mouse scrolling"),
        "input.smooth_scroll": ("Yumuşak fare kaydırma", "Smooth mouse scrolling"),
        "input.disable_accel": ("Fare ivmesini kapat", "Disable mouse acceleration"),
        "input.side_buttons": ("Fare yan tuşları", "Mouse side buttons"),
        "input.side_back": ("Yan Tuş 3", "Side Button 3"),
        "input.side_forward": ("Yan Tuş 4", "Side Button 4"),
        "input.snippets": ("Metin Kısaltmaları (Snippets)", "Text Snippets"),
        "input.trigger": ("Tetikleyici", "Trigger"),
        "input.replacement": ("Genişletilmiş metin", "Replacement text"),
        "input.keep_awake": ("Uyanık Tut", "Keep Awake"),
        "input.keep_awake_on": ("Uyku engelleniyor", "Sleep prevented"),
        "input.keep_awake_off": ("Normal uyku düzeni", "Normal sleep"),
        "input.indefinite": ("Süresiz", "Indefinite"),

        // Productivity
        "prod.clipboard": ("Pano Geçmişi", "Clipboard History"),
        "prod.clipboard_empty": ("Henüz kayıt yok", "No clipboard items yet"),
        "prod.paste_plain": ("Düz Metin Yapıştır", "Paste Plain Text"),
        "prod.clean_url": ("URL Temizle", "Clean URL"),
        "prod.auto_clean_url": ("Kopyalanan URL'lerde takip parametrelerini otomatik temizle", "Auto-strip tracking params on copy"),
        "prod.url_cleaned": ("takip parametresi temizlendi", "tracking params removed"),
        "prod.no_trackers": ("Temizlenecek takip parametresi yok", "No tracking parameters found"),
        "prod.history_limit": ("Geçmiş limiti", "History limit"),
        "prod.plain_done": ("Düz metin olarak hazırlandı", "Prepared as plain text"),

        // Capture & OCR
        "cap.area": ("Alan Yakala", "Capture Area"),
        "cap.window": ("Pencere Yakala", "Capture Window"),
        "cap.fullscreen": ("Tam Ekran", "Fullscreen"),
        "cap.ocr": ("Ekran OCR", "Screen OCR"),
        "cap.send_to_shelf": ("Çekimleri Dinamik Ada Rafı'na ekle", "Add captures to Dynamic Island Shelf"),
        "cap.ocr_done": ("Metin kopyalandı", "Text copied"),
        "cap.ocr_empty": ("Metin algılanamadı", "No text detected"),

        // Cache & RAM Cleaner
        "clean.ram_title": ("RAM Önbelleği", "RAM Cache"),
        "clean.ram_cached": ("Önbelleklenen Dosyalar", "Cached Files"),
        "clean.ram_purgeable": ("Temizlenebilir", "Purgeable"),
        "clean.ram_free": ("Serbest", "Free"),
        "clean.ram_flush": ("RAM Önbelleğini Temizle", "Flush RAM Cache"),
        "clean.ram_dns_flush": ("RAM + DNS Önbelleği", "Flush RAM + DNS"),
        "clean.admin_note": ("macOS /usr/sbin/purge ve DNS temizliği için Touch ID / yönetici onayı ister.", "Requires Touch ID / admin prompt for macOS /usr/sbin/purge and DNS flush."),
        "clean.disk_title": ("Sistem & Kullanıcı Önbellekleri", "System & User Caches"),
        "clean.scan": ("Tara", "Scan"),
        "clean.scanning": ("Taranıyor...", "Scanning..."),
        "clean.clean_selected": ("Seçilenleri Temizle", "Clean Selected"),
        "clean.cleaning": ("Temizleniyor...", "Cleaning..."),
        "clean.freed": ("temizlendi", "freed"),
        "clean.cancelled": ("İşlem iptal edildi", "Cancelled"),
        "clean.nothing_selected": ("Temizlenecek kategori seçin", "Select at least one category"),
        "clean.ram_done": ("RAM önbelleği temizlendi", "RAM cache flushed"),
        "clean.dns_done": ("RAM ve DNS önbelleği temizlendi", "RAM & DNS cache flushed"),
        "clean.safe_note": ("Korumalı iCloud / sistem dosyaları otomatik olarak atlanır; kişisel belgelerinize dokunulmaz.", "Protected iCloud / system caches are skipped automatically; personal files are never touched."),
        "clean.cat.userAppCaches": ("Kullanıcı Uygulama Önbellekleri", "User App Caches"),
        "clean.cat.browserCaches": ("Tarayıcı Önbellekleri", "Browser Caches"),
        "clean.cat.userLogs": ("Uygulama Günlükleri (Logs)", "Application Logs"),
        "clean.cat.devCaches": ("Geliştirici Önbellekleri (Xcode/Swift/Brew)", "Developer Caches (Xcode/Swift/Brew)"),
        "clean.cat.tempFiles": ("Geçici Sistem Dosyaları (Temp)", "Temporary Files"),
        "clean.quick_btn": ("Önbellek", "Clean")
    ]
}
