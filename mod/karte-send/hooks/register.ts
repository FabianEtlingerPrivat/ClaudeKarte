import type { EngineInterface, Register } from 'claude-code'

// Holt Nachrichten, die in der ClaudeKarte für diese Sitzung geschrieben wurden,
// und reicht sie als eigene Eingabe ein. Kein Modell, keine Dateien, keine Prozesse:
// nur $.http.fetch (127.0.0.1), $.prompt.submit, $.session.id und $.clock.every.

/** Wie oft nachgesehen wird, ob ein Abruf nötig ist. */
export const TICK_MS = 1500
/** So lange hält die App einen Abruf höchstens offen (unter 30 s). */
export const WAIT_SECONDS = 25
/** Längste Nachricht, die weitergereicht wird (wie in der App). */
export const MAX_TEXT = 20_000

export function pollURL(port: number, token: string, session: string): string {
  return `http://127.0.0.1:${port}/mod/next?t=${encodeURIComponent(token)}` +
    `&session=${encodeURIComponent(session)}&wait=${WAIT_SECONDS}`
}

/** Liest `{ "text": "…" }` aus der Antwort der App; alles andere wird ignoriert. */
export function messageFrom(status: number, body: string): string | undefined {
  if (status !== 200) return undefined
  try {
    const parsed: unknown = JSON.parse(body)
    if (typeof parsed !== 'object' || parsed === null) return undefined
    const text = (parsed as { text?: unknown }).text
    if (typeof text !== 'string') return undefined
    const trimmed = text.trim()
    return trimmed.length > 0 && trimmed.length <= MAX_TEXT ? trimmed : undefined
  } catch {
    return undefined
  }
}

/** Ein Abruf bei der App; eine wartende Nachricht wird als eigene Eingabe eingereicht. */
async function pollOnce($: EngineInterface, port: number, token: string): Promise<void> {
  // Die Sitzungs-ID jedes Mal neu lesen: nach /clear läuft der Prozess unter einer neuen ID weiter.
  const session = await $.session.id()
  let status = 0
  let body = ''
  try {
    const res = await $.http.fetch(pollURL(port, token, session))
    status = res.status
    body = res.text
  } catch {
    return // App läuft nicht: still bleiben, beim nächsten Takt neu versuchen.
  }
  const text = messageFrom(status, body)
  if (text !== undefined) {
    await $.prompt.submit({ text, asUser: true })
  }
}

export const register: Register = (on, options) => {
  const port = Number(options['port'] ?? 53210)
  const token = typeof options['token'] === 'string' ? options['token'].trim() : ''
  const configured = token.length > 0 && Number.isInteger(port) && port > 0 && port < 65536
  let timer: { cancel: () => void } | undefined
  let busy = false

  on('session.start', async ($, e, next) => {
    const result = await next(e)
    if (!configured) return result
    timer?.cancel()
    timer = $.clock.every(TICK_MS, () => {
      if (busy) return
      busy = true
      pollOnce($, port, token)
        .catch(() => undefined)
        .finally(() => {
          busy = false
        })
    })
    return result
  })

  on('session.end', async (_$, e, next) => {
    // Bei /clear geht es unter neuer ID weiter (ohne session.start): weiter abrufen.
    if (e.reason !== 'clear') {
      timer?.cancel()
      timer = undefined
    }
    return next(e)
  })
}
