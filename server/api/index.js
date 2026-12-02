// The Flockmind relay: agents tell it what they are doing; your Flockmind app asks it what they said.
//
// The relay runs as several copies at once (Vercel starts more as requests overlap), and each copy has its own
// memory. So the flock is kept in one small shared file (flock.json, a private Vercel Blob): every report updates that
// file, and every read comes from it, whichever copy answers. A report can never land somewhere your Mac doesn't read.
// Without a store (BLOB_READ_WRITE_TOKEN unset, for example in tests) it keeps the flock in memory, as before.
//
// A report is an id, the chat's name, a state, the task it's on, its helpers' jobs, one short step line, the names of
// the last few tasks it finished, and a few counts. It never holds what you wrote, a command, a path or a file's contents.
// Every call needs your Perch key. The relay itself only knows the key's fingerprint (PERCH_KEY_SHA256).
const crypto = require('node:crypto')

const startedAt = Date.now()
// Which copy of the relay this is, and when a Flockmind app last read from this copy.
const instance = crypto.randomBytes(4).toString('hex')
let lastRead = 0
const STATES = new Set(['working', 'needs', 'done', 'limit'])
const MAX_AGENTS = 200
const KEEP_MS = 7 * 24 * 3600 * 1000
const FILE = 'flock.json'
let windowStart = 0
let windowCount = 0

// ---- Where the flock lives ----
const empty = () => ({ agents: {}, roster: { chats: [], at: 0 } })

function memoryStore() {
  let state = empty()
  return {
    shared: false,
    async read() { return JSON.parse(JSON.stringify(state)) },
    async change(fn) { fn(state); return state },
  }
}

function blobStore(blob) {
  // The file's contents (always from storage itself, never a cached copy).
  async function contents() {
    const got = await blob.get(FILE, { access: 'private', useCache: false })
    if (!got || got.statusCode !== 200 || !got.stream) return empty()
    const text = await new Response(got.stream).text()
    let state
    try { state = JSON.parse(text) } catch { state = empty() }
    return state && typeof state.agents === 'object' && state.roster ? state : empty()
  }
  // Its version, in the form a conditional save checks against ("" while there is no file yet).
  async function version() {
    try { return (await blob.head(FILE)).etag || '' } catch (e) {
      if ((blob.BlobNotFoundError && e instanceof blob.BlobNotFoundError) || /not.?found/i.test(String(e && e.message))) return ''
      throw e
    }
  }
  return {
    shared: true,
    read: contents,
    // Note the version, read, change, and save only if nobody saved in between; otherwise start again (a few times).
    async change(fn) {
      for (let attempt = 0; attempt < 6; attempt++) {
        const etag = await version()
        const state = await contents()
        fn(state)
        try {
          await blob.put(FILE, JSON.stringify(state), {
            access: 'private', contentType: 'application/json', addRandomSuffix: false, allowOverwrite: true, cacheControlMaxAge: 60,
            ...(etag ? { ifMatch: etag } : {}),
          })
          return state
        } catch (e) {
          const clash = (blob.BlobPreconditionFailedError && e instanceof blob.BlobPreconditionFailedError) || /precondition/i.test(String(e && e.message))
          if (!clash) throw e
          await new Promise(r => setTimeout(r, 40 + Math.random() * 120))
        }
      }
      throw new Error('The flock was too busy to save just now.')
    },
  }
}

let store = null
function pickStore() {
  if (store) return store
  if (process.env.BLOB_READ_WRITE_TOKEN) {
    try { store = blobStore(require('@vercel/blob')) } catch { store = memoryStore() }
  } else store = memoryStore()
  return store
}
// Tests hand in their own store.
module.exports.useStore = s => { store = s }
module.exports.memoryStore = memoryStore
module.exports.blobStore = blobStore

function hasKey(req) {
  const want = process.env.PERCH_KEY_SHA256 || ''
  const m = /^Bearer\s+(\S{16,200})$/.exec(req.headers.authorization || '')
  if (!m || !/^[0-9a-f]{64}$/.test(want)) return false
  const got = crypto.createHash('sha256').update(m[1]).digest('hex')
  return crypto.timingSafeEqual(Buffer.from(got), Buffer.from(want))
}

const short = (v, n) => (typeof v === 'string' ? v.replace(/[\u0000-\u001f\u007f]/g, ' ').trim().slice(0, n) : '')
const count = (v, max) => (Number.isFinite(v) ? Math.max(0, Math.min(max, Math.floor(v))) : 0)

function tidy(state) {
  const now = Date.now()
  for (const [id, a] of Object.entries(state.agents)) if (now - a.at > KEEP_MS) delete state.agents[id]
  const all = Object.values(state.agents)
  if (all.length > MAX_AGENTS) for (const a of all.sort((x, y) => x.at - y.at).slice(0, all.length - MAX_AGENTS)) delete state.agents[a.id]
}

async function handler(req, res) {
  const path = (req.url || '').split('?')[0].replace(/\/+$/, '')
  res.setHeader('cache-control', 'no-store')
  const s = pickStore()
  if (path === '/api/health') return res.status(200).json({ ok: true, instance, shared: s.shared, awakeSince: startedAt, lastRead })
  if (!hasKey(req)) return res.status(401).json({ error: 'Your Perch key is missing or wrong.' })

  try {
    if (path === '/api/report' && req.method === 'POST') {
      const now = Date.now()
      if (now - windowStart > 60_000) { windowStart = now; windowCount = 0 }
      if (++windowCount > 1200) return res.status(429).json({ error: 'Too many reports. Try again in a minute.' })
      const b = req.body && typeof req.body === 'object' ? req.body : null
      if (!b || typeof b.id !== 'string' || !/^[A-Za-z0-9_-]{8,80}$/.test(b.id) || !STATES.has(b.state)) {
        return res.status(400).json({ error: 'A report needs an id and a state (working, needs, done or limit).' })
      }
      await s.change(state => {
        const before = state.agents[b.id]
        state.agents[b.id] = {
          id: b.id,
          app: short(b.app, 40) || 'Claude Code',
          where: b.where === 'cloud' ? 'cloud' : 'computer',
          project: short(b.project, 60),
          title: short(b.title, 60) || (before && before.title) || '',
          state: b.state,
          line: short(b.line, 100),
          task: short(b.task, 80),
          jobs: Array.isArray(b.jobs) ? b.jobs.slice(0, 3).map(j => short(j, 60)).filter(Boolean) : [],
          eggs: count(b.eggs, 999),
          total: count(b.total, 999),
          helpers: count(b.helpers, 99),
          // Ready to judge: the chat's own one-line outcome for you ("In short: ...").
          summary: short(b.summary, 160),
          resets: b.state === 'limit' ? short(b.resets, 32) : '',
          // The names of the last few finished tasks, for the nest (from the chat's own to-do list or a helper's job).
          finished: Array.isArray(b.finished) ? b.finished.slice(0, 5).map(f => short(f, 90)).filter(Boolean) : [],
          since: b.state === 'working' ? (Number.isFinite(b.since) ? b.since : before && before.state === 'working' ? before.since : now) : now,
          at: now,
        }
        tidy(state)
      })
      return res.status(200).json({ ok: true })
    }

    if (path === '/api/roster' && req.method === 'POST') {
      const b = req.body && typeof req.body === 'object' ? req.body : null
      if (!b || !Array.isArray(b.chats)) return res.status(400).json({ error: 'A roster needs a list of chats.' })
      const STATUSES = new Set(['working', 'waiting', 'idle', 'done'])
      const roster = {
        at: Date.now(),
        chats: b.chats.slice(0, 200).filter(c => c && typeof c.id === 'string' && /^[A-Za-z0-9_-]{8,80}$/.test(c.id)).map(c => ({
          id: c.id,
          title: short(c.title, 80),
          status: STATUSES.has(c.status) ? c.status : 'idle',
          updatedAt: Number.isFinite(c.updatedAt) ? c.updatedAt : 0,
          waitingFor: short(c.waitingFor, 120),
          scheduled: c.scheduled === true,
        })),
      }
      await s.change(state => { state.roster = roster })
      return res.status(200).json({ ok: true, chats: roster.chats.length })
    }

    if (path === '/api/flock' && req.method === 'GET') {
      lastRead = Date.now()
      const state = await s.read()
      tidy(state)
      return res.status(200).json({ agents: Object.values(state.agents), roster: state.roster, now: Date.now(), awakeSince: startedAt, instance, shared: s.shared })
    }
  } catch (e) {
    // Never the report itself, never a key: only why the shared file couldn't be reached (for the relay's own log).
    console.error('flock store:', e && e.name, String(e && e.message).slice(0, 200))
    return res.status(503).json({ error: 'The relay could not reach its memory just now. Try again in a moment.' })
  }

  return res.status(404).json({ error: 'Not found.' })
}

module.exports = Object.assign(handler, module.exports)
