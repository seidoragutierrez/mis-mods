import type { EngineInterface, Register } from 'claude-code'

// /seg-codigo, /seg-servidor y /seg-reglas. El análisis lo hace el motor en PowerShell
// (motor/seg.ps1) sin gastar tokens: el mod lo lanza, enseña el resumen a la persona y deja
// al modelo, como mucho, una línea que dice dónde está el detalle.

/** Lo que devuelve el motor con -Json (texto en ASCII con \uXXXX). */
export type SalidaMotor = {
  ok: boolean
  accion?: string
  texto?: string
  contexto?: string | null
  error?: string
}

/** Respuesta de un comando: el texto es solo para la persona; `context`, lo que lee el modelo. */
export type Respuesta = { text: string; context?: string[]; isTextDisplayOnly: true }

const MINUTOS_10 = 600_000
const MINUTO = 60_000

/** Parte los argumentos respetando comillas: marcar SEG-00001 N/A "no hay subidas". */
export const partirArgumentos = (texto: string): string[] => {
  const res: string[] = []
  let actual = ''
  let comilla: string | null = null
  let hay = false
  for (const ch of texto) {
    if (comilla) {
      if (ch === comilla) comilla = null
      else actual += ch
    } else if (ch === '"' || ch === "'" || ch === '«' || ch === '“') {
      comilla = ch === '«' ? '»' : ch === '“' ? '”' : ch
      hay = true
    } else if (/\s/.test(ch)) {
      if (hay || actual) res.push(actual)
      actual = ''
      hay = false
    } else {
      actual += ch
      hay = true
    }
  }
  if (hay || actual) res.push(actual)
  return res
}

const AYUDA_CODIGO = [
  'Uso de /seg-codigo:',
  '  /seg-codigo                     analiza el proyecto de la carpeta actual',
  '  /seg-codigo <ruta>              analiza otra carpeta',
  '  /seg-codigo estado              resultado del último análisis, sin analizar',
  '  /seg-codigo informe [filtro]    informe en .seguridad/informes/ (completo, no-cumple, resueltos o una norma)',
  '  /seg-codigo marcar <regla> <C|NC|P|N/A|nota> "motivo"   falso positivo, excepción o nota',
  'Los resultados se guardan en <proyecto>/.seguridad/ (registro.tsv, por-resolver.md e informes).',
].join('\n')

/** Argumentos del motor para /seg-codigo, o la ayuda si no se entienden. */
export const accionCodigo = (args: string): { motor: string[]; tiempo: number } | { ayuda: string } => {
  const a = partirArgumentos(args.trim())
  const primero = (a[0] ?? '').toLowerCase()
  if (a.length === 0) return { motor: ['-Accion', 'analizar', '-Ruta', '.'], tiempo: MINUTOS_10 }
  if (['ayuda', 'help', '-h', '--help', '?'].includes(primero)) return { ayuda: AYUDA_CODIGO }
  if (primero === 'estado') return { motor: ['-Accion', 'estado', '-Ruta', a[1] ?? '.'], tiempo: MINUTO }
  if (primero === 'informe') return { motor: ['-Accion', 'informe', '-Ruta', '.', '-Filtro', a.slice(1).join(' ') || 'completo'], tiempo: MINUTOS_10 }
  if (primero === 'marcar') {
    if (a.length < 4) return { ayuda: `Faltan datos para marcar.\n${AYUDA_CODIGO}` }
    return {
      motor: ['-Accion', 'marcar', '-Ruta', '.', '-Regla', a[1]!.toUpperCase(), '-Resultado', a[2]!, '-Nota', a.slice(3).join(' ')],
      tiempo: MINUTOS_10,
    }
  }
  return { motor: ['-Accion', 'analizar', '-Ruta', a.join(' ')], tiempo: MINUTOS_10 }
}

/** Argumentos del motor para /seg-reglas, o el aviso de lo que aún no está. */
export const accionReglas = (args: string): { motor: string[]; tiempo: number } | { aviso: string } => {
  const a = partirArgumentos(args.trim())
  if ((a[0] ?? '').toLowerCase() === 'buscar') return { motor: ['-Accion', 'buscar', '-Texto', a.slice(1).join(' ')], tiempo: MINUTO }
  return {
    aviso: [
      '/seg-reglas está en construcción (fase 4): crear, revisar y retirar reglas desde aquí llegará más adelante.',
      'Ya funciona: /seg-reglas buscar <texto>  (por ejemplo: /seg-reglas buscar contraseña)',
      'Mientras tanto, pide a Claude en el chat que redacte o cambie una regla en el formato del mod.',
    ].join('\n'),
  }
}

export const AVISO_SERVIDOR = [
  '/seg-servidor está en construcción (fase 3): comprobará la configuración de IIS, los permisos de las carpetas y las cabeceras por HTTP.',
  'Por ahora, /seg-codigo analiza el código y la configuración del proyecto.',
].join('\n')

/** Orden para lanzar el motor: PowerShell de Windows (viene con el sistema) o pwsh en los demás. */
export const ordenMotor = (raiz: string, plataforma: string | undefined, args: string[], datos?: string): string[] => {
  const windows = plataforma === 'windows'
  const sep = windows ? '\\' : '/'
  const guion = `${raiz.replace(/[\\/]+$/, '')}${sep}motor${sep}seg.ps1`
  const base = windows
    ? ['powershell.exe', '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'RemoteSigned', '-File', guion]
    : ['pwsh', '-NoProfile', '-NonInteractive', '-File', guion]
  return [...base, ...args, ...(datos ? ['-Datos', datos] : []), '-Json']
}

const POLITICA = /ExecutionPolicy|execution polic|directiva de ejecuci|not digitally signed|no est[aá] firmad|running scripts is disabled|ejecuci[oó]n de scripts est[aá] deshabilitada|PSSecurityException|UnauthorizedAccess/i

/** Convierte lo que devolvió el motor en la respuesta del comando. */
export const respuesta = (r: { exitCode: number; stdout: string; stderr: string }): Respuesta => {
  let salida: SalidaMotor | null = null
  try {
    salida = JSON.parse(r.stdout.trim()) as SalidaMotor
  } catch {
    salida = null
  }
  if (salida && salida.ok !== false && typeof salida.texto === 'string') {
    return {
      text: salida.texto,
      ...(salida.contexto ? { context: [salida.contexto] } : {}),
      isTextDisplayOnly: true,
    }
  }
  const error = salida?.error ?? (r.stderr.trim() || r.stdout.trim() || `el motor terminó con el código ${r.exitCode}`)
  const breve = error.split(/\r?\n/).filter((l) => l.trim()).slice(0, 6).join('\n')
  const consejo = POLITICA.test(error)
    ? '\nLa directiva de ejecución de PowerShell no deja ejecutar el motor. No la saltes con Bypass: hay que firmar motor/*.ps1 con un certificado de confianza de la empresa o pedir una excepción para la carpeta del mod.'
    : ''
  return { text: `No se pudo completar: ${breve}${consejo}`, isTextDisplayOnly: true }
}

/** Lanza el motor con esos argumentos desde la carpeta de la sesión. */
const lanzarMotor = async ($: EngineInterface, args: string[], tiempo: number): Promise<Respuesta> => {
  const [env, cwd, info] = await Promise.all([$.process.hookEnv(), $.session.cwd(), $.session.info()])
  const raiz = env.CLAUDE_PLUGIN_ROOT
  if (!raiz) return { text: 'No se pudo completar: falta CLAUDE_PLUGIN_ROOT, la carpeta del mod.', isTextDisplayOnly: true }
  const argv = ordenMotor(raiz, info.platform, args, env.CLAUDE_PLUGIN_DATA)
  try {
    const r = await $.process.run(argv, { cwd, timeoutMs: tiempo })
    return respuesta(r)
  } catch (err) {
    const msg = err instanceof Error ? err.message : String(err)
    const tarde = /time|tiempo|killed/i.test(msg)
    return {
      text: tarde
        ? `No se pudo completar: el motor ha tardado más de ${Math.round(tiempo / 60_000)} min. Prueba con una subcarpeta: /seg-codigo <ruta>.`
        : `No se pudo completar: no se pudo lanzar PowerShell (${msg}).`,
      isTextDisplayOnly: true,
    }
  }
}

export const register: Register = (on) => {
  on('session.start', async ($, e, next) => {
    await $.command.register({
      name: 'seg-codigo',
      description: 'Analiza la seguridad del código del proyecto contra las reglas del mod (sin gastar tokens)',
      argumentHint: '[estado | informe [filtro] | marcar <regla> <resultado> "motivo" | <ruta>]',
    })
    await $.command.register({
      name: 'seg-servidor',
      description: 'Analiza la seguridad de un servidor (en construcción)',
    })
    await $.command.register({
      name: 'seg-reglas',
      description: 'Reglas de seguridad del mod: buscar (crear y revisar, en construcción)',
      argumentHint: 'buscar <texto>',
    })
    return next(e)
  })

  on('command.run', { command: 'seg-codigo' }, async ($, e) => {
    const a = accionCodigo(e.args)
    if ('ayuda' in a) return { text: a.ayuda, isTextDisplayOnly: true }
    return lanzarMotor($, a.motor, a.tiempo)
  })

  on('command.run', { command: 'seg-reglas' }, async ($, e) => {
    const a = accionReglas(e.args)
    if ('aviso' in a) return { text: a.aviso, isTextDisplayOnly: true }
    return lanzarMotor($, a.motor, a.tiempo)
  })

  on('command.run', { command: 'seg-servidor' }, async () => ({ text: AVISO_SERVIDOR, isTextDisplayOnly: true }))
}
