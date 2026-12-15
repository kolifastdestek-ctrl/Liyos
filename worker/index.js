const project = "liyos-a91bb";
const issuer = "https://securetoken.google.com/" + project;
const documents = "https://firestore.googleapis.com/v1/projects/" + project + "/databases/(default)/documents/families/";
const encoder = new TextEncoder();
let keys, keysUntil = 0, access, accessUntil = 0;
const b64 = data => btoa(String.fromCharCode(...new Uint8Array(data))).replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_");
const decode = s => Uint8Array.from(atob(s.replace(/-/g, "+").replace(/_/g, "/")), c => c.charCodeAt(0));
const parse = s => JSON.parse(new TextDecoder().decode(decode(s)));
const algorithm = {name: "RSASSA-PKCS1-v1_5", hash: "SHA-256"};
const safe = s => typeof s === "string" && /^[a-zA-Z0-9_-]{1,128}$/.test(s);

async function identify(jwt) {
  const [h,p,s] = jwt.split(".");
  const header = parse(h), claims = parse(p), now = Date.now()/1000;
  if (header.alg !== "RS256" || claims.iss !== issuer || claims.aud !== project ||
      !Number.isFinite(claims.exp) || claims.exp <= now || !Number.isFinite(claims.iat) ||
      claims.iat > now + 60 || !safe(claims.sub)) return null;
  if (Date.now() >= keysUntil) {
    const r = await fetch("https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com");
    if (!r.ok) throw Error("verification keys unavailable");
    keys = (await r.json()).keys;
    keysUntil = Date.now() + 600000;
  }
  const jwk = keys.find(k => k.kid === header.kid);
  if (!jwk) return null;
  const key = await crypto.subtle.importKey("jwk", jwk, algorithm, false, ["verify"]);
  return await crypto.subtle.verify(algorithm, key, decode(s), encoder.encode(h+"."+p)) ? claims.sub : null;
}

async function fcmAccess(secret) {
  if (Date.now() < accessUntil) return access;
  const account = JSON.parse(secret);
  const now = Math.floor(Date.now()/1000);
  const encode = obj => b64(encoder.encode(JSON.stringify(obj)));
  const tokenUrl = "https://oauth2.googleapis.com/token";
  const body = encode({alg:"RS256",typ:"JWT"})+"."+encode({iss:account.client_email,
    aud:tokenUrl,scope:"https://www.googleapis.com/auth/firebase.messaging",iat:now,exp:now+3600});
  const pem = account.private_key.replace(/-----[^-]+-----|\s/g,"");
  const key = await crypto.subtle.importKey("pkcs8",decode(pem),algorithm,false,["sign"]);
  const signature = b64(await crypto.subtle.sign(algorithm,key,encoder.encode(body)));
  const r = await fetch(tokenUrl,{method:"POST",body:new URLSearchParams({
    grant_type:"urn:ietf:params:oauth:grant-type:jwt-bearer",assertion:body+"."+signature})});
  if (!r.ok) throw Error("sender credentials unavailable");
  const result = await r.json();
  access = result.access_token;
  accessUntil = Date.now() + (result.expires_in-120)*1000;
  return access;
}

async function read(path, jwt, fields) {
  const url = new URL(documents+path);
  for (const field of fields) url.searchParams.append("mask.fieldPaths",field);
  const res = await fetch(url,{headers:{Authorization:"Bearer "+jwt}});
  if ([403,404].includes(res.status)) return {};
  if (!res.ok) throw Error("database unavailable");
  return (await res.json()).fields || {};
}

const reply = status => new Response(null,{status});
export default {
  async fetch(request, env) {
    const kind = new URL(request.url).pathname.slice(1);
    if (request.method !== "POST" || !["register","message","call"].includes(kind)) return reply(404);
    const auth = request.headers.get("Authorization") || "";
    if (!auth.startsWith("Bearer ") || auth.length > 8192) return reply(401);
    const jwt = auth.slice(7);
    let uid;
    try { uid = await identify(jwt); } catch { return reply(401); }
    if (!uid) return reply(401);
    let data;
    try { data = await request.json(); } catch { return reply(400); }
    const {family,peer,id,token} = data || {};
    if (!safe(family)) return reply(400);
    try {
      const member = user => read(family+"/members/"+user,jwt,["approved"]);
      if ((await member(uid)).approved?.booleanValue !== true) return reply(403);
      const devices = env.DEVICES;
      const deviceKey = user => ["device",family,user].join(":");
      if (kind === "register") {
        if (typeof token !== "string" || !token.length || token.length > 4096) return reply(400);
        if (await devices.get(deviceKey(uid)) !== token) await devices.put(deviceKey(uid),token);
        return reply(204);
      }
      if (!safe(peer) || !safe(id) || uid === peer) return reply(400);
      if ((await member(peer)).approved?.booleanValue !== true) return reply(403);
      const call = kind === "call", chat = [uid,peer].sort().join("_");
      const path = call ? "calls/"+id : "chats/"+chat+"/messages/"+id;
      const doc = await read(family+"/"+path,jwt,["from","to","createdAt","type","status","video"]);
      const age = Date.now()-Date.parse(doc.createdAt?.timestampValue);
      if (doc.from?.stringValue !== uid || !Number.isFinite(age) || age < -5000 ||
          age > (call ? 60000 : 300000)) return reply(403);
      if (call ? (doc.to?.stringValue !== peer || doc.status?.stringValue !== "ringing")
               : !["text","voice","image"].includes(doc.type?.stringValue)) return reply(403);
      const sent = ["sent",family,path].join(":");
      const target = await devices.get(deviceKey(peer));
      if (!target || await devices.get(sent)) return reply(204);
      const response = await fetch("https://fcm.googleapis.com/v1/projects/"+project+"/messages:send",{
        method:"POST",headers:{Authorization:"Bearer "+await fcmAccess(env.SERVICE_ACCOUNT),"Content-Type":"application/json"},
        body:JSON.stringify({message:{token:target,data:{family,kind},notification:{title:"Liyos",
          body:call ? (doc.video?.booleanValue ? "Gelen görüntülü arama" : "Gelen sesli arama") : "Yeni aile mesajı"},
          android:{priority:"high",ttl:call ? Math.max(1,Math.floor((60000-age)/1000))+"s" : "3600s",
            notification:{tag:call?id:chat,default_sound:true}}}})});
      if (!response.ok) return reply(502);
      await devices.put(sent,"1",{expirationTtl:360});
      return reply(204);
    } catch { return reply(503); }
  }
};
