#!/usr/bin/env bash
# Gate de estilo del front: twig-cs-fixer sobre los .twig y ESLint sobre los .js/.jsx/.mjs cambiados
# en la rama, y reporta SOLO las violaciones en líneas cambiadas (lo legacy del resto del archivo
# no se reporta). Los errores fatales (sintaxis) se reportan siempre.
# Cada herramienta se usa solo si el proyecto ya la tiene (vendor/bin/twig-cs-fixer,
# node_modules/.bin/eslint + eslint.config.*); nunca la instala.
# Uso: front-lint-gate.sh  (desde la raíz del proyecto; FRONT_LINT_BASE=<ref> fuerza la base)
set -euo pipefail

DIR="$(dirname "$0")"
BASE=${FRONT_LINT_BASE:-$("$DIR"/base-ref.sh)} || { echo "❌ estilo front — sin rama base para comparar"; exit 1; }

TWIG=vendor/bin/twig-cs-fixer
ESLINT=node_modules/.bin/eslint
ESLINT_CFG=$(ls eslint.config.js eslint.config.mjs eslint.config.cjs eslint.config.ts 2>/dev/null | head -1 || true)
[ -x "$TWIG" ] || TWIG=
{ [ -x "$ESLINT" ] && [ -n "$ESLINT_CFG" ]; } || ESLINT=
[ -n "$TWIG$ESLINT" ] || { echo "⏭ estilo front — el proyecto no tiene twig-cs-fixer ni ESLint configurado"; exit 0; }

OUT=var/front-lint-gate
mkdir -p "$OUT"
SPECS=()
[ -n "$TWIG" ] && SPECS+=('*.twig')
[ -n "$ESLINT" ] && SPECS+=('*.js' '*.jsx' '*.mjs')
"$DIR"/changed-lines.sh "$BASE" "${SPECS[@]}" > "$OUT/changed.tsv"
[ -s "$OUT/changed.tsv" ] || { echo "✅ estilo front — sin .twig/.js cambiados"; exit 0; }

: > "$OUT/violations.tsv"   # archivo \t línea (0 = fatal, se reporta siempre) \t mensaje

if [ -n "$TWIG" ]; then
  mapfile -t files < <(cut -f1 "$OUT/changed.tsv" | grep '\.twig$' | sort -u)
  if [ ${#files[@]} -gt 0 ]; then
    cfg=$(ls .twig-cs-fixer.php .twig-cs-fixer.dist.php 2>/dev/null | head -1 || true)
    timeout 300 "$TWIG" lint ${cfg:+-c "$cfg"} -r github --no-cache "${files[@]}" > "$OUT/twig.log" 2>&1 || true
    # ::error file=X,line=N,col=C::msg  |  ::error file=X::msg (fatal, sin línea)
    sed -nE 's/^::error file=([^,:]+),line=([0-9]+)[^:]*::(.*)$/\1\t\2\ttwig: \3/p; s/^::error file=([^,:]+)::(.*)$/\1\t0\ttwig: \2/p' \
      "$OUT/twig.log" >> "$OUT/violations.tsv"
  fi
fi

if [ -n "$ESLINT" ]; then
  mapfile -t files < <(cut -f1 "$OUT/changed.tsv" | grep -E '\.(js|jsx|mjs)$' | sort -u)
  if [ ${#files[@]} -gt 0 ]; then
    rc=0
    timeout 300 "$ESLINT" -f json --no-warn-ignored "${files[@]}" > "$OUT/eslint.json" 2> "$OUT/eslint.log" || rc=$?
    [ "$rc" -le 1 ] || { echo "❌ estilo front — ESLint falló (exit $rc), ver $OUT/eslint.log"; tail -5 "$OUT/eslint.log"; exit 1; }
    root=$(pwd)
    jq -r --arg root "$root/" '.[] | (.filePath | ltrimstr($root)) as $f | .messages[]
      | [$f, (if .fatal then "0" else (.line | tostring) end), "eslint: \(.message) (\(.ruleId // "parse"))"] | join("\t")' \
      "$OUT/eslint.json" >> "$OUT/violations.tsv"
  fi
fi

# cruza violaciones con rangos cambiados
hits=$(awk -F'\t' '
  NR == FNR { lo[$1] = lo[$1] " " $2; hi[$1] = hi[$1] " " $3; next }
  {
    if ($2 == 0) { print $1 ": " $3; next }
    n = split(lo[$1], a, " "); split(hi[$1], b, " ")
    for (i = 1; i <= n; i++) if ($2 >= a[i] && $2 <= b[i]) { print $1 ":" $2 "  " $3; break }
  }' "$OUT/changed.tsv" "$OUT/violations.tsv" | sort -u)

if [ -n "$hits" ]; then
  echo "❌ estilo front — violaciones en líneas cambiadas:"
  printf '%s\n' "$hits" | head -50
  [ "$(printf '%s\n' "$hits" | wc -l)" -le 50 ] || echo "  … (lista completa en $OUT/violations.tsv)"
  exit 1
fi
echo "✅ estilo front — sin violaciones en líneas cambiadas"
