![FolderPier ile tek proje, birden çok disk](Overview.png)

[English](../README.md) · **Türkçe** · [Português](README.pt-PT.md)

# Proje aynı yerde, dosyalar seçtiğin diskte

Projendeki `1` Mac’te kalırken `2` ve `3` başka bir diskte depolanabilir. **1.2 önizlemesi** yeni işlemlerde gerçek bir proje klasörü oluşturur. Finder’da dosyaları yerinde göstermek için macOS 26 veya üstü ve etkin bir FolderPier dosya sistemi uzantısı gerekir.

## Mac’te kurulum

macOS 14 veya üzeri ve Swift 6 içeren Apple geliştirici araçları gerekir. Kaynak kodu [MIT lisansıyla](../LICENSE) ücretsizdir. Bu aşamada yerel derleme sunuyoruz. Apple noter onaylı kurulum paketi henüz yok.

```sh
git clone --branch codex/finder-image-folders https://github.com/alpismet/FolderPier.git
cd FolderPier
Scripts/build-app.sh
open .build/FolderPier.app
```

Uygulamayı kalıcı kullanmak için `.build/FolderPier.app` dosyasını Uygulamalar klasörüne kopyala.

## Hangi işlem sana uygun?

**Yeni bağlantı** (⌘N) içinde iki yön var.

- **Var olanı burada göster** ile önce SSD’deki `2` klasörünü, sonra projendeki `Stüdyo` klasörünü seç. Dosyalar yerinde kalır.
- **Taşı ve burada depola** ile önce projendeki `Stüdyo/3` klasörünü, sonra diskteki üst klasörü seç. Yolları, boyutu ve öğe sayısını incele. Aktarım iki tarafta da yazılabilir APFS gerektirir. Yedeği saklarsan Mac’te yer kaplamaya devam eder.

**Finder’a bağla** için Sistem Ayarları → Genel → Oturum Açma Öğeleri ve Genişletmeler → Kategoriye Göre → Dosya Sistemi Genişletmeleri bölümünü kontrol et. Anahtar açık olsa bile Apple’ın FSKit profili olmadan klasör bağlanamaz. `folderpier finder-status` ile kontrol et. [Profil ile derleme](../CONTRIBUTING.md#build-with-an-fskit-profile) Bağlanmadan hazırlanan klasör boş görünür. **Dosyalar** üzerinden listeye ve asıl klasöre ulaşabilirsin. Çevrimdışı arama için kataloğu kaydet. Diski çıkarmadan önce bağlantıyı kes.

**Projeden kaldır** ile eski kısayolu Çöp Sepeti’ne taşıyabilir veya yalnız kaydı unutabilirsin. Kaynak diskteki dosyalar kalır. **Geri getir** işlemi dosyaları projeye kopyalar. Yarım kalan aktarımda **Aktarımı incele** yolunu aç. Geçici kopya doğrulanabiliyorsa **Yarım kopyayı Çöp Sepeti’ne taşı** seçeneğini kullan. Kaydı kapatırsan dosyalar yerinde kalır.

## Finder’da açılır klasörler

Ayrı bir seçenek olarak **Disk görüntüsünden klasör ekle** ile her klasöre ayrı bir APFS `.sparseimage` seç. Görüntü sana ait, tek bölümlü ve bağlantısı kesilmiş olmalı. Projede kullanılmayan bir ad seç. **Bağla** ile yeşil rozetli klasörü Finder’da genişlet. Kaydettiğin dosyalar görüntünün bulunduğu diske yazılır.

Klasörün **…** menüsünden kaynak disk etiketini açabilirsin. Finder’da liste başlığına sağ tıkla ve **Etiketler** sütununu aç. Etiket yalnızca ana klasöre eklenir. Finder bağlı klasörü hâlâ bir disk olarak tanır. Konumlar’da önceki bir kayıt kaldıysa o satıra sağ tıklayıp **Kenar Çubuğundan Sil** seçeneğini kullan.

Fiziksel diski çıkarmadan önce dosyaları kapat ve FolderPier’da **Bağlantıyı kes**. Gri klasördeki son kayıtlı dosya adlarına çift tıklayınca gereken disk ve asıl boyut gösterilir. Finder küçük kayıt dosyasının boyutunu ve `.folderpieritem` uzantısını gösterebilir. Diski geri takınca **Bağla** seçeneğini kullan. [Sınırlar ve örnek kurulum](GUIDE.md#expandable-folders-in-finder)

## AI ile yönetim

Yerel komut çalıştırabilen bir asistana şu isteği verebilirsin.

> FolderPier ile Stüdyo projesindeki çevrimdışı bağlantıları göster. Kataloglarda “röportaj” ara, sonuçlara son tarama tarihini ekle. Hiçbir şeyi değiştirme.

`folderpier help` tüm komutları JSON olarak döndürür. Değişiklikler önce önizlenir. Taşıma ve geri getirmede önizlemeye ait plan kimliği zorunludur. Finder rozetleri isteğe bağlıdır. Görünümlerini macOS yönetir.

[AI ve komutlar](AUTOMATION.md) · [Kurtarma](GUIDE.md#recover-a-transfer) · [Finder kurulumu](GUIDE.md#finder-badges) · [Sürümler](https://github.com/alpismet/FolderPier/releases)
