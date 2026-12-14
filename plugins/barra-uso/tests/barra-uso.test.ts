import { expect, mock, test } from 'claude-code/testing'
import { delJson, lineaDe, uneLimites } from '../hooks/register'
declare const console: { log: (...a: unknown[]) => void }
declare const performance: { now: () => number }

// Cada caso parte de un JSON con la forma del que recibe el comando statusLine
// (los mismos nombres de campo que /tmp/sl.json) y lo traduce a lo que el motor
// da al mod: $.session.id(), $.session.usage() y el evento session.measure.

type Json = {
  session_id: string
  model: { id: string; display_name: string }
  effort?: { level: string }
  cost?: { total_cost_usd: number }
  context_window: {
    context_window_size: number
    used_percentage?: number
    current_usage?: { input_tokens: number; cache_creation_input_tokens: number; cache_read_input_tokens: number }
  }
  prompt_cache?: { warm: boolean; ttl: '5m' | '1h'; expires_at?: number }
  rate_limits?: {
    five_hour?: { used_percentage: number; resets_at: number }
    seven_day?: { used_percentage: number; resets_at: number }
  }
}

const AHORA = Date.now()
const s = (seg: number) => Math.floor(AHORA / 1000) + seg // epoch en segundos, como el JSON
const ESC = /\x1b\[[0-9;]*m/g
const plano = (t: string | null | undefined) => (t ?? '').replace(ESC, '')
const hhmm = (epoch: number) => {
  const d = new Date(epoch * 1000)
  return `${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}`
}

const uso = (tokens: number) => ({ input_tokens: 1, cache_creation_input_tokens: 1000, cache_read_input_tokens: tokens - 1001 })

/** Lo que el motor da al mod a partir del JSON de la status line. */
const usoDe = (j: Json) => {
  const cu = j.context_window.current_usage
  const iso = (t: number) => new Date(t * 1000).toISOString()
  return {
    context: {
      window: j.context_window.context_window_size,
      ...(cu ? { tokens: cu.input_tokens + cu.cache_creation_input_tokens + cu.cache_read_input_tokens } : {}),
      ...(j.context_window.used_percentage !== undefined ? { percent: j.context_window.used_percentage } : {}),
    },
    rateLimits: [
      ...(j.rate_limits?.five_hour ? [{ kind: 'five_hour', percentUsed: j.rate_limits.five_hour.used_percentage, resetsAt: iso(j.rate_limits.five_hour.resets_at) }] : []),
      ...(j.rate_limits?.seven_day ? [{ kind: 'seven_day', percentUsed: j.rate_limits.seven_day.used_percentage, resetsAt: iso(j.rate_limits.seven_day.resets_at) }] : []),
    ],
    ...(j.cost ? { cost: { usd: j.cost.total_cost_usd } } : {}),
    ...(j.prompt_cache
      ? { promptCache: { isWarm: j.prompt_cache.warm, ttl: j.prompt_cache.ttl, ...(j.prompt_cache.expires_at ? { expiresAt: j.prompt_cache.expires_at * 1000 } : {}) } }
      : {}),
  }
}

// ── JSON de ejemplo ────────────────────────────────────────────
// Reinicios lejos de los bordes de celda: 5h dentro de 2 h 45 min (pasado el
// 45 % de la ventana → marca en la celda 4); 7d dentro de 3,3 días (52,9 % →
// celda 5).
const R5H = s(2 * 3600 + 45 * 60)
const R7D = s(Math.round(3.3 * 86400))
const A: Json = {
  session_id: 'aaaaaaaa-0000-0000-0000-000000000001',
  model: { id: 'claude-opus-5-5', display_name: 'Opus 5.5' },
  effort: { level: 'high' },
  cost: { total_cost_usd: 3.0712 },
  context_window: { context_window_size: 1_000_000, used_percentage: 13, current_usage: uso(52_000) },
  prompt_cache: { warm: true, ttl: '1h', expires_at: s(40 * 60) },
  rate_limits: { five_hour: { used_percentage: 29, resets_at: R5H }, seven_day: { used_percentage: 44, resets_at: R7D } },
}
// Aviso y crítico: ctx 72 %, 5h 92 % con reinicio en 20 min (93 % de la
// ventana → celda 9), 7d 86 % con reinicio en 3,3 días
const C: Json = {
  ...A,
  effort: { level: 'max' },
  cost: { total_cost_usd: 8.4 },
  context_window: { ...A.context_window, used_percentage: 72, current_usage: uso(280_000) },
  rate_limits: { five_hour: { used_percentage: 92, resets_at: s(20 * 60) }, seven_day: { used_percentage: 86, resets_at: R7D } },
}

// ── Motor simulado ─────────────────────────────────────────────
// estado.json es el JSON del momento: el motor responde con sus datos y la
// salida de statusline.sh (e.props.text) lleva su modelo y su esfuerzo.
const motor = (on: any, estado: { json: Json }, almacen: Record<string, unknown> | null = {}) => {
  if (almacen) mock.store(on, almacen) // null: el test pone su propio almacén
  const r = { texto: null as string | null, reloj: mock.clock(on, { now: AHORA }) }
  on('session.id', () => ({ value: estado.json.session_id }))
  on('session.usage', () => ({ value: usoDe(estado.json) }))
  on('session.start', (_: unknown, e: { cwd: string }) => ({ cwd: e.cwd }))
  on('session.measure', (_: unknown, e: { changed: string[] }) => ({ changed: e.changed }))
  on('ui.status', () => ({ value: undefined }))
  on('ui.render', { component: 'StatusLine' }, (_: unknown, e: { props: { text: string | null } }, next: (e: unknown) => unknown) => {
    r.texto = e.props.text
    return next(e)
  })
  return r
}

/** Lo que statusline.sh añade a su salida con el modelo y el esfuerzo del JSON. */
const salidaComando = (j: Json) =>
  `\x1b]7701;barra-uso;${JSON.stringify({ m: j.model.display_name ?? null, e: j.effort?.level ?? null })}\x1b\\(línea de reserva)`

const linea = async ($: any, r: { texto: string | null }, j: Json, columns = 100) => {
  r.texto = null
  const ui = await $.ui.mount({
    plugin: 'barra-uso',
    surface: 'terminal',
    component: 'StatusLine',
    props: { text: salidaComando(j), isManaged: false, isWorking: false, maxRows: 5, columns },
  })
  await ui.unmount()
  return r.texto ?? ''
}

// Para verla en texto: relleno █, pista ░ y la marca │ (fondos de las barras)
const RELLENOS = ['158;164;224', '217;192;138', '217;154;154']
const PISTAS = ['42;45;69', '58;52;36', '61;42;44']
const vis = (t: string) => {
  let fondo = ''
  let out = ''
  for (const m of t.matchAll(/\x1b\[([0-9;]*)m|([\s\S])/gu)) {
    if (m[1] !== undefined) {
      if (m[1] === '0') fondo = ''
      else if (m[1].startsWith('48;2;')) fondo = m[1].slice(5)
      continue
    }
    const c = m[2]!
    if (RELLENOS.includes(fondo)) out += c === '│' ? '│' : '█'
    else if (PISTAS.includes(fondo)) out += c === '│' ? '│' : '░'
    else out += c
  }
  return out
}
/** Barra esperada: `llenas` celdas de relleno y la marca en `marca`. */
const bar = (llenas: number, marca?: number) =>
  Array.from({ length: 10 }, (_, i) => (i === marca ? '│' : i < llenas ? '█' : '░')).join('')
const dia = (epoch: number) => {
  const d = new Date(epoch * 1000)
  return `${['dom', 'lun', 'mar', 'mié', 'jue', 'vie', 'sáb'][d.getDay()]} ${d.getHours()}h`
}
const muestra = (caso: string, t: string) => console.log(`${caso.padEnd(52)} ${vis(t)}`)

/** Una lectura nueva del motor con el JSON de ese momento. */
const lectura = async ($: any, estado: { json: Json }, j: Json) => {
  estado.json = j
  await $.session.measure({ ...usoDe(j), changed: ['context', 'cost'] } as never)
}
const arranca = ($: any) => $.session.start({ cwd: '/', surface: 'terminal', isInteractive: true } as never)

const con = (j: Json, cambios: { sid?: string; coste?: number; tokens?: number; pct?: number }): Json => ({
  ...j,
  ...(cambios.sid ? { session_id: cambios.sid } : {}),
  ...(cambios.coste !== undefined ? { cost: { total_cost_usd: cambios.coste } } : {}),
  ...(cambios.tokens !== undefined
    ? { context_window: { context_window_size: 1_000_000, used_percentage: cambios.pct, current_usage: uso(cambios.tokens) } }
    : {}),
})
const SID_A = 'aaaaaaaa-0000-0000-0000-00000000000a'
const SID_B = 'bbbbbbbb-0000-0000-0000-00000000000b'

// ── Dibujado ───────────────────────────────────────────────────
test('normal', async ($, on) => {
  const r = motor(on, { json: A })
  await arranca($)
  const t = await linea($, r, A)
  muestra('normal', t)
  expect(vis(t)).toBe(`[Opus 5.5 high]  ctx ${bar(1)} 13%  5h ${bar(3, 4)} 29%  7d ${bar(4, 5)} 44%  $3.07`)
  const g = '\x1b[38;2;107;114;128m' // #6b7280
  expect(t.startsWith(`${g}[\x1b[1m\x1b[38;2;216;220;240mOpus 5.5\x1b[22m \x1b[38;2;169;174;223mhigh${g}]`)).toBe(true)
  expect(t).toContain(`${g}ctx\x1b[0m \x1b[48;2;158;164;224m `) // etiqueta gris, relleno #9ea4e0
  expect(t).toContain('\x1b[48;2;42;45;69m ') // pista #2a2d45
  expect(t).toContain('\x1b[48;2;42;45;69m\x1b[38;2;224;226;245m│') // marca #e0e2f5
  expect(t).toContain('\x1b[38;2;200;203;232m13%') // % #c8cbe8
  expect(t).toContain(`${g}$3.07`)
  expect(t).not.toContain('7701') // la secuencia del JSON no pasa a la línea
})

test('aviso y crítico, con hora de reinicio', async ($, on) => {
  const r = motor(on, { json: C })
  await arranca($)
  const t = await linea($, r, C)
  muestra('aviso (ctx) y crítico (5h, 7d)', t)
  const h5 = hhmm(C.rate_limits!.five_hour!.resets_at)
  expect(vis(t)).toBe(`[Opus 5.5 max]  ctx ${bar(7)} 72%  5h ${bar(9, 9)} 92% ${h5}  7d ${bar(9, 5)} 86% ${dia(R7D)}  $8.40`)
  expect(t).toContain('\x1b[48;2;217;192;138m') // relleno aviso #d9c08a
  expect(t).toContain('\x1b[48;2;58;52;36m') // pista aviso #3a3424
  expect(t).toContain('\x1b[38;2;217;192;138m72%') // % aviso
  expect(t).toContain('\x1b[48;2;217;154;154m') // relleno crítico #d99a9a
  expect(t).toContain('\x1b[38;2;217;154;154m92%') // % crítico
  expect(t).toContain(`\x1b[38;2;107;114;128m${h5}`) // hora en gris
  expect(t).toContain('\x1b[38;2;107;114;128m5h\x1b[0m') // etiqueta siempre gris
})

test('reinicio: solo desde el 70 %', async ($, on) => {
  const j: Json = { ...A, rate_limits: { five_hour: { used_percentage: 69, resets_at: s(20 * 60) }, seven_day: { used_percentage: 70, resets_at: s(5 * 3600) } } }
  const r = motor(on, { json: j })
  await arranca($)
  const t = await linea($, r, j)
  muestra('5h 69 % (sin hora) y 7d 70 % (hora < 24 h)', t)
  expect(vis(t)).toContain(' 69%  7d ')
  expect(vis(t)).toContain(` 70% ${hhmm(s(5 * 3600))}  `)
})

test('ancho: quita coste, 7d y ctx; nunca en aviso o crítico', async ($, on) => {
  const r = motor(on, { json: A })
  await arranca($)
  const t = await linea($, r, A, 44)
  muestra('normal a 44 columnas', t)
  expect(vis(t)).toBe(`[Opus 5.5 high]  5h ${bar(3, 4)} 29%`)
})

test('ancho: lo que está en aviso o crítico no se quita', async ($, on) => {
  const rc = motor(on, { json: C })
  await arranca($)
  const tc = await linea($, rc, C, 44)
  muestra('aviso y crítico a 44 columnas', tc)
  expect(plano(tc)).not.toContain('$') // el coste sí se quita
  expect(vis(tc)).toContain(' 72%') // ctx en aviso se queda
})

// ── Esfuerzo y modelo: solo del JSON, en cada dibujado ─────────
test('/effort y /model a mitad de sesión: se ven en el siguiente dibujado', async ($, on) => {
  const estado = { json: A }
  const r = motor(on, estado)
  await arranca($)
  const t = await linea($, r, { ...A, effort: { level: 'low' } })
  muestra('/effort low (sin peticiones entre medias)', t)
  expect(vis(t)).toMatch(/^\[Opus 5\.5 low\]  ctx/)
  const t2 = await linea($, r, { ...A, model: { id: 'claude-sonnet-5-5', display_name: 'Sonnet 5.5' }, effort: undefined })
  muestra('/model Sonnet 5.5, sin effort en el JSON', t2)
  expect(vis(t2)).toMatch(/^\[Sonnet 5\.5\]  ctx/)
})

// ── Conversaciones ─────────────────────────────────────────────
test('/clear: session_id nuevo → ctx y coste se reinician', async ($, on) => {
  const estado = { json: con(A, { sid: SID_A, coste: 3.07, tokens: 52_000, pct: 13 }) }
  const r = motor(on, estado)
  await arranca($)
  muestra('/clear 1) sesión A', await linea($, r, estado.json))
  await lectura($, estado, { ...con(A, { sid: SID_B, coste: 3.07 }), context_window: { context_window_size: 1_000_000 } })
  const t2 = await linea($, r, estado.json)
  muestra('/clear 2) sesión B nueva, sin respuesta aún', t2)
  expect(vis(t2)).not.toContain('ctx')
  expect(vis(t2)).toMatch(/\$0\.00$/)
  await lectura($, estado, con(A, { sid: SID_B, coste: 3.12, tokens: 8_000, pct: 2 }))
  const t3 = await linea($, r, estado.json)
  muestra('/clear 3) sesión B tras su primera respuesta', t3)
  expect(vis(t3)).toContain(`ctx ${bar(0)} 2%`)
  expect(vis(t3)).toMatch(/\$0\.05$/)
})

test('/clear cuando Claude Code ya reinicia el total (2.1.346)', async ($, on) => {
  const estado = { json: con(A, { sid: SID_A, coste: 6.35, tokens: 204_852, pct: 51 }) }
  const r = motor(on, estado)
  await arranca($)
  await lectura($, estado, con(A, { sid: SID_B, coste: 1.23, tokens: 96_841, pct: 24 }))
  const t = await linea($, r, estado.json)
  muestra('/clear con total reiniciado (6.35 → 1.23)', t)
  expect(vis(t)).toMatch(/\$1\.23$/)
})

test('/compact: mismo session_id, contexto mucho más bajo → el coste se mantiene', async ($, on) => {
  const estado = { json: con(C, { sid: SID_A, coste: 8.4, tokens: 280_000, pct: 72 }) }
  const r = motor(on, estado)
  await arranca($)
  muestra('/compact 1) antes', await linea($, r, estado.json))
  await lectura($, estado, con(C, { sid: SID_A, coste: 8.46, tokens: 18_000, pct: 4 }))
  const t = await linea($, r, estado.json)
  muestra('/compact 2) después', t)
  expect(vis(t)).toContain(`ctx ${bar(0)} 4%`)
  expect(vis(t)).toMatch(/\$8\.46$/)
})

test('/resume: vuelve un session_id anterior → el coste continúa donde estaba', async ($, on) => {
  const estado = { json: con(A, { sid: SID_A, coste: 3.07, tokens: 52_000, pct: 13 }) }
  const r = motor(on, estado)
  await arranca($)
  await lectura($, estado, con(A, { sid: SID_B, coste: 0.0, tokens: 9_000, pct: 2 }))
  await lectura($, estado, con(A, { sid: SID_B, coste: 0.5, tokens: 20_000, pct: 5 }))
  muestra('/resume 1) /clear → sesión B, gasta $0.50', await linea($, r, estado.json))
  await lectura($, estado, con(A, { sid: SID_A, coste: 3.07, tokens: 52_000, pct: 13 }))
  const t = await linea($, r, estado.json)
  muestra('/resume 2) /resume → vuelve A', t)
  expect(vis(t)).toMatch(/13% .*\$3\.07$/)
  await lectura($, estado, con(A, { sid: SID_A, coste: 3.17, tokens: 60_000, pct: 15 }))
  expect(vis(await linea($, r, estado.json))).toMatch(/\$3\.17$/)
})

test('/resume en otro proceso: el total vuelve a 0 y el coste continúa', async ($, on) => {
  const estado = { json: con(A, { sid: SID_A, coste: 0.02, tokens: 52_000, pct: 13 }) }
  const r = motor(on, estado, { [`coste:${SID_A}`]: { base: 0, ultimo: 3.07 } })
  await arranca($)
  expect(vis(await linea($, r, estado.json))).toMatch(/\$3\.09$/)
})

// ── Varias sesiones abiertas ───────────────────────────────────
// Cada sesión solo recibe los límites con sus propias respuestas; las demás
// los leen del almacén, común a todas.
const lim = (kind: string, pct: number, reinicio: number) => ({ kind, percentUsed: pct, resetsAt: new Date(reinicio * 1000).toISOString() })

test('varias sesiones: al arrancar ve lo que otra ya publicó, sin esperar a su primera respuesta', async ($, on) => {
  const sinDatos = { ...A, cost: undefined, rate_limits: undefined, context_window: { context_window_size: 1_000_000 } } as Json
  const r = motor(on, { json: sinDatos }, { limites: [lim('five_hour', 60, R5H), lim('seven_day', 50, R7D)] })
  await arranca($)
  expect(vis(await linea($, r, sinDatos))).toBe(`[Opus 5.5 high]  5h ${bar(6, 4)} 60%  7d ${bar(5, 5)} 50%`)
})

test('varias sesiones: una lectura propia más vieja no baja el %', async ($, on) => {
  const estado = { json: A }
  const r = motor(on, estado, { limites: [lim('five_hour', 60, R5H), lim('seven_day', 50, R7D)] })
  await arranca($)
  await lectura($, estado, A) // esta sesión aún cree 29 % y 44 %
  const t = await linea($, r, A)
  muestra('otra sesión ya va por 60 % y 50 %', t)
  expect(vis(t)).toBe(`[Opus 5.5 high]  ctx ${bar(1)} 13%  5h ${bar(6, 4)} 60%  7d ${bar(5, 5)} 50%  $3.07`)
})

test('varias sesiones: publica sus lecturas y relee las de las demás', async ($, on) => {
  const estado = { json: A }
  const r = motor(on, estado, null)
  // Almacén compartido por las sesiones: esta publica en él y «otra» escribe
  const almacen = new Map<string, { value: unknown; version: number }>()
  const guardado = () => almacen.get('limites')?.value
  const escribe = (key: string, value: unknown) => almacen.set(key, { value, version: (almacen.get(key)?.version ?? 0) + 1 })
  on('store.get', (_: unknown, e: { key: string }) => ({ value: almacen.get(e.key)?.value, version: almacen.get(e.key)?.version ?? 0 }))
  on('store.set', (_: unknown, e: { key: string; value: unknown; ifVersion?: number }) => {
    const actual = almacen.get(e.key)?.version ?? 0
    if (e.ifVersion !== undefined && e.ifVersion !== actual) return { value: { isSet: false, version: actual } }
    escribe(e.key, e.value)
    return { value: { isSet: true, version: actual + 1 } }
  })
  on('store.delete', (_: unknown, e: { key: string }) => (almacen.delete(e.key), { value: undefined }))
  on('store.keys', () => ({ value: [...almacen.keys()] }))
  await arranca($)
  await lectura($, estado, A)
  expect(guardado()).toEqual([lim('five_hour', 29, R5H), lim('seven_day', 44, R7D)])
  // Otra sesión sube el 5h al 75 %: esta, parada, lo ve en la siguiente relectura
  escribe('limites', [lim('five_hour', 75, R5H), lim('seven_day', 44, R7D)])
  expect(vis(await linea($, r, A))).toMatch(/ 5h \S+ 29% /)
  await r.reloj.advance(15_000)
  const t = await linea($, r, A)
  muestra('otra sesión gasta; esta, parada, relee', t)
  expect(vis(t)).toMatch(/ 5h \S+ 75% /)
})

test('varias sesiones: ventana nueva gana aunque su % sea menor', async () => {
  const vieja = lim('five_hour', 90, s(-60)) // ya reinició
  const nueva = lim('five_hour', 5, s(5 * 3600 - 60))
  expect(uneLimites([vieja], [nueva])).toEqual([nueva])
  expect(uneLimites([nueva], [vieja])).toEqual([nueva])
  // Misma ventana (reinicios a segundos de distancia): gana el % más alto
  expect(uneLimites([lim('five_hour', 40, R5H)], [lim('five_hour', 30, R5H + 2)])).toEqual([lim('five_hour', 40, R5H)])
  expect(uneLimites([{ kind: 'five_hour', percentUsed: NaN }], [])).toEqual([])
})

test('modelo con paréntesis final: se quita («Opus 5.5 (1M context)» → «Opus 5.5»)', async () => {
  const t = lineaDe({ modelo: 'Opus 5.5 (1M context)', esfuerzo: 'high', costeBase: 0 }, 100, AHORA)
  expect(plano(t)).toBe('[Opus 5.5 high]')
})

// ── Robustez y tiempo ──────────────────────────────────────────
test('datos que faltan o rotos: se omite el segmento, no la línea', async ($, on) => {
  const roto = { ...A, effort: undefined, rate_limits: undefined, cost: undefined } as Json
  const r = motor(on, { json: roto })
  await arranca($)
  const t = await linea($, r, roto)
  muestra('sin effort, rate_limits ni coste', t)
  expect(vis(t)).toBe(`[Opus 5.5]  ctx ${bar(1)} 13%`)
})

test('sin ningún dato: no rompe, deja la línea de reserva', async ($, on) => {
  const roto = { ...A, effort: undefined, rate_limits: undefined, cost: undefined } as Json
  const sinTodo = { ...roto, model: { id: '', display_name: '' }, context_window: { context_window_size: 1_000_000 } } as Json
  const r2 = motor(on, { json: sinTodo })
  await arranca($)
  expect(await linea($, r2, sinTodo)).toBe(salidaComando(sinTodo)) // pasa la salida del comando sin tocar
  expect(delJson('\x1b]7701;barra-uso;{roto\x1b\\')).toEqual({})
  expect(delJson(null)).toEqual({})
})

test('tiempo: menos de 50 ms', async () => {
  const vista = { modelo: 'Opus 5.5', esfuerzo: 'max', costeBase: 0, datos: { sid: 'x', ...usoDe(C) } as never }
  const texto = salidaComando(C)
  const N = 2000
  const t0 = performance.now()
  for (let i = 0; i < N; i++) lineaDe({ ...vista, ...delJson(texto) }, 100, AHORA)
  const ms = (performance.now() - t0) / N
  console.log(`tiempo: ${ms.toFixed(4)} ms por línea (media de ${N})`)
  expect(ms).toBeLessThan(50)
})
