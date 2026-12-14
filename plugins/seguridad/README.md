# seguridad

Analiza la seguridad del código de un proyecto contra reglas ampliables, sin
gastar tokens: el análisis lo hace un motor en PowerShell en tu PC y Claude solo
recibe, si algo falla, una línea que dice dónde está el detalle.

```
Seguridad del código · mi-web · 2026-12-14 16:32 · 7 reglas
✘ 2 no cumplen · ◌ 5 sin verificar

✘ SEG-00001 Subidas de ficheros seguras — 3 hallazgo(s)
   Subir.ashx.vb El punto de subida no comprueba la sesión ni la identidad de quien sube
   Subir.ashx.vb:8 Guarda los ficheros subidos dentro de la web
   … y 1 más

✘ SEG-00007 Consultas SQL con parámetros — 1 hallazgo(s)
   Consultas.vb:4 Valor metido entre comillas en el texto de la consulta

Detalle: D:\Proyectos\mi-web\.seguridad\por-resolver.md
```

## Comandos

| Comando | Qué hace |
| --- | --- |
| `/seg-codigo` | Analiza el proyecto de la carpeta actual |
| `/seg-codigo <ruta>` | Analiza otra carpeta |
| `/seg-codigo estado` | Resultado del último análisis, sin analizar |
| `/seg-codigo informe [filtro]` | Informe en `.seguridad/informes/`: `completo` (por defecto), `no-cumple`, `resueltos` o el nombre de una norma |
| `/seg-codigo marcar <regla> <C\|NC\|P\|N/A\|nota> "motivo"` | Falso positivo, excepción o nota; vale mientras la evidencia no cambie |
| `/seg-reglas buscar <texto>` | Busca reglas por texto, norma o identificador |
| `/seg-servidor` | En construcción: revisará IIS, permisos y cabeceras por HTTP |

Para corregir lo que sale, pídeselo a Claude en el chat («revisa por-resolver.md
y corrige la SEG-00001»): lee el detalle solo entonces.

## Resultados

Cada proyecto guarda los suyos en `.seguridad/` (añádelo a `.gitignore`: el mod
avisa si no está).

- `registro.tsv`: la historia, solo se añaden líneas. Columnas `fecha`,
  `regla`, `versión`, `antes`, `ahora`, `huella`, `detalle` y `quién`. Se anota
  el primer resultado de cada regla, cada cambio de resultado o de versión de
  la regla, una revalidación cada 6 meses, las marcas del usuario y una línea
  `*` por análisis.
- `por-resolver.md`: se rehace en cada análisis con lo que no cumple, hasta 20
  reglas y 10 evidencias por regla, y la corrección de cada una.
- `informes/AAAA-MM-DD[-filtro].md`: qué pasa, riesgo y prioridad, evidencia,
  corrección y cómo se comprueba. Son confidenciales: no los subas a ningún
  repositorio.

| Símbolo | Resultado |
| --- | --- |
| ✘ | No cumple |
| ◷ | Pendiente de comprobar (por ejemplo, en el servidor) |
| ? | No se pudo comprobar |
| ◌ | Sin verificar: no se ha detectado nada, pero la regla aún no está verificada para esa tecnología, así que no cuenta como «cumple» |
| ✔ | Cumple |
| – | No aplica |

Un «no cumple» de una regla en revisión se enseña como posible falso positivo.
Nunca sale el valor de un secreto: solo dónde está.

## Reglas

Una regla es un fichero `reglas/<ámbito>/<ID>.md` con una cabecera YAML y cuatro
apartados: «Qué pasa», «Riesgo y prioridad», «Qué debe conseguir la corrección»
y «Cómo se comprueba».

```yaml
---
título: Consultas SQL con parámetros
nivel: O                      # O obligatoria, C condicional, R recomendada, off
ámbito: [código]
aplica: [dotnet]              # todas, dotnet, vb, cs, dart, aspnet, webforms, aspnetcore, blazorwasm, flutter
origen: [ORG1 WEB-04, ASVS 5.0 V1.2]
estado: borrador              # borrador, verificada, en revisión, retirada
verificada_en: []             # pilas donde se ha validado: webforms-vb, dotnet-vb...
versión: 1
motor_mínimo: 0.1.0
comprobaciones:
  - id: valor-entre-comillas
    tipo: patron              # patron, ficheros, config o especial
    ficheros: ['*.vb', '*.cs']
    buscar: '…expresión regular…'
    mensaje: Valor metido entre comillas en el texto de la consulta
---
```

Tipos de comprobación:

- `patron`: líneas que cumplen `buscar` (y `y`, y no `no`) en `ficheros`;
  `modo: obligatorio` exige que aparezca. Ignora comentarios.
- `ficheros`: ficheros cuya ruta cumple `rutas` (`seguidos_git: si`, solo los
  que están en git; `excepto_protector: si`, salvo un `web.config` que protege
  su carpeta).
- `config`: atributos (`xpath`, `atributo`, `prohibido`, `esperado`,
  `si_falta`), cabeceras (`cabecera`, `contiene`, `o_cabecera`),
  `quitar_cabecera`, `verbo_denegado` y `extension_denegada` en las
  configuraciones que se publican: las variantes `Web.<entorno>.config` (si son
  transformaciones, aplicadas sobre `Web.config`) y solo `Web.config` si no hay
  variantes. Las de desarrollo (`Web.Debug.config`…) no cuentan.
- `especial`: lógica propia del motor (`subidas`, `rutas-datos`,
  `datos-en-web`, `secretos-config`, `secretos-en-web`, `huerfanos`,
  `compilado-sin-pagina`).

Una regla nueva o cambiada empieza en `borrador`: nunca da «cumple» hasta que se
valida en los dos sentidos (un caso que no cumple y uno que cumple) y pasa a
`verificada` con sus pilas en `verificada_en`.

### Reglas de un proyecto

En `<proyecto>/.seguridad/reglas/` (identificador recomendado `PRY-00001`).
Para desactivar una regla del mod en ese proyecto: un fichero con el mismo
identificador y solo `nivel: off`.

### Nombres de las normas

El campo `origen` puede usar un alias (`ORG1`) para no publicar el nombre de una
norma interna. Para ver el nombre real en los informes y buscarlo con
`/seg-reglas buscar`, crea `alias.tsv` en la carpeta de datos del mod
(`~/.claude/plugins/data/` + la carpeta del mod), una línea por alias:

```
ORG1	Nombre real de la norma
```

## PowerShell

En Windows, el mod lanza `powershell.exe -ExecutionPolicy RemoteSigned -File
motor/seg.ps1` (el PowerShell que trae el sistema); en macOS y Linux, `pwsh`. No
usa `Bypass` ni `-EncodedCommand`. Si una directiva de grupo impide ejecutar
scripts, el mod lo dice: la solución es firmar `motor/*.ps1` con un certificado
de confianza de la empresa o pedir una excepción para la carpeta del mod.

A mano, desde la carpeta del proyecto:

```
powershell -NoProfile -ExecutionPolicy RemoteSigned -File <mod>\motor\seg.ps1
powershell -NoProfile -ExecutionPolicy RemoteSigned -File <mod>\motor\seg.ps1 -Accion informe
```

## Pruebas

- `claude plugin test .`: los comandos y la respuesta del mod.
- `pwsh -NoProfile -File tests/motor.tests.ps1` (y con `powershell` 5.1): las
  reglas en los dos sentidos con los casos inventados de `tests/reglas/`, el
  registro, las marcas, los informes y que ningún secreto salga en la salida.

Los casos de prueba son inventados. Cada carpeta de caso lleva un fichero
`.seguridad-caso` con los hallazgos esperados, y el análisis de un proyecto se
salta esas carpetas.
