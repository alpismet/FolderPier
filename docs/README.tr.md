![FolderPier ile tek proje, birden çok disk](Overview.png)

[English](../README.md) · **Türkçe** · [Português](README.pt-PT.md)

# Proje aynı yerde, dosyalar seçtiğin diskte

Mac’inde `Projeler/Stüdyo` klasörünü açtığında `1`, `2` ve `3` klasörlerini birlikte görürsün. `1` Mac’te kalır. `2` ve `3` harici SSD’ye bağlıysa içlerine kaydettiğin yeni dosyalar doğrudan SSD’ye yazılır. Disk çıkınca FolderPier bu klasörleri soluk gösterir. Bağlantılar projende kalır.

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

- **Dosyalar zaten SSD’deyse** ⌘N ile **Klasör bağla** penceresini aç. Kaynak olarak SSD’deki `2` klasörünü, bağlantının görüneceği yer olarak `Stüdyo` klasörünü seç. Adı `2` olsun. Aynısını `3` için yap.
- **Dosyalar hâlâ Mac’teyse** açık dosyaları kapat, bağımsız yedeğini kontrol et ve ⇧⌘M ile **Diske taşı** seçeneğini kullan. Kaynak olarak `Stüdyo/2`, hedef olarak SSD’deki üst klasörü seç. Kopya doğrulanınca proje yolu bağlantıya dönüşür. İşlem sonunda asıl kopyanın konumunu kaydet. İki kopyayı da tutmak Mac’te yer açmaz.
- **Klasörü Mac’e almak için** bağlantı menüsündeki **Geri getir** seçeneğini kullan. Harici kopya kalır.
- **Disk takılı değilken arama yapmak için** disk takılıyken **Çevrimdışı katalog** oluştur. Kayıt zamanı, dosya adları ve boyutları Mac’te kalır. Dosyayı açmak için diski bağla.
- **İçeriği bağla** seçeneği görünür alt öğelere tek tek bağlantı kurar. Doğrudan hedef klasörde oluşturduğun dosyalar orada kalır. Otomatik güncelleme için uygulamanın açık olması gerekir.

> [!IMPORTANT]
> Bağlantının içinden sildiğin dosya asıl konumundan da silinir. **Kaydı unut** yalnızca uygulamadaki kaydı ve kataloğu kaldırır. Disklere farklı adlar ver. Finder aynı yolu kullanan başka bir diske yazabilir. Taşıma iki tarafta da yazılabilir APFS gerektirir.

## Finder’da açılır klasörler

1.1 önizlemesinde **Disk görüntüsünden klasör ekle** ile her klasöre ayrı bir APFS `.sparseimage` seç. Görüntü sana ait, tek bölümlü ve bağlantısı kesilmiş olmalı. Projede kullanılmayan bir ad seç. **Bağla** ile yeşil rozetli klasörü Finder’da genişlet. Kaydettiğin dosyalar görüntünün bulunduğu diske yazılır.

Klasörün **…** menüsünden kaynak disk etiketini açabilirsin. Finder’da liste başlığına sağ tıkla ve **Etiketler** sütununu aç. Etiket yalnızca ana klasöre eklenir. Finder bağlı klasörü hâlâ bir disk olarak tanır. Konumlar’da önceki bir kayıt kaldıysa o satıra sağ tıklayıp **Kenar Çubuğundan Sil** seçeneğini kullan.

Fiziksel diski çıkarmadan önce dosyaları kapat ve FolderPier’da **Bağlantıyı kes**. Gri klasördeki son kayıtlı dosya adlarına çift tıklayınca gereken disk ve asıl boyut gösterilir. Finder küçük kayıt dosyasının boyutunu ve `.folderpieritem` uzantısını gösterebilir. Diski geri takınca **Bağla** seçeneğini kullan. [Sınırlar ve örnek kurulum](GUIDE.md#expandable-folders-in-finder)

## AI ile yönetim

Yerel komut çalıştırabilen bir asistana şu isteği verebilirsin.

> FolderPier ile Stüdyo projesindeki çevrimdışı bağlantıları göster. Kataloglarda “röportaj” ara, sonuçlara son tarama tarihini ekle. Hiçbir şeyi değiştirme.

`folderpier help` tüm komutları JSON olarak döndürür. Değişiklikler önce önizlenir. Taşıma ve geri getirmede önizlemeye ait plan kimliği zorunludur. Finder rozetleri isteğe bağlıdır. Görünümlerini macOS yönetir.

[AI ve komutlar](AUTOMATION.md) · [Kurtarma](GUIDE.md#recover-a-transfer) · [Finder kurulumu](GUIDE.md#finder-badges) · [Sürümler](https://github.com/alpismet/FolderPier/releases)
