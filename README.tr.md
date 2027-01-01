<p align="center">
  <img src="docs/icon.png" width="112" height="112" alt="GridDesk simgesi">
</p>

<h1 align="center">GridDesk</h1>

<p align="center"><a href="README.md">English</a> · <b>Türkçe</b></p>

<p align="center">macOS için Windows tarzı masaüstü: simgeler sol üstten başlar, gerçek bir ızgaraya oturur ve bıraktığınız yerde kalır.<br>Ayrıca dosya dönüştürme, Mac'i uyanık tutma, sistem, ağ, ses ve güvenlik duvarı için tek panel.</p>

<p align="center">
  <a href="https://github.com/muratbulusx/GridDesk/actions/workflows/ci.yml"><img src="https://github.com/muratbulusx/GridDesk/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="https://github.com/muratbulusx/GridDesk/releases/latest"><img src="https://img.shields.io/github/v/release/muratbulusx/GridDesk" alt="Son sürüm"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-blue" alt="macOS 14+">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="MIT Lisansı"></a>
</p>

<p align="center"><b><a href="https://github.com/muratbulusx/GridDesk/releases/latest">macOS için indir</a></b></p>

<p align="center"><img src="docs/tr/hero.webp" width="840" alt="GridDesk ile örnek masaüstü: simgeler sol üstten sütun sütun, Sistem paneli açık"></p>

GridDesk küçük, açık kaynaklı bir menü çubuğu uygulamasıdır. Finder'ın masaüstüne çizdiği simgelerin yerine kendi ızgarasını koyar. Yeni dosyalar ilk boş hücreye yerleşir, sürüklenen simgeler hücreye oturur ve simge boyutunu değiştirmek düzeninizi bozmaz. Dosyalarınız olduğu yerde kalır, yalnızca gösterilme biçimi değişir.

## Masaüstü

- **Sol üstten başlayan, sütun öncelikli ızgara:** simgeler önce ilk sütunu yukarıdan aşağı doldurur, sonra bir sonraki sütuna geçer.
- **Sürükle ve oturt:** bir simgeyi herhangi bir yere bırakın, en yakın boş hücreye oturur.
- **Yeni dosyalar sol üstten itibaren ilk boş hücreye** yerleşir.
- **Otomatik Düzenle**, Ada, Türe, Tarihe veya Boyuta göre **Sırala** ve tek seferlik **Boşlukları Kapat**.
- **Daha uzun etiketler:** etiket başına 1 ile 5 satır arasında seçim yapın.
- Etiketin altında **öğe bilgisi** (örneğin bir dosyanın boyutu ya da bir klasördeki öğe sayısı), Finder'daki "Öğe bilgisini göster" gibi.
- **Finder gibi renk etiketleri:** etiketli klasörler etiket renginde görünür; sağ tık menüsünde Finder'daki renkli etiket noktaları vardır.
- **Finder tarzı dosya işlemleri:** açma, Birlikte Aç, Hızlı Bakış, yeniden adlandırma, Çöp Sepeti'ne taşıma, Bilgi Al, Sıkıştır, Çoğalt, Takma Ad Yap, Paylaş, kopyala/yapıştır ve yeni klasör. Yeni dosyalar kaynağın hemen yanında belirir.
- **Her şey geri alınır:** <kbd>⌘</kbd><kbd>Z</kbd>; taşınan simgeleri, sıralamayı, ad değişikliklerini, kopyalamaları, taşımaları, etiketleri ve çöpe atılanları geri getirir.
- **Dosyalarınıza dikkat eder:** kopyalama hiçbir dosyanın üzerine yazmaz, yarıda kalan kopya çöp bırakmaz ve bir sorun olursa size söylenir.
- **Menü çubuğunda yüzde:** uzun kopyalamalar ve Sıkıştır, GridDesk simgesinin yanında yüzdeyi gösterir.
- **İçeri ve dışarı sürükleme:** başka uygulamalardan masaüstüne dosya, tarayıcıdan resim veya e-posta eki bırakın ya da masaüstü simgelerini başka uygulamalara ve Finder pencerelerine sürükleyin.
- **Güvenli tasarım:** GridDesk'ten çıktığınızda Finder simgeleri geri gelir; GridDesk çökerse bir bekçi (watchdog) süreci onları geri yükler.
- İngilizce ve Türkçe arayüz.

### Neden Finder değil?

- **Simgeler sağda birikir.** Finder masaüstünü sağ üst köşeye hizalar. Soldan başlatma seçeneği yoktur.
- **Yeni dosyalar rastgele yerlere düşer.** Çoğu zaman diğer simgelerden uzakta ya da onların üstünde belirir.
- **Simge boyutunu veya aralığı değiştirmek her şeyi karıştırır.** Finder piksel konumlarını sakladığı için farklı bir ızgara, özenle kurduğunuz düzeni bozar.
- **Etiketler kısa kesilir.** Uzun dosya adları iki satırda kırpılır.

## Sağ tıkla dosya dönüştürme

<p align="center"><img src="docs/tr/convert.webp" width="640" alt="Bir videonun sağ tık menüsünde Dönüştür açık: MOV, GIF, MP3, M4A, WAV"></p>

Dosyaya sağ tıklayıp **Dönüştür**'ü seçin. Yalnızca o dosyaya uygun biçimler görünür ve her şey Mac'inizde yapılır.

| Kaynak | Hedef |
| --- | --- |
| Word, metin, Markdown, HTML | PDF, Word, düz metin |
| Excel, CSV | PDF, Excel, CSV |
| PowerPoint | PDF, slayt başına bir resim |
| PDF | Word (yalnızca metin), düz metin, resim |
| Resimler | PDF, JPEG, PNG, HEIC, WebP, TIFF; birkaçı tek PDF'te |
| Videolar | MP4, MOV, GIF ya da yalnızca sesi |
| Ses | MP3, M4A, WAV, FLAC |

Bazı biçimler için Microsoft Office ya da `ffmpeg` gerekir, bkz. [Sınırlamalar](#sınırlamalar).

Finder pencerelerinde **Servisler → GridDesk ile Dönüştür** altındadır, Terminal'de ise: `GridDesk --convert pdf rapor.docx`.

## Geri kalan her şey tek panelde

Menü çubuğundaki simgeye tıklayın. Görüntüler gerçek uygulamadan ve gerçek ölçümlerden, örnek dosyalarla alındı. İçlerinde yalnızca macOS ile gelen uygulamalar listelenir, Güvenlik görüntüsünde de örnek ayarlar vardır.

<table>
<tr>
<td align="center" valign="top" width="33%">
<img src="docs/tr/panel-system.webp" width="270" alt="Sistem">
<br><b>Sistem</b><br>İşlemci, grafik ve bellek yükü, buna hangi uygulamaların yol açtığı
</td>
<td align="center" valign="top" width="33%">
<img src="docs/tr/panel-network.webp" width="270" alt="Ağ">
<br><b>Ağ</b><br>İndirme ve yükleme hızı, ağı kullanan uygulamalar ve hız testi
</td>
<td align="center" valign="top" width="33%">
<img src="docs/tr/panel-sound.webp" width="270" alt="Ses">
<br><b>Ses</b><br>Aygıtlar ve her uygulama için ayrı ses ayarı
</td>
</tr>
<tr>
<td align="center" valign="top" width="33%">
<img src="docs/tr/panel-awake.webp" width="270" alt="Uyanık">
<br><b>Uyanık</b><br>Belirli bir süre ya da siz kapatana kadar, kapak kapalıyken de
</td>
<td align="center" valign="top" width="33%">
<img src="docs/tr/panel-desktop.webp" width="270" alt="Masaüstü">
<br><b>Masaüstü</b><br>Simge boyutu, aralık, etiketler, sıralama ve Windows gibi dönen fare tekerleği
</td>
<td align="center" valign="top" width="33%">
<img src="docs/tr/panel-security.webp" width="270" alt="Güvenlik">
<br><b>Güvenlik</b><br>Güvenlik duvarı, gizli mod ve Ekran Paylaşımı, ayrıca macOS'in diğer korumalarının açık olup olmadığı
</td>
</tr>
</table>

## Kurulum

1. [Releases](https://github.com/muratbulusx/GridDesk/releases/latest) sayfasından en güncel `GridDesk-x.y.z.zip` dosyasını indirin.
2. Arşivi açın ve **GridDesk.app** uygulamasını `/Applications` (Uygulamalar) klasörüne taşıyın.
3. **İlk açılış:** GridDesk Apple tarafından onaylı (notarized) değildir, bu yüzden macOS ilk seferde engeller. Bir kez açmayı deneyin, sonra **Sistem Ayarları → Gizlilik ve Güvenlik** bölümünde aşağı inip **Yine de Aç**'a tıklayın. (macOS 14'te uygulamaya sağ tıklayıp **Aç**'ı da seçebilirsiniz.) Ya da şunu çalıştırın:

   ```sh
   xattr -dr com.apple.quarantine /Applications/GridDesk.app
   ```

4. macOS, GridDesk'in **Masaüstü klasörüne** erişip erişemeyeceğini sorduğunda **İzin Ver**'e tıklayın. GridDesk masaüstü dosyalarınızı göstermek için bu izne ihtiyaç duyar.
5. İlk çalıştırmada GridDesk, **Finder**'ı denetlemek için izin isteyebilir. Bunu yalnızca bir kez, Finder'daki mevcut simge konumlarını okuyup düzeninizi korumak için kullanır. Reddetmeniz sorun değildir; bu durumda simgeleriniz sol üstten başlayarak dizilir.

macOS 14 Sonoma veya üstü gerekir. Hem Apple silicon hem Intel desteklenir (universal binary).

## Kaynaktan derleme

macOS 14+ üzerinde Xcode 16 veya üstü (ya da uyumlu bir Swift araç zinciri) gerekir.

```sh
git clone https://github.com/muratbulusx/GridDesk.git
cd GridDesk
./scripts/install.sh      # dist/GridDesk.app'i derler, /Applications'a kurar ve açar
swift test                # birim testlerini çalıştırır
```

Diğer betikler:

| Betik | Ne yapar |
| --- | --- |
| `./scripts/build-app.sh [--universal] [--debug]` | `dist/GridDesk.app` ve `dist/GridDesk-<sürüm>.zip` dosyalarını üretir. Kendi sertifikanızla imzalamak için `CODESIGN_IDENTITY` değişkenini ayarlayın (varsayılan: ad-hoc). |
| `./scripts/install.sh` | Derler, çalışan kopyayı kapatır, `/Applications` (veya `~/Applications`) klasörüne kurar ve açar. |
| `./scripts/uninstall.sh` | GridDesk'i kapatır, Finder simgelerini geri getirir; uygulamayı, düzeni ve tercihleri siler. |
| `./scripts/screenshots.sh <klasör>` | Bu sayfadaki görüntüleri iki dilde alır. |
| `swift scripts/make-icon.swift --png docs/icon.png` | Uygulama simgesini (`Resources/AppIcon.icns`) yeniden çizer. |

Sürüm numarası `VERSION` dosyasında tutulur.

## Kullanım

GridDesk alıştığınız masaüstü gibi davranır:

| İşlem | Nasıl |
| --- | --- |
| Aç | Çift tıklama veya <kbd>⌘</kbd><kbd>O</kbd> |
| Yeniden adlandır | <kbd>Return</kbd> veya <kbd>F2</kbd> |
| Bilgi Al | <kbd>⌘</kbd><kbd>I</kbd> (sağ tık menüsü) |
| Çoğalt | <kbd>⌘</kbd><kbd>D</kbd> (sağ tık menüsü) |
| Çöp Sepeti'ne taşı | <kbd>⌘</kbd><kbd>⌫</kbd> |
| Hızlı Bakış | <kbd>Boşluk</kbd> |
| Tümünü seç | <kbd>⌘</kbd><kbd>A</kbd> |
| Dosyaları kopyala / yapıştır | <kbd>⌘</kbd><kbd>C</kbd> / <kbd>⌘</kbd><kbd>V</kbd> |
| Kopyalanan dosyaları buraya taşı | <kbd>⌥</kbd><kbd>⌘</kbd><kbd>V</kbd> |
| Geri al / yinele | <kbd>⌘</kbd><kbd>Z</kbd> / <kbd>⇧</kbd><kbd>⌘</kbd><kbd>Z</kbd> |
| Yeni klasör | <kbd>⇧</kbd><kbd>⌘</kbd><kbd>N</kbd> |
| Seçimi taşı | Ok tuşları |
| Simgeleri taşı | Sürükleyin; ızgaraya oturur |
| İçeri sürüklerken taşımak yerine kopyala | Bırakırken <kbd>⌥</kbd> tuşunu basılı tutun |
| Diğer işlemler | Bir simgeye veya boş masaüstüne sağ tıklayın |

## Menü çubuğu ayarları

Menü çubuğundaki GridDesk simgesine tıklayınca panel açılır. Sağ tıklayınca menü açılır:

- **Sırala:** Ad, Tür, Tarih veya Boyut
- **Otomatik Düzenle:** simgeleri her zaman sıralı tutar
- **Boşlukları Kapat:** mevcut sırayı koruyarak boşlukları bir kez kapatır
- Not: **Otomatik Düzenle** açıkken herhangi bir dosya değişikliği tüm masaüstünü yeniden sıralar. Simgeleri elle yerleştirmek için kapalı tutun.
- **Simge Boyutu**, **Aralık**, **Etiket Satırı** (1–5) ve **Yazı Boyutu**
- **Öğe Bilgisini Göster**
- **Masaüstü Klasörünü Aç**
- **Girişte Başlat**
- **Ayarları Sıfırla**
- **GridDesk Hakkında** ve **GridDesk'ten Çık**

## Nasıl çalışır?

- GridDesk, Finder'ın kendi masaüstü simgelerini
  `defaults write com.apple.finder CreateDesktop -bool false` ile gizler ve kendi simgelerini, Finder simgeleriyle aynı katmandaki saydam bir pencerede çizer.
- **GridDesk'ten çıkmak** (menü çubuğu → GridDesk'ten Çık) Finder'ın masaüstü simgelerini yeniden açar.
- Küçük bir **bekçi süreç (watchdog)**, GridDesk çökerse veya zorla kapatılırsa Finder simgelerini geri yükler.
- Düzeniniz piksel konumları olarak değil, **ızgara hücreleri (sütun, satır)** olarak
  `~/Library/Application Support/GridDesk/layout.json` dosyasına kaydedilir. Simge boyutunu veya aralığı değiştirmek simgelerinizi asla karıştırmaz.
- Düzen dosyaları hiçbir zaman taşımaz veya değiştirmez. GridDesk yalnızca `~/Desktop` klasörünü okur ve sizin istediğiniz dosya işlemlerini yapar.

## Finder simgelerini elle geri getirme

Finder'ın masaüstü simgeleri kaybolduysa ve GridDesk çalışmıyorsa Terminal'de şunu çalıştırın:

```sh
defaults delete com.apple.finder CreateDesktop; killall Finder
```

## Sınırlamalar

- **Yalnızca ana ekran.** v1'de simgeler yalnızca ana ekranda gösterilir.
- **Masaüstü widget'ları** simgelerin altında kalabilir; boş masaüstüne yapılan tıklamalar alttaki widget'lara değil GridDesk'e gider.
- **Sahne Yöneticisi / "Masaüstünü göstermek için duvar kâğıdını tıkla":** duvar kâğıdına yapılan tıklamaları Finder değil GridDesk karşılar, bu yüzden bu macOS özelliği GridDesk çalışırken farklı davranabilir.
- Yığınlar (Stacks) gibi **yalnızca Finder'a özgü masaüstü özellikleri** kullanılamaz.
- **Ekran Paylaşımı** panelden kapatılabilir; açmak için GridDesk, Sistem Ayarları'ndaki sayfayı açar. Gatekeeper, FileVault ve SIP yalnızca gösterilir, çünkü macOS uygulamaların bunları değiştirmesine izin vermez.
- **Fare tekerleği Windows gibi dönsün** ayarı gerçek tekerleği olan farelerde çalışır. macOS, Magic Mouse'un yüzeyini trackpad gibi gördüğü için o aynı kalır. macOS 27.3'ten beri GridDesk için Sistem Korumalarını Geçersiz Kıl'ı seçin; Uygulama Seç ile kaydırma hareketi gelmez. Bir güncellemeden sonra macOS izni tanımazsa GridDesk'i o listeden silip yeniden ekleyin.
- **PDF'ten Word'e** çeviri metni korur, sayfa düzenini ve resimleri korumaz.
- **Office dosyaları** için Microsoft Word, Excel veya PowerPoint; WebP resimleri için `cwebp`; MP3, GIF ve sıra dışı video biçimleri için `ffmpeg` gerekir (`brew install webp ffmpeg`). Mac'inizde yapılamayan biçimler menüde görünmez.
- GridDesk henüz noter onaylı değildir; ilk açılış için [Kurulum](#kurulum) bölümündeki adımları izleyin.

## Gizlilik

GridDesk **hiçbir analiz veya telemetri** içermez ve kendiliğinden hiçbir yere bağlanmaz. Yalnızca siz başlattığınızda hız testi Apple'ın sunucularıyla konuşur (macOS'un kendi `networkQuality` aracı). Bir uygulamanın sesini değiştirmek Sistem Sesi Kaydı iznini gerektirir, çünkü o uygulamanın sesini GridDesk çalar; hiçbir şey kaydedilmez. Fare tekerleğinin yönünü çevirmek Erişilebilirlik iznini gerektirir; bunun adı macOS 27.3'ten beri Sistem ve Uygulama Korumasını Geçersiz Kılma. macOS'te bunun için daha dar bir izin olmadığından bu izin Mac'in tam denetimi olarak anlatılır; GridDesk yalnızca kaydırma hareketlerini alır, tıklamaları ve tuşları almaz, hiçbirini de saklamaz. Güvenlik sekmesinde bir şeyi değiştirdiğinizde macOS şifrenizi kendi penceresinde sorar, GridDesk şifreyi görmez. Her şey Mac'inizde kalır: ayarlar macOS tercihlerinde, düzen ise `~/Library/Application Support/GridDesk` klasöründe saklanır.

## Kaldırma

`./scripts/uninstall.sh` betiğini çalıştırın ya da menü çubuğundan GridDesk'ten çıkın, uygulamayı silin ve `~/Library/Application Support/GridDesk` klasörünü kaldırın.

## Katkıda bulunma

Hata bildirimleri, fikirler ve pull request'ler memnuniyetle karşılanır. Ayrıntılar için [CONTRIBUTING.md](CONTRIBUTING.md) dosyasına bakın.

## Lisans

[MIT](LICENSE) © 2026 muratbulusx
