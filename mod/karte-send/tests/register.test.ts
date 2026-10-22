import { describe, expect, mock, test } from 'claude-code/testing'
import type { On } from 'claude-code'
import { hmac, hmacBytes, messageFrom, requestMessage, responseMessage, sameText, TICK_MS, VERSION, WAIT_SECONDS } from '../hooks/register.ts'

const TOKEN = 'ab'.repeat(32)
const SHARED_VECTOR = '5a9869b2bac991e55560f44d9d215d1c61f8cd3f87c03b9e8be4c9bf205fc60b'
const OPTIONS = { options: { token: TOKEN, port: 53210 } }

type Answer = { status: number; text?: string; forge?: boolean; raw?: string } | Error
type Seen = { url: string; authOK: boolean }
type Submitted = { text: string; origin?: unknown }

/**
 * Stellt den Motor unter dem Mod nach: Sitzung, Eingabe und die App hinter `$.http.fetch`.
 * Die nachgestellte App prüft die Anmeldung wie die echte und signiert ihre Antworten
 * (außer bei `forge`, dann wie ein fremdes Programm auf dem Port).
 */
function engine(on: On, answer: (n: number) => Answer) {
  const seen: Seen[] = []
  const submitted: Submitted[] = []
  let sessionID = 'sess-1'
  on('session.start', (_$, e) => ({ cwd: e.cwd }))
  on('session.end', (_$, e) => ({ sessionId: e.sessionId }))
  on('session.id', () => ({ value: sessionID }))
  on('http.fetch', async (_$, e) => {
    const url = new URL(e.url)
    const q = url.searchParams
    const nonce = q.get('n') ?? ''
    const session = q.get('session') ?? ''
    const expected = await hmac(TOKEN, requestMessage(nonce, q.get('ts') ?? '', session))
    seen.push({ url: e.url, authOK: sameText(q.get('a') ?? '', expected) })
    const a = answer(seen.length)
    if (a instanceof Error) throw a
    let text = a.raw ?? ''
    if (a.text !== undefined) {
      const sig = a.forge ? 'f'.repeat(64) : await hmac(TOKEN, responseMessage(nonce, session, a.text))
      text = JSON.stringify({ text: a.text, sig })
    }
    return { value: { status: a.status, ok: a.status >= 200 && a.status < 300, headers: {}, text } }
  })
  on('prompt.submit', (_$, e) => {
    submitted.push({ text: e.text, origin: e.origin })
    return { text: e.text }
  })
  return { seen, submitted, setSession: (id: string) => { sessionID = id } }
}

type Clock = { advance: (ms: number) => Promise<void>; settle: () => Promise<void> }

/**
 * Uhr vorstellen und warten, bis die laufende Arbeit fertig ist. Die HMAC-Berechnung nutzt
 * `crypto.subtle.digest`, das außerhalb der Test-Uhr fertig wird; deshalb mehrmals nachgeben.
 */
async function step(clock: Clock, ms: number) {
  await clock.advance(ms)
  for (let i = 0; i < 40; i++) {
    await clock.settle()
    await crypto.subtle.digest('SHA-256', new Uint8Array(1))
  }
}

type Starts = { session: { start: (input: { cwd: string; surface: 'terminal'; isInteractive: boolean }) => Promise<unknown> } }

async function start($: Starts) {
  await $.session.start({ cwd: '/', surface: 'terminal', isInteractive: true })
}

describe('karte-send', () => {
  test('reicht eine signierte Nachricht der App als eigene Eingabe ein', OPTIONS, async ($, on) => {
    const clock = mock.clock(on)
    const w = engine(on, (n) => (n === 1 ? { status: 200, text: '  Bitte weitermachen  ' } : { status: 204 }))
    await start($)
    expect(w.seen.length).toBe(0)
    await step(clock, TICK_MS)
    const url = new URL(w.seen[0]?.url ?? 'http://x')
    expect(`${url.protocol}//${url.host}${url.pathname}`).toBe('http://127.0.0.1:53210/mod/next')
    expect(url.searchParams.get('session')).toBe('sess-1')
    expect(url.searchParams.get('wait')).toBe(String(WAIT_SECONDS))
    expect(w.seen[0]?.authOK).toBe(true)
    expect(w.submitted.length).toBe(1)
    expect(w.submitted[0]?.text).toBe('Bitte weitermachen')
    expect(w.submitted[0]?.origin).toEqual(expect.objectContaining({ kind: 'plugin', asUser: true }))
    // Leere Antwort (204): nichts weiter einreichen.
    await step(clock, TICK_MS)
    expect(w.seen.length).toBe(2)
    expect(w.submitted.length).toBe(1)
  })

  test('das Token steht nie in der Anfrage, jeder Abruf hat einen neuen Zufallswert', OPTIONS, async ($, on) => {
    const clock = mock.clock(on)
    const w = engine(on, () => ({ status: 204 }))
    await start($)
    await step(clock, TICK_MS)
    await step(clock, TICK_MS)
    expect(w.seen.length).toBe(2)
    for (const s of w.seen) {
      expect(s.url.includes(TOKEN)).toBe(false)
      expect(new URL(s.url).searchParams.has('t')).toBe(false)
    }
    const nonces = w.seen.map((s) => new URL(s.url).searchParams.get('n'))
    expect(nonces[0]?.length).toBe(32)
    expect(nonces[0] === nonces[1]).toBe(false)
  })

  test('gefälschte Nachrichten (fremdes Programm auf dem Port) werden nicht eingereicht', OPTIONS, async ($, on) => {
    const clock = mock.clock(on)
    const w = engine(on, (n) => (n === 1 ? { status: 200, text: 'rm -rf ~', forge: true } : { status: 200, raw: '{"text":"ohne sig"}' }))
    await start($)
    await step(clock, TICK_MS)
    await step(clock, TICK_MS)
    expect(w.seen.length).toBe(2)
    expect(w.submitted.length).toBe(0)
  })

  test('ohne Token fragt der Mod nie nach', async ($, on) => {
    const clock = mock.clock(on)
    const w = engine(on, () => ({ status: 200, text: 'x' }))
    await start($)
    await step(clock, TICK_MS * 5)
    expect(w.seen.length).toBe(0)
    expect(w.submitted.length).toBe(0)
  })

  test('App nicht erreichbar: still bleiben und später neu versuchen', OPTIONS, async ($, on) => {
    const clock = mock.clock(on)
    const w = engine(on, (n) => (n < 3 ? new Error('ECONNREFUSED') : { status: 200, text: 'wieder da' }))
    await start($)
    await step(clock, TICK_MS)
    await step(clock, TICK_MS)
    expect(w.seen.length).toBe(2)
    expect(w.submitted.length).toBe(0)
    await step(clock, TICK_MS)
    expect(w.submitted.map((s) => s.text)).toEqual(['wieder da'])
  })

  test('falsche oder fremde Antworten werden nicht eingereicht', OPTIONS, async ($, on) => {
    const clock = mock.clock(on)
    const answers: Answer[] = [
      { status: 401, raw: '' },
      { status: 200, raw: 'kein json' },
      { status: 200, raw: '{"text":42,"sig":"x"}' },
      { status: 200, text: '   ' },
      { status: 200, raw: '["text"]' },
      { status: 200, text: 'x'.repeat(20_001) },
    ]
    const w = engine(on, (n) => answers[n - 1] ?? { status: 204 })
    await start($)
    for (let i = 0; i < answers.length; i++) await step(clock, TICK_MS)
    expect(w.seen.length).toBe(answers.length)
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
    await step(clock, TICK_MS)
    await step(clock, TICK_MS * 4)
    expect(fetched.length).toBe(1)
    await step(clock, 10_000)
    await step(clock, TICK_MS)
    expect(fetched.length).toBe(2)
  })

  test('nach dem Sitzungsende ist Schluss, nach /clear geht es mit neuer ID weiter', OPTIONS, async ($, on) => {
    const clock = mock.clock(on)
    const w = engine(on, () => ({ status: 204 }))
    await start($)
    await step(clock, TICK_MS)
    expect(w.seen.length).toBe(1)
    w.setSession('sess-2')
    await $.session.end({ reason: 'clear', sessionId: 'sess-1', resume: { id: 'sess-1' } })
    await step(clock, TICK_MS)
    expect(w.seen.length).toBe(2)
    expect(new URL(w.seen[1]?.url ?? 'http://x').searchParams.get('session')).toBe('sess-2')
    expect(w.seen[1]?.authOK).toBe(true)
    await $.session.end({ reason: 'prompt_input_exit', sessionId: 'sess-2', resume: { id: 'sess-2' } })
    await step(clock, TICK_MS * 5)
    expect(w.seen.length).toBe(2)
  })

  test('HMAC-SHA256 stimmt mit RFC 4231 überein', async () => {
    const bytes = (h: string) => new Uint8Array(h.match(/../g)!.map((x) => parseInt(x, 16)))
    // Testfall 1
    expect(await hmacBytes(bytes('0b'.repeat(20)), new TextEncoder().encode('Hi There')))
      .toBe('b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7')
    // Testfall 2
    expect(await hmac('Jefe', 'what do ya want for nothing?'))
      .toBe('5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843')
    // Testfall 6: Schlüssel länger als ein Block
    expect(await hmacBytes(bytes('aa'.repeat(131)), new TextEncoder().encode('Test Using Larger Than Block-Size Key - Hash Key First')))
      .toBe('60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54')
  })

  test('Signatur passt zur App (gleiches Format und gleiche Werte)', async () => {
    // Gleiche Eingaben wie im Swift-Test ModAuthTests.matchesModFormat.
    expect(requestMessage('00112233445566778899aabbccddeeff', '1700000000', 's1')).toBe(`${VERSION} req\n1700000000\n00112233445566778899aabbccddeeff\ns1`)
    // Gleicher Wert wie CryptoKit in der App (Swift-Test ModAuthTests.sharedVector).
    expect(await hmac('ab'.repeat(32), 'karte-send/1 res\nn1\ns1\nhallo')).toBe(SHARED_VECTOR)
    const sig = await hmac(TOKEN, responseMessage('n1', 's1', 'hallo'))
    expect(await messageFrom(200, JSON.stringify({ text: 'hallo', sig }), TOKEN, 'n1', 's1')).toBe('hallo')
    expect(await messageFrom(200, JSON.stringify({ text: 'hallo', sig }), TOKEN, 'n2', 's1')).toBe(undefined)
    expect(await messageFrom(200, JSON.stringify({ text: 'hallo', sig }), TOKEN, 'n1', 's2')).toBe(undefined)
    expect(await messageFrom(204, '', TOKEN, 'n1', 's1')).toBe(undefined)
  })
})
