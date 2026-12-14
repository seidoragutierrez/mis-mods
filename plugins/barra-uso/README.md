# barra-uso

Status line para Claude Code en una sola línea: modelo y esfuerzo, contexto,
ventanas de uso de 5 h y 7 días con barras, y coste de la conversación.

```
[Opus 5.5 high]  ctx █░░░░░░░░░ 13%  5h ███░│░░░░░ 29%  7d ████░│░░░░ 44%  $3.07
[Opus 5.5 max]  ctx ███████░░░ 72%  5h █████████│ 92% 09:50  7d █████│███░ 86% jue 16h  $8.40
```

(Las barras son espacios con color de fondo; aquí, █ relleno, ░ pista y │ la
marca del tiempo transcurrido de la ventana, como en `/usage`.)

- `[Modelo esfuerzo]`: corchetes en gris, el nombre y la versión del modelo en
  negrita, el esfuerzo en lila. Segmentos separados por dos espacios.
- Barras de 10 celdas para ctx (`used_percentage`), 5h y 7d. Normal por debajo
  del 70 %, aviso desde el 70 % y crítico desde el 85 %: el color cambia en la
  barra y el %, las etiquetas siempre en gris.
- 5h y 7d llevan la marca «│» del tiempo transcurrido de la ventana y, desde el
  70 %, la hora de reinicio en gris («HH:MM» si es antes de 24 h; si no, «jue 16h»).
- Se redibuja cada minuto para que avance la marca.
- Varias sesiones abiertas: cada una publica sus límites de 5h y 7d en el
  almacén del mod (común a todas) y relee los de las demás cada 15 s, así que
  una sesión parada no se queda con un % viejo. Por ventana gana la más nueva
  y, en la misma ventana, el % más alto.
- Se adapta al ancho: quita el coste, el 7d y el ctx (nunca si están en aviso o
  crítico).
- Conversaciones: solo cuenta el cambio de `session_id`. `/clear` (id nuevo)
  reinicia el contexto y el coste ($0.00; si Claude Code ya reinicia su total,
  nunca sale negativo). `/resume` (vuelve un id ya visto) recupera el coste de
  esa conversación y sigue sumando. `/compact` no reinicia nada.

Pruebas: `claude plugin test .` (normal, alertas, ancho, `/effort`, `/clear`,
`/compact`, `/resume`).

Modelo y esfuerzo salen del JSON de la status line (`.model.display_name` y
`.effort.level`) en cada dibujado: el comando `statusLine`
(`statusline.sh`, en esta carpeta, solo con bash) los añade a su salida en una
secuencia OSC invisible (`ESC ] 7701 ; barra-uso ; {"m":…,"e":…} ESC \`).
Sin ese comando el resto de la línea funciona y el modelo no se muestra. Si el
mod está desactivado, `statusline.sh` pinta una línea de reserva: `[Opus 5.5 high]`. El mod
sustituye la salida del comando. Los umbrales y colores están al principio de
`hooks/register.ts`.

## Instalación

```
/plugin install barra-uso --marketplace seidoragutierrez/mis-mods
```

Eso instala el mod; la status line necesita además el comando `statusline.sh`
en `settings.json`. El [README del marketplace](../../README.md) tiene un
instalador de una línea para Windows que lo hace todo.

El coste que muestra es una estimación de Claude Code, no la factura.
