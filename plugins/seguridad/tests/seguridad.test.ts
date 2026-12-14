import { expect, test } from 'claude-code/testing'
import { accionCodigo, accionReglas, ordenMotor, partirArgumentos, respuesta } from '../hooks/register'

// El motor (PowerShell) se simula: cada prueba dice qué devuelve process.run y comprueba
// con qué argumentos lo lanzó el mod y qué enseña.

type Lanzamiento = { argv: readonly string[]; init?: { cwd?: string; timeoutMs?: number } }

const motor = (
  on: any,
  salida: { exitCode?: number; stdout?: string; stderr?: string } | (() => never),
  plataforma: 'windows' | 'linux' = 'windows',
) => {
  const lanzados: Lanzamiento[] = []
  on('command.register', (_: unknown, e: { name: string }) => ({ value: { command: e.name } }))
  on('session.start', (_: unknown, e: { cwd: string }) => ({ cwd: e.cwd }))
  on('process.hookEnv', () => ({ value: { CLAUDE_PLUGIN_ROOT: 'C:\\mods\\seguridad', CLAUDE_PLUGIN_DATA: 'C:\\datos\\seguridad' } }))
  on('session.cwd', () => ({ value: 'D:\\Proyectos\\demo' }))
  on('session.info', () => ({ value: { transcriptPath: '', platform: plataforma, isHosted: false } }))
  on('process.run', (_: unknown, e: Lanzamiento) => {
    lanzados.push(e)
    if (typeof salida === 'function') salida()
    const s = salida as { exitCode?: number; stdout?: string; stderr?: string }
    return { value: { exitCode: s.exitCode ?? 0, stdout: s.stdout ?? '', stderr: s.stderr ?? '', isStdoutTruncated: false, isStderrTruncated: false } }
  })
  return lanzados
}
const arranca = ($: any) => $.session.start({ cwd: 'D:\\Proyectos\\demo', surface: 'terminal', isInteractive: true } as never)
const json = (o: unknown) => JSON.stringify(o).replace(/[\u0080-\uffff]/g, (c) => `\\u${c.charCodeAt(0).toString(16).padStart(4, '0')}`)

test('argumentos con comillas', () => {
  expect(partirArgumentos('marcar SEG-00001 N/A "no hay subidas en esta web"')).toEqual(['marcar', 'SEG-00001', 'N/A', 'no hay subidas en esta web'])
  expect(partirArgumentos("informe  'no-cumple'")).toEqual(['informe', 'no-cumple'])
  expect(partirArgumentos('marcar SEG-00004 nota «lo cifra el despliegue»')).toEqual(['marcar', 'SEG-00004', 'nota', 'lo cifra el despliegue'])
  expect(partirArgumentos('')).toEqual([])
  expect(partirArgumentos('""')).toEqual([''])
})

test('/seg-codigo: qué pide al motor', () => {
  expect(accionCodigo('')).toEqual({ motor: ['-Accion', 'analizar', '-Ruta', '.'], tiempo: 600_000 })
  expect(accionCodigo('estado')).toEqual({ motor: ['-Accion', 'estado', '-Ruta', '.'], tiempo: 60_000 })
  expect(accionCodigo('informe no-cumple')).toEqual({ motor: ['-Accion', 'informe', '-Ruta', '.', '-Filtro', 'no-cumple'], tiempo: 600_000 })
  expect(accionCodigo('informe')).toEqual({ motor: ['-Accion', 'informe', '-Ruta', '.', '-Filtro', 'completo'], tiempo: 600_000 })
  expect(accionCodigo('marcar seg-00001 N/A "no hay subidas"')).toEqual({
    motor: ['-Accion', 'marcar', '-Ruta', '.', '-Regla', 'SEG-00001', '-Resultado', 'N/A', '-Nota', 'no hay subidas'],
    tiempo: 600_000,
  })
  expect(accionCodigo('"D:\\Otro proyecto\\web"')).toEqual({ motor: ['-Accion', 'analizar', '-Ruta', 'D:\\Otro proyecto\\web'], tiempo: 600_000 })
  expect('ayuda' in accionCodigo('marcar SEG-00001')).toBe(true)
  expect('ayuda' in accionCodigo('ayuda')).toBe(true)
})

test('/seg-reglas: buscar va al motor y lo demás está en construcción', () => {
  expect(accionReglas('buscar contraseña')).toEqual({ motor: ['-Accion', 'buscar', '-Texto', 'contraseña'], tiempo: 60_000 })
  const a = accionReglas('nueva')
  expect('aviso' in a && a.aviso.includes('en construcción')).toBe(true)
})

test('orden del motor: PowerShell de Windows sin Bypass, pwsh en los demás', () => {
  const w = ordenMotor('C:\\mods\\seguridad\\', 'windows', ['-Accion', 'estado'], 'C:\\datos')
  expect(w).toEqual(['powershell.exe', '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'RemoteSigned', '-File', 'C:\\mods\\seguridad\\motor\\seg.ps1', '-Accion', 'estado', '-Datos', 'C:\\datos', '-Json'])
  expect(w.join(' ')).not.toContain('Bypass')
  expect(w.join(' ')).not.toContain('EncodedCommand')
  expect(ordenMotor('/opt/mods/seguridad', 'linux', ['-Accion', 'estado'])).toEqual(['pwsh', '-NoProfile', '-NonInteractive', '-File', '/opt/mods/seguridad/motor/seg.ps1', '-Accion', 'estado', '-Json'])
})

test('respuesta: el texto es para la persona y al modelo solo va la nota', () => {
  const r = respuesta({ exitCode: 0, stderr: '', stdout: json({ ok: true, texto: '✘ 2 no cumplen', contexto: 'SEG-00001 (NC): detalle en .seguridad/por-resolver.md' }) })
  expect(r).toEqual({ text: '✘ 2 no cumplen', context: ['SEG-00001 (NC): detalle en .seguridad/por-resolver.md'], isTextDisplayOnly: true })
  const sinNota = respuesta({ exitCode: 0, stderr: '', stdout: json({ ok: true, texto: '✔ todo bien', contexto: null }) })
  expect(sinNota).toEqual({ text: '✔ todo bien', isTextDisplayOnly: true })
})

test('respuesta: errores del motor y de la directiva de ejecución', () => {
  const e = respuesta({ exitCode: 1, stderr: '', stdout: json({ ok: false, error: 'No existe la carpeta D:\\x' }) })
  expect(e.text).toBe('No se pudo completar: No existe la carpeta D:\\x')
  expect(e.context).toBeUndefined()
  const p = respuesta({ exitCode: 1, stdout: '', stderr: 'File seg.ps1 cannot be loaded. The file is not digitally signed. (PSSecurityException)' })
  expect(p.text).toContain('directiva de ejecución')
  expect(p.text).toContain('No la saltes con Bypass')
})

test('/seg-codigo lanza el motor en la carpeta de la sesión y enseña su texto', async ($, on) => {
  const lanzados = motor(on, { stdout: json({ ok: true, accion: 'analizar', texto: 'Seguridad del código · demo\n✘ 1 no cumple', contexto: 'nota corta' }) })
  await arranca($)
  const r = await $.command.run({ command: 'seg-codigo', args: '' } as never)
  expect(r.text).toBe('Seguridad del código · demo\n✘ 1 no cumple')
  expect(r.context).toEqual(['nota corta'])
  expect(lanzados.length).toBe(1)
  expect(lanzados[0]!.argv[0]).toBe('powershell.exe')
  expect(lanzados[0]!.argv).toContain('C:\\mods\\seguridad\\motor\\seg.ps1')
  expect(lanzados[0]!.init?.cwd).toBe('D:\\Proyectos\\demo')
  expect(lanzados[0]!.init?.timeoutMs).toBe(600_000)
})

test('/seg-codigo ayuda no lanza el motor', async ($, on) => {
  const lanzados = motor(on, { stdout: '' })
  await arranca($)
  const r = await $.command.run({ command: 'seg-codigo', args: 'ayuda' } as never)
  expect(r.text).toContain('/seg-codigo marcar')
  expect(lanzados.length).toBe(0)
})

test('/seg-servidor está en construcción', async ($, on) => {
  const lanzados = motor(on, { stdout: '' })
  await arranca($)
  const r = await $.command.run({ command: 'seg-servidor', args: '' } as never)
  expect(r.text).toContain('en construcción')
  expect(lanzados.length).toBe(0)
})

test('si PowerShell no arranca, lo dice', async ($, on) => {
  motor(on, () => {
    throw new Error('spawn powershell.exe ENOENT')
  })
  await arranca($)
  const r = await $.command.run({ command: 'seg-codigo', args: 'estado' } as never)
  expect(r.text).toContain('No se pudo completar')
})
