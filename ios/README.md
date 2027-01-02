# Coach iOS Companion App

Mevcut AWS EC2 backend'ine bağlanan, **kilit ekranı geri sayımı (Live Activity / Dynamic Island)**, **kilit ekranından "Sonraki Set" ve "+15 sn" butonları (`AppIntents`)**, **ekran kilitliyken çalan yerel dinlenme alarmı** ve **-2 kat offline çalışma + otomatik senkronizasyon** özellikli native SwiftUI uygulaması.

Tasarım kararları ve etkileşim kuralları [DESIGN.md](DESIGN.md) dosyasında belgelenmiştir.

## Mimari

- **`CoachCore/`** — Paylaşılan Swift Package (modeller, TR/EN set arası süre ayrıştırıcısı, deterministik antrenman durum makinesi, App Group atomik dosya deposu, API istemcisi, FIFO offline sync yöneticisi, `WorkoutActivityAttributes`). Mac'te Xcode olmadan da `swift test` ile doğrulanır.
- **`CoachApp/`** — Ana SwiftUI iOS uygulaması (`1:1` kart kaydırma, haptikler, stepper'lar, `TimelineView` dinlenme halkası, Swift Charts geçmiş, Wake Lock, `.ambient` zil sesi).
- **`CoachWidgets/`** — WidgetKit Extension (`WorkoutLiveActivity` + `AdvanceWorkoutIntent` + `AdjustRestIntent`).

## Ücretsiz Apple ID ile iPhone'a Kurulum (\$0)

1. **Xcode'u yükle:** Mac App Store'dan **Xcode** indirip aç (ilk açılışta iOS bileşenini indirir).
2. **Projeyi aç:** `ios/CoachApp.xcodeproj` dosyasına çift tıkla.
3. **İmzalama (Signing):** Sol panelde `CoachApp` projesini seç:
   - `CoachApp` target → **Signing & Capabilities** → **Team** alanından ücretsiz Apple ID hesabını seç.
   - `Bundle Identifier` benzersiz değilse `com.<adın>.fitness` olarak değiştir.
   - **App Groups** bölümündeki `group.com.coach.fitness` kimliğini de kendi benzersiz adına (ör. `group.com.<adın>.fitness`) çevir.
   - Aynı adımı `CoachWidgets` target'ında da yap (Bundle ID: `com.<adın>.fitness.widgets` ve aynı App Group).
   - Eğer App Group adını değiştirdiysen `CoachCore/Sources/CoachCore/SharedStore.swift` içindeki `appGroupID` sabitini de aynı değerle güncelle.
4. **Çalıştır:** iPhone'unu kabloyla (veya aynı Wi-Fi'da) bağla, üst çubuktan iPhone'unu seç ve **Run (`⌘R`)** tuşuna bas.
5. **İlk giriş:** Uygulama açılınca EC2 sunucu adresini (`https://senin-domainin.com`) ve web giriş ekranında kullandığın `TELEGRAM_API_TOKEN` değerini girip **Bağlan ve Başla** de.
6. **-2 katta test:** İnternet varken şablon ve programların ekranda göründüğünü kontrol et; sonra uçak modunu açıp antrenman başlatabilir ve kilit ekranındaki canlı sayacı/butonları deneyebilirsin.

> **Not:** Ücretsiz Apple ID ile kurulan uygulamaların imzası **7 günde bir** yenilenir; haftada bir Mac'ten `⌘R` ile 10 saniyede yenileyebilirsin.

## Yerel Doğrulama

```bash
cd ios/CoachCore && swift test
```

> **Not:** `CoachCore` içindeki `WorkoutEngine` ve `OfflineSyncManager` testleri Xcode olmadan Command Line Tools ile çalışır.
