import type { EngineInterface, Register } from 'claude-code'

// Holt Nachrichten, die in der ClaudeKarte für diese Sitzung geschrieben wurden,
// und reicht sie als eigene Eingabe ein. Kein Modell, keine Dateien, keine Prozesse:
// nur $.http.fetch (127.0.0.1), $.prompt.submit, $.session.id und $.clock.every.
//
// Anmeldung per Challenge-Response: Das Token verlässt den Mod nie. Jede Anfrage trägt
// einen Zufallswert, die Zeit und HMAC(Token, Anfrage); jede Nachricht der App trägt
// HMAC(Token, Antwort). Ein fremdes Programm auf dem Port erfährt so nichts und kann
// keine Eingaben unterschieben.

/** Wie oft nachgesehen wird, ob ein Abruf nötig ist. */
export const TICK_MS = 1500
/** So lange hält die App einen Abruf höchstens offen (unter 30 s). */
export const WAIT_SECONDS = 25
/** Längste Nachricht, die weitergereicht wird (wie in der App). */
export const MAX_TEXT = 20_000
export const VERSION = 'karte-send/1'

const encoder = new TextEncoder()

function hex(bytes: ArrayBuffer | Uint8Array): string {
  return Array.from(bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes))
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('')
}

async function sha256(data: Uint8Array): Promise<Uint8Array> {
  return new Uint8Array(await crypto.subtle.digest('SHA-256', data))
}

function concat(a: Uint8Array, b: Uint8Array): Uint8Array {
  const out = new Uint8Array(a.length + b.length)
  out.set(a, 0)
  out.set(b, a.length)
  return out
}

/** HMAC-SHA256 nach RFC 2104 als Hex (die Umgebung bietet nur `crypto.subtle.digest`). */
export async function hmacBytes(key: Uint8Array, message: Uint8Array): Promise<string> {
  const block = 64
  let k = key.length > block ? await sha256(key) : key
  const padded = new Uint8Array(block)
  padded.set(k)
  k = padded
  const inner = new Uint8Array(block)
  const outer = new Uint8Array(block)
  for (let i = 0; i < block; i++) {
    inner[i] = (k[i] ?? 0) ^ 0x36
    outer[i] = (k[i] ?? 0) ^ 0x5c
  }
  return hex(await sha256(concat(outer, await sha256(concat(inner, message)))))
}

export async function hmac(token: string, message: string): Promise<string> {
  return hmacBytes(encoder.encode(token), encoder.encode(message))
}

/** Vergleich ohne frühen Abbruch. */
export function sameText(a: string, b: string): boolean {
  let diff = a.length ^ b.length
  for (let i = 0; i < Math.max(a.length, b.length); i++) {
    diff |= (a.charCodeAt(i) || 0) ^ (b.charCodeAt(i) || 0)
  }
  return diff === 0
}

export function newNonce(): string {
  const bytes = new Uint8Array(16)
  crypto.getRandomValues(bytes)
  return hex(bytes)
}

export const requestMessage = (nonce: string, ts: string, session: string): string =>
  `${VERSION} req\n${ts}\n${nonce}\n${session}`

export const responseMessage = (nonce: string, session: string, text: string): string =>
  `${VERSION} res\n${nonce}\n${session}\n${text}`

export async function pollURL(port: number, token: string, session: string, nonce: string, ts: string): Promise<string> {
  const auth = await hmac(token, requestMessage(nonce, ts, session))
  return `http://127.0.0.1:${port}/mod/next?n=${nonce}&ts=${ts}` +
    `&session=${encodeURIComponent(session)}&wait=${WAIT_SECONDS}&a=${auth}`
}

/** Liest `{ "text", "sig" }` und prüft die Signatur; alles andere wird ignoriert. */
export async function messageFrom(status: number, body: string, token: string, nonce: string, session: string): Promise<string | undefined> {
  if (status !== 200) return undefined
  let text: unknown
  let sig: unknown
  try {
    const parsed: unknown = JSON.parse(body)
    if (typeof parsed !== 'object' || parsed === null) return undefined
    text = (parsed as { text?: unknown }).text
    sig = (parsed as { sig?: unknown }).sig
  } catch {
    return undefined
  }
  if (typeof text !== 'string' || typeof sig !== 'string') return undefined
  if (!sameText(sig, await hmac(token, responseMessage(nonce, session, text)))) return undefined
  const trimmed = text.trim()
  return trimmed.length > 0 && trimmed.length <= MAX_TEXT ? trimmed : undefined
}

/** Ein Abruf bei der App; eine echte (signierte) Nachricht wird als eigene Eingabe eingereicht. */
async function pollOnce($: EngineInterface, port: number, token: string): Promise<void> {
  // Die Sitzungs-ID jedes Mal neu lesen: nach /clear läuft der Prozess unter einer neuen ID weiter.
  const session = await $.session.id()
  const nonce = newNonce()
  const ts = String(Math.floor(Date.now() / 1000))
  let status = 0
  let body = ''
  try {
    const res = await $.http.fetch(await pollURL(port, token, session, nonce, ts))
    status = res.status
    body = res.text
  } catch {
    return // App läuft nicht: still bleiben, beim nächsten Takt neu versuchen.
  }
  const text = await messageFrom(status, body, token, nonce, session)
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
