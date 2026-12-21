---
paths:
  - "**/templates/**"
  - "**/assets/**"
---

# Convenciones Twig / Symfony UX / JavaScript

**Alcance de la regla:** se carga bajo demanda al tocar `templates/**`, `assets/**`.

## Twig — cero lógica de negocio
- Las plantillas renderizan datos ya preparados por el controlador/servicio. Si una plantilla necesita un `if` con más de una condición de negocio, esa lógica debería vivir en el controlador o en una extensión Twig (`AbstractExtension`), no en la plantilla.
- `|raw` solo tras sanitización explícita y documentada — es el vector de XSS más común en proyectos Symfony.

## Pipeline de assets — uno solo por proyecto
Symfony 6.4, 7.4 y 8 soportan tanto Webpack Encore como AssetMapper. **Confirma cuál usa el proyecto antes de escribir una sola línea de asset** (`importmap.php` existe → AssetMapper; `webpack.config.js` existe → Encore). Nunca introduzcas el otro sin que el usuario lo pida explícitamente — mezclar ambos duplica el build y rompe el caché de producción.

## jQuery existente (proyectos legacy)
- Comportamiento **nuevo**: Stimulus, si el proyecto ya lo tiene (`assets/controllers/`).
- Al tocar un script jQuery que ya existe, sigue su estilo para el cambio pedido. Si el script es **chico y autocontenido** — un solo comportamiento, ~50 líneas o menos, sin plugins jQuery (DataTables, select2, datepicker…) y sin globales que usen otros scripts —, **recomienda** pasarlo a un controller Stimulus en el reporte, con el archivo y el porqué en una línea. No lo migres sin acuerdo: la conversión va como tarea aparte o si el usuario la aprueba.
- Lo grande o acoplado a plugins jQuery se queda en jQuery; no lo recomiendes.

## Stimulus
- Un controller por responsabilidad — si un controller Stimulus supera ~100 líneas o mezcla dos comportamientos no relacionados, divídelo.
- `static targets`/`static values` para leer del DOM, nunca `querySelector` disperso dentro del controller.
- Sin dependencia de jQuery ni manipulación directa del DOM fuera de los targets declarados.
- Un controller aumenta HTML ya existente, no lo genera — si te encuentras construyendo DOM a mano dentro de un controller, esa responsabilidad pertenece a un TwigComponent o LiveComponent, no a Stimulus.
- Si `connect()` añade listeners, timers o instancias de librerías externas, `disconnect()` debe removerlos — sin esto, cada navegación Turbo (que no recarga la página) acumula listeners fantasma de la instancia anterior.
- Con Turbo Drive, `connect()` puede ejecutarse **más de una vez** para el mismo controller (no asumas ciclo de vida de SPA de un solo montaje).
- Values y action params siempre llegan como string desde el DOM: `""` no se castea a `false` en un value `Boolean`, un `data-*-value` con JSON malformado falla en silencio, y un action param `"123"` nunca es `123` — castea explícitamente en el controller.
- Un controller anidado (hijo) bloquea el acceso del controller padre a los targets declarados dentro del scope del hijo — si el padre necesita ese elemento, decláralo como target propio, no dependas del scope del hijo.
- **Lazy loading:** si el controller se usa en pocas vistas (widget pesado y poco frecuente — editor WYSIWYG, date picker, mapa), márcalo lazy para no descargar su JS en páginas donde no aparece:
  - **AssetMapper** (`symfony/stimulus-bundle`): agrega `/* stimulusFetch: 'lazy' */` como primera línea literal del archivo, antes de cualquier `import`.
  - **Webpack Encore** (`@symfony/stimulus-bridge`): marca `"fetch": "lazy"` en la entrada correspondiente de `assets/controllers.json`, no un comentario en el archivo.
  - No lo apliques a controllers que aparecen en casi todas las vistas (navbar, layout base) — ahí el roundtrip de dynamic import solo agrega latencia sin ahorrar nada.

## Turbo
- Redirect tras un POST debe responder **303** (`See Other`), no 302 — con 302 Turbo puede reenviar el método original y duplicar la acción.
- Errores de validación de formulario responden **422**, nunca 200 — un 200 con el form re-renderizado hace que Turbo lo trate como éxito y no actualice el DOM correctamente.

## Twig Component vs Live Component — criterio de decisión
- **Antes de editar** un Live Component (`#[AsLiveComponent]`, `data-model`, `data-live-*`) o Turbo (`<turbo-frame>`, `<turbo-stream>`, `data-turbo-*`), invoca el skill `live-component` o `turbo`: sus gotchas (`LiveArg`, `initialFormData`, `emitUp`, frames y streams) viven ahí, no en esta regla.
- **TwigComponent**: renderiza una sola vez en el servidor, sin re-render tras interacción del usuario. Úsalo para presentación estática (botones, cards, alerts, badges).
- **LiveComponent**: re-renderiza vía AJAX cuando el usuario interactúa. Úsalo solo cuando el componente necesita reaccionar a cambios de datos o acciones — el costo de un roundtrip AJAX no se justifica para algo puramente visual.
- No uses LiveComponent para interactividad puramente client-side (toggle de un menú, animación) — ahí Stimulus solo es más simple y no paga el costo de un roundtrip AJAX.

## Formularios
- Usa `form_start()/form_end()` y los helpers de tema de formulario de Symfony — no reconstruyas manualmente el HTML de un `FormType` ya generado por el framework.
- Todo formulario que muta estado lleva protección CSRF activa (por defecto en el componente Form; no la desactives salvo justificación explícita revisada por `adversarial`).

## CSS
- Sigue la convención ya presente en el proyecto (BEM, utility-first, o CSS Modules vía Encore) — no mezcles convenciones dentro del mismo componente.
