---
name: ub-mode-twig
description: Use when a Twig template is too large or hard to change (hundreds or thousands of lines, inline JS/CSS, repeated sections, near-identical twin templates), when the user asks to split, "desplazar", partir o achicar una plantilla Twig, or runs /ub-mode-twig.
---

# ub-mode-twig

Principios de ub-mode (Uncle Bob) aplicados a plantillas Twig. El objetivo es **partir una plantilla grande en piezas chicas sin cambiar el HTML que produce**. Se trabaja igual que en `/ub-mode-php`: primero que funcione, después que quede bien, en unidades chicas y verificables.

## 1. Medir antes de tocar

Mide el archivo y deja las cifras en el reporte. Esta es la línea base contra la que se compara el resultado.

| Métrica | Cómo medirla | Meta por archivo |
|---|---|---|
| Líneas | `wc -l` | ≤ 200 |
| JS embebido | líneas dentro de `<script>` | 0 (va a `assets/`) |
| CSS embebido | líneas dentro de `<style>` y `style=` | 0 en `<style>` |
| Cálculos en Twig | `{% set %}` con aritmética o `\|replace` sobre montos | 0 (va a PHP) |
| Duplicación | gemelas: `diff` contra plantillas parecidas; dentro del archivo: secciones con la misma estructura | una sola copia |

Las métricas se toman con estos comandos, no a ojo, y su salida va en el reporte (`T=<plantilla>`):

```bash
wc -l "$T"
awk '/<script/{f=1} f{n++} /<\/script>/{f=0} END{print n+0}' "$T"    # líneas de JS embebido
awk '/<style/{f=1} f{n++} /<\/style>/{f=0} END{print n+0}' "$T"      # líneas de CSS embebido
grep -nE '\{%-?\s*set\b' "$T" | grep -E '\|replace|\|number_format| [-+*/%] |\|round'   # cálculos en Twig: cada línea es un hallazgo
```

**Busca gemelas siempre.** Ejemplo: `arqueo.html.twig` frente a `arqueo_new.html.twig`. Si existe una gemela, las piezas extraídas se diseñan para que **ambas** las usen. Partir una sola deja la decisión duplicada.

## 2. Elegir el mecanismo por pieza

| La pieza es… | Mecanismo |
|---|---|
| Fragmento de HTML con datos propios | `{% include '_x.html.twig' with {…} only %}`: las entradas se declaran, sin heredar todo el contexto |
| La misma estructura repetida con datos distintos (sección cantidad/efectivo/adjunto, fila de denominación) | `{% macro %}` o `{% embed %}` con `block` para las partes que varían. **Una sola** copia, N llamadas |
| Pieza de UI reutilizable con props, si el proyecto tiene `symfony/ux-twig-component` | Twig Component (`<twig:Nombre … />`) |
| Zona que el layout declara (`head_stylesheets`, `javascripts`) | `block` en el padre; dentro de él, el `include` |
| JS de comportamiento | archivo en `assets/` o controller Stimulus; los datos de Twig pasan por `data-*`, no por `{{ }}` dentro del JS |
| Cálculo de totales o lógica de negocio | PHP: FormType, controlador o `AbstractExtension`. Nunca un partial con los mismos `set` |

Si dudas entre `include` y `macro`: hay repetición → `macro`/`embed`; no la hay → `include ... only`.

## 3. Trampas que rompen el HTML sin dar error

- **Alcance:** un `set` dentro de un `include`/`macro` no sale de él. Antes de mover un bloque, `grep` cada variable que define y cada variable que usa.
- **Formularios:** un campo se marca como renderizado la primera vez que se dibuja. Si un `include` cambia el orden o deja de renderizar un campo, `form_end()`/`form_rest()` lo dibuja al final, duplicado u oculto. Los campos deben salir en el mismo orden y una sola vez.
- **`form_theme`:** se aplica a la vista del form, no al archivo. Debe ejecutarse antes del primer `include` que dibuja campos.
- **Macros:** no ven el contexto. Todo lo que usan se pasa como argumento, incluido el `form`.
- **Orden de scripts:** si un script usa una función definida en otro, se conserva el orden de carga.
- **Ids y bugs existentes:** se conservan tal cual (ids duplicados, typos). Partir no es arreglar; cada arreglo va en su propio commit.

## 4. La palanca: diff del HTML renderizado

Antes del primer cambio, construye la herramienta que compara el HTML de antes y de después:

1. Un `WebTestCase` (o script) que hace `loginUser()` y un GET a la ruta real, y guarda `$client->getResponse()->getContent()` en `var/twig-split/<caso>.html`. Hay que guardar los tokens CSRF y los ids aleatorios normalizados.
2. Cubre los **casos que cambian ramas** de la plantilla: modo edición sí/no, con borrador y sin borrador, y los estados del workflow que muestran botones distintos.
3. Corre la herramienta antes de tocar nada; esa es la línea base. Después de **cada** extracción, `diff -w` contra la base debe quedar vacío. Corre también `php bin/console lint:twig <dir>`.

Sin esta herramienta no hay refactor: se decide a ojo.

## 5. Orden de trabajo (un commit por paso, cada uno con diff vacío)

1. Herramienta de diff y línea base.
2. CSS y JS a `assets/` (el riesgo más bajo).
3. Modales y bloques autocontenidos → `include ... only`.
4. Secciones repetidas → una `macro`/`embed`, usada también por la gemela.
5. Cálculos en `set` → PHP, con test de la función nueva. Este paso **sí** cambia código: va en un commit propio y con su test.
6. El padre queda con `extends`, los `block` y las llamadas. Mide otra vez y reporta antes → después.

## Errores comunes

| Error | Corrección |
|---|---|
| Un partial por sección copiando la misma estructura | Una macro o embed y N llamadas |
| `include` sin `only` | Declarar las entradas con `with {…} only` |
| Mover el `<script>` a un partial `.twig` | Moverlo a `assets/`; un partial deja el JS igual de imposible de probar |
| Partir solo una de dos gemelas | Diseñar las piezas para ambas |
| Verificar «abriendo la página» | Diff del HTML renderizado por caso |
| Arreglar bugs mientras se parte | Commit aparte, después de que el diff quede vacío |
