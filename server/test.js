// Run with: node server/test.js
const assert = require('node:assert/strict')
const crypto = require('node:crypto')
process.env.PERCH_KEY_SHA256 = crypto.createHash('sha256').update('test-key-0123456789').digest('hex')
const handler = require('./api/index.js')

function call(method, url, { key, body } = {}) {
  return new Promise(resolve => {
    const res = { code: 0, headers: {}, setHeader(k, v) { this.headers[k] = v }, status(c) { this.code = c; return this }, json(v) { resolve({ code: this.code, body: v }) } }
    handler({ method, url, headers: key ? { authorization: `Bearer ${key}` } : {}, body }, res)
  })
}

;(async () => {
  assert.equal((await call('GET', '/api/health')).code, 200)
  assert.equal((await call('GET', '/api/flock')).code, 401, 'no key, no flock')
  assert.equal((await call('GET', '/api/flock', { key: 'wrong-key-0123456789' })).code, 401)
  const key = 'test-key-0123456789'
  assert.equal((await call('POST', '/api/report', { key, body: { id: 'x', state: 'working' } })).code, 400, 'an id has a shape')
  assert.equal((await call('POST', '/api/report', { key, body: { id: 'session_01AbCdEfGh', state: 'flying' } })).code, 400)
  const sent = await call('POST', '/api/report', { key, body: { id: 'session_01AbCdEfGh', state: 'working', line: 'Reading auth.ts\n' + 'x'.repeat(500), eggs: 2, total: 5, helpers: 1, where: 'cloud', extra: 'ignored', since: 123 } })
  assert.equal(sent.code, 200)
  const got = await call('GET', '/api/flock/', { key })
  assert.equal(got.code, 200)
  const a = got.body.agents[0]
  assert.equal(got.body.agents.length, 1)
  assert.deepEqual([a.id, a.state, a.eggs, a.total, a.helpers, a.where, a.since], ['session_01AbCdEfGh', 'working', 2, 5, 1, 'cloud', 123])
  assert.ok(a.line.length <= 100 && !a.line.includes('\n'))
  assert.equal(a.extra, undefined, 'only the known fields are kept')
  await call('POST', '/api/report', { key, body: { id: 'session_01AbCdEfGh', state: 'done' } })
  assert.equal((await call('GET', '/api/flock', { key })).body.agents[0].state, 'done')
  console.log('service: all checks passed')
})().catch(e => { console.error(e); process.exit(1) })
