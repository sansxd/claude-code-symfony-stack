#!/usr/bin/env bash
# Gate de PHPStan estricto para código nuevo: analiza los .php cambiados en src/ con la config del
# proyecto (y su baseline) a nivel más alto + opciones estrictas del core, y reporta SOLO los errores
# en líneas cambiadas. No toca el baseline ni la config del proyecto: la config estricta es temporal
# (var/phpstan-strict-gate/) y usa su propia caché para no invalidar la del PHPStan normal.
# Si el proyecto ya tiene phpstan/phpstan-strict-rules (sin extension-installer), lo incluye.
# Uso: phpstan-strict-gate.sh  (desde la raíz del proyecto)
#   PHPSTAN_STRICT_BASE=<ref>   fuerza la base   ·   PHPSTAN_STRICT_LEVEL=<n> nivel (default 8)
#   PHPSTAN_STRICT_MEMORY=<m>   memory_limit (default 2G)
set -euo pipefail

DIR="$(dirname "$0")"
LEVEL=${PHPSTAN_STRICT_LEVEL:-8}
MEMORY=${PHPSTAN_STRICT_MEMORY:-2G}
BASE=${PHPSTAN_STRICT_BASE:-$("$DIR"/base-ref.sh)} || { echo "❌ PHPStan estricto — sin rama base para comparar"; exit 1; }

[ -x vendor/bin/phpstan ] || { echo "⏭ PHPStan estricto — el proyecto no tiene PHPStan"; exit 0; }
PROJECT_CFG=$(ls phpstan.neon phpstan.neon.dist phpstan.dist.neon 2>/dev/null | head -1 || true)
[ -n "$PROJECT_CFG" ] || { echo "⏭ PHPStan estricto — el proyecto no tiene config de PHPStan"; exit 0; }

OUT="$(pwd)/var/phpstan-strict-gate"
mkdir -p "$OUT/cache"
"$DIR"/changed-lines.sh "$BASE" > "$OUT/changed.tsv"
[ -s "$OUT/changed.tsv" ] || { echo "✅ PHPStan estricto — sin .php cambiados en src/"; exit 0; }
mapfile -t files < <(cut -f1 "$OUT/changed.tsv" | sort -u)

STRICT_RULES=
if [ -f vendor/phpstan/phpstan-strict-rules/rules.neon ] && [ ! -d vendor/phpstan/extension-installer ]; then
  STRICT_RULES="    - $(pwd)/vendor/phpstan/phpstan-strict-rules/rules.neon"
fi
cat > "$OUT/strict.neon" <<EOF
includes:
    - $(pwd)/$PROJECT_CFG
$STRICT_RULES
parameters:
    tmpDir: $OUT/cache
    reportUnmatchedIgnoredErrors: false
    checkUninitializedProperties: true
    checkTooWideReturnTypesInProtectedAndPublicMethods: true
    checkBenevolentUnionTypes: true
EOF

rc=0
timeout 580 php -d memory_limit="$MEMORY" vendor/bin/phpstan analyse -c "$OUT/strict.neon" --level "$LEVEL" \
  --no-progress --error-format=json "${files[@]}" > "$OUT/phpstan.json" 2> "$OUT/phpstan.log" || rc=$?
jq -e '.totals' "$OUT/phpstan.json" >/dev/null 2>&1 \
  || { echo "❌ PHPStan estricto — PHPStan falló (exit $rc), ver $OUT/phpstan.log"; tail -5 "$OUT/phpstan.log"; exit 1; }

# archivo \t línea (0 = sin línea, se reporta siempre) \t mensaje
root="$(pwd)/"
jq -r --arg root "$root" '
  (.files // {} | to_entries[] | (.key | ltrimstr($root)) as $f | .value.messages[]
    | [$f, (.line // 0 | tostring), (.message + (if .identifier then " (" + .identifier + ")" else "" end))] | join("\t")),
  (.errors // [] | .[] | ["general", "0", .] | join("\t"))' "$OUT/phpstan.json" > "$OUT/errors.tsv"

hits=$(awk -F'\t' '
  NR == FNR { lo[$1] = lo[$1] " " $2; hi[$1] = hi[$1] " " $3; next }
  {
    if ($2 == 0) { print $1 ": " $3; next }
    n = split(lo[$1], a, " "); split(hi[$1], b, " ")
    for (i = 1; i <= n; i++) if ($2 >= a[i] && $2 <= b[i]) { print $1 ":" $2 "  " $3; break }
  }' "$OUT/changed.tsv" "$OUT/errors.tsv" | sort -u)

total=$(wc -l < "$OUT/errors.tsv")
if [ -n "$hits" ]; then
  echo "❌ PHPStan estricto (nivel $LEVEL) — errores en líneas cambiadas:"
  printf '%s\n' "$hits" | head -50
  [ "$(printf '%s\n' "$hits" | wc -l)" -le 50 ] || echo "  … (lista completa en $OUT/errors.tsv)"
  echo "  ($total errores en total en esos archivos; el resto es legado fuera de las líneas cambiadas)"
  exit 1
fi
echo "✅ PHPStan estricto (nivel $LEVEL) — sin errores en líneas cambiadas ($total en el legado de esos archivos)"
