const {initializeApp} = require("firebase-admin/app");
const {getFirestore} = require("firebase-admin/firestore");
const {getMessaging} = require("firebase-admin/messaging");
const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {onDocumentCreated} = require("firebase-functions/v2/firestore");

initializeApp();
const db = getFirestore();
const validId = value => typeof value === "string" && value.length > 0 &&
  value.length <= 128 && !value.includes("/") && ![".", ".."].includes(value);
const member = (fid, uid) => db.doc(`families/${fid}/members/${uid}`);
const device = (fid, uid) => db.doc(`liyosPushFamilies/${fid}/devices/${uid}`);

exports.registerLiyosDevice = onCall(async request => {
  const uid = request.auth?.uid;
  const {family, token} = request.data || {};
  if (!uid) throw new HttpsError("unauthenticated", "Oturum gerekli.");
  if (!validId(family) || typeof token !== "string" || token.length < 1 || token.length > 4096) {
    throw new HttpsError("invalid-argument", "Cihaz bilgisi geçersiz.");
  }
  if (!(await member(family, uid).get()).get("approved")) {
    throw new HttpsError("permission-denied", "Aile onayı gerekli.");
  }
  await device(family, uid).set({token});
  return {ok: true};
});

async function notify(event, from, to, kind, body) {
  const family = event.params.fid;
  if (!validId(from) || !validId(to) || from === to) return;
  const [sender, recipient, saved] = await db.getAll(member(family, from), member(family, to), device(family, to));
  const token = saved.get("token");
  if (sender.get("approved") !== true || recipient.get("approved") !== true || !token) return;
  const call = kind === "call";
  const lifetime = call ? 60000 : 86400000;
  const remaining = lifetime - (Date.now() - Date.parse(event.time));
  if (remaining <= 0) return;
  try {
    await getMessaging().send({
      token,
      notification: {title: "Liyos", body},
      data: {family, kind},
      android: {priority: "high", ttl: Math.min(lifetime, remaining),
        notification: {tag: event.params.callId || event.params.chatId, defaultSound: true}},
    });
  } catch (error) {
    if (error.code !== "messaging/registration-token-not-registered") throw error;
    await db.runTransaction(async tx => {
      if ((await tx.get(saved.ref)).get("token") === token) tx.delete(saved.ref);
    });
  }
}

exports.liyosMessageCreated = onDocumentCreated(
  {document: "families/{fid}/chats/{chatId}/messages/{msgId}", retry: true},
  async event => {
    const message = event.data.data();
    if (!["text", "voice", "image"].includes(message.type)) return;
    const pair = event.params.chatId.split("_");
    if (pair.length !== 2 || !pair.includes(message.from)) return;
    const to = pair.find(uid => uid !== message.from);
    await notify(event, message.from, to, "message", "Yeni aile mesajı");
  });

exports.liyosCallCreated = onDocumentCreated(
  {document: "families/{fid}/calls/{callId}", retry: true},
  async event => {
    const call = (await event.data.ref.get()).data();
    if (call?.status !== "ringing") return;
    await notify(event, call.from, call.to, "call",
      call.video ? "Gelen görüntülü arama" : "Gelen sesli arama");
  });
