// Only this init container can read the App key. Hand off an installation
// token for a single repository in the pod's memory-backed volume.
const { readFileSync, writeFileSync } = require('node:fs');
const { sign } = require('node:crypto');
const encode = value => Buffer.from(JSON.stringify(value)).toString('base64url');

async function issueToken() {
  const repo = process.env.RENOVATE_REPOSITORIES;
  if (!/^[\w.-]+\/[\w.-]+$/.test(repo)) throw Error('Expected one owner/repository');
  const id = readFileSync('/app-key/app-id', 'utf8').trim();
  if (!/^\d+$/.test(id)) throw Error('Expected a numeric GitHub App ID');
  const now = Math.floor(Date.now() / 1000);
  const data = encode({ alg: 'RS256', typ: 'JWT' }) + '.' +
    encode({ iat: now - 60, exp: now + 540, iss: id });
  const signature = sign('RSA-SHA256', Buffer.from(data), readFileSync('/app-key/private-key.pem'));
  const headers = {
    Authorization: 'Bearer ' + data + '.' + signature.toString('base64url'),
    Accept: 'application/vnd.github+json',
    'User-Agent': 'homelab-renovate',
    'Content-Type': 'application/json'
  };
  async function request(path, options = {}) {
    const res = await fetch('https://api.github.com' + path, {
      headers, redirect: 'error', signal: AbortSignal.timeout(20000), ...options
    });
    if (!res.ok) throw Error('GitHub App request failed (HTTP ' + res.status + ')');
    return res.json();
  }
  const installation = await request('/repos/' + repo + '/installation');
  const { token } = await request('/app/installations/' + installation.id + '/access_tokens', {
    method: 'POST',
    body: JSON.stringify({
      repositories: [repo.split('/')[1]],
      permissions: {
        contents: 'write', issues: 'write', pull_requests: 'write',
        statuses: 'write', checks: 'read'
      }
    })
  });
  if (!token) throw Error('No installation token received');
  writeFileSync('/auth/token', token, { mode: 0o600 });
}
issueToken().catch(error => {
  console.error(error.message);
  process.exitCode = 1;
});
