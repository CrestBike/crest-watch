// Run locally with the intended repository name. Secret values travel over stdin.
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';

const repo = process.argv[2];
if (!/^[\w.-]+\/[\w.-]+$/.test(repo ?? '')) throw new Error('Usage: node scripts/signing-secrets.mjs OWNER/REPO');
const root = path.join(os.homedir(), '.crest', 'ios-signing');
const fields = [
  ['DIST_P12', 'dist.p12', 'base64'],
  ['DIST_PASSWORD', '.p12pass', 'utf8'],
  ['PHONE_PROFILE', 'site.bupt.crest.watch.mobileprovision', 'base64'],
  ['WATCH_PROFILE', 'site.bupt.crest.watch.watchkitapp.mobileprovision', 'base64'],
];
for (const [name, filename, encoding] of fields) {
  const input = fs.readFileSync(path.join(root, filename)).toString(encoding).trim();
  const result = spawnSync('gh', ['secret', 'set', name, '--repo', repo], {
    input, stdio: ['pipe', 'ignore', 'inherit'],
  });
  if (result.status !== 0) throw new Error('Could not set ' + name);
  console.log('Configured ' + name);
}
