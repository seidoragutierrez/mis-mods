# mis-mods

[![Comprobar](https://github.com/seidoragutierrez/mis-mods/actions/workflows/comprobar.yml/badge.svg)](https://github.com/seidoragutierrez/mis-mods/actions/workflows/comprobar.yml)

Marketplace propio de mods para Claude Code.

| Mod | Qué hace |
| --- | --- |
| [barra-uso](plugins/barra-uso) | Status line en una línea: modelo y esfuerzo, barras de contexto y de las ventanas de 5h y 7d con la marca del tiempo, y coste de la conversación |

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

## Desinstalar

En PowerShell:

```
irm https://raw.githubusercontent.com/seidoragutierrez/mis-mods/main/desinstalar.ps1 | iex
```

Quita el mod y el marketplace y devuelve la status line que tenías antes de
instalarlo (o la quita, si no había ninguna). Si la cambiaste después, no la
toca. Guarda antes una copia de `settings.json`.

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

1. Cambia el mod en `plugins/barra-uso/`.
2. Sube `version` en `plugins/barra-uso/.claude-plugin/plugin.json` (es el
   único sitio donde está).
3. Comprueba: `claude plugin validate .`, `claude plugin validate plugins/barra-uso`
   y `claude plugin test plugins/barra-uso`.
4. Haz commit y push. GitHub repite esas comprobaciones en cada push
   (`.github/workflows/comprobar.yml`) y marca en rojo si algo falla.
