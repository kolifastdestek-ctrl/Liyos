# Liyos Android bildirimleri

Worker adresi: https://liyos-bildirim.minzircocuk.workers.dev

Cloudflare Workers üzerinde `index.js` modülünü yayımla. Workers KV alanını `DEVICES` adıyla bağla. `SERVICE_ACCOUNT` gizli değişkenine yalnızca Liyos projesinde FCM gönderme yetkisine sahip hizmet hesabının JSON anahtarını gir. Uygulama Firebase kimlik belirtecini kullanır. Firestore okumaları kullanıcının izinleriyle yapılır.

Yeni APK'yı iki cihaza kurup bildirim iznini ver. Aile üyelerinin ana ekranını aç. KV kayıtlarının yayılmasının ardından alıcı arka plandayken mesaj ve aramayla teslimatı kontrol et.
