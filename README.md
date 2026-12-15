# Liyos

Sadece aileye açık mesajlaşma ve arama uygulaması (Android).

- Yazılı mesaj, fotoğraf ve sesli mesaj (en fazla 60 sn)
- Sesli ve görüntülü arama
- Aileye sadece ebeveynin onayladığı kişiler katılabilir; ebeveyn istediği kişiyi çıkarabilir

## APK nereden indirilir?

Her yüklemeden sonra GitHub uygulamayı otomatik derler. Deponun **Releases** bölümündeki en son sürümde bulunan **Liyos.apk** dosyasını telefondan indirip kurabilirsin.

## İlk kurulum

1. Ebeveyn telefonunda Liyos'u aç, **Yeni aile kur** seçeneğine dokun ve adını yaz.
2. Sağ üstteki kişi ekle düğmesine dokunup 6 haneli aile kodunu al.
3. Çocuğun tabletinde Liyos'u aç, **Aileye katıl** seçeneğine dokun, adını ve kodu yaz.
4. Ebeveyn telefonunda çıkan isteği **Onayla**.

## Bilinen sınırlar (v1)

- Mesaj ve arama bildirimleri için aşağıdaki Firebase işlevlerini yayımla. Her cihazda güncel APK’yı bir kez aç ve bildirim iznini ver.
- Bazı mobil operatör ağlarında görüntülü arama bağlanamayabilir. Wi-Fi'da sorun olmaz.
- Uygulama silinip yeniden kurulursa aileye tekrar katılmak gerekir.

## Teknik

Flutter + Firebase (Anonim giriş, Firestore) + WebRTC. Firestore güvenlik kuralları `firestore.rules` dosyasındadır.

## Android bildirimlerini etkinleştirme

Firebase projesi `liyos-a91bb` üzerinde Cloud Functions dağıtımı için Blaze planı gerekir.
Firebase CLI ile yetkili hesaba giriş yaptıktan sonra depo kökünde çalıştır:

```sh
npm --prefix functions install
firebase deploy --project liyos-a91bb --only functions:liyos-notifications
```

Alıcı cihazda uygulamayı ana ekran tuşuyla arka plana al ve ekranı kilitle.
Başka bir onaylı aile üyesinden metin, fotoğraf, sesli mesaj ve arama gönder.
Her olay için sistem bildirimini kontrol et. Android ayarlarından zorla durdurulan uygulamayı yeniden aç.
