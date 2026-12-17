#!/usr/bin/env node
// Stop hook: Claude may not finish while the project's checks fail.
// - A JS/TS/JSON/SQL file changed: typecheck and tests (npm).
// - Anything under ios/ changed: `swift test` in ios/Packages/HealthModules
//   (Specimen's logic; CI has no Swift, so this is its only gate).
// Both sets run side by side. Failing output (last lines only) is sent back
// so Claude fixes it. Gives up after 3 attempts in a row and tells you
// instead of looping.

import { readFileSync, writeFileSync, existsSync } from 'node:fs';
import { execFileSync, spawn } from 'node:child_process';
import { join } from 'node:path';
import { tmpdir } from 'node:os';

const MAX_ATTEMPTS = 3;
const TAIL_LINES = 60;
const STARTED = Date.now();
const BUDGET_MS = 280_000; // the hook's own timeout is 300 s
const SWIFT_PACKAGE = 'ios/Packages/HealthModules';
const NPM_FILE = /\.(m?[jt]s|cjs|json|sql)$/;

let input = {};
try { input = JSON.parse(readFileSync(0, 'utf8')); } catch { /* run anyway */ }
// The session's own folder (a worktree), not CLAUDE_PROJECT_DIR, which is
// the main folder even in a worktree session.
const dir = input.cwd || process.env.CLAUDE_PROJECT_DIR || process.cwd();
const git = (...args) => execFileSync('git', args, { cwd: dir, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'], maxBuffer: 20 * 1024 * 1024 });

// 1. What changed: tracked changes plus untracked files that aren't ignored.
//    Nothing relevant (Claude only answered a question, or only docs): done.
let root = dir;
let npm = true;
let swift = true;
try {
  root = git('rev-parse', '--show-toplevel').trim();
  const entries = git('status', '--porcelain', '-z', '--untracked-files=all').split('\0');
  const paths = [];
  for (let i = 0; i < entries.length; i++) {
    const e = entries[i];
    if (e.length < 4) continue;
    paths.push(e.slice(3));
    if (/[RC]/.test(e[0])) paths.push(entries[++i] || ''); // a rename's old path follows
  }
  // Claude Code's own files (these hooks, settings, worktrees) aren't the
  // project's code: in the main folder the untracked hooks made every stop,
  // even an answer, run the npm checks (2026-11-21).
  const project = paths.filter((p) => !p.startsWith('.claude/'));
  npm = project.some((p) => NPM_FILE.test(p));
  swift = project.some((p) => p.startsWith('ios/') || p.endsWith('.swift'));
} catch { /* not a git repo: run what exists */ }
if (!npm && !swift) process.exit(0);

// 2. Loop protection.
const counter = join(tmpdir(), `claude-stopgate-${input.session_id || 'x'}`);
let attempts = 0;
if (input.stop_hook_active && existsSync(counter)) attempts = +readFileSync(counter, 'utf8') || 0;
if (attempts >= MAX_ATTEMPTS) {
  writeFileSync(counter, '0');
  console.log(JSON.stringify({ systemMessage: `Stop-gate: checks still failing after ${MAX_ATTEMPTS} attempts. Review before committing.` }));
  process.exit(0);
}

// 3. Work out which checks exist.
const npmChecks = [];
if (npm) {
  let scripts = null;
  try { scripts = JSON.parse(readFileSync(join(root, 'package.json'), 'utf8')).scripts || {}; } catch { /* no npm project */ }
  if (scripts) {
    const pm = existsSync(join(root, 'pnpm-lock.yaml')) ? 'pnpm' : existsSync(join(root, 'yarn.lock')) ? 'yarn'
      : existsSync(join(root, 'bun.lockb')) || existsSync(join(root, 'bun.lock')) ? 'bun' : 'npm';
    const run = (s) => (pm === 'npm' ? `npm run -s ${s}` : `${pm} run ${s}`);
    const pick = (...names) => names.find((n) => scripts[n] && !/no test specified/.test(scripts[n]));
    const tc = pick('typecheck', 'type-check', 'check-types', 'tsc');
    if (tc) npmChecks.push(['typecheck', run(tc)]);
    else if (existsSync(join(root, 'tsconfig.json'))) npmChecks.push(['typecheck', 'npx --no-install tsc --noEmit']);
    const test = pick('test:run', 'test:ci', 'test');
    if (test) npmChecks.push(['test', run(test)]);
  }
}
const swiftCheck = swift && existsSync(join(root, SWIFT_PACKAGE, 'Package.swift'))
  ? ['swift test', 'swift test', join(root, SWIFT_PACKAGE)] : null;
if (!npmChecks.length && !swiftCheck) process.exit(0);

// 4. Run them: the npm checks one after another, `swift test` beside them,
//    all inside the time budget. A check's whole process group is stopped
//    when time runs out, so no compiler keeps running after the hook.
function runCheck(name, cmd, cwd = root) {
  return new Promise((done) => {
    const left = BUDGET_MS - (Date.now() - STARTED);
    if (left < 5_000) return done({ name, cmd, ok: false, timedOut: true, out: '' });
    const child = spawn('/bin/sh', ['-c', cmd], {
      cwd, detached: true, stdio: ['ignore', 'pipe', 'pipe'],
      env: { ...process.env, CI: '1', FORCE_COLOR: '0', NO_COLOR: '1' },
    });
    let out = '';
    // Decode as UTF-8 so a `✘` split across two chunks still matches below.
    child.stdout.setEncoding('utf8');
    child.stderr.setEncoding('utf8');
    const keep = (d) => { out += d; if (out.length > 4_000_000) out = out.slice(-2_000_000); };
    child.stdout.on('data', keep);
    child.stderr.on('data', keep);
    let timedOut = false;
    const timer = setTimeout(() => {
      timedOut = true;
      try { process.kill(-child.pid, 'SIGKILL'); } catch { /* already gone */ }
    }, left);
    child.on('close', (code) => { clearTimeout(timer); done({ name, cmd, ok: code === 0 && !timedOut, timedOut, out }); });
    child.on('error', (e) => { clearTimeout(timer); done({ name, cmd, ok: false, timedOut, out: `${out}\n${e.message}` }); });
  });
}

async function runNpm() {
  const results = [];
  for (const [name, cmd] of npmChecks) results.push(await runCheck(name, cmd));
  return results;
}

function report({ name, cmd, timedOut, out }) {
  const lines = out.trim().split('\n');
  let body = lines.slice(-TAIL_LINES);
  if (name === 'swift test') {
    // Swift Testing prints every passing test, so a failure can sit far above
    // the tail: send the failing and error lines first, then a short tail.
    // (`: error: ` is a compiler error; a bare `error:` can be test code.)
    const bad = lines.filter((l) => /^✘ |: error: |^error: |Fatal error/.test(l)).slice(0, 40);
    body = [...bad, ...(bad.length ? ['…'] : []), ...lines.slice(-(bad.length ? 10 : TAIL_LINES))];
  }
  const head = timedOut
    ? `### ${name} stopped: out of time (the gate has ${BUDGET_MS / 1000} s). The build is kept, so the next attempt is faster; if the output below shows no error, stop again to rerun.`
    : `### ${name} failed (\`${cmd}\`)`;
  return `${head}\n${body.join('\n')}`;
}

const [npmResults, swiftResult] = await Promise.all([
  runNpm(),
  swiftCheck ? runCheck(...swiftCheck) : Promise.resolve(null),
]);
const failures = [...npmResults, swiftResult].filter((r) => r && !r.ok).map(report);

if (!failures.length) { try { writeFileSync(counter, '0'); } catch {} process.exit(0); }

writeFileSync(counter, String(attempts + 1));
process.stderr.write(
  `Not done yet: project checks fail (attempt ${attempts + 1}/${MAX_ATTEMPTS}). ` +
  'Fix the cause; do not skip, delete or weaken tests to pass. ' +
  'If a failure is unrelated to your change, say so with file and line instead of fixing it.\n\n' +
  failures.join('\n\n') + '\n');
process.exit(2);
