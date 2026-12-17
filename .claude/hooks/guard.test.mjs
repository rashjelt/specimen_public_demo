#!/usr/bin/env node
// Table test for guard.mjs: its Bash rules and its write checks by file type.
// Run: node guard.test.mjs. Each case is fed to the guard as the hook would
// feed it; the guard exits 2 to block (or warn) and 0 to allow.

import { spawnSync } from 'node:child_process';
import { mkdtempSync, mkdirSync, writeFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const guard = join(dirname(fileURLToPath(import.meta.url)), 'guard.mjs');
const trailer = 'Co-Authored-By: Claude <noreply@anthropic.com>';

const allowed = [
  'grep -rn "foo" lib/',
  'rg foo app | head -5',
  "find . -name '*.swift' -newer x",
  `git commit -m "Fix it\n\n${trailer}"`,
  "awk 'NR<42 || NR>75' HANDOFF.md",
  "git log --format='%h | cat %s; tail'",
  'node -e "console.log(1 > 0)"',
  'echo hi > /tmp/x.txt',
  'echo hi > "/tmp/x.txt"',
  'npm test 2>&1 | tail -5',
  'npm run lint > /dev/null',
  `git commit -F - <<'EOF'\nmore tests\n\n${trailer}\nEOF`,
  "git diff main...HEAD -- '*.swift' | head -50",
  'git status --short && git log --oneline -3',
  "jq '.a > 1' /tmp/x.json | head",
  // Interpreter code that only reads, writes a literal temp path, or a script file the repo keeps.
  "python3 - <<'EOF'\nimport json\nprint(len(json.load(open('ios/Fixtures/oura-map.json'))))\nEOF",
  "python3 -c \"print(open('docs/map.md').read()[:10])\"",
  "python3 - <<'EOF'\nopen('/tmp/out.txt', 'w').write('x')\nEOF",
  "node -e \"require('fs').writeFileSync('/tmp/x.json', '{}')\"",
  'node scripts/phone-rules.mts',
  'npx tsx scripts/food-tables.mts',
  'python3 -m json.tool /tmp/x.json',
];

const blocked = [
  'cat CLAUDE.md',
  'echo ok; head -40 docs/changelog.md',
  'tail -5 HANDOFF.md',
  'echo x > CLAUDE.md',
  'echo x >> "lib/foo.ts"',
  "cat > lib/foo.ts <<'EOF'\nx\nEOF",
  "sed -i '' 's/a/b/' lib/foo.ts",
  'echo x | tee lib/foo.ts',
  "echo 'quoted' > lib/foo.ts",
  `git log -1 && echo "${trailer}" > notes.txt`,
  // Interpreter code writing project files (the 2026-11-23 python edits).
  "python3 - <<'EOF'\np='Sources/HealthData/OuraRemote.swift'\ns=open(p).read()\nopen(p,'w').write(s)\nEOF",
  "cd ios && python3 - <<'EOF'\nwith open('x.swift', mode='w') as f: f.write('')\nEOF",
  "python3 -c \"from pathlib import Path; Path('lib/a.ts').write_text('x')\"",
  "python3 - x.md <<'EOF'\nimport sys;p=sys.argv[1];s=open(p).read()\nopen(p,'a').write(s)\nEOF",
  "python3 -c \"import shutil; shutil.copy('/tmp/a', 'lib/a.ts')\"",
  "node -e \"require('fs').writeFileSync('lib/a.ts', 'x')\"",
  "perl -e 'open(my $f, \">\", \"lib/a.ts\"); print $f 1'",
  "ruby -e 'File.write(\"lib/a.ts\", \"x\")'",
  "/usr/bin/python3 - <<'EOF'\nimport os\nos.remove('docs/map.md')\nEOF",
];

let failures = 0;
const run = (command, wantBlocked) => {
  const res = spawnSync('node', [guard, 'pre-bash'], {
    input: JSON.stringify({ tool_name: 'Bash', tool_input: { command } }),
    encoding: 'utf8',
  });
  const isBlocked = res.status === 2;
  const ok = isBlocked === wantBlocked && (res.status === 0 || res.status === 2);
  if (!ok) failures += 1;
  const label = `${ok ? 'ok  ' : 'FAIL'} ${wantBlocked ? 'blocked' : 'allowed'}`;
  console.log(`${label}  ${JSON.stringify(command).slice(0, 90)}`);
  if (!ok) console.log(`      exit ${res.status}: ${res.stderr.trim().split('\n').slice(1).join(' / ')}`);
};

allowed.forEach((c) => run(c, false));
blocked.forEach((c) => run(c, true));

// The write checks, by file type: .swift gets every check, .mts only the size
// and TODO warnings, the three generated-or-golden Swift files none; tests,
// fixtures and scripts keep the TODO warning but have no line limit. A temp
// folder stands in for the repo (post-write reads the file from disk).
const repo = mkdtempSync(join(tmpdir(), 'guard-test-'));
const sqlConcat = 'let q = "select id from foods where id = " + id\n';
const long = 'let x = 1\n'.repeat(401);
const writeCases = [
  // [mode, path in repo, content, wantFlagged]
  ['pre-write', 'ios/A.swift', sqlConcat, true],
  ['pre-write', 'ios/A.swift', '// ... rest of code\n', true],
  ['pre-write', 'scripts/a.mts', sqlConcat, false],
  ['pre-write', 'ios/Packages/HealthModules/Sources/HealthData/Mirror/MirrorSchema.swift', sqlConcat, false],
  ['post-write', 'ios/Long.swift', long, true],
  ['post-write', 'ios/Short.swift', 'let x = 1\n', false],
  ['post-write', 'ios/Todo.swift', '// TODO: later\n', true],
  ['post-write', 'lib/long.mts', long, true],
  ['post-write', 'scripts/todo.mts', '// TODO: later\n', true],
  // No line limit on tests, fixtures and generator scripts (guard.config.json sizeExempt).
  ['post-write', 'scripts/long.mts', long, false],
  ['post-write', 'ios/Packages/HealthModules/Tests/HealthCoreTests/LongTests.swift', long, false],
  ['post-write', 'lib/oura/long.test.ts', long, false],
  ['post-write', 'ios/Packages/HealthModules/Tests/HealthCoreTests/TodoTests.swift', '// TODO: later\n', true],
  ['post-write', 'ios/Packages/HealthModules/Sources/HealthData/Mirror/MirrorRules.swift', long, false],
  ['post-write', 'ios/Packages/HealthModules/Tests/HealthDataTests/PhoneWritesGolden.swift', long, false],
];
for (const [mode, path, content, want] of writeCases) {
  const file_path = join(repo, path);
  mkdirSync(dirname(file_path), { recursive: true });
  writeFileSync(file_path, content);
  const res = spawnSync('node', [guard, mode], {
    input: JSON.stringify({ tool_name: 'Write', cwd: repo, tool_input: { file_path, content } }),
    encoding: 'utf8',
  });
  const flagged = res.status === 2;
  const ok = flagged === want && (res.status === 0 || res.status === 2);
  if (!ok) failures += 1;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${want ? 'flagged' : 'passed '}  ${mode} ${path}`);
  if (!ok) console.log(`      exit ${res.status}: ${res.stderr.trim()}`);
}
rmSync(repo, { recursive: true, force: true });

const total = allowed.length + blocked.length + writeCases.length;
console.log(failures ? `${failures} case(s) failed` : `all ${total} cases pass`);
process.exit(failures ? 1 : 0);
