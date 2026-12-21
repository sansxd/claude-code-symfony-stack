#!/usr/bin/env bash
# PostToolUse Write|Edit|MultiEdit:
#  .php
#   1. registra el archivo para que stop-phpstan.sh lo analice al final del turno
#   2. aplica php-cs-fixer solo si el archivo es nuevo o ya cumplía el estándar en HEAD
#      (evita reformatear archivos legacy enteros y ensuciar el diff del ticket)
#  .twig / .js / .jsx / .mjs — mismo criterio, con twig-cs-fixer / ESLint si el proyecto los tiene;
#   lo que el fixer no arregla solo se devuelve como contexto (el archivo cumplía, así que lo metió la edición)
input=$(cat)
f=$(jq -r '.tool_response.filePath // .tool_input.file_path // empty' <<<"$input")
sid=$(jq -r '.session_id // "nosession"' <<<"$input")

[ -n "$f" ] && [ -f "$f" ] || exit 0
case "$f" in */vendor/*|*/node_modules/*|*/var/*|*/public/build/*) exit 0 ;; esac
case "$f" in *.min.js) exit 0 ;; esac
case "$f" in *.php) kind=php ;; *.twig) kind=twig ;; *.js|*.jsx|*.mjs) kind=js ;; *) exit 0 ;; esac

# raíz del proyecto = primer directorio hacia arriba con composer.json (la sesión puede estar abierta fuera del proyecto)
root=$(dirname "$f")
while [ "$root" != "/" ] && [ ! -f "$root/composer.json" ]; do root=$(dirname "$root"); done
[ "$root" != "/" ] || exit 0

# ¿el archivo es nuevo o cumplía en HEAD? $1 = comando que lee el contenido de HEAD por stdin (exit 0 = cumple)
was_compliant() {
  git ls-files --error-unmatch -- "$rel" >/dev/null 2>&1 || return 0
  git show "HEAD:$rel" 2>/dev/null | "$@" >/dev/null 2>&1
}
report() {   # $1 = violaciones restantes, una por línea
  [ -n "$1" ] || return 0
  jq -n --arg f "$f" --arg m "$1" '{hookSpecificOutput: {hookEventName: "PostToolUse",
    additionalContext: ("Estilo en " + $f + " (archivo nuevo o que cumplía antes de la edición: lo metió esta edición, corregir):\n" + $m)}}'
}

if [ "$kind" != php ]; then
  cd "$root" || exit 0
  rel=${f#"$root"/}
  if [ "$kind" = twig ]; then
    tool=vendor/bin/twig-cs-fixer
    [ -x "$tool" ] || exit 0
    cfg=$(ls .twig-cs-fixer.php .twig-cs-fixer.dist.php 2>/dev/null | head -1)
    tmp=$(mktemp -d)
    lint_head() { cat > "$tmp/$(basename "$rel")"; "$tool" lint ${cfg:+-c "$cfg"} --no-cache -r null "$tmp/$(basename "$rel")"; }
    was_compliant lint_head || { rm -rf "$tmp"; exit 0; }
    rm -rf "$tmp"
    "$tool" fix ${cfg:+-c "$cfg"} --no-cache -r null "$f" >/dev/null 2>&1
    report "$("$tool" lint ${cfg:+-c "$cfg"} --no-cache -r github "$f" 2>/dev/null \
      | sed -nE 's/^::error file=[^,:]+,line=([0-9]+)[^:]*::(.*)$/línea \1: \2/p; s/^::error file=[^,:]+::(.*)$/\1/p' | head -10)"
  else
    tool=node_modules/.bin/eslint
    [ -x "$tool" ] && [ -n "$(ls eslint.config.js eslint.config.mjs eslint.config.cjs eslint.config.ts 2>/dev/null)" ] || exit 0
    was_compliant "$tool" --stdin --stdin-filename "$rel" || exit 0
    "$tool" --fix --no-warn-ignored "$f" >/dev/null 2>&1
    report "$("$tool" -f json --no-warn-ignored "$f" 2>/dev/null \
      | jq -r '.[].messages[] | "línea \(.line): \(.message) (\(.ruleId // "parse"))"' 2>/dev/null | head -10)"
  fi
  exit 0
fi

state="$HOME/.claude/hooks/state"
mkdir -p "$state"
grep -qxF "$f" "$state/$sid.php-files" 2>/dev/null || echo "$f" >> "$state/$sid.php-files"

# aviso de sentencias de debug olvidadas (dd, dump, var_dump, die, ray); ignora comentarios
# y llamadas a métodos como Yaml::dump() o $x->dump()
debug=$(grep -nE '(^|[^>:$[:alnum:]_])(dd|dump|var_dump|die|ray)[[:space:]]*\(' "$f" 2>/dev/null \
  | grep -vE '^[0-9]+:[[:space:]]*(//|#|\*|/\*)' | grep -vE 'function[[:space:]]+(dd|dump|ray)' | head -5)
if [ -n "$debug" ]; then
  jq -n --arg f "$f" --arg m "$debug" '{hookSpecificOutput: {hookEventName: "PostToolUse",
    additionalContext: ("Sentencias de debug en " + $f + " — quitarlas antes de comitear:\n" + $m)}}'
fi

cd "$root" || exit 0
fixer=vendor/bin/php-cs-fixer
[ -x "$fixer" ] || exit 0
rel=${f#"$root"/}

if git ls-files --error-unmatch -- "$rel" >/dev/null 2>&1; then
  tmp=$(mktemp -d)
  git show "HEAD:$rel" > "$tmp/$(basename "$rel")" 2>/dev/null || { rm -rf "$tmp"; exit 0; }
  "$fixer" fix --dry-run --using-cache=no --quiet "$tmp/$(basename "$rel")" >/dev/null 2>&1
  compliant=$?
  rm -rf "$tmp"
  [ "$compliant" -eq 0 ] || exit 0
fi

"$fixer" fix --quiet "$f" >/dev/null 2>&1
exit 0
