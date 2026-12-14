# mis-mods

[![Comprobar](https://github.com/seidoragutierrez/mis-mods/actions/workflows/comprobar.yml/badge.svg)](https://github.com/seidoragutierrez/mis-mods/actions/workflows/comprobar.yml)

Marketplace propio de mods para Claude Code.

| Mod | Qué hace |
| --- | --- |
| [barra-uso](plugins/barra-uso) | Status line en una línea: modelo y esfuerzo, barras de contexto y de las ventanas de 5h y 7d con la marca del tiempo, y coste de la conversación |
| [seguridad](plugins/seguridad) | Analiza la seguridad del código contra reglas ampliables con `/seg-codigo`, sin gastar tokens; registro, «por resolver» e informes por proyecto |

## Instalación en un PC

Hace falta Claude Code. El instalador pone Git Bash en Windows si falta, añade
este marketplace, instala `barra-uso` para todos los proyectos y configura la
status line en `~/.claude/settings.json` (guardando antes una copia).
`statusline.sh` solo necesita bash: nada de jq.

En Windows, abre PowerShell y pega:

```
irm https://raw.githubusercontent.com/seidoragutierrez/mis-mods/main/instalar.ps1 | iex
```

Se puede repetir: sirve para actualizar. En macOS o Linux, sigue los pasos «A
mano» de abajo.

Después, reinicia Claude Code o escribe `/reload-plugins`.

### A mano

```
claude plugin marketplace add seidoragutierrez/mis-mods
claude plugin install barra-uso@mis-mods --scope user
```

y en `~/.claude/settings.json`:

```json
"statusLine": {
  "type": "command",
  "command": "bash ~/.claude/plugins/marketplaces/mis-mods/plugins/barra-uso/statusline.sh",
  "padding": 0
}
```

`statusline.sh` solo necesita bash (en Windows, Git Bash, que ya usa Claude Code).

El mod `seguridad` no lo pone el instalador. Para añadirlo:

```
claude plugin install seguridad@mis-mods --scope user
```

Necesita PowerShell (en Windows viene con el sistema; en macOS y Linux, `pwsh`).

## Desinstalar

En PowerShell:

```
irm https://raw.githubusercontent.com/seidoragutierrez/mis-mods/main/desinstalar.ps1 | iex
```

Quita el mod y el marketplace y devuelve la status line que tenías antes de
instalarlo (o la quita, si no había ninguna). Si la cambiaste después, no la
toca. Guarda antes una copia de `settings.json`.

### Desinstalar a mano

1. Desinstala el mod y quita el marketplace:

   ```
   claude plugin uninstall barra-uso@mis-mods
   claude plugin marketplace remove mis-mods
   ```

2. Abre `~/.claude/settings.json` (en Windows,
   `%USERPROFILE%\.claude\settings.json`) y borra el bloque
   `"statusLine": { … }`. Si antes tenías otra status line, cópiala de
   `settings.json.antes-mis-mods-<fecha>`, en la misma carpeta: es la copia que
   guardó el instalador. Sin este paso, la status line queda apuntando a un
   script que ya no existe y se ve vacía.
3. Reinicia Claude Code o escribe `/reload-plugins`.

### Quitar solo una versión antigua

Tras actualizar, la carpeta de la versión anterior puede quedarse en la caché.
Mira cuál está en uso con `claude plugin list` (línea `Version:` debajo de
`barra-uso@mis-mods`) y borra las demás, nunca esa. En PowerShell:

```
ls "$HOME\.claude\plugins\cache\mis-mods\barra-uso"
Remove-Item -Recurse "$HOME\.claude\plugins\cache\mis-mods\barra-uso\1.4.1"
```

### Si tienes una versión vieja

Las versiones anteriores a la 1.4.2 no se actualizan solas: las 1.3.x y
anteriores se instalaban desde una carpeta local (`barra-uso@barra-uso`), y las
1.4.0 y 1.4.1 se instalaban sin actualización automática. Basta con ejecutar
una vez el instalador, sea cual sea la versión. En PowerShell:

```
irm https://raw.githubusercontent.com/seidoragutierrez/mis-mods/main/instalar.ps1 | iex
```

y reinicia Claude Code. Quita la instalación antigua si la hay, deja la última
versión y activa la actualización automática: a partir de ahí las versiones
nuevas llegan solas. Si venías de una 1.3.x, después puedes borrar la carpeta
`~/.claude/mods/barra-uso`.

## Actualizar

Claude Code no actualiza solo los marketplaces de terceros salvo que se le
pida. El instalador lo pide (`"autoUpdate": true` en la declaración de
`mis-mods` dentro de `extraKnownMarketplaces`, en `~/.claude/settings.json`),
así que la versión nueva llega al abrir Claude Code. Las sesiones con
`claude -p` no actualizan. Para forzarlo:

```
claude plugin marketplace update mis-mods
claude plugin update barra-uso@mis-mods
```

y `/reload-plugins`.

## Publicar una versión nueva

1. Cambia el mod en `plugins/<mod>/`.
2. Sube `version` en `plugins/<mod>/.claude-plugin/plugin.json` (es el
   único sitio donde está).
3. Comprueba: `claude plugin validate .`, `claude plugin validate plugins/<mod>`
   y `claude plugin test plugins/<mod>`. En `seguridad`, también
   `pwsh -NoProfile -File plugins/seguridad/tests/motor.tests.ps1`.
4. Haz commit y push. GitHub repite esas comprobaciones en cada push
   (`.github/workflows/comprobar.yml`) y marca en rojo si algo falla. También
   si cambia algo del mod (salvo sus tests y los `.md` de su carpeta raíz, como
   el README) y la versión no sube: sin versión nueva, el cambio no llega a los
   PC que ya lo tienen. Las reglas de `seguridad` son `.md` en subcarpetas y sí
   cuentan.

## Licencia

MIT: puedes usarlo, copiarlo y modificarlo libremente, manteniendo el aviso de
`LICENSE`.
