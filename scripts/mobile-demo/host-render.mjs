// Render staging only. Never reads Windows configuration or enables SMTP.
import { spawn } from 'node:child_process';
import { readFile } from 'node:fs/promises';
import { createInterface } from 'node:readline';
import { randomBytes } from 'node:crypto';
import { fileURLToPath } from 'node:url';
import process from 'node:process';

const app = suffix => fileURLToPath(new URL('../../'+suffix,import.meta.url));
const compiled = (await readFile(app('approved-origin.txt'),'utf8')).trim();
const origin = process.env.RENDER_EXTERNAL_URL;
const pin = process.env.SUVDDENT_DEMO_PIN ?? '';
const proof = process.env.SUVDDENT_DEMO_PROOF ?? randomBytes(24).toString('hex');
if (!/^https:\/\/[a-z0-9][a-z0-9-]{0,61}[a-z0-9]\.onrender\.com$/.test(compiled) ||
    compiled !== origin || !/^[a-zA-Z0-9]{24,96}$/.test(pin) ||
    !/^[a-zA-Z0-9]{32,96}$/.test(proof) || pin === proof) throw Error('Render demo origin or credentials are not configured.');
const webPort = Number(process.env.PORT);
const apiPort = 5019;
if (!Number.isInteger(webPort) || webPort < 1024 || webPort > 65535 || webPort === apiPort) throw Error('Invalid public container port');

let closing = false;
let gateway;
const base = {HOME:'/tmp',DOTNET_CLI_HOME:'/tmp',TZ:'UTC',DOTNET_CLI_TELEMETRY_OPTOUT:'1',DOTNET_EnableDiagnostics:'0'};
const fixture = spawn('/usr/share/dotnet/dotnet',[app('runtime/DentalApi.SchoolFixture.dll'),'serve-mobile-demo','--api-port',String(apiPort)],
  {env:base,cwd:app('runtime'),stdio:['ignore','pipe','ignore']});
function close(status) {
  if (closing) return;
  closing = true;
  process.exitCode = status;
  clearTimeout(startTimeout);
  gateway?.kill();
  fixture.kill();
  const disconnect = setTimeout(() => { gateway?.kill('SIGKILL'); fixture.kill('SIGKILL'); },5000);
  disconnect.unref();
}
const startTimeout = setTimeout(()=>close(1),45_000);
for (const signal of ['SIGINT','SIGTERM']) process.on(signal,()=>close(0));
fixture.on('error',()=>close(1));
fixture.on('exit',()=>close(1));
createInterface({input:fixture.stdout}).on('line', line=>{
  if (line !== 'SUVDDENT MOBILE DEMO READY' || gateway || closing) return;
  clearTimeout(startTimeout);
  gateway = spawn(process.execPath,[fileURLToPath(new URL('./gateway.mjs',import.meta.url))],{
    env:{SUVDDENT_DEMO_RENDER:'1',SUVDDENT_DEMO_PUBLIC_ORIGIN:origin,SUVDDENT_DEMO_WEB:app('web'),
      SUVDDENT_DEMO_PIN:pin,SUVDDENT_DEMO_PROOF:proof,SUVDDENT_DEMO_GATEWAY_PORT:String(webPort),
      SUVDDENT_DEMO_BACKEND_PORT:String(apiPort)},
    stdio:['ignore','inherit','inherit']});
  gateway.on('error',()=>close(1));
  gateway.on('exit',()=>close(1));
});
