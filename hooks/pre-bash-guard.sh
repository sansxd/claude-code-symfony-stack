#!/usr/bin/env bash
# PreToolUse Bash: niega o pide confirmación para comandos peligrosos.
#  1. git push forzado: --force, --force-with-lease, -f (también agrupado, ej. -uf) o refspec con + (origin +main)
#  2. bucle for con rm -rf / git reset --hard / git clean -f
#  3. git commit / git push estando en main o master, o push con destino main/master (regla 10)
#     excepción: el push (no el commit) se permite en los repos listados en ~/.claude/hooks/push-main-allowed
#     (una ruta por línea, raíz del repo; # comenta). El push forzado sigue bloqueado por la regla 1.
#  4. migraciones/schema destructivo fuera de local (--env=prod|staging, DATABASE_URL no local o vía ssh): pide confirmación (regla 11)
#  5. leer secretos de prod/staging por shell (.env.prod.local, .env.staging.local, .env.local.php, config/secrets/{prod,staging}/)
input=$(cat)
c=$(jq -r '.tool_input.command // empty' <<<"$input")
cwd=$(jq -r '.cwd // empty' <<<"$input")

deny() {
  jq -n --arg r "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
  exit 0
}
ask() {
  jq -n --arg r "$1" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "ask", permissionDecisionReason: $r}}'
  exit 0
}

if grep -qE '(^|[;&|[:space:]])git[[:space:]]+push([[:space:]]|$)' <<<"$c"; then
  push=$(grep -oE 'git[[:space:]]+push[^;&|]*' <<<"$c")
  if grep -qE '[[:space:]](--force[a-z-]*|-[a-zA-Z]*f[a-zA-Z]*)([[:space:]=]|$)|[[:space:]]\+[^[:space:]]' <<<"$push"; then
    deny "git push forzado bloqueado — pide autorización explícita"
  fi
fi

if grep -qE '(^|[;&|[:space:]])for\b' <<<"$c" \
  && grep -qE 'rm[[:space:]]+-rf|git[[:space:]]+reset[[:space:]]+--hard|git[[:space:]]+clean[[:space:]]+-f' <<<"$c"; then
  deny "for-loop con comando peligroso (rm -rf / git reset --hard / git clean -f) bloqueado — pide autorización explícita"
fi

# 3. commit/push en main o master
if grep -qE '(^|[;&|[:space:]])git[[:space:]]+(-C[[:space:]]+[^[:space:]]+[[:space:]]+)?(commit|push)([[:space:]]|$)' <<<"$c"; then
  dir=$cwd
  if [[ $c =~ git[[:space:]]+-C[[:space:]]+([^[:space:]]+) ]]; then
    dir=${BASH_REMATCH[1]}
  elif [[ $c =~ ^[[:space:]]*cd[[:space:]]+([^\;\&\|]+)[[:space:]]*(\&\&|\;) ]]; then
    dir=${BASH_REMATCH[1]}
    dir=${dir%"${dir##*[![:space:]]}"}
  fi
  dir=${dir/#\~/$HOME}
  branch=$(git -C "${dir:-.}" branch --show-current 2>/dev/null)
  commits=0; grep -qE '(^|[;&|[:space:]])git[[:space:]]+(-C[[:space:]]+[^[:space:]]+[[:space:]]+)?commit([[:space:]]|$)' <<<"$c" && commits=1
  push_ok=0
  allow_file="$HOME/.claude/hooks/push-main-allowed"
  if [ -f "$allow_file" ] && top=$(git -C "${dir:-.}" rev-parse --show-toplevel 2>/dev/null); then
    while IFS= read -r p; do
      p=${p%%#*}; p=${p//[[:space:]]/}; p=${p/#\~/$HOME}; p=${p%/}
      [ -n "$p" ] && [ "$p" = "$top" ] && push_ok=1
    done < "$allow_file"
  fi
  if [[ $branch == main || $branch == master ]] && { [ "$commits" -eq 1 ] || [ "$push_ok" -eq 0 ]; }; then
    deny "git commit/push en '$branch' bloqueado (regla 10): trabaja en una rama feature/* o fix/*; main/master solo recibe merge/PR"
  fi
  if [ "$push_ok" -eq 0 ] && grep -qE 'git[[:space:]]+(-C[[:space:]]+[^[:space:]]+[[:space:]]+)?push' <<<"$c"; then
    push=$(grep -oE 'git[[:space:]]+(-C[[:space:]]+[^[:space:]]+[[:space:]]+)?push[^;&|]*' <<<"$c")
    if grep -qE '(^|[[:space:]:/])(main|master)([[:space:]]|$)' <<<"$push"; then
      deny "git push con destino main/master bloqueado (regla 10): solo vía merge/PR"
    fi
  fi
fi

# 4. migraciones fuera de local
if grep -qE 'doctrine:migrations:(migrate|execute|version)|migrations:migrate|doctrine:schema:(update[^;&|]*--force|drop)|doctrine:database:drop' <<<"$c"; then
  if grep -qE '(--env[= ]|APP_ENV=)(prod|staging|stg)' <<<"$c"; then
    ask "Migración/cambio de esquema con entorno prod/staging (regla 11): confirma que quieres ejecutarlo fuera de local"
  fi
  if grep -qE '(^|[;&|[:space:]])(ssh|scp)[[:space:]]' <<<"$c"; then
    ask "Migración/cambio de esquema vía ssh (regla 11): confirma que quieres ejecutarlo en un servidor remoto"
  fi
  if [[ $c =~ DATABASE_URL=[\'\"]?[a-z0-9+]+://[^@[:space:]]*@([^:/[:space:]\'\"]+) ]]; then
    host=${BASH_REMATCH[1]}
    case $host in
      127.0.0.1|localhost|::1|db|database|mysql|mariadb) ;;
      *) ask "Migración/cambio de esquema contra '$host' (regla 11): no parece local, confirma antes de ejecutar" ;;
    esac
  fi
fi

# 5. leer secretos de prod/staging por shell (el deny de Read no cubre Bash)
if grep -qE '(^|[;&|[:space:]])(cat|less|more|head|tail|sed|awk|grep|egrep|rg|source|cp|base64|xxd|strings|bat|od)[[:space:]][^;&|]*(\.env\.(prod|staging)\.local|\.env\.local\.php|config/secrets/(prod|staging)/)' <<<"$c"; then
  deny "Lectura de secretos prod/staging por shell bloqueada — pide autorización explícita"
fi

echo '{}'
