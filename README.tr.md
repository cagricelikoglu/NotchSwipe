<p align="center">
  <img src="assets/logo-banner.svg" alt="NotchSwipe — MacBook çentiğini akıcı bir macOS Space kontrolüne dönüştürün" width="100%">
</p>

<p align="center">
  <a href="https://www.apple.com/macos/"><img src="https://img.shields.io/badge/macOS-13.0%2B-090B10?logo=apple&logoColor=white" alt="macOS 13.0+"></a>
  <a href="https://swift.org"><img src="https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white" alt="Swift 6.0"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/Lisans-PolyForm%20Noncommercial%201.0.0-334155.svg" alt="PolyForm Noncommercial 1.0.0"></a>
  <img src="https://img.shields.io/badge/Ba%C4%9F%C4%B1ml%C4%B1l%C4%B1k-S%C4%B1f%C4%B1r-CBD5E1" alt="Sıfır Bağımlılık">
  <a href="README.md"><img src="https://img.shields.io/badge/EN-English%20README-1E222A?labelColor=090B10" alt="English README"></a>
</p>

**NotchSwipe**, MacBook ekran çentiğini (notch) macOS **Space (Masaüstü)** geçişleri ve **Mission Control** için dokunsal, akıcı bir kontrol alanına dönüştüren hafif ve yerel bir menü çubuğu uygulamasıdır.

Tamamen saf **Swift 6**, **AppKit** ve **CoreAnimation** ile geliştirilmiştir — üçüncü parti bağımlılık içermez, internete bağlanmaz ve boşta **~%0 CPU / GPU** kullanacak şekilde olay tabanlı (event-driven) çalışır.

---

## Gereksinimler

- **macOS 13.0 (Ventura)** veya üzeri (**Apple Silicon / `arm64`**)
- Dahili çentikli ekrana sahip bir **MacBook** *(çentiksiz harici ekranlarda güvenle pasif kalır)*
- *(Sadece kaynak koddan derlemek isterseniz)* **Xcode Command Line Tools** / **Swift 6**

---

## Kurulum Kılavuzu

### Seçenek 1: Hazır Uygulamayı İndir *(En Kolay Yol)*

1. [**Releases**](../../releases/latest) sayfasından en güncel `NotchSwipe-v1.0.0-macos-arm64.zip` dosyasını indirin ve arşivden çıkarın.
2. Çıkan **`NotchSwipe.app`** uygulamasını **Uygulamalar (`/Applications`)** klasörüne sürükleyin.
3. Uygulama ad-hoc (yerel) imzalı olduğu için macOS ilk açılışta güvenlik uyarısı verebilir. Terminal'i açıp şu komutu çalıştırarak karantina etiketini kaldırın:
   ```bash
   xattr -cr /Applications/NotchSwipe.app
   ```
4. `NotchSwipe.app` uygulamasını başlatın. Menü çubuğunun sağ üst köşesinde çentik ikonu görünecektir.
5. **Erişilebilirlik (Accessibility) iznini verin:**
   - **Sistem Ayarları → Gizlilik ve Güvenlik → Erişilebilirlik** yolunu izleyin.
   - Listede **NotchSwipe** anahtarını açın.
   - İzin sonrası Space geçişi hemen tepki vermezse menü çubuğundaki **Restart NotchSwipe to Apply Permission** seçeneğine tıklayın.

---

### Seçenek 2: Kaynak Koddan Derle *(Geliştiriciler İçin)*

Sisteminizde Xcode Command Line Tools yoksa önce kurun:

```bash
xcode-select --install
```

Ardından repoyu indirip release `.app` paketini oluşturun:

```bash
git clone <repo-url>
cd NotchSwipe
./scripts/bundle.sh
```

Oluşan uygulamayı `/Applications` klasörüne kopyalayıp başlatın:

```bash
cp -R dist/NotchSwipe.app /Applications/
open /Applications/NotchSwipe.app
```

*(İsteğe bağlı)* Birim testlerini çalıştırmak için:

```bash
swift test
```

---

## Nasıl Kullanılır?

| Hareket | İşlev |
| --- | --- |
| **Çentikte Sola / Sağa Kaydır** | Komşu Space (Masaüstü) ekranına yerel macOS trackpad fiziğiyle geçer. Sürüklemeye başladıktan sonra imlecin menü çubuğunda kalması gerekmez. |
| **Çentiğe Çift Tıkla** | **Mission Control** görünümünü açar ve çentik çevresinde merkezden dışa doğru **Mercury Chrome** sıvı dalga geri bildirimi gösterir. |
| **Menü Çubuğu İkonu** | Uygulamayı etkinleştir/duraklat, **Kaydırma Yönünü Ters Çevir**, **Tam Ekran Uygulamalarda Duraklat** ve **Girişte Başlat** seçeneklerini yönetin. |

### Öne Çıkan Detaylar
- **Mercury Chrome & Liquid Obsidian Tasarım:** Fiziksel çentiği düz dikey üst kesimle saran akışkan metalik kontur, elastik sürükleme dalgası ve yaylı geri sekme (`CVDisplayLink` durduğunda tamamen kapanır).
- **Space Geçiş Sürekliliği:** Trackpad veya kısayolla masaüstü değiştirirken kontur görünümü geçiş boyunca akıcı biçimde korunur.
- **Hareketi Azalt (Reduce Motion) Desteği:** macOS erişilebilirlik ayarlarına otomatik uyum sağlar.
- **Güvenli Çarpışma Koruması:** Pencere sürüklerken çentik üzerinden geçildiğinde yanlışlıkla tetiklenmez; çentik dışındaki tüm tıklamalar doğrudan menü çubuğuna iletilir.

---

## İzinler ve Gizlilik

- **Yalnızca Erişilebilirlik (Accessibility):** Çentik üzerindeki tıklama/sürükleme hareketlerini algılamak ve Space geçiş olaylarını tetiklemek için gerekir.
- **Sıfır Gereksiz İzin:** Ekran Kaydı, Giriş İzleme, Tam Disk Erişimi veya Ağ izni istemez.
- **Sıfır Telemetri:** Hiçbir sunucuya veri göndermez, tamamen cihazınızda çalışır.
- Ayrıntılar için [SECURITY.md](SECURITY.md) dosyasına göz atabilirsiniz.

---

## Sorun Giderme

- **"NotchSwipe hasarlı veya açılamıyor" uyarısı:** Yerel imzalı paketlerde macOS karantina uygular. Terminal'de `xattr -cr /Applications/NotchSwipe.app` komutunu çalıştırıp uygulamayı yeniden açın.
- **Erişilebilirlik izni verdim ama Space değişmiyor:** macOS bazen izin sonrası uygulamanın yeniden başlatılmasını ister. Menü çubuğundan **Restart NotchSwipe to Apply Permission** seçeneğine tıklayın.
- **Space kısayolları devre dışı uyarısı:** **Sistem Ayarları → Klavye → Klavye Kısayolları → Mission Control** altından sola/sağa alan geçiş kısayollarının etkin olduğundan emin olun.

---

## Lisans

[PolyForm Noncommercial License 1.0.0](LICENSE) ile lisanslanmıştır. Kişisel, eğitim ve ticari olmayan kullanım için tamamen ücretsizdir; ticari kullanım veya dağıtım için telif hakkı sahibinden ayrı lisans gerekir.
