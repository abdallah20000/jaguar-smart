// Local test of functions/api/sys-push.js: a throw-away VAPID pair and a fake phone.
// Checks that the fake phone can decrypt the payload (RFC 8291) and that the VAPID token is validly signed. Nothing is sent anywhere.
//   node supabase/tuya-system/test/push.test.mjs
import crypto from "node:crypto";
import assert from "node:assert/strict";
import { onRequest } from "../../../functions/api/sys-push.js";

const vapid = crypto.createECDH("prime256v1"); vapid.generateKeys();
const phone = crypto.createECDH("prime256v1"); phone.generateKeys();
const auth = crypto.randomBytes(16);
const pub = vapid.getPublicKey().toString("base64url"), priv = vapid.getPrivateKey().toString("base64url");

let sent = null;
globalThis.fetch = async (url, opt) => { sent = { url, opt }; return new Response(null, { status: 201 }); };
const call = (body, env = {}, headers = {}) => onRequest({ env, request: new Request("https://jaguarsmart.com/api/sys-push",
  { method: "POST", headers: { "content-type": "application/json", ...headers }, body: JSON.stringify(body) }) });
const body = { notification: { id: "n1", title: "مهمة جديدة — Tuya Suez", body: "عبدالله ادّاك: «كلّم العميل»", ref: { task: "t1" }, kind: "task.assigned" },
  subscriptions: [{ endpoint: "https://fcm.googleapis.com/fcm/send/abc", p256dh: phone.getPublicKey().toString("base64url"), auth: auth.toString("base64url") },
                  { endpoint: "https://evil.example.com/x", p256dh: "x", auth: "y" }],
  vapid: { publicKey: pub, privateKey: priv } };

const res = await (await call(body)).json();
assert.equal(res.sent, 1); assert.equal(res.results[1].status, "bad endpoint");
assert.equal(sent.url, "https://fcm.googleapis.com/fcm/send/abc");

// the phone side of RFC 8291
const raw = Buffer.from(sent.opt.body), salt = raw.subarray(0, 16), idlen = raw[20], asPub = raw.subarray(21, 21 + idlen), ct = raw.subarray(21 + idlen);
assert.equal(raw.readUInt32BE(16), 4096);
const shared = phone.computeSecret(asPub);
const ikm = Buffer.from(crypto.hkdfSync("sha256", shared, auth, Buffer.concat([Buffer.from("WebPush: info\0"), phone.getPublicKey(), asPub]), 32));
const cek = Buffer.from(crypto.hkdfSync("sha256", ikm, salt, Buffer.from("Content-Encoding: aes128gcm\0"), 16));
const nonce = Buffer.from(crypto.hkdfSync("sha256", ikm, salt, Buffer.from("Content-Encoding: nonce\0"), 12));
const d = crypto.createDecipheriv("aes-128-gcm", cek, nonce); d.setAuthTag(ct.subarray(ct.length - 16));
const plain = Buffer.concat([d.update(ct.subarray(0, ct.length - 16)), d.final()]);
assert.equal(plain[plain.length - 1], 2);
assert.deepEqual(JSON.parse(plain.subarray(0, -1).toString()), body.notification);

// the VAPID token
const [, t, k] = sent.opt.headers.Authorization.match(/^vapid t=([^,]+), k=(.+)$/);
assert.equal(k, pub);
const [h, p, s] = t.split(".");
const P = vapid.getPublicKey();
const key = crypto.createPublicKey({ format: "jwk", key: { kty: "EC", crv: "P-256", x: P.subarray(1, 33).toString("base64url"), y: P.subarray(33).toString("base64url") } });
assert.ok(crypto.verify("sha256", Buffer.from(`${h}.${p}`), { key, dsaEncoding: "ieee-p1363" }, Buffer.from(s, "base64url")));
assert.equal(JSON.parse(Buffer.from(p, "base64url")).aud, "https://fcm.googleapis.com");

// refusals
assert.equal((await call({ ...body, vapid: {} })).status, 503);                          // keys not filled in yet
assert.equal((await call(body, { SYS_PUSH_SECRET: "s3" })).status, 401);
assert.equal((await call(body, { SYS_PUSH_SECRET: "s3" }, { "x-sys-push-secret": "s3" })).status, 200);
assert.equal((await call({ ...body, vapid: { publicKey: "xx", privateKey: "yy" } })).status, 400);
assert.equal((await onRequest({ env: {}, request: new Request("https://x/api/sys-push") })).status, 200);
console.log("push function ok");
