#!/usr/bin/env node

const fs = require('fs');
const path = require('path');
const { execSync } = require('child_process');

const root = path.resolve(__dirname, '..');
const src = path.join(root, 'packages', 'shared');
const dest = path.join(root, 'backend', 'vendor', 'shared');

const EXCLUDE = new Set(['node_modules', '.git', '.DS_Store']);

function copyDir(from, to) {
  fs.mkdirSync(to, { recursive: true });
  for (const ent of fs.readdirSync(from, { withFileTypes: true })) {
    if (EXCLUDE.has(ent.name)) continue;
    const s = path.join(from, ent.name);
    const d = path.join(to, ent.name);
    if (ent.isDirectory()) {
      copyDir(s, d);
    } else {
      fs.copyFileSync(s, d);
    }
  }
}

function main() {
  if (!fs.existsSync(src)) {
    console.error(`sync-shared: missing source ${src}`);
    process.exit(1);
  }

  try {
    execSync('npm run build -w @roomdrop/shared', { cwd: root, stdio: 'inherit' });
  } catch {
    console.error('sync-shared: `npm run build -w @roomdrop/shared` failed');
    process.exit(1);
  }

  fs.rmSync(dest, { recursive: true, force: true });
  fs.mkdirSync(path.dirname(dest), { recursive: true });
  copyDir(src, dest);

  console.log(`sync-shared: synced ${src} → ${dest}`);
}

main();
