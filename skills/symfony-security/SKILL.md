---
name: symfony-security
description: "Seguridad en Symfony: voters, #[IsGranted], access_control, firewalls, CSRF, login, authenticators, password hashers, remember me, login throttling, acceso a recursos ajenos (IDOR). Úsalo al crear o revisar permisos, rutas protegidas, formularios que mutan estado, login/logout o config de security.yaml, y cuando el usuario diga 'voter', '403', 'permisos', 'quién puede ver/editar X', 'CSRF', 'firewall'."
---

# Symfony Security — autorización, CSRF y autenticación

Skill de **cómo construir** la seguridad. Para auditar un diff, recorre el checklist del final. Los patrones base (voter, `denyAccessUnlessGranted`) están en `rules/php/symfony.md` y en el cartucho `backend-expert`; aquí no se repiten.

## Primer paso — siempre

```bash
composer show symfony/security-bundle | grep versions
php bin/console debug:config security          # firewalls, providers, access_control reales
php bin/console debug:firewall main            # qué authenticators y listeners están activos
php bin/console debug:router | grep -i admin   # rutas sensibles sin revisar
```

Lee `config/packages/security.yaml` completo antes de proponer algo: un cambio de `access_control` o de firewall se evalúa contra lo que ya existe, no en abstracto.

## Qué trae cada versión

| Función | 6.4 (LTS) | 7.x / 8.x |
|---|---|---|
| `#[IsGranted('edit', 'post')]` con subject por nombre de argumento | sí | sí |
| `#[IsCsrfTokenValid]` | **no existe** (7.1) | sí; `methods:` desde 7.3, `tokenSource:` desde 7.4 |
| CSRF stateless (`stateless_token_ids`) | no (7.2) | sí; por defecto con Flex |
| `$vote` en `voteOnAttribute()` (razones del rechazo) | no (7.3) | sí, `?Vote $vote = null` |
| `login_throttling` | sí | sí |

Regla: no uses en 6.4 algo de la columna derecha. Datos verificados contra la documentación de Symfony 7.4.

## Autorización

- **Una ruta que expone datos no públicos lleva `#[IsGranted]` o `denyAccessUnlessGranted()`.** El subject es el recurso (`#[IsGranted('edit', 'post')]` usa el argumento `$post` del método), no solo un rol: `ROLE_USER` no dice si el recurso es suyo.
- **IDOR (acceso a recursos ajenos).** Todo `{id}` que llega por la URL o el body y carga una entidad necesita un voter sobre esa entidad. Cargar con `find($id)` y devolver es la falla más común.
- **Listados: filtra en la query, no después.** `findBy(['owner' => $user])` o un método de repositorio por intención (`findVisibleTo($user)`). Traer todo y filtrar en PHP filtra datos en paginación, conteos y exportaciones.
- **`access_control` es first-match-wins.** El orden importa: una regla general arriba tapa a las específicas de abajo. Una regla `^/admin` debajo de `^/` pública nunca se evalúa. Revísalo con `debug:firewall` y con un test de 403 por cada prefijo protegido.
- **Voters:** un voter por entidad, constantes por acción (`VIEW`, `EDIT`, `DELETE`), `supports()` estricto (atributo + tipo del subject). Un `Voter` no puede abstenerse según el usuario; si lo necesitas, implementa `VoterInterface` directamente.
- **Roles vs permisos:** los roles (`ROLE_ADMIN`) abren áreas; las reglas por recurso van en voters. No metas `if ($user->getId() === $post->getOwner()->getId())` en controladores ni en Twig.
- **Twig:** `is_granted('edit', post)` solo oculta el botón. La ruta igual necesita su propia comprobación.

## CSRF

- Formularios con el componente Form: `form_start()` ya incluye el token; no lo desactives (`csrf_protection: false`) para "arreglar" un error, averigua por qué falla.
- Acciones fuera de Form (botón eliminar, cambio de estado, toggles): **método POST/DELETE, nunca GET**, con token propio por recurso:

```twig
<form method="post" action="{{ path('post_delete', {id: post.id}) }}">
    <input type="hidden" name="token" value="{{ csrf_token('delete-post-' ~ post.id) }}">
    <button>Eliminar</button>
</form>
```

```php
// 6.4 y superior
if (!$this->isCsrfTokenValid('delete-post-'.$post->getId(), $request->getPayload()->getString('token'))) {
    throw $this->createAccessDeniedException('Token CSRF inválido.');
}

// 7.1 y superior — equivalente declarativo
#[IsCsrfTokenValid(new Expression('"delete-post-" ~ args["post"].getId()'), tokenKey: 'token')]
```

- Peticiones `fetch`/Turbo/Stimulus que mutan: manda el token en el body o en un header y valídalo igual; "es una llamada AJAX" no es protección.
- Un token por acción y recurso (`delete-post-12`), no uno global reutilizado.
- Con CSRF stateless (7.2+) la validación usa `Origin`/`Referer` y una cookie de doble envío; no hay que cambiar el código de la acción, pero sí los tests funcionales (envían el header `Origin`).

## Autenticación

- **Login de formulario:** `form_login` + `login_throttling`. Por defecto limita a 5 intentos por minuto y usa el pool `cache.rate_limiter`; `max_attempts` e `interval` se ajustan, y `limiter:` acepta un servicio propio. Actívalo antes de escribir un limiter manual.
- **Hashing:** `password_hashers: { Symfony\Component\Security\Core\User\PasswordAuthenticatedUserInterface: 'auto' }`. El repositorio de usuarios implementa `PasswordUpgraderInterface` para que los hashes viejos se actualicen al iniciar sesión.
- **API:** para tokens usa el authenticator `access_token` y firewall `stateless: true`; una API sin sesión no necesita CSRF, pero sí autorización por recurso.
- **Authenticator propio:** extiende `AbstractAuthenticator`; `authenticate()` devuelve un `Passport` con `UserBadge` y credenciales, nunca consultes el usuario a mano. Añade `CsrfTokenBadge` si es un formulario.
- **Remember me:** solo con `secret` fuera del repositorio y `signature_properties` que cambien al cambiar la contraseña.
- **Mensajes de error de login:** iguales para "usuario no existe" y "contraseña incorrecta".

## Superficies frecuentes

- **Mass assignment:** un FormType que mapea toda la entidad deja al cliente enviar `roles`, `owner`, `isVerified`. Usa DTOs de entrada o `'mapped' => false` en campos sensibles, y asigna a mano.
- **Open redirect:** `_target_path`, `redirect`, `returnUrl` del request no se redirigen sin validar que sean rutas relativas o del mismo host.
- **`|raw` en Twig:** solo sobre HTML sanitizado en servidor y demostrable; nunca sobre input de usuario.
- **Uploads:** valida MIME por contenido (`File` constraint), nombre generado por el servidor, y guarda fuera de `public/` cuando el archivo no debe ser público.
- **Secretos:** nunca en `.env` versionado; ver `CLAUDE.md` (Secrets Vault o `.env.local`).
- **Enumeración:** respuestas distintas para "existe/no existe" en recuperación de contraseña y registro.

## Tests

Sigue `rules/php/testing.md`: toda ruta protegida con un test de **403 para un usuario sin permiso** además del 200, y `loginUser()` para autenticar. Para un voter, un test unitario con la matriz **atributo × usuario × recurso** (dueño, otro usuario, anónimo, atributo no soportado, subject de otro tipo).

## Checklist de revisión (para `adversarial`)

1. ¿Cada ruta con datos no públicos tiene voter o `#[IsGranted]` sobre el recurso?
2. ¿Hay `find($id)` de un id del request sin comprobación de pertenencia?
3. ¿Los listados filtran en la query?
4. ¿El orden de `access_control` deja alguna ruta protegida detrás de una regla pública?
5. ¿Hay acciones que mutan estado por GET o sin token CSRF?
6. ¿Algún formulario mapea `roles`, `owner` o campos de estado sin restricción?
7. ¿`login_throttling` está activo y el hash usa `auto`?
8. ¿Redirecciones, `|raw` o uploads reciben input sin validar?
9. ¿Existen tests de 403 y del voter?
10. ¿Se usó algo exclusivo de 7.x/8.x en un proyecto 6.4?
