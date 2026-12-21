#!/usr/bin/env bash
# Rangos de líneas cambiadas vs la base de la rama (incluye sin commitear y nuevos).
# Salida: "<archivo>\t<desde>\t<hasta>" por rango; un archivo nuevo sale como 1..999999.
# Uso: changed-lines.sh [base] [pathspec...]
#   sin base usa base-ref.sh; sin pathspec mira src/*.php (excluye Migrations, DataFixtures y Kernel)
set -euo pipefail

BASE=${1:-$("$(dirname "$0")"/base-ref.sh)}
shift || true
if [ $# -gt 0 ]; then
  SPECS=("$@"); EXCLUDE='^(vendor|node_modules|var|public/build)/|\.min\.js$'
else
  SPECS=('src/*.php'); EXCLUDE='^src/(Migrations|DataFixtures)/|^src/Kernel\.php$'
fi

git diff -U0 --diff-filter=d "$BASE" -- "${SPECS[@]}" | awk '
  /^\+\+\+ b\// { file = substr($0, 7); next }
  /^@@/ { split($3, a, ","); s = substr(a[1], 2); n = (a[2] == "" ? 1 : a[2]);
          if (n > 0) printf "%s\t%d\t%d\n", file, s, s + n - 1 }' | grep -v -E "$EXCLUDE" || true
git ls-files --others --exclude-standard -- "${SPECS[@]}" | grep -v -E "$EXCLUDE" | sed 's/$/\t1\t999999/' || true
