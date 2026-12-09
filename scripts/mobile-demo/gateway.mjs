import { createServer, request } from 'node:http';
import { randomBytes, timingSafeEqual } from 'node:crypto';
import { createReadStream } from 'node:fs';
import { stat, realpath, readFile } from 'node:fs/promises';
import { resolve, extname, sep } from 'node:path';
import { fileURLToPath } from 'node:url';

const env = process.env;
function readPort(key) {
  const n = Number(env[key]);
  if (!Number.isInteger(n) || n < 1024 || n > 65535) throw Error('Invalid ' + key);
  return n;
}
const gatewayPort = readPort('SUVDDENT_DEMO_GATEWAY_PORT');
const backendPort = readPort('SUVDDENT_DEMO_BACKEND_PORT');
if (gatewayPort === backendPort) throw Error('Demo ports must be distinct');
const pin = env.SUVDDENT_DEMO_PIN ?? '';
const proof = env.SUVDDENT_DEMO_PROOF ?? '';
if (!/^[A-Za-z0-9]{16,96}$/.test(pin) || !/^[A-Za-z0-9]{32,96}$/.test(proof) || pin === proof) {
  throw Error('Missing independent Mobile demo access and readiness credentials');
}
const localOnly = env.SUVDDENT_DEMO_LOCAL_ONLY === '1';
const functional = env.SUVDDENT_DEMO_FUNCTIONAL === '1';
const originFile = env.SUVDDENT_DEMO_ORIGIN_FILE;
const render = env.SUVDDENT_DEMO_RENDER === '1';
function exactHttps(raw) {
  const url = new URL(raw);
  if (url.protocol !== 'https:' || url.origin !== raw || url.port || !url.hostname.includes('.')) {
    throw Error('Mobile demo requires an exact HTTPS origin');
  }
  return url;
}
if (render && (localOnly || originFile || !env.SUVDDENT_DEMO_PUBLIC_ORIGIN ||
    !/^[a-z0-9][a-z0-9-]*[a-z0-9]\.onrender\.com$/.test(exactHttps(env.SUVDDENT_DEMO_PUBLIC_ORIGIN).hostname))) {
  throw Error('Render staging requires an exact onrender.com origin');
}
let edge = localOnly
  ? new URL('http://127.0.0.1:' + gatewayPort)
  : env.SUVDDENT_DEMO_PUBLIC_ORIGIN
    ? exactHttps(env.SUVDDENT_DEMO_PUBLIC_ORIGIN)
    : null;
if (!edge && !originFile) throw Error('Mobile demo requires an exact HTTPS origin or private origin handoff');
// The classroom code is opt-in for this isolated host only. Expired or
// malformed optional settings fall back to the existing strong access code.
const guestMaxLifetimeMs = 24 * 3600_000;
const guestPin = env.SUVDDENT_DEMO_GUEST_PIN ?? '';
const guestUntilRaw = env.SUVDDENT_DEMO_GUEST_UNTIL ?? '';
const guestUntil = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/.test(guestUntilRaw)
  ? Date.parse(guestUntilRaw) : NaN;
const guestEnabled = render && functional && edge?.origin === 'https://suvddent-v3-preview.onrender.com'
  && /^[0-9]{6}$/.test(guestPin) && guestUntil > Date.now() && guestUntil <= Date.now() + guestMaxLifetimeMs
  && new Date(guestUntil).toISOString() === guestUntilRaw.replace(/Z$/, '.000Z');
let guestFailures = 0;
let guestGrants = 0;
const guestOpen = () => guestEnabled && Date.now() < guestUntil && guestFailures < 8 && guestGrants < 12;
async function currentEdge() {
  if (edge) return edge;
  const file = await stat(originFile).catch(()=>null);
  if (!file?.isFile() || file.size > 256) return null;
  const parsed = exactHttps((await readFile(originFile,'utf8')).trim());
  if (!/^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.trycloudflare\.com$/.test(parsed.hostname)) return null;
  edge = parsed;
  return edge;
}
const root = await realpath(env.SUVDDENT_DEMO_WEB || fileURLToPath(new URL('../../web/', import.meta.url)));
if (!(await stat(resolve(root,'index.html'))).isFile()) throw Error('Missing Mobile PWA build');
const ttl = 4 * 3600;
const expires = Date.now() + ttl * 1000;
const cookie = localOnly ? 'suvd-demo-session' : '__Host-suvd-demo-session';
const sessions = new Map();
const gateAttempts = new Map();
let globalAttempts = 0;
let minute = 0;
const authApi = /^\/api\/Auth\/(?:login|register|registration-code|verify|resend-code|verify-email)$/;
const getApi = /^(?:\/api\/Auth\/me|\/api\/Patients\/me|\/api\/notification-preferences\/me|\/api\/appointment-notifications\/me|\/api\/appointments\/(?:me|services|doctors|slots|[1-9]\d{0,9}(?:\/(?:reschedule-slots|payment-estimate))?))$/;
const postApi = /^\/api\/(?:Patients\/me|appointments(?:\/[1-9]\d{0,9}\/(?:cancel|reschedule))?)$/;
const putApi = /^\/api\/(?:Patients\/me|notification-preferences\/me)$/;
const mime = {
  '.html':'text/html; charset=utf-8', '.js':'text/javascript; charset=utf-8', '.mjs':'text/javascript; charset=utf-8',
  '.wasm':'application/wasm', '.json':'application/json; charset=utf-8', '.webmanifest':'application/manifest+json',
  '.css':'text/css; charset=utf-8', '.png':'image/png', '.jpg':'image/jpeg', '.jpeg':'image/jpeg',
  '.webp':'image/webp', '.svg':'image/svg+xml', '.ico':'image/x-icon', '.woff2':'font/woff2', '.ttf':'font/ttf',
  '.otf':'font/otf', '.bin':'application/octet-stream', '.frag':'text/plain', '.txt':'text/plain',
};
const esc = Buffer.from;
function safeEqual(value, expected) {
  if (typeof value !== 'string' || !/^[A-Za-z0-9]+$/.test(value) || value.length !== expected.length) return false;
  return timingSafeEqual(esc(value), esc(expected));
}
const firewall = "default-src 'none'; base-uri 'self'; frame-ancestors 'none'; form-action 'self'; script-src 'self' 'wasm-unsafe-eval'; img-src 'self' data: blob:; font-src 'self' data:; style-src 'self' 'unsafe-inline'; connect-src 'self' blob:; worker-src 'self' blob:; manifest-src 'self'";
function write(res, status, body, type = 'text/plain; charset=utf-8') {
  res.writeHead(status, {'Content-Type':type});
  res.end(body);
}
function landing(res, failed = false) {
  write(res, failed ? 403 : 200, `<!doctype html><html lang="mn"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>SuvdDent</title>
<style>body{margin:0;min-height:100dvh;display:grid;place-items:center;background:#060b16;color:#f5f8ff;font:1rem system-ui,sans-serif}main{width: min(27rem,calc(100% - 4rem));border:1px solid #243657;border-radius:22px;padding:1.5rem;background:#0b1426}h1{margin:.4rem 0}p{color:#bdcbe1;line-height:1.5}input,button{box-sizing:border-box;display:block;width:100%;min-height:48px;margin:.6rem 0;padding:.6rem .9rem;border:1px solid #446287;border-radius:10px;font:inherit}button{background:#287bff;color:#060b16;font-weight:700}input{background:#14233c;color:#f5f8ff}small{color:#67c7ff}</style></head>
<body><main><small>SuvdDent</small><h1>${functional ? 'Гар утсанд нэвтрэх' : 'Гар утасны туршилт'}</h1>
<p>${functional ? 'Баталгаажуулах кодыг зөвшөөрсөн имэйл хаягаар илгээнэ. Эмнэлгийн бодит өгөгдөл бүү оруул.' : 'Зөвхөн зохиомол мэдээлэл ашиглана. Бодит имэйл илгээхгүй.'}</p>
${failed ? '<p role="alert">Хандалтын код таарахгүй байна.</p>' : ''}
${guestOpen() ? `<form method="post" action="/__mobile_demo/access"><label for="guest-pin">Түр 6 оронтой демо код</label>
<input id="guest-pin" name="pin" type="password" inputmode="numeric" maxlength="6" pattern="[0-9]{6}" autocomplete="off" required><button>Демо нээх</button></form>
<details><summary>Урт хандалтын код ашиглах</summary>` : ''}
<form method="post" action="/__mobile_demo/access"><label for="pin">Демо хандалтын код</label>
<input id="pin" name="pin" type="password" autocomplete="off" maxlength="96" required><button>Демо нээх</button></form>${guestOpen() ? '</details>' : ''}</main></body></html>`, 'text/html; charset=utf-8');
}
async function readBody(req, cap) {
  const declared = req.headers['content-length'];
  if (declared && (!/^\d+$/.test(declared) || Number(declared)>cap)) return null;
  let size = 0;
  const chunks = [];
  for await (const chunk of req) {
    size += chunk.length;
    if (size > cap) return null;
    chunks.push(chunk);
  }
  return Buffer.concat(chunks);
}
function viaBackend(method, path, headers = {}, body) {
  return new Promise((resolve, reject) => {
    const req = request({host:'127.0.0.1', port:backendPort, method, path, headers}, resolve);
    req.setTimeout(15_000, () => req.destroy(Error('Upstream timeout')));
    req.on('error', reject);
    req.end(body);
  });
}
function isGranted(req) {
  const pair = String(req.headers.cookie ?? '').split(';').map(c => c.trim()).find(c=>c.startsWith(cookie+'='));
  return pair && (sessions.get(pair.slice(cookie.length + 1)) ?? 0) > Date.now();
}
function rateLimit(req) {
  const now = Math.floor(Date.now() / 60_000);
  if (minute !== now) { minute = now; globalAttempts = 0; gateAttempts.clear(); }
  if (++globalAttempts > 40) return false;
  const ip = String(req.headers['cf-connecting-ip'] || req.socket.remoteAddress).slice(0, 64);
  const attempts = (gateAttempts.get(ip) ?? 0) + 1;
  gateAttempts.set(ip, attempts);
  return attempts <= 8;
}
const server = createServer({maxHeaderSize:16*1024, requestTimeout:25_000, headersTimeout:15_000}, async (req,res) => {
  res.setHeader('Cache-Control','no-store, private, max-age=0');
  res.setHeader('X-Content-Type-Options','nosniff');
  // Preserve exact Origin on same-origin form POST without sharing a cross-origin referrer.
  res.setHeader('Referrer-Policy','same-origin');
  res.setHeader('X-Frame-Options','DENY');
  res.setHeader('X-Robots-Tag','noindex, nofollow, noarchive');
  res.setHeader('Permissions-Policy','camera=(), microphone=(), geolocation=(), payment=()');
  res.setHeader('Content-Security-Policy',firewall);
  if (!localOnly) res.setHeader('Strict-Transport-Security','max-age=3600');
  try {
    const edge = await currentEdge();
    if (!edge) return write(res,503,'Демо холбоос хараахан нээгдээгүй байна.');
    // Render's internal probe has the service hostname but can omit forwarded
    // scheme. Only this exact path/method can bypass the browser HTTPS check.
    if (render && functional && req.method === 'GET' && req.url === '/health' && req.headers.host === edge.host) {
      const upstream = await viaBackend('GET', '/health').catch(() => null);
      upstream?.on('error', () => {});
      upstream?.resume();
      const healthy = upstream?.statusCode === 200;
      return write(res, healthy ? 200 : 503, healthy ? 'Healthy' : 'Unavailable');
    }
    if (req.headers.host !== edge.host || (!localOnly && req.headers['x-forwarded-proto'] !== 'https')) {
      return write(res,421,'Буруу хост эсвэл HTTPS холбоос.');
    }
    if (!render && Date.now() >= expires) return write(res,410,'Демо холболтын хугацаа дууссан.');
    const [pathname] = (req.url ?? '').split('?');
    const method = req.method;
    // No alternate encodings, dot-segments, absolute URLs or encoded path separators.
    if (!/^\/[A-Za-z0-9_.@+()/-]*$/.test(pathname) || pathname.includes('//') ||
        pathname.split('/').some(chunk=>chunk === '.' || chunk === '..') || req.url.length > 2048) return write(res,404,'Олдсонгүй.');
    if (pathname === '/__mobile_demo/health' && method === 'GET') {
      if (!safeEqual(req.headers['x-suvddent-demo-proof'],proof)) return write(res,404,'Олдсонгүй.');
      const upstream = await viaBackend('GET','/health');
      upstream.resume();
      if (upstream.statusCode !== 200) return write(res,503,'Демо API бэлэн биш байна.');
      res.setHeader('X-SuvdDent-Demo-Proof',proof);
      return write(res,200,JSON.stringify({service:'suvddent-mobile-demo',ready:true}),'application/json');
    }
    if (pathname === '/__mobile_demo/access' && method === 'POST') {
      if (req.headers.origin !== edge.origin || !/^application\/x-www-form-urlencoded(?:;|$)/.test(req.headers['content-type'] ?? '')) return write(res,403,'Зөвшөөрөлгүй хүсэлт.');
      for (const [key, until] of sessions) if (until <= Date.now()) sessions.delete(key);
      if (!rateLimit(req) || sessions.size >= 256) return write(res,429,'Түр хүлээгээд дахин оролдоно уу.');
      const body = await readBody(req,512);
      const supplied = body && new URLSearchParams(body.toString()).get('pin');
      const isGuest = /^[0-9]{6}$/.test(supplied ?? '');
      if (isGuest) {
        if (!guestOpen()) return landing(res,true);
        if (!safeEqual(supplied,guestPin)) { guestFailures++; return landing(res,true); }
        guestGrants++;
      } else if (!safeEqual(supplied,pin)) return landing(res,true);
      const session = randomBytes(32).toString('hex');
      const maxSessionUntil = render ? Date.now() + ttl * 1000 : expires;
      const until = isGuest ? Math.min(guestUntil, maxSessionUntil) : maxSessionUntil;
      sessions.set(session,until);
      res.setHeader('Set-Cookie',`${cookie}=${session}; Path=/; HttpOnly; SameSite=Strict; Max-Age=${Math.floor((until-Date.now())/1000)}${localOnly ? '' : '; Secure'}`);
      res.setHeader('Location','/');
      return write(res,303,'');
    }
    if (!isGranted(req)) {
      if (pathname === '/' && method === 'GET') return landing(res);
      return write(res,401,'Демо хандалтын код шаардлагатай.');
    }
    if (pathname.startsWith('/api/')) {
      const allowed = (method === 'GET' && getApi.test(pathname)) ||
        (method === 'POST' && (authApi.test(pathname) || postApi.test(pathname))) ||
        (method === 'PUT' && putApi.test(pathname));
      if (!allowed) return write(res,404,'Олдсонгүй.');
      let body;
      const headers = {'Accept':'application/json'};
      if (req.headers.authorization) headers.Authorization = req.headers.authorization;
      if (method !== 'GET') {
        if (req.headers.origin !== edge.origin || !/^application\/json(?:;|$)/.test(req.headers['content-type'] ?? '')) return write(res,403,'Зөвшөөрөлгүй хүсэлт.');
        body = await readBody(req,16*1024);
        if (!body) return write(res,413,'Хүсэлт хэт урт байна.');
        headers['Content-Type'] = 'application/json';
        headers['Content-Length'] = body.length;
      }
      const upstream = await viaBackend(method,req.url,headers,body);
      upstream.on('error',()=>res.destroy());
      const type = upstream.headers['content-type'] ?? 'text/plain; charset=utf-8';
      if (upstream.statusCode >= 300 && upstream.statusCode < 400) {
        upstream.resume();
        return write(res,502,'Демо API хариу буруу байна.');
      }
      // No upstream Set-Cookie, redirect, CORS, caching or diagnostics headers are forwarded.
      res.writeHead(upstream.statusCode,{'Content-Type':type.startsWith('application/') ? 'application/json; charset=utf-8' : 'text/plain; charset=utf-8'});
      upstream.pipe(res);
      res.on('close',()=>upstream.destroy());
      return;
    }
    if (!['GET','HEAD'].includes(method)) return write(res,404,'Олдсонгүй.');
    const asset = pathname === '/' ? '/index.html' : pathname;
    const ext = extname(asset);
    if (!Object.hasOwn(mime,ext) || /(?:^|\/)\./.test(asset) || asset.endsWith('/flutter_service_worker.js')) return write(res,404,'Олдсонгүй.');
    const path = await realpath(resolve(root,'.'+asset)).catch(()=>null);
    const meta = path && path.startsWith(root+sep) ? await stat(path).catch(()=>null) : null;
    if (!meta?.isFile()) return write(res,404,'Олдсонгүй.');
    res.writeHead(200,{'Content-Type':mime[ext],'Content-Length':meta.size});
    if (method === 'HEAD') return res.end();
    const stream = createReadStream(path);
    stream.on('error',()=>res.destroy());
    res.on('close',()=>stream.destroy());
    stream.pipe(res);
  } catch {
    if (!res.headersSent) return write(res,502,'Демо API түр боломжгүй байна.');
    res.destroy();
  }
});
server.maxConnections = 96;
server.on('error', (e) => { console.error('Mobile demo gateway could not listen: ' + e.code); process.exitCode = 1; });
server.listen(gatewayPort,render ? '0.0.0.0' : '127.0.0.1',()=>console.log('SUVDDENT MOBILE GATEWAY BOUND'));
