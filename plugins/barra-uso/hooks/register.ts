import type {
  EngineInterface,
  Register,
  SessionContextUsage,
  SessionCost,
  SessionPromptCache,
  SessionRateLimit,
} from 'claude-code'

// Status line: una línea de texto, sin fondos, segmentos separados por " │ ".
// Dibuja la línea de estado de Claude Code (componente StatusLine) y
// sustituye la salida de cualquier comando statusLine configurado.
//
// Datos (los mismos que el JSON del comando statusLine):
//   session_id                     → $.session.id() (el nombre del transcript:
//     /clear da uno nuevo; /resume vuelve al de la conversación reanudada)
//   model.display_name, effort.level → del JSON, en cada dibujado y sin caché:
//     statusline.sh (en esta misma carpeta) los añade a su salida en una secuencia OSC
//     invisible (ESC ] 7701 ; barra-uso ; {"m":…,"e":…} ESC \) que llega al mod
//     en e.props.text; si el mod no está, Claude Code la descarta al pintar
//   context_window.used_percentage → $.session.usage().context.percent
//   rate_limits.five_hour|seven_day → rateLimits (percentUsed, resetsAt)
//   prompt_cache                   → promptCache (se lee, no se muestra)
//   cost.total_cost_usd            → cost.usd (menos la base de la conversación)
//   ancho: el JSON no lo trae; el mod usa el de la línea (e.props.columns)
//
// Sin llamadas de red: todo sale del propio Claude Code.

// ── Umbrales (%) ───────────────────────────────────────────────
// Barras de ctx, 5h y 7d: aviso ≥, crítico ≥
const AVISO = 70
const CRITICO = 85
// Hora de reinicio de 5h y 7d: se muestra a partir de este %
const RESET_DESDE = 70
// Celdas de cada barra y duración de cada ventana (para la marca de tiempo)
const CELDAS = 10
const DURACION_MS: Record<string, number> = { '5h': 5 * 3_600_000, '7d': 7 * 86_400_000 }
// Registros de coste por session_id que se guardan (para /resume)
const MAX_REGISTROS = 500

// ── Colores truecolor ──────────────────────────────────────────
const GRIS = '#6b7280' // corchetes, etiquetas, hora de reinicio y coste
const FG_MODELO = '#d8dcf0'
const FG_ESFUERZO = '#a9aedf'
const FG_MARCA = '#e0e2f5' // «│» del tiempo transcurrido de la ventana
const BARRA = {
  normal: { relleno: '#9ea4e0', pista: '#2a2d45', texto: '#c8cbe8' },
  aviso: { relleno: '#d9c08a', pista: '#3a3424', texto: '#d9c08a' },
  critico: { relleno: '#d99a9a', pista: '#3d2a2c', texto: '#d99a9a' },
} as const

const rgb = (hex: string) => {
  const n = parseInt(hex.slice(1), 16)
  return `${(n >> 16) & 255};${(n >> 8) & 255};${n & 255}`
}
const fg = (hex: string) => `\x1b[38;2;${rgb(hex)}m`
const bg = (hex: string) => `\x1b[48;2;${rgb(hex)}m`
const NEGRITA = '\x1b[1m'
const SIN_NEGRITA = '\x1b[22m'
const RESET = '\x1b[0m'
const SEP = '  '

// ── Segmentos ──────────────────────────────────────────────────
type Nivel = keyof typeof BARRA
/** `plano` es el texto visible (para medir el ancho); `pintado`, con colores. */
type Segmento = { id: string; nivel: Nivel; plano: string; pintado: string; visible: boolean }

const nivelDe = (pct: number): Nivel => (pct >= CRITICO ? 'critico' : pct >= AVISO ? 'aviso' : 'normal')

const DIAS = ['dom', 'lun', 'mar', 'mié', 'jue', 'vie', 'sáb']
const dos = (n: number) => String(n).padStart(2, '0')

/** Barra de CELDAS espacios con fondo: relleno hasta `pct`, pista el resto y, si
 *  hay `marca`, un «│» en esa celda (tiempo transcurrido de la ventana). */
const barra = (pct: number, nv: Nivel, marca?: number) => {
  const c = BARRA[nv]
  const llenas = Math.min(CELDAS, Math.max(0, Math.round((pct / 100) * CELDAS)))
  let pintado = ''
  let plano = ''
  for (let i = 0; i < CELDAS; i++) {
    const car = i === marca ? '│' : ' '
    pintado += bg(i < llenas ? c.relleno : c.pista) + (i === marca ? fg(FG_MARCA) : '') + car
    plano += car
  }
  return { pintado: pintado + RESET, plano }
}

/** «ctx ▕barra▏ 13%», con el % del color del nivel y la etiqueta en gris. */
const conBarra = (id: string, pct: number, marca?: number, extra = ''): Segmento => {
  const nv = nivelDe(pct)
  const b = barra(pct, nv, marca)
  return {
    id,
    nivel: nv,
    plano: `${id} ${b.plano} ${pct}%${extra ? ' ' + extra : ''}`,
    pintado: `${fg(GRIS)}${id}${RESET} ${b.pintado} ${fg(BARRA[nv].texto)}${pct}%${RESET}${extra ? ` ${fg(GRIS)}${extra}${RESET}` : ''}`,
    visible: true,
  }
}

const ventana = (id: string, r: SessionRateLimit | undefined, ahora: number): Segmento | undefined => {
  if (!r || typeof r.percentUsed !== 'number' || !isFinite(r.percentUsed)) return undefined
  const pct = Math.round(r.percentUsed)
  const t = r.resetsAt ? Date.parse(r.resetsAt) : NaN
  let marca: number | undefined
  let hora = ''
  if (!isNaN(t)) {
    const dur = DURACION_MS[id] ?? 0
    const pasado = (ahora - (t - dur)) / dur // fracción transcurrida de la ventana
    if (dur > 0 && pasado >= 0 && pasado <= 1) marca = Math.min(CELDAS - 1, Math.floor(pasado * CELDAS))
    if (pct >= RESET_DESDE) {
      const d = new Date(t)
      hora = t - ahora < 86_400_000 ? `${dos(d.getHours())}:${dos(d.getMinutes())}` : `${DIAS[d.getDay()]} ${d.getHours()}h`
    }
  }
  return conBarra(id, pct, marca, hora)
}

/** Lo que dibuja la línea. `datos` lleva el session_id del que salió. */
export type Datos = {
  sid: string
  context: SessionContextUsage
  rateLimits: SessionRateLimit[]
  cost?: SessionCost
  promptCache?: SessionPromptCache
}
export type Vista = {
  /** model.display_name del JSON */
  modelo?: string
  /** effort.level del JSON */
  esfuerzo?: string
  datos?: Datos
  /** Límites 5h y 7d unidos con los de las otras sesiones; si no, los de `datos` */
  limites?: SessionRateLimit[]
  /** Coste acumulado al empezar esta conversación (se resta del total) */
  costeBase: number
}

// ── Límites compartidos entre sesiones ─────────────────────────
// Cada sesión solo conoce los límites de sus propias respuestas: con varias
// abiertas, la que está parada se quedaría con un % viejo. Por eso se unen
// las lecturas de todas: por ventana, gana la de reinicio más tardío (ventana
// más nueva) y, en la misma ventana, el % más alto (dentro de una ventana el
// uso solo sube). Dos ventanas distintas reinician con horas de diferencia;
// lecturas con reinicios a menos de MISMA_VENTANA_MS son la misma ventana.
const MISMA_VENTANA_MS = 10 * 60_000
const reinicioDe = (r: SessionRateLimit) => (r.resetsAt ? Date.parse(r.resetsAt) : NaN)
const masNueva = (r: SessionRateLimit, x: SessionRateLimit) => {
  const tr = reinicioDe(r)
  const tx = reinicioDe(x)
  if (isNaN(tr) !== isNaN(tx)) return !isNaN(tr) // con hora de reinicio gana
  if (!isNaN(tr) && Math.abs(tr - tx) >= MISMA_VENTANA_MS) return tr > tx
  return r.percentUsed > x.percentUsed
}
export const esLimite = (x: unknown): x is SessionRateLimit =>
  typeof x === 'object' &&
  x !== null &&
  typeof (x as SessionRateLimit).kind === 'string' &&
  typeof (x as SessionRateLimit).percentUsed === 'number' &&
  isFinite((x as SessionRateLimit).percentUsed)
/** Une lecturas de límites: una por ventana (`kind`), la más nueva, en orden de `kind`. */
export const uneLimites = (...listas: readonly (readonly SessionRateLimit[])[]): SessionRateLimit[] => {
  const por = new Map<string, SessionRateLimit>()
  for (const r of listas.flat()) {
    if (!esLimite(r)) continue
    const x = por.get(r.kind)
    if (!x || masNueva(r, x)) por.set(r.kind, r)
  }
  return [...por.values()].sort((a, b) => (a.kind < b.kind ? -1 : a.kind > b.kind ? 1 : 0))
}

const segmentos = (v: Vista, ahora: number): Segmento[] => {
  const s: Segmento[] = []
  const run = (f: () => Segmento | undefined) => {
    try {
      const x = f()
      if (x) s.push(x)
    } catch {
      /* un dato raro omite su segmento, no la línea */
    }
  }

  // 1. [Modelo esfuerzo]: nombre y versión del modelo, en negrita, sin el
  //    paréntesis final si lo trae («Opus 5.5 (1M context)» → «Opus 5.5»)
  run(() => {
    const nombre = v.modelo?.replace(/\s*\([^()]*\)\s*$/, '').trim().replace(/\s+/g, ' ')
    if (!nombre) return undefined
    const esf = v.esfuerzo ? ` ${v.esfuerzo}` : ''
    return {
      id: 'modelo',
      nivel: 'normal',
      plano: `[${nombre}${esf}]`,
      pintado:
        `${fg(GRIS)}[${NEGRITA}${fg(FG_MODELO)}${nombre}${SIN_NEGRITA}` +
        (esf ? ` ${fg(FG_ESFUERZO)}${v.esfuerzo}` : '') +
        `${fg(GRIS)}]${RESET}`,
      visible: true,
    }
  })
  const d = v.datos
  const limites = v.limites ?? d?.rateLimits ?? []

  // 2. ctx: context_window.used_percentage
  run(() => {
    const p = d?.context.percent
    return typeof p === 'number' && isFinite(p) ? conBarra('ctx', Math.round(p)) : undefined
  })

  // 3-4. Ventanas de 5h y 7d, con la marca del tiempo transcurrido (también
  // antes de la primera respuesta de esta sesión, si otra ya las conoce)
  run(() => ventana('5h', limites.find(r => r.kind === 'five_hour'), ahora))
  run(() => ventana('7d', limites.find(r => r.kind === 'seven_day'), ahora))

  // 5. Coste de esta conversación (total menos la base), en gris
  run(() => {
    if (!d?.cost || typeof d.cost.usd !== 'number') return undefined
    const t = `$${Math.max(0, d.cost.usd - v.costeBase).toFixed(2)}`
    return { id: 'coste', nivel: 'normal', plano: t, pintado: fg(GRIS) + t + RESET, visible: true }
  })

  return s
}

/** Ancho visible (sin ANSI): segmentos visibles + dos espacios entre cada dos. */
const anchoTotal = (s: Segmento[]) => {
  const vis = s.filter(x => x.visible)
  return vis.reduce((n, x) => n + [...x.plano].length, 0) + Math.max(0, vis.length - 1) * SEP.length
}

/** Si no cabe: quita coste, 7d y ctx, en ese orden (nunca en aviso o crítico). */
const ajusta = (s: Segmento[], ancho: number) => {
  for (const id of ['coste', '7d', 'ctx']) {
    if (anchoTotal(s) <= ancho) return
    for (const x of s) if (x.id === id && x.nivel === 'normal') x.visible = false
  }
}

/** Une los segmentos visibles con dos espacios (nunca sobran al principio ni al final). */
const dibuja = (s: Segmento[]) =>
  s
    .filter(x => x.visible)
    .map(x => x.pintado)
    .join(SEP)

/** La línea completa para un ancho y una hora; undefined si no hay nada que mostrar. */
export const lineaDe = (v: Vista, columnas: number, ahora: number): string | undefined => {
  const s = segmentos(v, ahora)
  if (s.length === 0) return undefined
  ajusta(s, columnas)
  return dibuja(s)
}


/** Lee model.display_name y effort.level del JSON que statusline.sh pasa en su salida. */
const MARCA = /\x1b\]7701;barra-uso;([^\x1b\x07]*)(?:\x1b\\|\x07)/
export const delJson = (texto: string | null | undefined): { modelo?: string; esfuerzo?: string } => {
  const m = texto ? MARCA.exec(texto) : null
  if (!m || !m[1]) return {}
  try {
    const j = JSON.parse(m[1]) as { m?: unknown; e?: unknown }
    return {
      ...(typeof j.m === 'string' && j.m ? { modelo: j.m } : {}),
      ...(typeof j.e === 'string' && j.e ? { esfuerzo: j.e } : {}),
    }
  } catch {
    return {}
  }
}

// ── Estado (las variables se reinician al recargar el mod) ─────
// Coste por conversación: registro { base, ultimo } por session_id en $.store.
//   base: lo que se resta al total de Claude Code
//   ultimo: el último total visto en esa conversación
// Conversación nueva = session_id nunca visto (/clear). Un session_id ya visto
// (/resume) recupera su registro. /compact no cambia el session_id: no reinicia.
type Registro = { base: number; ultimo: number }

let sid: string | undefined // session_id de la conversación que se muestra
let datos: Datos | undefined // solo vale si datos.sid === sid
let reg: Registro | undefined // registro de coste de `sid`
let costePrevio: number | undefined // último total de la conversación anterior (solo para la nueva)
let limites: SessionRateLimit[] = [] // los de esta sesión unidos con los del almacén

const PREFIJO = 'coste:'
// Límites de todas las sesiones en el almacén ($.store, común a todas): cada
// una publica los suyos al recibirlos y relee los demás cada LEE_LIMITES_MS
const CLAVE_LIMITES = 'limites'
const LEE_LIMITES_MS = 15_000
const lista = (v: unknown) => (Array.isArray(v) ? uneLimites(v) : [])
const iguales = (a: SessionRateLimit[], b: SessionRateLimit[]) => JSON.stringify(a) === JSON.stringify(b)

/** Une `propios` con lo del almacén y guarda el resultado si cambia. */
async function publicaLimites($: EngineInterface, propios: readonly SessionRateLimit[]) {
  const antes = limites
  limites = uneLimites(limites, propios)
  try {
    for (let i = 0; i < 3; i++) {
      // Escritura condicionada: si otra sesión escribe entretanto, se vuelve a unir
      const leido = await $.store.get(CLAVE_LIMITES, { isVersioned: true })
      const guardados = lista(leido.value)
      limites = uneLimites(guardados, limites)
      if (iguales(limites, guardados)) break
      if ((await $.store.set(CLAVE_LIMITES, limites, { ifVersion: leido.version })).isSet) break
    }
  } catch {
    /* almacén ocupado o sin almacén: la próxima lectura lo reintenta */
  }
  if (!iguales(limites, antes)) $.ui.invalidate('ui.render')
}

/** Trae los límites que otras sesiones han publicado. */
async function leeLimites($: EngineInterface) {
  try {
    const unidos = uneLimites(limites, lista(await $.store.get(CLAVE_LIMITES)))
    if (iguales(unidos, limites)) return
    limites = unidos
    $.ui.invalidate('ui.render')
  } catch {
    /* sin almacén: solo los de esta sesión */
  }
}
const esRegistro = (x: unknown): x is Registro =>
  typeof x === 'object' && x !== null && typeof (x as Registro).base === 'number' && typeof (x as Registro).ultimo === 'number'

async function guardaRegistro($: EngineInterface) {
  if (!sid || !reg) return
  try {
    await $.store.set(PREFIJO + sid, reg)
  } catch {
    /* sin almacén: se pierde solo la continuidad tras reiniciar */
  }
}

/** Borra los registros más antiguos y las claves de versiones anteriores del mod. */
async function poda($: EngineInterface) {
  try {
    const claves = await $.store.keys()
    const viejas = claves.filter(k => k.startsWith('coste-base:') || k === 'esfuerzo')
    const regs = claves.filter(k => k.startsWith(PREFIJO))
    for (const k of [...viejas, ...regs.slice(0, Math.max(0, regs.length - MAX_REGISTROS))]) await $.store.delete(k)
  } catch {
    /* no importa */
  }
}

/** Cambio de session_id: /resume si ya tiene registro; si no, conversación nueva. */
async function cambiaSesion($: EngineInterface, nuevo: string) {
  costePrevio = reg?.ultimo
  sid = nuevo
  datos = undefined // nada de la conversación anterior
  reg = undefined
  try {
    const r = await $.store.get(PREFIJO + nuevo)
    if (esRegistro(r)) reg = r
  } catch {
    /* sin registro */
  }
}

/** Guarda una lectura del motor para la conversación `idLectura`. */
async function aplica($: EngineInterface, idLectura: string, u: Omit<Datos, 'sid'>) {
  if (sid !== idLectura) await cambiaSesion($, idLectura)
  if (sid !== idLectura) return // otra lectura cambió la conversación entretanto

  const usd = u.cost?.usd
  if (typeof usd === 'number') {
    if (!reg) {
      // Conversación nueva: el total del momento del /clear es la base. Si
      // Claude Code ya reinició el total (2.1.346 lo hace), la base es 0.
      const base = costePrevio !== undefined && usd >= costePrevio ? costePrevio : 0
      reg = { base, ultimo: usd }
      costePrevio = undefined
      await guardaRegistro($)
      void poda($)
    } else if (usd !== reg.ultimo) {
      // Mismo session_id. Si el total retrocede es que Claude Code volvió a
      // contar desde 0 (reanudar en otro proceso): se suma a lo que ya llevaba.
      if (usd < reg.ultimo) reg = { base: reg.base - reg.ultimo, ultimo: usd }
      else reg = { ...reg, ultimo: usd }
      await guardaRegistro($)
    }
  }

  datos = { sid: idLectura, ...u }
  $.ui.invalidate('ui.render')
  if (u.rateLimits.length) await publicaLimites($, u.rateLimits)
}

async function leeUso($: EngineInterface) {
  try {
    const [id, u] = await Promise.all([$.session.id(), $.session.usage()])
    await aplica($, id, { context: u.context, rateLimits: u.rateLimits, cost: u.cost, promptCache: u.promptCache })
  } catch {
    /* sin datos todavía */
  }
}

export const register: Register = on => {
  let relojes: { cancel: () => void }[] = []

  on('session.start', async ($, e, next) => {
    const r = await next(e)
    $.ui.status(undefined) // limpia la línea de versiones anteriores del mod
    await leeLimites($) // los que ya conocen otras sesiones
    await leeUso($) // arranque o recarga: recupera el registro de esta conversación
    $.ui.invalidate('ui.render')

    // Caché y reinicios dependen de la hora: redibuja una vez por minuto. Y
    // relee los límites que publiquen las otras sesiones abiertas.
    try {
      for (const x of relojes) x.cancel()
      relojes = [
        $.clock.every(60_000, () => $.ui.invalidate('ui.render')),
        $.clock.every(LEE_LIMITES_MS, () => leeLimites($)),
      ]
    } catch {
      /* sin reloj: se redibuja con cada medida */
    }
    return r
  })

  on('session.measure', async ($, e, next) => {
    try {
      const id = await $.session.id()
      await aplica($, id, { context: e.context, rateLimits: e.rateLimits, cost: e.cost, promptCache: e.promptCache })
    } catch {
      /* lectura rota: la línea sigue con lo anterior */
    }
    return next(e)
  })

  // /clear, /resume, /branch: relee en cuanto Claude Code enlaza la conversación
  on('session.load', async ($, e, next) => {
    const r = await next(e)
    if (r.id !== undefined) await leeUso($)
    return r
  }).catch(($, e, next) => next(e)) // si algo falla, el /clear o el /resume siguen igual

  on('ui.render', { component: 'StatusLine' }, ($, e, next) => {
    let texto: string | undefined
    try {
      const { modelo, esfuerzo } = delJson(e.props.text) // del JSON, en cada dibujado
      const d = datos && datos.sid === sid ? datos : undefined
      const vista: Vista = { modelo, esfuerzo, datos: d, limites: uneLimites(limites, d?.rateLimits ?? []), costeBase: reg?.base ?? 0 }
      texto = lineaDe(vista, e.props.columns || 100, Date.now()) // ancho real de la línea; 100 si no lo hay
    } catch {
      texto = undefined
    }
    if (texto === undefined) return next(e) // si algo falla, la línea de siempre en vez de romperla
    return next({ ...e, props: { ...e.props, text: texto } })
  })
}
