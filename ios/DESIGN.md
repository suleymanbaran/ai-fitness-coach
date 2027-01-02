# Coach iOS — Tasarım Sistemi (`DESIGN.md`)

Bu doküman, `Coach` iOS uygulamasının görsel yönünü, etkileşim fiziğini, tipografisini ve arayüz dili kurallarını tek yerde toplar. Kullanım ortamı: **karanlık, tek elle tutulan, -2 katta internetsiz çalışabilen spor salonu aracı (Operate modu)**.

## 1. Yön ve İlkeler

- **Araç, vitrin değil.** Her ekran tek bir karar veya eyleme hizmet eder: sıradaki seti kaydet, süreyi gör, internet geldiğinde eşitle.
- **Sıcaklık değil, okunabilirlik.** Salonda iki metreden ve kilit ekranından bir bakışta okunabilen yüksek kontrastlı yüzeyler, geniş dokunma hedefleri (48–52 pt) ve sabit genişlikli rakamlar (`monospacedDigit`).
- **Tek odak rengi.** Ana eylem ve aktif durum `#C8F542` (volt); dinlenme sayacı `#38BDF8` (cyan); süre aşımı veya atlama `#FB7185` (coral); offline kuyruk ve alternatif hareket `#F59E0B` (amber).
- **Reddedilen alışkanlıklar:** dekoratif glassmorphism bulanıklığı, gradyan metin, tümü büyük harf üst başlıklar (eyebrow/kicker), her kartın solunda renkli şerit, gereksiz gölge yığınları, sahte/doldurma istatistikler.

## 2. Renk Token'ları (`DesignTokens.swift`)

| Token | Hex | Kullanım |
| --- | --- | --- |
| `canvas` | `#0A0B0E` | OLED siyahına yakın ana zemin (düşük parlaklık, yüksek pil verimi) |
| `surface` | `#13161C` | Kart, alt panel ve sheet yüzeyi |
| `well` | `#1B1F27` | Giriş kutusu, stepper yuvası, pasif çip |
| `hairline` | `rgba(255,255,255,0.09)` | 1 pt yüzey ayracı |
| `ink` | `#F4F5F7` | Birincil metin (kontrast ≥ 14:1) |
| `inkMuted` | `#9AA0AE` | İkincil bilgi (kontrast ≥ 6.5:1) |
| `inkSubtle` | `#6E7485` | Pasif etiket, yer tutucu |
| `volt` | `#C8F542` | Tek ana vurgu: aktif set, birincil CTA, tamamlanan ilerleme |
| `onVolt` | `#0A0B0E` | `volt` üzerindeki metin ve ikonlar |
| `restCyan` | `#38BDF8` | Dinlenme sayacı ve aktif zaman göstergesi |
| `alertCoral` | `#FB7185` | Dinlenme aşımı, silme/vazgeçme, set atlama |
| `queueAmber` | `#F59E0B` | Offline mod, senkron bekleyen kayıtlar, alternatif hareket (`ALT`) |

## 3. Tipografi ve Aralıklar

- **Yazı tipi:** Sistem `SF Pro` (yuvarlatılmamış, yüksek x-yüksekliği) + tüm rakamlarda (kg, tekrar, RIR, sayaç) `.monospacedDigit()`.
- **Ölçek:**
  - Sayaç / geri sayım: 52 pt Bold
  - Ağırlık / tekrar girişi: 28 pt Bold (iPhone'da tek elle net okunur)
  - Hareket başlığı: 24 pt Bold, sol hizalı, dengeli satır kırılması
  - Bölüm başlığı: 16 pt Semibold, cümle düzeni (sentence case)
  - Gövde / buton: 15–16 pt Medium
  - Yardımcı bilgi / çip: 12–13 pt Medium (asla 11 pt altına inmez)
- **Aralık skalası:** `4 / 8 / 12 / 16 / 24 / 32 pt`.
- **Dokunma hedefleri:** Her birincil ve stepper butonu en az `48 × 48 pt`. Kart içi yardımcı aksiyonlar en az `44 pt` yükseklik.
- **Köşe yarıçapı hiyerarşisi:** Dış kart `22 pt`, iç kontrol/stepper `12 pt`, küçük rozet/çip `8 pt`.

## 4. Hareket ve Jest Sözleşmesi

1. **İki fazlı kaydırma (Track vs Release):**
   - Parmak ekrandayken (`Track`): geçiş süresi yok, yay yok; kart `DragGesture` ile parmağı 1:1 izler. Dinlenme kartında sağa kaydırmaya `0.2` direnç (rubber-band) uygulanır.
   - Sağdaki sıradaki kart (`PeekCard`), `dragOffset`'ten türetilen ölçek ve opaklıkla aynı anda öne gelir (tek kaynak: `progress`).
   - Parmak kalktığında (`Release`): mesafe (`≥ 92 pt`) **veya** hız (`predictedEndTranslation ≥ 160 pt`) eşiği geçilirse hareket yönünde çıkış yapılır. Eşik geçilmezse yay (`spring(duration: 0.34, bounce: 0.18)`) ile geri oturur.
2. **Sadece parmak kuvvetiyle sekme (bounce):**
   - Butonla ilerlemede (`Seti Bitir`, `Sonraki Set`) `bounce: 0` (`spring(duration: 0.28, bounce: 0)`) kullanılır.
3. **Etkileşim koruması:**
   - Metin/rakam giriş alanları ve stepper satırları yatay kaydırmayı başlatmaz.
   - `accessibilityReduceMotion` açıkken kaydırma yerine anında geçiş/solma uygulanır.
4. **Haptik geri bildirim:**
   - Set tamamlama: `notificationOccurred(.success)`
   - Kaydırma eşiği geçişi: `impactOccurred(style: .light)`
   - Stepper (`-2.5/+2.5`, `-15/+15`): `selectionChanged()`

## 5. Dil ve Mikro-Metin Kuralları

- Tüm arayüz metinleri, kilit ekranı kartları ve hata mesajları sade, doğal **İngilizce** ve **etken fiil** kullanır (`Complete Set`, `Next Set`, `Swap / Alt`, `Move later`, `Skip`, `Sync now`, `Save Workout`).
- Hata mesajları özür dilemez; ne olduğunu ve en küçük çözümü söyler (`"Saved offline. It will sync automatically when you're back online."`).
- Orta nokta (`·`) ve uzun tire (`—`) yalnızca doğal birim/set çiftlerinde (`Set 2 / 4`) kullanılır, etiket süslemesi için kullanılmaz.
- Boş ekranlar yönlendirici tek bir aksiyon sunar.
