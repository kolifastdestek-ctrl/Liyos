# Ailem

Sadece aileye açık mesajlaşma ve arama uygulaması (Android).

- Yazılı mesaj, fotoğraf ve sesli mesaj (en fazla 60 sn)
- Sesli ve görüntülü arama
- Aileye sadece ebeveynin onayladığı kişiler katılabilir; ebeveyn istediği kişiyi çıkarabilir

## APK nereden indirilir?

Her yüklemeden sonra GitHub uygulamayı otomatik derler. Deponun **Releases** bölümündeki en son sürümde bulunan **Ailem.apk** dosyasını telefondan indirip kurabilirsin.

## İlk kurulum

1. Ebeveyn telefonunda Ailem'i aç, **Yeni aile kur** seçeneğine dokun ve adını yaz.
2. Sağ üstteki kişi ekle düğmesine dokunup 6 haneli aile kodunu al.
3. Çocuğun tabletinde Ailem'i aç, **Aileye katıl** seçeneğine dokun, adını ve kodu yaz.
4. Ebeveyn telefonunda çıkan isteği **Onayla**.

## Bilinen sınırlar (v1)

- Gelen aramayı uygulama açıkken veya arka plandayken haber verir. Uygulama tamamen kapalıyken bildirim gelmez.
- Bazı mobil operatör ağlarında görüntülü arama bağlanamayabilir. Wi-Fi'da sorun olmaz.
- Uygulama silinip yeniden kurulursa aileye tekrar katılmak gerekir.

## Teknik

Flutter + Firebase (Anonim giriş, Firestore) + WebRTC. Firestore güvenlik kuralları `firestore.rules` dosyasındadır.
