// Run locally with the intended repository name. Secret values travel over stdin.
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';

const repo = process.argv[2];
if (!/^[\w.-]+\/[\w.-]+$/.test(repo ?? '')) throw new Error('Usage: node scripts/signing-secrets.mjs OWNER/REPO');
const crestDir = path.join(os.homedir(), '.crest');
const root = path.join(crestDir, 'ios-signing');
const asc = JSON.parse(fs.readFileSync(path.join(crestDir, 'asc.json'), 'utf8'));
const fields = [
  ['DIST_P12', fs.readFileSync(path.join(root, 'dist.p12')).toString('base64').trim()],
  ['DIST_PASSWORD', fs.readFileSync(path.join(root, '.p12pass'), 'utf8').trim()],
  ['PHONE_PROFILE', fs.readFileSync(path.join(root, 'site.bupt.crest.watch.mobileprovision')).toString('base64').trim()],
  ['WATCH_PROFILE', fs.readFileSync(path.join(root, 'site.bupt.crest.watch.watchkitapp.mobileprovision')).toString('base64').trim()],
  ['ASC_KEY_ID', String(asc.keyId).trim()],
  ['ASC_ISSUER_ID', String(asc.issuerId).trim()],
  ['ASC_KEY_P8', fs.readFileSync(asc.p8Path).toString('base64').trim()],
];
for (const [name, input] of fields) {
  const result = spawnSync('gh', ['secret', 'set', name, '--repo', repo], {
    input, stdio: ['pipe', 'ignore', 'inherit'],
  });
  if (result.status !== 0) throw new Error('Could not set ' + name);
  console.log('Configured ' + name);
}
