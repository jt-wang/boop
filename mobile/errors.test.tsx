// One failed answer from the computer at launch: the bot answers a 5xx with `{error}` (src/server.ts), and a request can
// fail outright while the assistant restarts. Each case here once left the app disconnected until it was closed and
// opened again, showed the naming screen for a named assistant, or threw while drawing. The computer answers once badly,
// then well; the app gets there by itself.
import { expect, open, test } from 'nsh/test'

const ORIGIN = 'http://127.0.0.1:3850'
const TOKEN = 'tok_abcdefghijklmnopqrstuvwxyz0123456789'
const meBody = { device: { id: 'd1', name: 'iPhone' }, assistant: { name: 'Nori' }, mainSessionId: 'main', connected: true, pushPublicKey: null }
const threads = [{ sessionId: 'main', title: '', updatedAt: 1700000000000, running: false, blank: false }]
const paired = { origin: ORIGIN, token: TOKEN, lang: 'en' }
const network = (routes: Record<string, unknown> = {}) => ({
  [`GET ${ORIGIN}/me`]: { body: meBody },
  [`GET ${ORIGIN}/threads`]: { body: threads },
  [`POST ${ORIGIN}/ws-ticket`]: { body: { ticket: 't' } },
  [`PUT ${ORIGIN}/me/context`]: { body: { ok: true } },
  ...routes,
  [`* ${ORIGIN}/*`]: { body: [] },
})
/** The first answer is `bad`, every later one `good`. */
const once = (bad: unknown, good: unknown) => { let n = 0; return () => (++n === 1 ? bad : good) }
const asked = (app: Awaited<ReturnType<typeof open>>, path: string) => app.requests().filter((r) => new URL(r.url).pathname === path).length
const NAMING = 'text:What will you call your assistant?'

test('a 500 on GET /goals at launch: the app still asks for /me and opens the events socket, and Discover draws the rest', async () => {
  const reminder = { id: 's1', name: 'Stretch', instruction: 'Stand up', when: { kind: 'daily', time: '09:00' }, nextRunAt: '2026-10-28T00:00:00Z', active: true }
  const app = await open('./App.tsx', {
    clock: {}, storage: { ...paired, me: JSON.stringify(meBody) },
    network: network({ [`GET ${ORIGIN}/goals`]: once({ status: 500, body: { error: 'internal' } }, { body: [] }), [`GET ${ORIGIN}/schedules`]: { body: [reminder] } }),
  })
  await app.wait(3000)
  expect(asked(app, '/me')).toBeGreaterThan(0)
  expect(asked(app, '/ws-ticket')).toBeGreaterThan(0)
  await app.host.send('tab', 1)
  await app.waitFor('text:Stretch')
})

test('a 500 on GET /ideas: the chat still takes typing', async () => {
  const app = await open('./App.tsx', { clock: {}, storage: paired, network: network({ [`GET ${ORIGIN}/ideas`]: once({ status: 500, body: { error: 'internal' } }, { body: [] }) }) })
  await app.waitFor('id:composer')
  await app.type('id:composer', 'hi')
  expect(app.value('id:composer')).toBe('hi')
})

test('just paired, a 503 on GET /me: no naming screen for a named assistant; the chat once /me answers', async () => {
  const app = await open('./App.tsx', { clock: {}, storage: paired, network: network({ [`GET ${ORIGIN}/me`]: once({ status: 503, body: { error: 'not connected to the assistant' } }, { body: meBody }) }) })
  for (let t = 0; t < 1000; t += 100) { expect(app.shows(NAMING)).toBe(false); await app.wait(100) }
  await app.wait(2000)
  await app.waitFor('id:composer')
  expect(app.shows(NAMING)).toBe(false)
  expect(app.requests().some((r) => r.method === 'PUT' && r.url.endsWith('/settings'))).toBe(false)
})

test('a 500 on GET /threads at launch: the events socket still opens', async () => {
  const app = await open('./App.tsx', { clock: {}, storage: paired, network: network({ [`GET ${ORIGIN}/threads`]: once({ status: 500, body: { error: 'internal' } }, { body: threads }) }) })
  await app.wait(3000)
  expect(asked(app, '/ws-ticket')).toBeGreaterThan(0)
})

test('a kept copy of /me with no assistant in it: /me is still asked for, and the chat opens', async () => {
  const app = await open('./App.tsx', { clock: {}, storage: { ...paired, me: JSON.stringify({ ...meBody, assistant: null }) }, network: network() })
  await app.wait(3000)
  expect(asked(app, '/me')).toBeGreaterThan(0)
  await app.waitFor('id:composer')
})

test('first connect, a 503 on POST /sessions/main: asked again, and the thread opens', async () => {
  const app = await open('./App.tsx', {
    clock: {}, storage: paired,
    network: network({
      [`GET ${ORIGIN}/me`]: { body: { ...meBody, mainSessionId: null } },
      [`POST ${ORIGIN}/sessions/main`]: once({ status: 503, body: { error: 'not connected to the assistant' } }, { body: { sessionId: 'main' } }),
    }),
  })
  await app.wait(5000)
  expect(asked(app, '/sessions/main')).toBe(2)
  expect(asked(app, '/ws-ticket')).toBeGreaterThan(0)
})
