# Low-Severity Fix Plan — Role Permissions Review

**Status:** Done

## 1. Clarify/limit `Owner` default role

Problem:
- `backend/app/core/permissions.py:85,93` gives any pre-existing role named `Owner` full access to all modules, including role/user/system_configuration. Old backend exact-match allowed only `Admin`.

Plan:
- Confirm with product owner whether `Owner` is intended as admin-equivalent (frontend legacy already treats `owner` as admin).
- If not, remove `"owner"` from `DEFAULT_ROLE_PERMISSIONS` or define explicit reduced defaults.
- Add backend test documenting intended Owner behavior.

## 2. Make malformed stored permissions fail closed

Problem:
- `backend/app/core/permissions.py:113-118`: non-dict `role.permissions` (corrupt JSON string/list) falls back to name-based defaults; Admin/Owner becomes full access.

Plan:
- In `effective_permissions`, if `role.permissions is not None` and not `isinstance(..., dict)`, treat as empty map (`{}`) and log/ignore invalid data, rather than falling back to built-in defaults; only `None` should trigger legacy name defaults.
- Optionally validate serialized map entries (unknown modules/levels already filtered).
- Add tests for malformed string/list role permissions with Admin name asserting no access.

## 3. Decide Telegram permission mapping

Problem:
- `backend/main.py:61` maps Telegram router to `system_configuration`, allowing custom roles/overrides with `system_configuration: edit/full` to call `POST /telegram/send`; previously Admin-only (`backend/app/routes/telegram/telegram_router.py:10`).

Plan:
- Preferred: add a dedicated `telegram` module/permission or preserve Admin-only dependency for Telegram if not meant to be delegated.
- If keeping mapping, add explicit documentation and test that non-admin roles with `system_configuration: view` remain denied (already covered by POST edit requirement), and ensure future GET Telegram endpoints are not exposed.
- Add frontend module label/localization only if a new module key is introduced (must match backend key).

## 4. Update stale approval error message

Problem:
- `backend/app/crud/purchase/purchase_requests.py:37,83` says “Only Admin can approve or reject requests.” while approval now checks `purchase_request: full`.

Plan:
- Change to “Insufficient permission to approve or reject purchase requests.” or equivalent.
- Add/adjust backend test if asserting detail text.

## 5. Strengthen permission tests that currently pass weakly

Problem:
- `backend/tests/test_permissions.py:160-162` uses `(status_code == 200) is expected`, accepting any non-200 for denied cases; no PUT/PATCH/HEAD coverage.
- `frontend/test/permissions_test.dart` doesn’t verify rendered dropdown selection, legacy fallback, missing/fake storage, or UserForm permission round-trip; view-only role screen test likely uses card not table at default width.

Plan:
- Backend:
  - Assert explicit status codes (403 for denied, 200 for allowed) in `test_require_permission_enforces_levels`.
  - Add PUT/PATCH/HEAD cases; add tests for `effective_permissions` explicit `{}`, `"none"`, missing role, malformed maps, case handling.
  - Add role rename/cache round-trip tests and router DELETE matrix tests.
- Frontend:
  - Assert DropdownButton rendered value after selection.
  - Test legacy session with no permissions map (role-name fallback) and storage unregistered/fake throwing `noSuchMethod` (RoleAccess should not crash).
  - Test UserController/UserForm payload `__inherit__`, `none`, view/edit/full gating.
  - Run role-save/gating tests at desktop width where table widgets are exercised.

## 6. Minor documentation/UX notes

- Consider documenting in code/README that `permissions: null` on update means “preserve existing map” while `{}` means “clear”; there is no reset-to-built-in-defaults API action.
- Consider adding a confirm dialog when editing own role/user permissions (ties to medium self-lockout plan).
- Re-check generated Linux plugin files (`frontend/linux/flutter/generated_plugin_registrant.cc`, `generated_plugins.cmake`) only before commit; they predate this feature and reflect `app_links_linux`.
