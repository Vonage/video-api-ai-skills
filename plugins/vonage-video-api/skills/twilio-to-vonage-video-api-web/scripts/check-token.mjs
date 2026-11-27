#!/usr/bin/env node
// Read-only check of a migrated Vonage token endpoint, for the twilio-to-vonage-video-api-web skill.
// Usage: node scripts/check-token.mjs <token-url> [--room-param roomName] [--header "Name: value"]... [key=value]...
//   <token-url>    the running endpoint, e.g. http://localhost:3000/token
//   --room-param   the query parameter that carries the room name (default: roomName)
//   --header       sent with every request, e.g. a session cookie when /token is behind the app's login
//   key=value      other query parameters the endpoint needs, e.g. identity=alice
// It requests two tokens for one room and one for another, plus one without a room, and checks the
// response contract ({ applicationId, sessionId, token, identity }) and the token's claims.
// The token is decoded locally and never printed. The signature is not checked (that needs the
// private key); the Vonage platform checks it when a client connects. Needs only Node.js 18+.
const MAX_TTL = 24 * 60 * 60;

function parseArgs(argv) {
  const opts = { url: null, roomParam: 'roomName', headers: {}, query: {} };
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === '--room-param') opts.roomParam = argv[++i];
    else if (arg === '--header') {
      const [name, ...rest] = String(argv[++i]).split(':');
      opts.headers[name.trim()] = rest.join(':').trim();
    } else if (arg === '-h' || arg === '--help') opts.help = true;
    else if (!opts.url && !arg.includes('=')) opts.url = arg;
    else if (arg.includes('=')) {
      const at = arg.indexOf('=');
      opts.query[arg.slice(0, at)] = arg.slice(at + 1);
    } else throw new Error(`Unexpected argument: ${arg}`);
  }
  return opts;
}

function decodeClaims(token) {
  const parts = String(token).split('.');
  if (parts.length !== 3) throw new Error('token is not a JWT');
  return JSON.parse(Buffer.from(parts[1], 'base64url').toString('utf8'));
}

async function request(opts, room) {
  const url = new URL(opts.url);
  for (const [k, v] of Object.entries(opts.query)) url.searchParams.set(k, v);
  if (room !== undefined) url.searchParams.set(opts.roomParam, room);
  const res = await fetch(url, { headers: opts.headers });
  const text = await res.text();
  let body = null;
  try { body = JSON.parse(text); } catch { /* not JSON */ }
  return { status: res.status, body, isJson: body !== null };
}

let failures = 0;
const ok = msg => console.log(`ok    ${msg}`);
const fail = msg => { failures++; console.log(`FAIL  ${msg}`); };
const check = (cond, msg) => (cond ? ok(msg) : fail(msg));

function checkCredentials(label, r) {
  if (r.status !== 200) return fail(`${label}: HTTP ${r.status}${r.body?.error ? ` (${r.body.error})` : ''}`);
  if (!r.isJson) return fail(`${label}: response is not JSON (still returning the Twilio JWT as text?)`);
  const { applicationId, sessionId, token, identity } = r.body;
  const missing = ['applicationId', 'sessionId', 'token', 'identity'].filter(k => !r.body[k]);
  if (missing.length) return fail(`${label}: response is missing ${missing.join(', ')}`);
  let claims;
  try { claims = decodeClaims(token); } catch (e) { return fail(`${label}: ${e.message}`); }
  const now = Math.floor(Date.now() / 1000);
  const problems = [];
  if (claims.scope !== 'session.connect') problems.push(`scope is ${claims.scope}, expected session.connect (not a Vonage client token)`);
  if (claims.application_id !== applicationId) problems.push('application_id in the token differs from applicationId in the response');
  if (claims.session_id !== sessionId) problems.push('session_id in the token differs from sessionId in the response');
  if (!claims.role) problems.push('token has no role');
  if (!(claims.exp > now)) problems.push('token is already expired');
  if (claims.exp > now + MAX_TTL + 60) problems.push('expiry is more than 24 h away (Vonage rejects it)');
  if (claims.exp - now < 16 * 60) problems.push('expiry is 15 minutes or less away: expireTime was probably a duration, not epoch seconds');
  if (claims.connection_data !== undefined && String(claims.connection_data).length > 1000) problems.push('connection data is over 1000 characters');
  if (problems.length) return fail(`${label}: ${problems.join('; ')}`);
  ok(`${label}: role ${claims.role}, expires in ${Math.round((claims.exp - now) / 60)} min, connection data ${JSON.stringify(claims.connection_data ?? null)}`);
  return r.body;
}

async function main() {
  const opts = parseArgs(process.argv.slice(2));
  if (opts.help || !opts.url) {
    console.log('Usage: node check-token.mjs <token-url> [--room-param roomName] [--header "Name: value"]... [key=value]...');
    process.exit(opts.help ? 0 : 2);
  }
  const roomA = `token-check-a-${Date.now()}`;
  const roomB = `token-check-b-${Date.now()}`;
  const a1 = checkCredentials(`room A, first request`, await request(opts, roomA));
  const a2 = checkCredentials(`room A, second request`, await request(opts, roomA));
  const b = checkCredentials(`room B`, await request(opts, roomB));
  if (a1 && a2) check(a1.sessionId === a2.sessionId, 'same room name gets the same sessionId');
  if (a1 && b) check(a1.sessionId !== b.sessionId, 'different room names get different sessionIds');
  if (a1 && a2) check(a1.token !== a2.token, 'each request gets its own token');
  const missing = await request(opts, undefined);
  check(missing.status >= 400 && missing.status < 500, `request without ${opts.roomParam} is rejected with a 4xx (got ${missing.status})`);
  console.log(failures ? `\n${failures} check(s) failed` : '\nAll checks passed. A client connect with one of these tokens is the final proof.');
  process.exit(failures ? 1 : 0);
}

main().catch(e => { console.error(`check-token: ${e.message}`); process.exit(2); });
