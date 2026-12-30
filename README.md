<p align="center">
  <img src="docs/icon.png" width="128" height="128" alt="GridDesk icon">
</p>

<h1 align="center">GridDesk</h1>

<p align="center">
  <b>A Windows-style desktop icon grid for macOS: icons anchored top-left, snapped to a real grid, never shuffled.</b>
</p>

<p align="center">
  <a href="https://github.com/muratbulusx/GridDesk/actions/workflows/ci.yml"><img src="https://github.com/muratbulusx/GridDesk/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="https://github.com/muratbulusx/GridDesk/releases/latest"><img src="https://img.shields.io/github/v/release/muratbulusx/GridDesk" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-blue" alt="macOS 14+">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-green" alt="MIT License"></a>
</p>

<p align="center">
  <a href="#english">English</a> · <a href="#türkçe">Türkçe</a>
</p>

<p align="center">
  <img src="docs/screenshot.png" width="800" alt="GridDesk showing desktop icons in a left-aligned grid">
</p>

---

## English

GridDesk is a small, open-source menu-bar app that replaces Finder's desktop icons with its own grid. Icons start in the top-left corner and fill the screen column by column, exactly like on Windows. New files take the first free cell, dragged icons snap to cells, and your layout stays put.

### Why?

Finder's desktop works, but its grid has some long-standing annoyances:

- **Icons pile up on the right.** Finder anchors the desktop to the top-right corner. There's no option to start from the left.
- **New files land wherever they like.** They often appear far from your other icons or on top of them.
- **Changing icon size or spacing reshuffles everything.** Finder stores pixel positions, so a different grid breaks a careful layout.
- **Labels are cut short.** Long file names are truncated to two lines.

GridDesk keeps the desktop folder exactly as it is and only changes how it is shown.

### Features

- **Top-left, column-major grid:** icons fill the first column from top to bottom, then the next column.
- **Drag and snap:** drop an icon anywhere and it snaps to the nearest free cell.
- **New files fill the first free cell** from the top-left instead of landing at random.
- **Auto Arrange** and **Arrange By** Name, Kind, Date or Size, plus a one-off **Clean Up**.
- **Longer labels:** choose 1 to 5 lines per label.
- **Item info** under the label (for example a file's size or a folder's item count), like Finder's "Show item info".
- **Colour tags like Finder:** tagged folders are painted in their tag colour, and the context menu has Finder's row of tag dots.
- **Finder-style file actions:** open, Open With, Quick Look, rename, move to Trash, Get Info, Compress, Duplicate, Make Alias, Share, copy/paste and new folder. New files appear right next to the original.
- **Undo for everything:** <kbd>⌘</kbd><kbd>Z</kbd> takes back moved icons, sorting, renames, copies, moves, tags and files sent to the Trash.
- **Careful with your files:** copying never overwrites anything, a failed copy leaves no half-written file behind, and you are told when something goes wrong.
- **Progress in the menu bar:** long copies and Compress show a percentage next to the GridDesk icon.
- **Drag in and out:** drop files, browser pictures or mail attachments from other apps onto the desktop, or drag desktop icons into other apps and Finder windows.
- **Convert To:** right-click a file and turn it into another format that makes sense for it: Word, Excel and PowerPoint to PDF, pictures to JPEG, PNG, HEIC or WebP, several pictures or PDFs into one PDF, videos to MP4, GIF or MP3. Everything happens on your Mac. In Finder windows it is under Services → Convert with GridDesk.
- **Keep Awake:** for a set time, until a time of day or until you switch it off; with the lid closed too, if you like. It stops by itself when the battery runs low.
- **System, network and sound in one panel:** processor, graphics and memory load with the apps behind it, download and upload speed, and a volume slider for every app.
- **Settings in the menu bar:** icon size, spacing, label lines, text size, item info, sorting and launch at login.
- **Safe by design:** Finder's icons come back when you quit GridDesk, and a watchdog restores them if GridDesk crashes.
- English and Turkish interface.

### Install

1. Download the latest `GridDesk-x.y.z.zip` from [Releases](https://github.com/muratbulusx/GridDesk/releases/latest).
2. Unzip it and move **GridDesk.app** to `/Applications`.
3. **First launch:** GridDesk is ad-hoc signed but not notarized, so Gatekeeper will block a double-click. Either right-click (or Control-click) **GridDesk.app**, choose **Open**, and confirm, or run:

   ```sh
   xattr -dr com.apple.quarantine /Applications/GridDesk.app
   ```

4. When macOS asks whether GridDesk may access your **Desktop folder**, click **Allow**. GridDesk needs this to show your desktop files.
5. On first run GridDesk may ask to control **Finder**. It uses this once to read Finder's current icon positions so your existing layout is kept. Declining is fine; your icons are then arranged from the top-left.

Requires macOS 14 Sonoma or later. Apple silicon and Intel are both supported (universal binary).

### Build from source

You need Xcode 16 or later (or a matching Swift toolchain) on macOS 14+.

```sh
git clone https://github.com/muratbulusx/GridDesk.git
cd GridDesk
./scripts/install.sh      # builds dist/GridDesk.app, installs it to /Applications and launches it
swift test                # runs the unit tests
```

Other scripts:

| Script | What it does |
| --- | --- |
| `./scripts/build-app.sh [--universal] [--debug]` | Builds `dist/GridDesk.app` and `dist/GridDesk-<version>.zip`. Set `CODESIGN_IDENTITY` to sign with your own certificate (ad-hoc by default). |
| `./scripts/install.sh` | Builds, quits a running copy, installs to `/Applications` (or `~/Applications`) and opens it. |
| `./scripts/uninstall.sh` | Quits GridDesk, restores Finder's icons, and removes the app, its layout and its preferences. |
| `swift scripts/make-icon.swift --png docs/icon.png` | Redraws the app icon (`Resources/AppIcon.icns`). |

The version number lives in the `VERSION` file.

### Usage

GridDesk behaves like the desktop you already know:

| Action | How |
| --- | --- |
| Open | Double-click, or <kbd>⌘</kbd><kbd>O</kbd> |
| Rename | <kbd>Return</kbd> or <kbd>F2</kbd> |
| Get Info | <kbd>⌘</kbd><kbd>I</kbd> (right-click menu) |
| Duplicate | <kbd>⌘</kbd><kbd>D</kbd> (right-click menu) |
| Move to Trash | <kbd>⌘</kbd><kbd>⌫</kbd> |
| Quick Look | <kbd>Space</kbd> |
| Select all | <kbd>⌘</kbd><kbd>A</kbd> |
| Copy / paste files | <kbd>⌘</kbd><kbd>C</kbd> / <kbd>⌘</kbd><kbd>V</kbd> |
| Move copied files here | <kbd>⌥</kbd><kbd>⌘</kbd><kbd>V</kbd> |
| Undo / redo | <kbd>⌘</kbd><kbd>Z</kbd> / <kbd>⇧</kbd><kbd>⌘</kbd><kbd>Z</kbd> |
| New folder | <kbd>⇧</kbd><kbd>⌘</kbd><kbd>N</kbd> |
| Move the selection | Arrow keys |
| Move icons | Drag; they snap to the grid |
| Copy instead of move (when dragging files in) | Hold <kbd>⌥</kbd> while dropping |
| More actions | Right-click an icon or the empty desktop |

### Menu bar settings

Click the GridDesk icon in the menu bar to open the panel. Right-click it for the menu:

- **Arrange By:** Name, Kind, Date or Size
- **Auto Arrange:** keep icons sorted automatically
- **Clean Up:** close gaps once, keeping the current order
- Note: while **Auto Arrange** is on, any file change re-sorts the whole desktop. Turn it off to place icons by hand.
- **Icon Size**, **Spacing**, **Label Lines** (1–5) and **Text Size**
- **Show Item Info**
- **Open Desktop Folder**
- **Launch at Login**
- **Reset Settings**
- **About GridDesk** and **Quit GridDesk**

### How it works

- GridDesk hides Finder's own desktop icons with
  `defaults write com.apple.finder CreateDesktop -bool false` and draws its own icons in a transparent window at the same level as Finder's desktop icons.
- **Quitting GridDesk** (menu bar → Quit GridDesk) turns Finder's desktop icons back on.
- A small **watchdog** restores Finder's icons if GridDesk crashes or is force-quit.
- Your layout is saved as **grid cells (column, row)**, not pixel positions, in
  `~/Library/Application Support/GridDesk/layout.json`. Changing icon size or spacing never shuffles your icons.
- Files are never moved or modified by the layout. GridDesk only reads `~/Desktop` and performs the file actions you ask for.

### Restoring Finder's icons manually

If Finder's desktop icons are ever missing and GridDesk isn't running, run this in Terminal:

```sh
defaults delete com.apple.finder CreateDesktop; killall Finder
```

### Limitations

- **Main display only.** In v1, icons are shown on the main display only.
- **Desktop widgets** may be covered by icons, and clicks on the empty desktop go to GridDesk rather than to widgets underneath.
- **Stage Manager / "Click wallpaper to reveal desktop":** clicks on the wallpaper are handled by GridDesk, not Finder, so this macOS feature may behave differently while GridDesk is running.
- **Finder-only desktop features** such as Stacks, Quick Actions and the Services submenu are not available.
- **PDF to Word** keeps the text, not the layout or pictures.
- **Office files** need Microsoft Word, Excel or PowerPoint, WebP pictures need `cwebp`, and MP3, GIF and unusual video formats need `ffmpeg` (`brew install webp ffmpeg`). Formats that aren't possible on your Mac don't appear.
- GridDesk isn't notarized yet, so the first launch needs the steps described in [Install](#install).

### Privacy

GridDesk has **no analytics or telemetry** and connects to nothing by itself. Only the speed test, when you start it, talks to Apple's servers (macOS's own `networkQuality`). Changing an app's volume needs the permission System Audio Recording, because GridDesk then plays that app's sound itself; nothing is recorded. Everything stays on your Mac: settings are stored in macOS preferences and the layout in `~/Library/Application Support/GridDesk`.

### Uninstall

Run `./scripts/uninstall.sh`, or quit GridDesk from the menu bar, delete the app, and remove `~/Library/Application Support/GridDesk`.

### Contributing

Bug reports, ideas and pull requests are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md).

### License

[MIT](LICENSE) © 2026 muratbulusx

---

## Türkçe

GridDesk, Finder'ın masaüstü simgelerinin yerine kendi ızgarasını çizen küçük, açık kaynaklı bir menü çubuğu uygulamasıdır. Simgeler sol üst köşeden başlar ve ekranı Windows'taki gibi sütun sütun doldurur. Yeni dosyalar ilk boş hücreye yerleşir, sürüklenen simgeler hücrelere oturur ve düzeniniz bozulmaz.

### Neden?

Finder'ın masaüstü ızgarasının yıllardır süren bazı sorunları var:

- **Simgeler sağda birikir.** Finder masaüstünü sağ üst köşeye hizalar. Soldan başlatma seçeneği yoktur.
- **Yeni dosyalar rastgele yerlere düşer.** Çoğu zaman diğer simgelerden uzakta ya da onların üstünde belirir.
- **Simge boyutunu veya aralığı değiştirmek her şeyi karıştırır.** Finder piksel konumlarını sakladığı için farklı bir ızgara, özenle kurduğunuz düzeni bozar.
- **Etiketler kısa kesilir.** Uzun dosya adları iki satırda kırpılır.

GridDesk masaüstü klasörüne dokunmaz, yalnızca nasıl gösterildiğini değiştirir.

### Özellikler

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
- **Dönüştür:** bir dosyaya sağ tıklayıp ona uygun başka bir biçime çevirin: Word, Excel ve PowerPoint'ten PDF'e, resimden JPEG, PNG, HEIC veya WebP'ye, birden çok resim ya da PDF'ten tek PDF'e, videodan MP4, GIF veya MP3'e. Her şey Mac'inizde yapılır. Finder pencerelerinde Servisler → GridDesk ile Dönüştür altındadır.
- **Uyanık Tut:** belirli bir süre, belirli bir saate kadar ya da siz kapatana kadar; isterseniz kapak kapalıyken de. Pil azalınca kendiliğinden kapanır.
- **Sistem, ağ ve ses tek panelde:** işlemci, grafik ve bellek yükü ile buna yol açan uygulamalar, indirme ve yükleme hızı ve her uygulama için ayrı ses ayarı.
- **Menü çubuğunda ayarlar:** simge boyutu, aralık, etiket satırları, yazı boyutu, öğe bilgisi, sıralama ve girişte başlatma.
- **Güvenli tasarım:** GridDesk'ten çıktığınızda Finder simgeleri geri gelir; GridDesk çökerse bir bekçi (watchdog) süreci onları geri yükler.
- İngilizce ve Türkçe arayüz.

### Kurulum

1. [Releases](https://github.com/muratbulusx/GridDesk/releases/latest) sayfasından en güncel `GridDesk-x.y.z.zip` dosyasını indirin.
2. Arşivi açın ve **GridDesk.app** uygulamasını `/Applications` (Uygulamalar) klasörüne taşıyın.
3. **İlk açılış:** GridDesk ad-hoc imzalıdır ancak noter onaylı (notarized) değildir, bu yüzden Gatekeeper çift tıklamayı engeller. **GridDesk.app** üzerine sağ tıklayıp (veya Control-tıklayıp) **Aç**'ı seçin ve onaylayın, ya da şunu çalıştırın:

   ```sh
   xattr -dr com.apple.quarantine /Applications/GridDesk.app
   ```

4. macOS, GridDesk'in **Masaüstü klasörüne** erişip erişemeyeceğini sorduğunda **İzin Ver**'e tıklayın. GridDesk masaüstü dosyalarınızı göstermek için bu izne ihtiyaç duyar.
5. İlk çalıştırmada GridDesk, **Finder**'ı denetlemek için izin isteyebilir. Bunu yalnızca bir kez, Finder'daki mevcut simge konumlarını okuyup düzeninizi korumak için kullanır. Reddetmeniz sorun değildir; bu durumda simgeleriniz sol üstten başlayarak dizilir.

macOS 14 Sonoma veya üstü gerekir. Hem Apple silicon hem Intel desteklenir (universal binary).

### Kaynaktan derleme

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
| `swift scripts/make-icon.swift --png docs/icon.png` | Uygulama simgesini (`Resources/AppIcon.icns`) yeniden çizer. |

Sürüm numarası `VERSION` dosyasında tutulur.

### Kullanım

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

### Menü çubuğu ayarları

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

### Nasıl çalışır?

- GridDesk, Finder'ın kendi masaüstü simgelerini
  `defaults write com.apple.finder CreateDesktop -bool false` ile gizler ve kendi simgelerini, Finder simgeleriyle aynı katmandaki saydam bir pencerede çizer.
- **GridDesk'ten çıkmak** (menü çubuğu → GridDesk'ten Çık) Finder'ın masaüstü simgelerini yeniden açar.
- Küçük bir **bekçi süreç (watchdog)**, GridDesk çökerse veya zorla kapatılırsa Finder simgelerini geri yükler.
- Düzeniniz piksel konumları olarak değil, **ızgara hücreleri (sütun, satır)** olarak
  `~/Library/Application Support/GridDesk/layout.json` dosyasına kaydedilir. Simge boyutunu veya aralığı değiştirmek simgelerinizi asla karıştırmaz.
- Düzen dosyaları hiçbir zaman taşımaz veya değiştirmez. GridDesk yalnızca `~/Desktop` klasörünü okur ve sizin istediğiniz dosya işlemlerini yapar.

### Finder simgelerini elle geri getirme

Finder'ın masaüstü simgeleri kaybolduysa ve GridDesk çalışmıyorsa Terminal'de şunu çalıştırın:

```sh
defaults delete com.apple.finder CreateDesktop; killall Finder
```

### Sınırlamalar

- **Yalnızca ana ekran.** v1'de simgeler yalnızca ana ekranda gösterilir.
- **Masaüstü widget'ları** simgelerin altında kalabilir; boş masaüstüne yapılan tıklamalar alttaki widget'lara değil GridDesk'e gider.
- **Sahne Yöneticisi / "Masaüstünü göstermek için duvar kâğıdını tıkla":** duvar kâğıdına yapılan tıklamaları Finder değil GridDesk karşılar, bu yüzden bu macOS özelliği GridDesk çalışırken farklı davranabilir.
- Yığınlar (Stacks) gibi **yalnızca Finder'a özgü masaüstü özellikleri** kullanılamaz.
- **PDF'ten Word'e** çeviri metni korur, sayfa düzenini ve resimleri korumaz.
- **Office dosyaları** için Microsoft Word, Excel veya PowerPoint; WebP resimleri için `cwebp`; MP3, GIF ve sıra dışı video biçimleri için `ffmpeg` gerekir (`brew install webp ffmpeg`). Mac'inizde yapılamayan biçimler menüde görünmez.
- GridDesk henüz noter onaylı değildir; ilk açılış için [Kurulum](#kurulum) bölümündeki adımları izleyin.

### Gizlilik

GridDesk **hiçbir analiz veya telemetri** içermez ve kendiliğinden hiçbir yere bağlanmaz. Yalnızca siz başlattığınızda hız testi Apple'ın sunucularıyla konuşur (macOS'un kendi `networkQuality` aracı). Bir uygulamanın sesini değiştirmek Sistem Sesi Kaydı iznini gerektirir, çünkü o uygulamanın sesini GridDesk çalar; hiçbir şey kaydedilmez. Her şey Mac'inizde kalır: ayarlar macOS tercihlerinde, düzen ise `~/Library/Application Support/GridDesk` klasöründe saklanır.

### Kaldırma

`./scripts/uninstall.sh` betiğini çalıştırın ya da menü çubuğundan GridDesk'ten çıkın, uygulamayı silin ve `~/Library/Application Support/GridDesk` klasörünü kaldırın.

### Katkıda bulunma

Hata bildirimleri, fikirler ve pull request'ler memnuniyetle karşılanır. Ayrıntılar için [CONTRIBUTING.md](CONTRIBUTING.md) dosyasına bakın.

### Lisans

[MIT](LICENSE) © 2026 muratbulusx
