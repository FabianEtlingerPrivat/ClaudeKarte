import { describe, expect, mock, test } from 'claude-code/testing'
import type { On } from 'claude-code'
import { messageFrom, pollURL, TICK_MS } from '../hooks/register.ts'

const OPTIONS = { options: { token: 'tok-123', port: 53210 } }

type Fetched = { url: string }
type Submitted = { text: string; origin?: unknown }

/** Stellt den Motor unter dem Mod nach: Sitzung, Netz (nur die App) und Eingabe. */
function engine(on: On, answer: (n: number) => { status: number; text: string } | Error) {
  const fetched: Fetched[] = []
  const submitted: Submitted[] = []
  let sessionID = 'sess-1'
  on('session.start', (_$, e) => ({ cwd: e.cwd }))
  on('session.end', (_$, e) => ({ sessionId: e.sessionId }))
  on('session.id', () => ({ value: sessionID }))
  on('http.fetch', (_$, e) => {
    fetched.push({ url: e.url })
    const a = answer(fetched.length)
    if (a instanceof Error) throw a
    return { value: { status: a.status, ok: a.status >= 200 && a.status < 300, headers: {}, text: a.text } }
  })
  on('prompt.submit', (_$, e) => {
    submitted.push({ text: e.text, origin: e.origin })
    return { text: e.text }
  })
  return { fetched, submitted, setSession: (id: string) => { sessionID = id } }
}

type Starts = { session: { start: (input: { cwd: string; surface: 'terminal'; isInteractive: boolean }) => Promise<unknown> } }

async function start($: Starts) {
  await $.session.start({ cwd: '/', surface: 'terminal', isInteractive: true })
}

describe('karte-send', () => {
  test('reicht eine Nachricht der App als eigene Eingabe ein', OPTIONS, async ($, on) => {
    const clock = mock.clock(on)
    const w = engine(on, (n) => (n === 1 ? { status: 200, text: '{"text":"  Bitte weitermachen  "}' } : { status: 204, text: '' }))
    await start($)
    expect(w.fetched.length).toBe(0)
    await clock.advance(TICK_MS)
    expect(w.fetched[0]?.url).toBe('http://127.0.0.1:53210/mod/next?t=tok-123&session=sess-1&wait=25')
    expect(w.submitted.length).toBe(1)
    expect(w.submitted[0]?.text).toBe('Bitte weitermachen')
    expect(w.submitted[0]?.origin).toEqual(expect.objectContaining({ kind: 'plugin', asUser: true }))
    // Leere Antwort (204): nichts weiter einreichen.
    await clock.advance(TICK_MS)
    expect(w.fetched.length).toBe(2)
    expect(w.submitted.length).toBe(1)
  })

  test('ohne Token fragt der Mod nie nach', async ($, on) => {
    const clock = mock.clock(on)
    const w = engine(on, () => ({ status: 200, text: '{"text":"x"}' }))
    await start($)
    await clock.advance(TICK_MS * 5)
    expect(w.fetched.length).toBe(0)
    expect(w.submitted.length).toBe(0)
  })

  test('App nicht erreichbar: still bleiben und später neu versuchen', OPTIONS, async ($, on) => {
    const clock = mock.clock(on)
    const w = engine(on, (n) => (n < 3 ? new Error('ECONNREFUSED') : { status: 200, text: '{"text":"wieder da"}' }))
    await start($)
    await clock.advance(TICK_MS)
    await clock.advance(TICK_MS)
    expect(w.fetched.length).toBe(2)
    expect(w.submitted.length).toBe(0)
    await clock.advance(TICK_MS)
    expect(w.submitted.map((s) => s.text)).toEqual(['wieder da'])
  })

  test('falsche oder fremde Antworten werden nicht eingereicht', OPTIONS, async ($, on) => {
    const clock = mock.clock(on)
    const bodies = [
      { status: 401, text: '' },
      { status: 200, text: 'kein json' },
      { status: 200, text: '{"text":42}' },
      { status: 200, text: '{"text":"   "}' },
      { status: 200, text: '["text"]' },
      { status: 200, text: JSON.stringify({ text: 'x'.repeat(20_001) }) },
    ]
    const w = engine(on, (n) => bodies[n - 1] ?? { status: 204, text: '' })
    await start($)
    for (let i = 0; i < bodies.length; i++) await clock.advance(TICK_MS)
    expect(w.fetched.length).toBe(bodies.length)
    expect(w.submitted.length).toBe(0)
  })

  test('nie zwei Abrufe gleichzeitig', OPTIONS, async ($, on) => {
    const clock = mock.clock(on)
    const fetched: string[] = []
    on('session.start', (_$, e) => ({ cwd: e.cwd }))
    on('session.id', () => ({ value: 'sess-1' }))
    on('http.fetch', async (_$, e) => {
      fetched.push(e.url)
      await clock.sleep(10_000) // die App hält den Abruf offen
      return { value: { status: 204, ok: true, headers: {}, text: '' } }
    })
    on('prompt.submit', (_$, e) => ({ text: e.text }))
    await start($)
    await clock.advance(TICK_MS)
    await clock.advance(TICK_MS * 4)
    expect(fetched.length).toBe(1)
    await clock.advance(10_000)
    await clock.advance(TICK_MS)
    expect(fetched.length).toBe(2)
  })

  test('nach dem Sitzungsende ist Schluss, nach /clear geht es mit neuer ID weiter', OPTIONS, async ($, on) => {
    const clock = mock.clock(on)
    const w = engine(on, () => ({ status: 204, text: '' }))
    await start($)
    await clock.advance(TICK_MS)
    expect(w.fetched.length).toBe(1)
    w.setSession('sess-2')
    await $.session.end({ reason: 'clear', sessionId: 'sess-1', resume: { id: 'sess-1' } })
    await clock.advance(TICK_MS)
    expect(w.fetched.length).toBe(2)
    expect(w.fetched[1]?.url).toContain('session=sess-2')
    await $.session.end({ reason: 'prompt_input_exit', sessionId: 'sess-2', resume: { id: 'sess-2' } })
    await clock.advance(TICK_MS * 5)
    expect(w.fetched.length).toBe(2)
  })

  test('URL und Antwort-Prüfung', () => {
    expect(pollURL(1234, 'a b&c', 's/1')).toBe('http://127.0.0.1:1234/mod/next?t=a%20b%26c&session=s%2F1&wait=25')
    expect(messageFrom(200, '{"text":"hallo"}')).toBe('hallo')
    expect(messageFrom(204, '')).toBe(undefined)
    expect(messageFrom(200, 'null')).toBe(undefined)
  })
})
