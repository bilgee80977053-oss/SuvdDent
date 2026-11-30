import test from 'node:test';
import assert from 'node:assert/strict';
import { once } from 'node:events';
import { createServer, request } from 'node:http';
import { spawn } from 'node:child_process';
import { mkdtemp, writeFile, mkdir, rename, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { randomBytes } from 'node:crypto';
import { createInterface } from 'node:readline';

test('Mobile gateway: open-after-ownership, private origin, HTTPS, session gate and patient-only proxy', async () => {
  const tmp = await mkdtemp(join(tmpdir(),'sd-gateway-test-'));
  const proof = randomBytes(24).toString('hex');
  const pin = randomBytes(24).toString('hex');
  await mkdir(join(tmp,'canvaskit'));
  await writeFile(join(tmp,'index.html'),'Flutter release fixture');
  await writeFile(join(tmp,'canvaskit','canvaskit.js'),'/* JS example */');
  await writeFile(join(tmp,'canvaskit','canvaskit.wasm'),'wasm example');
  await writeFile(join(tmp,'flutter_service_worker.js'),'cache disabled');
  const originFile = join(tmp,'origin');
  let seen = [];
  const upstream = createServer((req,res)=>{
    seen.push([req.method,req.url,req.headers]);
    res.writeHead(200,{'Content-Type':'application/json','Set-Cookie':'dont-pass=1','Access-Control-Allow-Origin':'*'});
    res.end('{}');
  });
  upstream.listen(0,'127.0.0.1');
  await once(upstream,'listening');
  const portSearch = createServer();
  portSearch.listen(0,'127.0.0.1');
  await once(portSearch,'listening');
  const gatewayPort = portSearch.address().port;
  await new Promise(resolve=>portSearch.close(resolve));
  const env = {SUVDDENT_DEMO_WEB:tmp, SUVDDENT_DEMO_BACKEND_PORT:String(upstream.address().port),
    SUVDDENT_DEMO_GATEWAY_PORT:String(gatewayPort), SUVDDENT_DEMO_PIN:pin,
    SUVDDENT_DEMO_PROOF:proof, SUVDDENT_DEMO_ORIGIN_FILE:originFile};
  const child = spawn(process.execPath,[new URL('./gateway.mjs',import.meta.url).pathname],{env,stdio:['ignore','pipe','pipe']});
  const lines = createInterface({input:child.stdout});
  const host = 'test-only-suvddent.trycloudflare.com';
  const origin = 'https://'+host;
  let cookie = '';
  function send(path, method='GET', headers={}, body) {
    return new Promise((resolve,reject)=>{
      const r = request({port:gatewayPort,host:'127.0.0.1',path,method,
        headers:{Host:host,'X-Forwarded-Proto':'https',...(cookie ? {Cookie:cookie} : {}),...headers}},
      res=>{const chunks=[];res.on('data',v=>chunks.push(v));res.on('end',()=>resolve({status:res.statusCode,heads:res.headers,body:Buffer.concat(chunks).toString()}));});
      r.setTimeout(5000,()=>r.destroy(Error('Timeout')));
      r.on('error', reject);
      r.end(body);
    });
  }
  try {
    await Promise.race([once(lines,'line').then(([line])=>assert.equal(line,'SUVDDENT MOBILE GATEWAY BOUND')),
      once(child,'exit').then(()=>{throw Error('Early gateway exit')})]);
    assert.equal((await send('/')).status,503);
    await writeFile(originFile+'.new',origin); await rename(originFile+'.new',originFile);
    assert.equal((await send('/','GET',{Host:'other.trycloudflare.com'})).status,421);
    assert.equal((await send('/','GET',{'X-Forwarded-Proto':'http'})).status,421);
    const landing=await send('/');
    assert.equal(landing.status,200); assert.match(landing.body,/Демо хандалтын код/); assert(!landing.body.includes(pin));
    assert.equal((await send('/canvaskit/canvaskit.js')).status,401);
    assert.equal((await send('/api/appointments/services')).status,401);
    const health='/__mobile_demo/health';
    assert.equal((await send(health)).status,404);
    const readiness=await send(health,'GET',{'X-SuvdDent-Demo-Proof':proof});
    assert.equal(readiness.status,200); assert.equal(readiness.heads['x-suvddent-demo-proof'],proof);
    assert.deepEqual(JSON.parse(readiness.body),{service:'suvddent-mobile-demo',ready:true});
    const login='/__mobile_demo/access';
    const posted={'Content-Type':'application/x-www-form-urlencoded',Origin:origin};
    assert.equal((await send(login,'POST',{...posted,Origin:'https://foreign.example'},'pin='+pin)).status,403);
    assert.equal((await send(login,'POST',posted,'pin='+encodeURIComponent('ө'.repeat(pin.length)))).status,403);
    const granted=await send(login,'POST',posted,'pin='+pin);
    assert.equal(granted.status,303); assert.equal(granted.heads.location,'/');
    const safeCookie=granted.heads['set-cookie'][0];
    for (const token of ['__Host-suvd-demo-session=', 'HttpOnly','Secure','SameSite=Strict','Path=/']) assert(safeCookie.includes(token));
    cookie=safeCookie.split(';')[0];
    assert.equal((await send('/')).body,'Flutter release fixture');
    assert.match((await send('/canvaskit/canvaskit.js')).heads['content-type'],/^text\/javascript/);
    assert.equal((await send('/canvaskit/canvaskit.wasm')).heads['content-type'],'application/wasm');
    assert.equal((await send('/flutter_service_worker.js')).status,404);
    for (const path of ['/api/admin/services','/api/clinical/appointments/assigned','/api/appointments/1/payment-estimate/email','/api/%41uth/me','/api/../health','/swagger','/.env']) assert.equal((await send(path)).status,404,path);
    const first=await send('/api/appointments/services','GET',{Authorization:'Bearer TEST'});
    assert.equal(first.status,200); assert.match(first.heads['cache-control'],/no-store/);
    assert(!first.heads['set-cookie'] && !first.heads['access-control-allow-origin']);
    assert.equal(seen.at(-1)[2].authorization,'Bearer TEST');
    assert.equal(seen.at(-1)[2].cookie,undefined);
    assert.equal((await send('/api/Auth/register','POST',{'Content-Type':'application/json'},'{}')).status,403);
    assert.equal((await send('/api/Auth/register','POST',{'Content-Type':'application/json',Origin:origin},'{}')).status,200);
  } finally {
    lines.close();
    child.kill();
    await new Promise(resolve=>upstream.close(resolve));
    await rm(tmp,{recursive:true,force:true});
  }
});

test('Functional Render health exposes only minimal backend readiness to assigned Host', async () => {
  const web = await mkdtemp(join(tmpdir(), 'sd-functional-render-test-'));
  await writeFile(join(web, 'index.html'), 'Synthetic web fixture');
  const seen = [];
  let upstreamStatus = 200;
  const upstream = createServer((req, res) => {
    seen.push([req.method, req.url, req.headers.host]);
    res.writeHead(upstreamStatus, {'x-private-test': 'not exposed'});
    res.end('private backend diagnostics');
  });
  upstream.listen(0, '127.0.0.1');
  await once(upstream,'listening');
  const probe = createServer();
  probe.listen(0, '127.0.0.1');
  await once(probe,'listening');
  const publicPort = probe.address().port;
  await new Promise(resolve => probe.close(resolve));
  const publicHost = 'synthetic-suvddent.onrender.com';
  const child = spawn(process.execPath, [new URL('./gateway.mjs', import.meta.url).pathname], {
    env: {
      SUVDDENT_DEMO_WEB: web, SUVDDENT_DEMO_RENDER: '1', SUVDDENT_DEMO_FUNCTIONAL: '1',
      SUVDDENT_DEMO_BACKEND_PORT: String(upstream.address().port),
      SUVDDENT_DEMO_GATEWAY_PORT: String(publicPort), SUVDDENT_DEMO_PIN: randomBytes(24).toString('hex'),
      SUVDDENT_DEMO_PROOF: randomBytes(32).toString('hex'), SUVDDENT_DEMO_PUBLIC_ORIGIN: 'https://' + publicHost,
    }, stdio: ['ignore','pipe','pipe'],
  });
  const lines = createInterface({input: child.stdout});
  function send(path, method = 'GET', headers = {}) {
    return new Promise((resolve, reject) => {
      const r = request({path, method, headers: {Host: publicHost, ...headers}, host:'127.0.0.1', port: publicPort},
        res => {
          const chunks = [];
          res.on('data', bytes => chunks.push(bytes));
          res.on('end', () => resolve([res.statusCode, Buffer.concat(chunks).toString(), res.headers]));
        });
      r.setTimeout(5000, () => r.destroy(Error('Gateway request timed out')));
      r.on('error', reject); r.end();
    });
  }
  try {
    await Promise.race([once(lines, 'line').then(([value]) => assert.equal(value, 'SUVDDENT MOBILE GATEWAY BOUND')),
      once(child,'exit').then(() => { throw Error('Early gateway exit'); })]);
    const [status, body, headers] = await send('/health');
    assert.equal(status, 200); assert.equal(body, 'Healthy'); assert.equal(headers['x-private-test'], undefined);
    upstreamStatus = 500;
    assert.deepEqual((await send('/health')).slice(0, 2), [503, 'Unavailable']);
    assert.equal((await send('/health', 'GET', {Host:'another-host.onrender.com'}))[0],421);
    assert.equal((await send('/health?extra=1'))[0],421);
    assert.equal((await send('/health', 'POST'))[0],421);
    assert.equal((await send('/__mobile_demo/health', 'GET', {'X-Forwarded-Proto':'https'}))[0],404);
    assert.equal((await send('/api/appointments/me', 'GET', {'X-Forwarded-Proto':'https'}))[0],401);
    assert.equal((await send('/'))[0],421);
    assert.deepEqual(seen, Array.from({length:2}, () => ['GET','/health','127.0.0.1:' + upstream.address().port]));
  } finally {
    lines.close(); const exit = once(child, 'exit'); child.kill(); await exit;
    await new Promise(resolve => upstream.close(resolve)); await rm(web, {recursive:true, force:true});
  }
});

test('Cloud mail diagnostic relay only forwards bounded and allowlisted warning fields', async () => {
  const { cloudMailDiagnostic } = await import('./cloud-mail-diagnostics.mjs');
  const oauth = 'warn: DentalApi.Services.GmailApiSession[8801] Gmail OAuth refresh rejected (HTTP 400; category invalid_grant).';
  assert.equal(cloudMailDiagnostic(oauth), '[8801] Gmail OAuth refresh rejected: HTTP 400, invalid_grant');
  const delivery = 'warn: DentalApi.Services.GmailApiSession[8802] Gmail send rejected (HTTP 403).';
  assert.equal(cloudMailDiagnostic(delivery), '[8802] Gmail send rejected: HTTP 403');
  const persist = 'warn: DentalApi.Services.RegistrationOtpService[8803] Registration verification delivery incomplete (stage persistence; reason not_accepted).';
  assert.equal(cloudMailDiagnostic(persist), '[8803] Registration OTP persistence: not_accepted');
  assert.equal(cloudMailDiagnostic(persist.replace('persistence', 'transport').replace('not_accepted', 'deadline')), '[8803] Registration OTP transport: deadline');
  for (const line of [
    oauth + ' private@example.invalid',
    'prefix ' + oauth,
    oauth.replace('invalid_grant', 'private-provider-value'),
    oauth.replace('HTTP 400', 'HTTP 123456'),
    delivery.replace('[8802]', '[9999]'),
    persist.replace('persistence', 'secret-token'),
    'database credential: private-connection-string',
  ]) assert.equal(cloudMailDiagnostic(line), null);
});
