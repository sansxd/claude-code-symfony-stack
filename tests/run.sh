#!/usr/bin/env bash
# Tests del repo: casos del hook pre-bash-guard.sh + frontmatter de agentes y skills + settings/hooks.json.
# Uso: tests/run.sh  (desde cualquier lado; requiere jq)
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
fail=0

# el guard mira la rama del cwd: se corre desde un directorio sin git para que el resultado no dependa de la rama actual
neutral=$(mktemp -d); trap 'rmdir "$neutral"' EXIT
# pre-bash-guard: cada línea es "<allow|deny>\t<comando>"
while IFS=$'\t' read -r exp cmd; do
  got=$(jq -n --arg c "$cmd" --arg d "$neutral" '{tool_input:{command:$c}, cwd:$d}' | hooks/pre-bash-guard.sh | jq -r '.hookSpecificOutput.permissionDecision // "allow"')
  [ "$got" = "$exp" ] || { echo "❌ pre-bash-guard: esperaba $exp, obtuvo $got — $cmd"; fail=1; }
done < tests/pre-bash-guard.cases

# excepción de push a main: solo en repos de ~/.claude/hooks/push-main-allowed (HOME temporal)
fake_home=$(mktemp -d); okrepo=$(mktemp -d); otherrepo=$(mktemp -d)
mkdir -p "$fake_home/.claude/hooks"
for r in "$okrepo" "$otherrepo"; do git -C "$r" init -q -b main; done
printf '# comentario\n%s\n' "$okrepo" > "$fake_home/.claude/hooks/push-main-allowed"
guard() { jq -n --arg c "$2" --arg d "$1" '{tool_input:{command:$c}, cwd:$d}' | HOME="$fake_home" hooks/pre-bash-guard.sh | jq -r '.hookSpecificOutput.permissionDecision // "allow"'; }
while IFS='|' read -r exp where cmd; do
  case $where in ok) d=$okrepo ;; other) d=$otherrepo ;; esac
  got=$(guard "$d" "$cmd")
  [ "$got" = "$exp" ] || { echo "❌ push-main-allowed: esperaba $exp, obtuvo $got — [$where] $cmd"; fail=1; }
done <<'CASES'
allow|ok|git push origin main
allow|ok|git push
deny|ok|git commit -m x
deny|ok|git push -f origin main
deny|other|git push origin main
deny|other|git push
CASES
# los directorios temporales quedan en $TMPDIR (son chicos)

# frontmatter: name + description en cada agente y SKILL.md; name igual al archivo/carpeta
for f in agents/*.md skills/*/SKILL.md; do
  [ "$(basename "$f")" = README.md ] && continue   # roster, no es un agente
  fm=$(awk 'NR==1 && $0!="---"{exit} NR>1 && $0=="---"{exit} NR>1{print}' "$f")
  name=$(sed -n 's/^name:[[:space:]]*//p' <<<"$fm" | tr -d "\"'")
  case "$f" in agents/*) want=$(basename "$f" .md) ;; *) want=$(basename "$(dirname "$f")") ;; esac
  [ "$name" = "$want" ] || { echo "❌ frontmatter: $f — name '$name', esperaba '$want'"; fail=1; }
  grep -q '^description:' <<<"$fm" || { echo "❌ frontmatter: $f — falta description"; fail=1; }
done

# settings/hooks.json: JSON válido y cada script referenciado existe y es ejecutable
jq -e . settings/hooks.json >/dev/null || { echo "❌ settings/hooks.json no es JSON válido"; fail=1; }
while read -r h; do
  [ -x "$h" ] || { echo "❌ settings/hooks.json referencia $h, que no existe o no es ejecutable"; fail=1; }
done < <(jq -r '.. | .command? // empty' settings/hooks.json | grep -oE '[~]/\.claude/hooks/[^ ]+' | sed 's|^[~]/\.claude/||')

[ "$fail" -eq 0 ] && echo "✅ tests del repo"
exit "$fail"
