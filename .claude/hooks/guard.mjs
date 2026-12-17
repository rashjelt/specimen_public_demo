#!/usr/bin/env node
// Claude Code guard hooks. One script, three modes:
//   pre-write  (PreToolUse  Write|Edit|MultiEdit) -> hard blocks (exit 2, reason goes to Claude)
//   pre-bash   (PreToolUse  Bash)                 -> hard blocks
//   post-write (PostToolUse Write|Edit|MultiEdit) -> warnings (exit 2 after the write, nothing is undone)
// Settings live in guard.config.json next to this file. No dependencies.

import { readFileSync, existsSync } from 'node:fs';
import { join, basename, extname, relative, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const mode = process.argv[2];
const projectDir = process.env.CLAUDE_PROJECT_DIR || process.cwd();
const here = dirname(fileURLToPath(import.meta.url));

let cfg = {};
try { cfg = JSON.parse(readFileSync(join(here, 'guard.config.json'), 'utf8')); } catch { /* defaults */ }
const on = (name) => cfg.enabled?.[name] !== false;

let input;
try { input = JSON.parse(readFileSync(0, 'utf8')); } catch { process.exit(0); }

const tool = input.tool_name;
const ti = input.tool_input || {};
const filePath = ti.file_path || '';
// In a git worktree session the project dir is the main folder, so paths
// are taken relative to the session's own folder when the file is in it.
const base = input.cwd && filePath.startsWith(input.cwd + '/') ? input.cwd : projectDir;
const rel = filePath ? relative(base, filePath).split('\\').join('/') : '';
const ext = extname(filePath).toLowerCase();
const name = basename(filePath);

const CODE = new Set(['.js', '.jsx', '.ts', '.tsx', '.mjs', '.cjs', '.py', '.go', '.rb', '.php',
  '.java', '.kt', '.cs', '.rs', '.vue', '.svelte', '.html', '.astro', '.swift']);
const isCode = CODE.has(ext);
// .mts scripts get only the size and TODO warnings: the SQL sniffer would
// block the generators' own SQL text (food-tables.mts, phone-rules.mts).
const SIZE_ONLY = new Set(['.mts', '.cts']);
const sizeChecked = isCode || SIZE_ONLY.has(ext);
const ignore = cfg.ignore ?? ['.claude/', 'node_modules/', 'dist/', 'build/', 'coverage/'];
const ignored = rel && (rel.startsWith('..') || ignore.some((p) => rel.startsWith(p)));

const problems = [];
const add = (rule, msg) => problems.push(`[${rule}] ${msg}`);

function finish(kind) {
  if (!problems.length) process.exit(0);
  const head = kind === 'block'
    ? `Blocked by project guard hook (${rel || 'bash'}). Fix and retry:`
    : `Guard warnings for ${rel} (the write went through; fix if they apply):`;
  process.stderr.write(`${head}\n- ${problems.join('\n- ')}\n`);
  process.exit(2);
}

function addedText() {
  if (tool === 'Write') return ti.content ?? '';
  if (tool === 'Edit') return ti.new_string ?? '';
  if (tool === 'MultiEdit') return (ti.edits || []).map((e) => e.new_string ?? '').join('\n');
  return '';
}
function diskText() {
  try { return existsSync(filePath) ? readFileSync(filePath, 'utf8') : ''; } catch { return ''; }
}
function removedText() {
  if (tool === 'Edit') return ti.old_string ?? '';
  if (tool === 'MultiEdit') return (ti.edits || []).map((e) => e.old_string ?? '').join('\n');
  if (tool === 'Write') return diskText();
  return '';
}
function resultText() {
  if (tool === 'Write') return ti.content ?? '';
  let t = diskText();
  const edits = tool === 'Edit' ? [ti] : (ti.edits || []);
  for (const e of edits) {
    if (e.old_string == null) continue;
    t = e.replace_all ? t.split(e.old_string).join(e.new_string ?? '') : t.replace(e.old_string, () => e.new_string ?? '');
  }
  return t;
}
const rx = (s, flags = '') => new RegExp(s, flags);

// ---------------------------------------------------------------- pre-write
function preWrite() {
  if (ignored) process.exit(0);
  const added = addedText();

  // Line endings
  if (on('lineEndings') && added.includes('\r\n')) add('crlf', 'Content contains CRLF line endings. Use LF (\\n) only.');

  // Hardcoded secrets
  if (on('hardcodedSecrets')) {
    const secretRx = [
      /-----BEGIN [A-Z ]*PRIVATE KEY-----/,
      /\bsk-(?:ant-|proj-)?[A-Za-z0-9_-]{20,}/,
      /\bAKIA[0-9A-Z]{16}\b/,
      /\bgh[pousr]_[A-Za-z0-9]{30,}/,
      /\beyJhbGciOi[A-Za-z0-9_-]{20,}\.[A-Za-z0-9_-]{20,}\.[A-Za-z0-9_-]{10,}/, // literal JWT
    ];
    if (!/^\.env/.test(name) && secretRx.some((r) => r.test(added)))
      add('secrets', 'Looks like a hardcoded secret/key. Read it from an environment variable instead.');
  }

  // Placeholder text (also prevents "// ... rest of code" wiping real code)
  if (on('placeholders') && isCode) {
    const ph = /(\/\/|#|\/\*|<!--|\{\/\*)\s*\.\.\.\s*(rest|existing|remaining|same|other)\b|\b(your code here|implement (this|me|later)|rest of (the )?(code|file|implementation)|lorem ipsum)\b/i;
    if (ph.test(added)) add('placeholder', 'Placeholder text found (e.g. "... rest of code", "implement later"). Write the real code.');
  }

  // Auth protection sentinel
  if (on('authSentinel')) {
    const weaken = [
      [/rejectUnauthorized\s*:\s*false/, 'TLS verification disabled'],
      [/NODE_TLS_REJECT_UNAUTHORIZED\s*=\s*['"]?0/, 'TLS verification disabled'],
      [/\bverify\s*=\s*False\b/, 'TLS verification disabled'],
      [/algorithms?\s*:\s*\[?\s*['"]none['"]/i, 'JWT "none" algorithm allowed'],
      [/disable\s+row\s+level\s+security/i, 'row level security disabled'],
      [/\bcors\(\s*\{[^}]*origin\s*:\s*(['"]\*['"]|true)[^}]*credentials\s*:\s*true/s, 'CORS wildcard with credentials'],
    ];
    for (const [r, why] of weaken) if (r.test(added)) add('auth', `This weakens security: ${why}.`);

    const removed = removedText();
    for (const p of cfg.authProtect || []) {
      if (p.file && !rx(p.file).test(rel)) continue;
      const r = rx(p.pattern, 'g');
      const before = (removed.match(r) || []).length;
      const after = (added.match(r) || []).length;
      if (before > after) add('auth', `Removes protected auth code matching /${p.pattern}/ — ${p.why || 'marked never-remove in guard.config.json'}. Ask the user first.`);
    }
  }

  if (!isCode) return finish('block');

  // SQL injection sniffer
  if (on('sqlInjection')) {
    const sql = /\b(select\b[\s\S]{0,200}?\bfrom|insert\s+into|update\s+[\w."`]+\s+set|delete\s+from)\b/i;
    const checks = [
      [/(?<![\w$.])`((?:\\.|[^`\\])*)`/g, (s) => s.includes('${')],          // untagged template literal
      [/\bf("""|'''|"|')([\s\S]*?)\1/g, (s) => /\{[^}]+\}/.test(s), 2],       // python f-string
      [/(["'])((?:\\.|(?!\1)[^\\\n])*)\1\s*\+\s*[\w(]/g, () => true, 2],     // "..." + var
      [/(["'])((?:\\.|(?!\1)[^\\\n])*)\1\s*%\s*[\w(]/g, () => true, 2],      // "..." % var
      [/(["'])((?:\\.|(?!\1)[^\\\n])*)\1\.format\(/g, () => true, 2],        // "...".format(
    ];
    let hit = false;
    for (const [r, cond, g = 1] of checks) for (const m of added.matchAll(r)) if (sql.test(m[g]) && cond(m[g])) hit = true;
    if (hit) add('sql', 'SQL built with string interpolation/concatenation. Use parameterized queries (placeholders + params array, or a tagged sql`` template).');
  }

  // localhost fetch from containers
  if (on('noLocalhostFetch') && cfg.containerized) {
    const r = /\b(fetch|axios(\.\w+)?|got|ky|requests\.\w+|httpx\.\w+|http\.get)\s*\(\s*[`'"]https?:\/\/(localhost|127\.0\.0\.1|0\.0\.0\.0)/;
    if (r.test(added)) add('localhost', 'HTTP call to localhost — inside containers use the service name (e.g. http://api:3000) or an env var.');
  }

  finish('block');
}

// Dockerfile / compose (runs in pre-write regardless of isCode)
function containerCheck() {
  if (!on('container') || ignored) return;
  const isDockerfile = /^Dockerfile/i.test(name) || ext === '.dockerfile';
  const isCompose = /^(docker-)?compose.*\.ya?ml$/i.test(name);
  if (!isDockerfile && !isCompose) return;
  const t = resultText();
  if (isDockerfile) {
    const stages = t.split(/^\s*FROM\s/im).slice(1); // only the final stage ships
    const last = stages[stages.length - 1] ?? t;
    const users = [...last.matchAll(/^\s*USER\s+(\S+)/gim)].map((m) => m[1]);
    const dropsInEntrypoint = /\b(gosu|su-exec|setpriv|runuser)\b/.test(t);
    if (!users.length && !dropsInEntrypoint) add('container', 'Final stage has no USER instruction, so it runs as root. Add a non-root USER.');
    else if (users.length && /^(root|0)(:|$)/.test(users[users.length - 1])) add('container', 'Last USER is root. Switch to a non-root user at the end.');
    for (const m of last.matchAll(/^\s*EXPOSE\s+(.+)$/gim))
      for (const p of m[1].split(/\s+/)) if (+p.split('/')[0] > 0 && +p.split('/')[0] < 1024) add('container', `EXPOSE ${p}: privileged port. Listen on >=1024 and map it on the host.`);
  }
  if (isCompose) {
    if (/^\s*privileged\s*:\s*true/im.test(t)) add('container', 'privileged: true in compose.');
    if (/^\s*user\s*:\s*['"]?(root|0)(:0)?['"]?\s*$/im.test(t)) add('container', 'Service runs as root (user: root/0).');
  }
}

// ---------------------------------------------------------------- pre-bash
// Quoted text and heredoc bodies are data, not shell syntax: an awk program
// with "NR>5", a commit message with "<name@host>" or a line starting with
// "more", a jq filter. Blank them before looking for commands and redirects.
// A quoted redirect target is kept, so `> "lib/x.ts"` is still seen.
function shellSkeleton(cmd) {
  return cmd
    .replace(/(<<-?\s*(['"]?)(\w+)\2)([^\n]*)\n(?:[\s\S]*?\n)?[ \t]*\3(?=\s|$)/g, '$1$4')
    .replace(/(>{1,2}\s*)?('[^']*'|"(?:[^"\\]|\\.)*")/g, (all, redirect) => (redirect ? all : "''"))
    .replace(/<[^<>\s]+@[^<>\s]+>/g, '');
}

// Inline interpreter code that writes files bypasses every write hook (found
// 2026-11-23: python heredocs edited Swift files past the guard). Only code
// typed into the command counts (a heredoc, -c, -e); a script file the repo
// keeps (a generator) may write. Reading is fine, and so is writing where
// the target is a literal temp path.
const INTERPRETER = /^(?:.*\/)?(python[\d.]*|node|perl|ruby)$/;
const TEMP = /^(\/tmp\/|\/private\/tmp\/|\$TMPDIR|\$\{TMPDIR\})/;

function isTempLiteral(arg) {
  const m = String(arg || '').trim().match(/^[rbfu]*(['"`])(.*)\1$/s);
  return Boolean(m && TEMP.test(m[2]));
}

function splitArgs(list) {
  const out = [];
  let depth = 0, cur = '', quote = '';
  for (const ch of list) {
    if (quote) { cur += ch; if (ch === quote) quote = ''; continue; }
    if (ch === '"' || ch === "'" || ch === '`') { quote = ch; cur += ch; continue; }
    if (ch === '(' || ch === '[' || ch === '{') depth += 1;
    if (ch === ')' || ch === ']' || ch === '}') depth -= 1;
    if (ch === ',' && depth === 0) { out.push(cur.trim()); cur = ''; continue; }
    cur += ch;
  }
  if (cur.trim()) out.push(cur.trim());
  return out;
}

/** The targets of file writes in a piece of code; '' when it can't be told. */
export function writeTargets(code) {
  const targets = [];
  const call = (rx, pick) => {
    for (const m of code.matchAll(rx)) targets.push(pick(splitArgs(m[1] ?? ''), m));
  };
  // python open(path, 'w' | 'a' | 'x' | 'r+' …)
  for (const m of code.matchAll(/\bopen\s*\(([^()]*(?:\([^()]*\)[^()]*)*)\)/g)) {
    const args = splitArgs(m[1]);
    const mode = args.find((a, i) => i === 1 || /^mode\s*=/.test(a)) ?? '';
    if (/^(?:mode\s*=\s*)?[rbfu]*(['"])[^'"]*[wax+][^'"]*\1$/.test(mode)) targets.push(args[0]);
    // perl open(F, '>', path) and open(F, ">path")
    if (/^(['"])\+?>>?\1$/.test(args[1] ?? '')) targets.push(args[2] ?? '');
    else if (/^(['"])\+?>>?\s*[^'"]+\1$/.test(args[1] ?? '')) targets.push(args[1].replace(/^(['"])\+?>>?\s*/, '$1'));
  }
  // python Path(...).write_text / write_bytes, or on any other object
  for (const m of code.matchAll(/(\bPath\s*\(([^()]*)\)\s*)?\.(write_text|write_bytes)\s*\(/g)) targets.push(m[2] ?? '');
  // python shutil / os: the destination (last argument) or the file removed
  call(/\b(?:shutil\.(?:copy\w*|move)|os\.(?:rename|replace))\s*\(([^()]*)\)/g, (a) => a[a.length - 1]);
  call(/\bos\.(?:remove|unlink)\s*\(([^()]*)\)/g, (a) => a[0]);
  // node fs: the path is the first argument (copy/rename: the second)
  call(/\b(?:writeFileSync|appendFileSync|writeFile|appendFile|createWriteStream|rmSync|unlinkSync)\s*\(([^()]*(?:\([^()]*\)[^()]*)*)\)/g, (a) => a[0]);
  call(/\b(?:copyFileSync|renameSync|cpSync)\s*\(([^()]*)\)/g, (a) => a[1]);
  // ruby File.write(path, …) / File.open(path, 'w')
  call(/\bFile\.write\s*\(([^()]*)\)/g, (a) => a[0]);
  for (const m of code.matchAll(/\bFile\.open\s*\(([^()]*)\)/g)) {
    const a = splitArgs(m[1]);
    if (/^(['"])[wa]/.test(a[1] ?? '')) targets.push(a[0]);
  }
  return targets;
}

function inlineCodeWrites(raw, skeleton) {
  if (!on('scriptWrites')) return;
  let inline = false;
  for (const command of skeleton.split(/&&|\|\||;|\n/)) {
    for (const seg of command.split('|').map((s) => s.trim()).filter(Boolean)) {
      const words = seg.replace(/^(\w+=\S*\s+)+/, '').replace(/^sudo\s+/, '').split(/\s+/);
      if (!INTERPRETER.test(words[0])) continue;
      const rest = words.slice(1);
      const script = rest.find((w) => !w.startsWith('-') && w !== "''" && !/^<</.test(w));
      if (/<</.test(seg) || rest.some((w) => /^(-c|-e|-E|-p|--eval|--print|-)$/.test(w)) || !script) inline = true;
    }
  }
  if (!inline) return;
  const outside = writeTargets(raw).filter((t) => !isTempLiteral(t));
  if (outside.length)
    add('bash', `Inline script code writes files (${outside.slice(0, 3).map((t) => t || 'a path it builds').join(', ')}), past the write hooks. Use the Edit or Write tool (a literal /tmp path is fine).`);
}

function preBash() {
  if (!on('bashGuard')) process.exit(0);
  const raw = String(ti.command || '');
  const cmd = shellSkeleton(raw);
  inlineCodeWrites(raw, cmd);
  // Only readers that have a tool to point to. The desktop app has Read but
  // no Grep or Glob tool, so grep, rg and find must stay usable in Bash.
  const readers = cfg.bashReaders ?? {
    cat: 'Read', head: 'Read', tail: 'Read', less: 'Read', more: 'Read',
  };
  for (const command of cmd.split(/&&|\|\||;|\n/)) {
    const segs = command.split('|').map((s) => s.trim()).filter(Boolean);
    segs.forEach((seg, i) => {
      const words = seg.replace(/^(\w+=\S*\s+)+/, '').replace(/^sudo\s+/, '').split(/\s+/);
      const w = words[0];
      // reading files directly (first in a pipeline). Piping output into grep/head is fine.
      if (i === 0 && readers[w] && !/<</.test(seg))
        add('bash', `"${w}" on files — use the ${readers[w]} tool instead (tracked, and cheaper on tokens).`);
      if (/^(sed|perl)$/.test(w) && /\s-i/.test(seg)) add('bash', `In-place edit with ${w} -i bypasses the edit hooks. Use the Edit tool.`);
      if (w === 'tee') add('bash', 'tee writes files outside the Write tool. Use the Write tool.');
    });
    // shell redirection into project files bypasses every write hook
    // "->" and "=>" are arrows, not redirects (Swift "-> some View", JS "=>")
    for (const m of command.matchAll(/(?:^|[^0-9&<>=-])>{1,2}\s*([^\s&|;]+)/g)) {
      const target = m[1].replace(/^['"]|['"]$/g, '');
      if (!/^(\/dev\/null|\/tmp\/|\/private\/tmp\/|\$TMPDIR|&\d)/.test(target)) add('bash', `Redirect into "${target}" bypasses the write hooks. Use the Write tool (or write to /tmp).`);
    }
  }
  finish('block');
}

// ---------------------------------------------------------------- post-write
function postWrite() {
  if (ignored) process.exit(0);
  const added = addedText();
  const full = diskText();

  // Tests, fixtures and generator scripts have no line limit (decisions.md
  // 2026-12-09): their suites share file-private fixtures, and a generator
  // that hashes itself changes its output when split.
  const sizeExempt = (cfg.sizeExempt ?? []).some((p) => new RegExp(p).test(rel));
  if (on('fileSize') && sizeChecked && !sizeExempt) {
    const max = cfg.maxLines ?? 400;
    const lines = full.split('\n').length;
    if (lines > max) add('size', `File is ${lines} lines (limit ${max}). Split it into smaller modules before adding more.`);
  }
  if (on('todoComments') && sizeChecked && /\b(TODO|FIXME|HACK|XXX)\b/.test(added))
    add('todo', 'TODO/FIXME/HACK added. Finish it now, or tell the user explicitly what is left undone.');
  finish('warn');
}

if (mode === 'pre-write') { containerCheck(); preWrite(); }
else if (mode === 'pre-bash') preBash();
else if (mode === 'post-write') postWrite();
else process.exit(0);
