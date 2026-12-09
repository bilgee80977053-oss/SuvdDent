// Separate Render release entrypoint: no laptop settings, no fixture or SMTP.
import { spawn } from 'node:child_process';
import { readFile } from 'node:fs/promises';
import { randomBytes } from 'node:crypto';
import { createInterface } from 'node:readline';
import { fileURLToPath } from 'node:url';
import process from 'node:process';
import { cloudMailDiagnostic } from './cloud-mail-diagnostics.mjs';

const app = suffix => fileURLToPath(new URL('../../' + suffix, import.meta.url));
const env = process.env;
const compiled = (await readFile(app('approved-origin.txt'), 'utf8')).trim();
const origin = env.RENDER_EXTERNAL_URL;
const pin = env.SUVDDENT_CLOUD_DEMO_PIN ?? '';
const hostPattern = /^https:\/\/[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.onrender\.com$/;
if (!hostPattern.test(compiled) || compiled !== origin || !/^[A-Za-z0-9]{24,96}$/.test(pin)) {
  throw Error('Render Functional Mobile origin or access PIN is not configured.');
}
const publicHost = new URL(origin).host;
if ((env.RENDER_EXTERNAL_HOSTNAME && env.RENDER_EXTERNAL_HOSTNAME !== publicHost) ||
    (env.SUVDDENT_CLOUD_HOST && env.SUVDDENT_CLOUD_HOST !== publicHost)) {
  throw Error('Render hostname does not match the compiled PWA origin.');
}
function validatedPort(raw) {
  if (!/^[0-9]{4,5}$/.test(raw ?? '')) throw Error('Missing or invalid Render port.');
  const value = Number(raw);
  if (value < 1024 || value > 65535) throw Error('Render port outside allowed range.');
  return value;
}
const webPort = validatedPort(env.PORT);
const apiPort = validatedPort(env.SUVDDENT_DEMO_BACKEND_PORT ?? '7359');
if (webPort === apiPort) throw Error('Gateway and API ports must be distinct.');

const backendEnv = {
  HOME: '/tmp', DOTNET_CLI_HOME: '/tmp', TZ: 'UTC',
  DOTNET_ENVIRONMENT: 'Production', ASPNETCORE_ENVIRONMENT: 'Production',
  DOTNET_CLI_TELEMETRY_OPTOUT: '1', DOTNET_EnableDiagnostics: '0',
  SUVDDENT_CLOUD_HOST: publicHost,
  SUVDDENT_DEMO_BACKEND_PORT: String(apiPort),
  'Email__Transport': 'GmailApi',
};
for (const setting of [
  'SUVDDENT_CLOUD_DATABASE_URL', 'SUVDDENT_CLOUD_ALLOWED_RECIPIENTS',
  'Email__GmailApi__ClientId', 'Email__GmailApi__ClientSecret',
  'Email__GmailApi__RefreshToken', 'Email__GmailApi__Sender',
  'Jwt__Key', 'PlatformJwt__Key',
]) {
  if (!env[setting]) throw Error('Required Functional Mobile setting missing: ' + setting);
  backendEnv[setting] = env[setting];
}

if (env.SUVDDENT_CLOUD_BOOTSTRAP) {
  if (env.SUVDDENT_CLOUD_BOOTSTRAP !== 'CREATE_ISOLATED_DEMO_ONLY') throw Error('Unknown isolated bootstrap mode.');
  backendEnv.SUVDDENT_CLOUD_BOOTSTRAP = env.SUVDDENT_CLOUD_BOOTSTRAP;
}

const proof = randomBytes(32).toString('hex');
let closing = false;
let gateway;
const backend = spawn('/usr/share/dotnet/dotnet', [app('runtime/DentalApi.dll'), '--suvddent-cloud'], {
  env: backendEnv, cwd: app('runtime'), stdio: ['ignore', 'pipe', 'pipe'],
});
function close(status) {
  if (closing) return;
  closing = true;
  process.exitCode = status;
  clearTimeout(timeout);
  gateway?.kill('SIGTERM');
  backend.kill('SIGTERM');
  const forced = setTimeout(() => { gateway?.kill('SIGKILL'); backend.kill('SIGKILL'); }, 5000);
  forced.unref();
}
const timeout = setTimeout(() => {
  console.error('Functional backend did not become ready.');
  close(1);
}, 90_000);
for (const signal of ['SIGINT', 'SIGTERM']) process.on(signal, () => close(0));
backend.on('error', () => { console.error('Functional backend could not start.'); close(1); });
backend.on('exit', () => { if (!closing) console.error('Functional backend exited.'); close(1); });
createInterface({ input: backend.stderr }).on('line', line => {
  const diagnostic = /^SUVDDENT CLOUD STARTUP: \[([A-Z_]+)\]/.exec(line);
  const type = /^SUVDDENT CLOUD STARTUP FAILED \(([A-Za-z]+)\)\./.exec(line);
  if (diagnostic) console.error('SuvdDent cloud startup check: ' + diagnostic[1]);
  if (type) console.error('SuvdDent cloud startup exception: ' + type[1]);
});
createInterface({ input: backend.stdout }).on('line', line => {
  const mailDiagnostic = cloudMailDiagnostic(line);
  if (mailDiagnostic) console.warn(mailDiagnostic);
  // Do not echo arbitrary backend output (could contain deployment details).
  if (line !== 'SUVDDENT CLOUD READY' || gateway || closing) return;
  clearTimeout(timeout);
  gateway = spawn(process.execPath, [fileURLToPath(new URL('./gateway.mjs', import.meta.url))], {
    env: {
      SUVDDENT_DEMO_RENDER: '1', SUVDDENT_DEMO_FUNCTIONAL: '1',
      SUVDDENT_DEMO_PUBLIC_ORIGIN: origin, SUVDDENT_DEMO_WEB: app('web'),
      SUVDDENT_DEMO_PIN: pin, SUVDDENT_DEMO_PROOF: proof,
      ...(origin === 'https://suvddent-v3-preview.onrender.com' ? {
        SUVDDENT_DEMO_GUEST_PIN: env.SUVDDENT_CLOUD_GUEST_PIN ?? '',
        SUVDDENT_DEMO_GUEST_UNTIL: env.SUVDDENT_CLOUD_GUEST_UNTIL ?? '',
      } : {}),
      SUVDDENT_DEMO_GATEWAY_PORT: String(webPort), SUVDDENT_DEMO_BACKEND_PORT: String(apiPort),
    },
    stdio: ['ignore', 'inherit', 'inherit'],
  });
  gateway.on('error', () => { console.error('Functional gateway could not start.'); close(1); });
  gateway.on('exit', () => { if (!closing) console.error('Functional gateway exited.'); close(1); });
});
