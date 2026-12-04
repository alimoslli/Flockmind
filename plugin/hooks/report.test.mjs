// Run with: node --test plugin/hooks/report.test.mjs
import assert from 'node:assert/strict'
import { test } from 'node:test'
import { readFileSync } from 'node:fs'
import { PLUGIN_VERSION, clean, cloudId, next, projectName, resetsFrom, stepLine } from './report.mjs'

test('a step line says the kind of work, never a file name, a path, a command or a message', () => {
  assert.equal(stepLine('Read', { file_path: '/Users/me/secret-project/src/auth.ts' }), 'Reading the code')
  assert.equal(stepLine('Read', { file_path: '/x/instagram.png' }), 'Looking at a picture')
  assert.equal(stepLine('Agent', { description: 'Review the login flow', prompt: 'private words' }), 'Sent a helper: Review the login flow')
  assert.equal(stepLine('Bash', { command: 'curl -H "Authorization: Bearer sk-live-abcdef123456" https://x.test', description: 'Run the tests' }), 'Run the tests')
  assert.equal(stepLine('Bash', { command: 'rm -rf build' }), 'Running a command')
  assert.equal(stepLine('mcp__Gmail__send_message', { body: 'private words' }), 'Using Gmail')
  assert.equal(stepLine('SomethingNew', { text: 'private words' }), 'Working')
})

test('a description is cleaned of links, emails, keys and long numbers', () => {
  const line = clean('Email bob@example.com the link https://a.test/x?token=1 with key sk-live-abcdef123456 and card 4111111111111111')
  assert.ok(!/example\.com|a\.test|abcdef|4111/.test(line), line)
  assert.ok(line.length <= 80)
})

test('a cloud session reports under its own session id', () => {
  assert.equal(cloudId({ CLAUDE_CODE_REMOTE_SDK_URL: 'https://api.anthropic.com/v1/code/sessions/cse_01AbCdEfGhIjKl' }), 'session_01AbCdEfGhIjKl')
  assert.equal(cloudId({}), null)
})

test('sending starts a turn, steps are spaced out, tasks are eggs, helpers come and go, done ends it', () => {
  let t = 1_000_000
  let r = next({}, { hook_event_name: 'UserPromptSubmit' }, t)
  assert.deepEqual([r.send, r.notes.state, r.notes.line], [true, 'working', 'On it'])

  r = next(r.notes, { hook_event_name: 'PreToolUse', tool_name: 'Read', tool_input: { file_path: '/a/b.ts' } }, t + 1000)
  assert.equal(r.send, false, 'a step right after a report waits')
  r = next(r.notes, { hook_event_name: 'PreToolUse', tool_name: 'Edit', tool_input: { file_path: '/a/c.ts' } }, t + 16_000)
  assert.deepEqual([r.send, r.notes.line], [true, 'Writing code'])

  r = next(r.notes, { hook_event_name: 'PreToolUse', tool_name: 'Agent', tool_input: { description: 'x' } }, t + 17_000)
  assert.deepEqual([r.send, r.notes.helpers], [true, 1])
  r = next(r.notes, { hook_event_name: 'SubagentStop' }, t + 18_000)
  assert.deepEqual([r.send, r.notes.helpers, r.notes.eggs], [true, 0, 1], 'a helper that finishes is an egg')

  r = next(r.notes, { hook_event_name: 'PostToolUse', tool_name: 'TaskUpdate', tool_input: { taskId: '3', status: 'completed' } }, t + 19_000)
  assert.deepEqual([r.send, r.notes.eggs], [true, 2])
  r = next(r.notes, { hook_event_name: 'PostToolUse', tool_name: 'TaskUpdate', tool_input: { taskId: '3', status: 'completed' } }, t + 19_500)
  assert.deepEqual([r.send, r.notes.eggs], [false, 2], 'the same task is one egg')
  const todos = [{ content: 'Fix the sign', status: 'completed' }, { content: 'Ship it', status: 'pending' }]
  r = next(r.notes, { hook_event_name: 'PostToolUse', tool_name: 'TodoWrite', tool_input: { todos } }, t + 19_600)
  assert.deepEqual([r.send, r.notes.eggs, r.notes.total], [true, 3, 2])
  r = next(r.notes, { hook_event_name: 'PostToolUse', tool_name: 'TodoWrite', tool_input: { todos } }, t + 19_700)
  assert.deepEqual([r.send, r.notes.eggs], [false, 3], 'the same to-do is one egg')
  assert.ok(!r.notes.done.some(k => k.includes('Fix the sign')), 'the once-only key is a fingerprint, not the words')
  assert.equal(r.notes.finished[0].text, 'Fix the sign', 'the nest names what got done (like the task line does)')

  r = next(r.notes, { hook_event_name: 'Notification', message: 'Claude needs your permission to use Bash' }, t + 20_000)
  assert.deepEqual([r.send, r.notes.state], [true, 'needs'])
  r = next(r.notes, { hook_event_name: 'Notification', message: 'Claude is waiting for your input' }, t + 21_000)
  assert.equal(r.send, false)

  r = next(r.notes, { hook_event_name: 'Stop' }, t + 22_000)
  assert.deepEqual([r.send, r.notes.state, r.notes.eggs], [true, 'done', 3])
  r = next(r.notes, { hook_event_name: 'UserPromptSubmit' }, t + 23_000)
  assert.deepEqual([r.notes.state, r.notes.eggs], ['working', 3], 'eggs stay for the day across messages')
  r = next(r.notes, { hook_event_name: 'UserPromptSubmit' }, t + 2 * 86_400_000)
  assert.equal(r.notes.eggs, 0, 'a new day starts with no eggs')
})

test('it reports to your Perch by default, with the key from the Mac app, or the cloud adds it', async () => {
  const { perchUrl, perchKey, macFolder } = await import('./report.mjs')
  assert.equal(perchUrl({}), null, 'no relay unless you set one')
  assert.equal(macFolder('linux', () => true), null, 'only on a Mac')
  assert.equal(macFolder('darwin', () => false), null, 'only with Perch installed')
  assert.match(macFolder('darwin', () => true), /Perch\/agents$/)
  assert.equal(perchUrl({ PERCH_URL: 'https://example.test/' }), 'https://example.test')
  assert.equal(perchUrl({ PERCH_URL: 'http://plain.test' }), null, 'never without https')
  assert.equal(perchKey({ CLAUDE_CODE_REMOTE: 'true' }, () => { throw new Error('no file') }), 'added-on-the-way-out')
  assert.equal(perchKey({}, () => 'abc123\n'), 'abc123')
  assert.equal(perchKey({}, () => { throw new Error('no file') }), null, 'no key, nothing sent')
  assert.equal(perchKey({ PERCH_KEY: 'k' }, () => 'other'), 'k')
})

test('the chat name comes from the chat record: your name for it first, else Claude\'s', async () => {
  const { chatTitle } = await import('./report.mjs')
  const { writeFileSync, mkdtempSync } = await import('node:fs')
  const { join } = await import('node:path')
  const { tmpdir } = await import('node:os')
  const f = join(mkdtempSync(join(tmpdir(), 'perch-')), 'chat.jsonl')
  writeFileSync(f, [
    JSON.stringify({ type: 'user', message: { content: 'my private words with a title" in them' } }),
    JSON.stringify({ type: 'ai-title', aiTitle: 'Fix the login page' }),
  ].join('\n'))
  assert.equal(await chatTitle(f), 'Fix the login page')
  writeFileSync(f, [JSON.stringify({ type: 'ai-title', aiTitle: 'Fix the login page' }), JSON.stringify({ type: 'custom-title', customTitle: 'LF COO' })].join('\n'))
  assert.equal(await chatTitle(f), 'LF COO')
  assert.equal(await chatTitle('/no/such/file'), '')
})

test('the chat\'s own task and its helpers\' jobs say what it is doing', async () => {
  const { next } = await import('./report.mjs')
  let t = 5_000_000
  let r = next({}, { hook_event_name: 'UserPromptSubmit' }, t)
  r = next(r.notes, { hook_event_name: 'PreToolUse', tool_name: 'TaskCreate', tool_input: { subject: 'Fix the sign', activeForm: 'Fixing the sign' } }, t + 1)
  r = next(r.notes, { hook_event_name: 'PreToolUse', tool_name: 'TaskCreate', tool_input: { subject: 'Ship it', activeForm: 'Shipping it' } }, t + 2)
  r = next(r.notes, { hook_event_name: 'PreToolUse', tool_name: 'TaskUpdate', tool_input: { taskId: '2', status: 'in_progress' } }, t + 3)
  assert.deepEqual([r.send, r.notes.task], [true, 'Shipping it'])
  r = next(r.notes, { hook_event_name: 'PreToolUse', tool_name: 'TodoWrite', tool_input: { todos: [{ content: 'Write tests', activeForm: 'Writing tests', status: 'in_progress' }] } }, t + 4)
  assert.equal(r.notes.task, 'Writing tests')
  r = next(r.notes, { hook_event_name: 'PreToolUse', tool_name: 'Agent', tool_input: { description: 'Check the Mac build' } }, t + 5)
  assert.deepEqual(r.notes.jobs, ['Check the Mac build'])
  r = next(r.notes, { hook_event_name: 'SubagentStop' }, t + 6)
  assert.deepEqual(r.notes.jobs, [])
  r = next(r.notes, { hook_event_name: 'Stop' }, t + 7)
  assert.equal(r.notes.task, '')
})

test('helpers still out in the background keep the chat working after its turn ends', async () => {
  const { next } = await import('./report.mjs')
  let r = next({}, { hook_event_name: 'UserPromptSubmit' }, 9_000_000)
  for (const d of ['One', 'Two', 'Three']) r = next(r.notes, { hook_event_name: 'PreToolUse', tool_name: 'Agent', tool_input: { description: d, run_in_background: true } }, 9_000_010)
  r = next(r.notes, { hook_event_name: 'Stop' }, 9_000_020)
  assert.deepEqual([r.notes.state, r.notes.helpers, r.notes.line], ['working', 3, '3 helpers still working'])
  r = next(r.notes, { hook_event_name: 'SubagentStop' }, 9_000_030)
  r = next(r.notes, { hook_event_name: 'SubagentStop' }, 9_000_040)
  assert.deepEqual([r.notes.state, r.notes.helpers], ['working', 1])
  r = next(r.notes, { hook_event_name: 'SubagentStop' }, 9_000_050)
  assert.deepEqual([r.notes.state, r.notes.helpers, r.notes.eggs], ['done', 0, 3])
})

test('a question for you or a plan to approve brings the bird to you', async () => {
  const { next } = await import('./report.mjs')
  let r = next({}, { hook_event_name: 'UserPromptSubmit' }, 7_000_000)
  r = next(r.notes, { hook_event_name: 'PreToolUse', tool_name: 'AskUserQuestion', tool_input: { questions: [{ question: 'private words' }] } }, 7_000_001)
  assert.deepEqual([r.send, r.notes.state, r.notes.line], [true, 'needs', 'Has a question for you'])
  assert.ok(!JSON.stringify(r.notes).includes('private words'))
  r = next(r.notes, { hook_event_name: 'PreToolUse', tool_name: 'Read', tool_input: { file_path: '/a.ts' } }, 7_000_100)
  assert.equal(r.notes.state, 'working', 'answered: back to work')
  r = next(r.notes, { hook_event_name: 'PreToolUse', tool_name: 'ExitPlanMode', tool_input: {} }, 7_000_200)
  assert.deepEqual([r.notes.state, r.notes.line], ['needs', 'Wants your OK on a plan'])
})

test('a report on this Mac lands whole in Perch\'s folder', async () => {
  const { writeLocal } = await import('./report.mjs')
  const { mkdtempSync, readFileSync, readdirSync } = await import('node:fs')
  const { join } = await import('node:path')
  const { tmpdir } = await import('node:os')
  const dir = join(mkdtempSync(join(tmpdir(), 'perch-')), 'agents')
  writeLocal(dir, { id: 'abc-123/../x', state: 'working', line: 'Writing code' })
  const files = readdirSync(dir)
  assert.deepEqual(files, ['abc-123_.._x.json'], 'one file, no path tricks, no leftover temp file')
  assert.equal(JSON.parse(readFileSync(join(dir, files[0]), 'utf8')).line, 'Writing code')
})

test('it names the app a chat runs in', async () => {
  const { hostApp } = await import('./report.mjs')
  assert.equal(hostApp({ TERM_PROGRAM: 'iTerm.app' }), 'iTerm2')
  assert.equal(hostApp({ TERM_PROGRAM: 'vscode', CURSOR_TRACE_ID: 'x' }), 'Cursor')
  assert.equal(hostApp({}), '')
})

test('each helper counts once, by its own id, however often it reports stopping', () => {
  let n = {}, t = 1_000_000
  const step = e => { n = next(n, e, (t += 1000)).notes }
  step({ hook_event_name: 'UserPromptSubmit' })
  for (const d of ['Research hooks', 'Draw the nest', 'Fix the count']) step({ hook_event_name: 'PreToolUse', tool_name: 'Agent', tool_input: { description: d } })
  step({ hook_event_name: 'SubagentStart', agent_id: 'a1', agent_type: 'general-purpose' })
  step({ hook_event_name: 'SubagentStart', agent_id: 'a2', agent_type: 'general-purpose' })
  step({ hook_event_name: 'SubagentStart', agent_id: 'a3', agent_type: 'general-purpose' })
  assert.equal(n.helpers, 3)
  assert.deepEqual(n.jobs, ['Research hooks', 'Draw the nest', 'Fix the count'])
  for (let i = 0; i < 4; i++) step({ hook_event_name: 'SubagentStop', agent_id: 'a1' })
  assert.equal(n.helpers, 2, 'four stops of one helper are one helper back')
  assert.equal(n.eggs, 1, 'and one egg')
  assert.deepEqual(n.finished.map(f => f.text), ['helper:Research hooks'])
})

test('a helper never heard from again is let go after three hours', () => {
  let n = {}
  n = next(n, { hook_event_name: 'PreToolUse', tool_name: 'Agent', tool_input: { description: 'Lost one' } }, 0).notes
  n = next(n, { hook_event_name: 'SubagentStart', agent_id: 'gone' }, 1000).notes
  assert.equal(n.helpers, 1)
  n = next(n, { hook_event_name: 'Stop' }, 3 * 3600_000 + 2000).notes
  assert.equal(n.helpers, 0)
  assert.equal(n.state, 'done')
})

test('a finished to-do is named for the nest', () => {
  let n = {}
  n = next(n, { hook_event_name: 'PostToolUse', tool_name: 'TodoWrite', tool_input: { todos: [{ content: 'Fix the helper count', status: 'completed' }] } }, 1).notes
  assert.equal(n.finished[0].text, 'Fix the helper count')
  n = next(n, { hook_event_name: 'PreToolUse', tool_name: 'TaskCreate', tool_input: { subject: 'Draw the nest' } }, 2).notes
  n = next(n, { hook_event_name: 'PostToolUse', tool_name: 'TaskUpdate', tool_input: { taskId: '1', status: 'completed' } }, 3).notes
  assert.equal(n.finished[0].text, 'Draw the nest')
  assert.equal(n.eggs, 2)
})

test('ready to judge: the chat\'s own "In short" line, and nothing else it wrote', async () => {
  const { inShort } = await import('./report.mjs')
  assert.equal(inShort('Lots of detail\n\nchanged auth.ts\n\n**In short:** Fixed the sign-in bug; nothing needed from you.'), 'Fixed the sign-in bug; nothing needed from you.')
  assert.equal(inShort('In short - I need your OK to deploy.'), 'I need your OK to deploy.')
  assert.equal(inShort('No summary line here.'), '')
  assert.equal(inShort('In short: see https://example.com/x'), 'see a link')
  let n = next({}, { hook_event_name: 'UserPromptSubmit' }, 1).notes
  n = next(n, { hook_event_name: 'Stop', last_assistant_message: 'Done.\nIn short: The nest now names each egg.' }, 2).notes
  assert.equal(n.summary, 'The nest now names each egg.')
  n = next(n, { hook_event_name: 'UserPromptSubmit' }, 3).notes
  assert.equal(n.summary, '', 'a new message starts a new turn')
})

test('a usage limit lays the bird out, with when it lifts', () => {
  const { notes, send } = next({ state: 'working', line: 'Writing code' }, { hook_event_name: 'StopFailure', error: 'rate_limit', last_assistant_message: "You've hit your session limit · resets 5pm (Europe/London)" }, 1000)
  assert.equal(send, true)
  assert.equal(notes.state, 'limit')
  assert.equal(notes.resets, '5pm (Europe/London)')
  assert.equal(resetsFrom('Claude AI usage limit reached|1767225600'), '2026-01-01T00:00:00.000Z')
})

test('other API errors end the turn instead of leaving it working forever', () => {
  const { notes } = next({ state: 'working', line: 'Writing code' }, { hook_event_name: 'StopFailure', error: 'server_error' }, 1000)
  assert.equal(notes.state, 'done')
})

test('picking back up after the limit is working again', () => {
  const { notes } = next({ state: 'limit', resets: '5pm' }, { hook_event_name: 'Notification', notification_type: 'quota_auto_resume_fired', message: 'Continuing' }, 1000)
  assert.equal(notes.state, 'working')
  assert.equal(notes.resets, '')
})

test('a chat with several repositories is named by its repositories, never by the folder that holds them', () => {
  const git = new Set(['/home/user/LIfeFlow/.git', '/home/user/everything-claude-code/.git', '/code/app/.git'])
  const exists = p => git.has(p)
  const list = () => ['LIfeFlow', 'everything-claude-code', '.claude', 'notes']
  assert.equal(projectName('/home/user', exists, list), 'LIfeFlow + everything-claude-code')
  assert.equal(projectName('/code/app', exists, list), 'app')
  assert.equal(projectName('/Users/me/notes', exists, () => ['a.md']), 'notes')
  assert.equal(projectName('/home/user', exists, () => ['LIfeFlow']), 'user')
  assert.equal(projectName(undefined), '')
})

test('a report carries the plug-in version from plugin.json, so Flockmind can tell when it is behind', () => {
  const manifest = JSON.parse(readFileSync(new URL('../.claude-plugin/plugin.json', import.meta.url), 'utf8'))
  assert.equal(PLUGIN_VERSION, manifest.version)
  assert.match(PLUGIN_VERSION, /^\d+\.\d+\.\d+$/)
})
