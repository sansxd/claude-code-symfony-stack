---
paths:
  - "**/settings.json"
  - ".claude/settings.local.json"
---

# Hooks — Detalle Técnico

**Alcance de la regla:** se carga bajo demanda al editar `~/.claude/settings.json`, `.claude/settings.json` de proyecto, o al escribir hooks nuevos.

## Ubicaciones

- **Hooks de proyecto:** `.claude/settings.json`
- **Hooks de usuario:** `~/.claude/settings.json`
- **Servidores MCP:** `.mcp.json` en la raíz del proyecto — NUNCA en `settings.json`

## Convenciones de salida

- `exit 2` + stderr → bloquea la llamada a la herramienta
- `exit 0` → continúa
- Cualquier otro código no-cero → se trata como bloqueo, con stderr mostrado

## Hooks clave recomendados para este stack

### PostToolUse (Edit | Write) — autoformateo
- `.php` → `vendor/bin/php-cs-fixer fix <archivo>`
- `.js` → `npx prettier --write <archivo>` (si el proyecto usa Prettier)
- Se dispara automáticamente tras cada Edit/Write; mantiene los commits limpios de estilo.

### PostToolUse (Bash) — comprimir salida verbosa de build
Filtra con `grep -E "(ERROR|error|WARNING|FAIL)" | head -200` antes de que Claude la lea. Evita que un log de build de 10K líneas contamine el contexto.

### PreToolUse (Bash) — bloquear push forzado y bucles destructivos
`hooks/pre-bash-guard.sh` responde `permissionDecision: "deny"` ante `git push` con `--force*`, `-f` (también agrupado, ej. `-uf`) o refspec con `+`, y ante bucles `for` con `rm -rf` / `git reset --hard` / `git clean -f`. El bypass requiere solicitud explícita del usuario. Los casos viven en `tests/pre-bash-guard.cases` (`tests/run.sh`); todo cambio al guard agrega su caso.

### Patrón de auto-fix en pre-push
Si el hook de pre-push falla en PHP-CS-Fixer/PHPStan:

1. Corre el fixer y PHPStan solo sobre los `.php` de la rama (mismo criterio que `validate`):
   ```bash
   S=$( [ -d .claude/scripts ] && echo .claude/scripts || echo ~/.claude/scripts )
   FILES=$(git diff --name-only --diff-filter=d "$("$S"/base-ref.sh)" -- '*.php')
   printf '%s\n' "$FILES" | grep . | xargs -r vendor/bin/php-cs-fixer fix --path-mode=intersection \
         --config="$(ls .php-cs-fixer.php .php-cs-fixer.dist.php 2>/dev/null | head -1)"
   printf '%s\n' "$FILES" | grep . | xargs -r timeout 580 vendor/bin/phpstan analyse --no-progress --memory-limit=1G
   ```
   Si el hook falla por archivos que la rama no tocó, avisa en vez de reformatearlos: eso es deuda previa y va en su propia tarea.
2. Re-stage solo los archivos que modificó el fixer (los que lista su salida), nunca `git add .` — así no se cuelan archivos sin trackear ni cambios a medio hacer
3. Comitea el fix de formato como commit separado
4. Reintenta `git push`

Nunca `--no-verify` salvo que el usuario lo pida explícitamente.

### Stop hook — gate de verificación
Script de verificación que bloquea el fin de turno hasta que pasa. El gate más fuerte para corridas desatendidas — evita que Claude declare completitud mientras los validadores siguen fallando.

## Permisos recomendados — proteger secretos de producción

En `permissions.deny` de `~/.claude/settings.json`:

```json
"Read(**/.env.prod.local)",
"Read(**/.env.staging.local)",
"Read(**/.env.local.php)",
"Read(**/config/secrets/prod/*.decrypt.private.php)",
"Read(**/config/secrets/staging/*.decrypt.private.php)"
```

- Bloquea solo lo que apunta a staging/producción: overrides `.env.<prod|staging>.local`, `.env.local.php` (`composer dump-env prod`) y las claves privadas del Secrets Vault de esos entornos.
- `.env`, `.env.local`, `.env.dev.local`, `.env.test.local` y el vault de `dev` siguen legibles — son config de desarrollo local y el agente los necesita para diagnosticar (DSN de MySQL/Redis/RabbitMQ locales).
- Claude Code no distingue entornos: el filtro es por nombre de archivo. Si un `.env.local` contiene credenciales reales de producción, el problema es ese archivo — muévelas al vault de `prod`.
- `deny` sobre `Read` no cubre `cat`/`grep` vía Bash — es una barrera contra lecturas accidentales, no un sandbox.
- Sintaxis: `Bash(php *)`, nunca `php:*` suelto (no es válido en Claude Code).

## Recetas de automatización (headless)

- `claude -p "prompt"` — no interactivo, para CI/cron/scripts
- `claude -p "..." --output-format stream-json --verbose` — JSON en streaming para pipelines
- `claude -p "..." --allowedTools "Edit,Bash(git commit *)"` — permisos acotados para corridas por lote
- `claude --permission-mode auto -p "..."` — seguridad por clasificador para corridas desatendidas (bloquea escalamiento de alcance)

## Regla de higiene de CLAUDE.md

Mantenlo corto — archivos abultados causan que se ignoren reglas. Para cada línea: "¿Quitar esto causaría errores?" Si no, córtala.

- `@ruta/al/archivo` dentro de CLAUDE.md carga ese archivo al contexto (útil para docs compartidos por el equipo)
- `CLAUDE.local.md` en la raíz del proyecto = overrides personales, nunca comiteado (agrégalo a `.gitignore`)
- Reglas específicas de dominio → `.claude/rules/` con patrones `paths:` (solo cargan cuando se tocan archivos que calzan)

## Ubicación de skills

`.claude/skills/<nombre>/SKILL.md` — conocimiento de dominio cargado bajo demanda, no en cada sesión. Se aplica automáticamente cuando es relevante, o se invoca con `/nombre-skill`.

**Prefiere skills sobre agregar a CLAUDE.md** para conocimiento que solo se necesita a veces.
