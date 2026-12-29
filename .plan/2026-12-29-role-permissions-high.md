# High-Severity Fix Plan — Role Permissions Review

**Status:** Done

Scope: fix the high-severity bugs found in the uncommitted permissions feature. Do not commit/push without approval.

## 1. Fix purchase-request edit/delete mismatch for Stock Manager

Problem:
- `Stock Manager` defaults to `purchase_request: "edit"` (`backend/app/core/permissions.py:65`).
- `DELETE` requires `"full"` (`backend/app/security.py:84-85`).
- The purchase-request edit flow deletes removed items and rolls back failed creates with `DELETE` (`frontend/lib/controllers/purchase/purchase_request_controller.dart:383-393,426-429`; `backend/app/routes/purchase/purchase_request_items.py:25-27`), so default Stock Manager cannot remove existing items or delete requests.

Plan:
1. Decide permission model for purchase-request child items. Preferred minimal fix: treat purchase-request item writes (POST/PUT/DELETE) as part of editing the parent request, while keeping approval (`status` changes) and purchase-request deletion at `full`.
   - In `backend/app/security.py`, add optional method-level overrides to `require_permission(module, *, methods=None)` or create a dedicated route-level checker for `purchase_request_items` that allows `edit` for DELETE when editing items (and keeps `full` for `/purchase_request/{id}` DELETE).
   - Alternatively, keep systemic rule `DELETE = full` and change frontend rollback/item-removal to not use DELETE, but that requires a new batch-update/delete endpoint or making item deletion a PUT/POST; this is larger.
2. Update `backend/main.py:57` mapping for `purchase_request_items_router` to allow edit-level item mutation according to the chosen rule.
3. Add guard in `PurchaseRequestController.savePurchaseRequest` rollback (`:390-392`) so rollback failure does not mask the original error; if delete fails, surface a clearer error or use an endpoint the role can call.
4. Gate/disable the Remove button for existing items in `frontend/lib/screen/purchase_request/widget/purchase_request_form_widget.dart:99-105` if backend still forbids deletion for `edit`; otherwise ensure it works.
5. Verify Stock Manager default behavior:
   - create request: allowed
   - edit details / add / update / remove item: allowed
   - approve/reject: denied (requires `full`)
   - delete purchase request: decide whether Stock Manager should keep old delete ability. If yes, either give `purchase_request: "full"` and guard approval by a separate approval rule/permission, or add an explicit approval/delete distinction. If no, document intentional behavior change.
6. Fix legacy UI mismatch in `frontend/lib/utils/role_access.dart:186-187` if delete remains disallowed: legacy `canFull` should not unconditionally return `true`; align purchase-request delete gate with effective legacy behavior.
7. Tests:
   - Add backend test granting Stock Manager default permissions and calling `POST/PUT/DELETE` on items and request delete.
   - Add router-level DELETE assertions in `backend/tests/test_role_gates.py` (currently only GET/POST).
   - Add frontend test editing a purchase request and removing an existing item with `purchase_request: edit`.

## 2. Fix legacy NULL-permission role rename granting built-in defaults

Problem:
- `update_role` leaves `permissions=None` for unknown legacy roles (`backend/app/crud/role/role.py:47-52`), then `effective_permissions` falls back to name-based defaults (`backend/app/core/permissions.py:113-118`), so renaming `Manager` to `Admin` grants full access.

Plan:
1. In `backend/app/crud/role/role.py`:
   - In `_materialize_defaults`, for any role with `permissions is None`, set permissions to `default_role_permissions(role.name)` if known, else `{}` (do not leave `None` for unknown roles).
   - In `update_role`, snapshot the existing defaults before renaming (already attempted at `:47-50`), but when no defaults exist for the old name set `db_role.permissions = {}` before applying the new name. Never leave `permissions=None` on a role whose name changes.
   - Consider changing `effective_permissions` fallback so name-based defaults apply only as an explicit legacy compatibility path (e.g., known built-in names only) and never after a persisted explicit empty map.
2. Ensure old built-in roles still behave identically:
   - legacy `Admin`/`Supervisor`/`Stock Manager`/`Cashier` with `permissions=None` resolve defaults.
   - renaming legacy `Admin` preserves Admin defaults (snapshot before rename).
   - renaming legacy unknown role keeps `{}` regardless of new name.
3. Tests:
   - Add backend tests for `get_role`/`update_role` rename cases (unknown→Admin, Admin→X, custom `{}`→Admin).
   - Add regression test that a user with renamed unknown role has `has_permission(..., "role", "full") is False`.
   - Verify seeder still fills only `None` roles and preserves explicit maps.

## 3. Prevent edit-level user/role delegation from escalating to full

Problem:
- `user: edit` allows `PUT /users/{id}` with attacker-controlled `role_id` and permission overrides (`backend/app/crud/user/user.py:59-63`); `role: edit` allows `PUT /role/{id}` with arbitrary permission maps (`backend/app/crud/role/role.py:45-50`).

Plan:
1. Define escalation rules in backend:
   - A non-`full` user-manager must not assign a role with permissions/levels higher than their own, must not edit their own role/overrides, and must not grant permission modules/levels they do not themselves hold.
   - Simplest safe rule: only callers with `full` on `user` may set `role_id`/`permissions`; `edit` may create/edit non-privileged profile fields only. Similarly only `full` on `role` may change `permissions`; `edit` may change name/description/is_active only.
   - Alternatively compute hierarchical capability check for every changed field.
2. Enforce in CRUD/service layer (not just UI), because API callers can bypass frontend:
   - pass `current_user` into `create_user`/`update_user`/`update_role` or check in routes using effective permissions.
   - block self-escalation (`user_id == current_user.id` permission/role changes) unless caller already has `full`.
   - validate assigned `role_id` exists and compare role privilege level.
3. Frontend:
   - Hide permission editor / role assignment for edit-only managers (or make fields read-only) in `frontend/lib/screen/user/widget/user_form_widget.dart` and `frontend/lib/screen/role/widget/role_form_widget.dart`.
4. Tests:
   - Backend tests: role with `user: edit` cannot set own overrides/role_id or create user with higher role; role with `role: edit` cannot change permissions; `full` can.
   - Verify existing Admin/full flows still round-trip.

## 4. Make PermissionEditor selections reactive

Problem:
- `PermissionEditor` reads `values[module.key]` in its own build (`frontend/lib/widget/permission_editor.dart:37-45`), outside the enclosing form `Obx`; mutating `ctr.permissions` does not rebuild the dropdown display.

Plan:
1. Make `PermissionEditor` itself reactive:
   - Wrap each dropdown (or the Column) in `Obx`, or make `PermissionEditor` a `StatelessWidget` that renders via `Obx(() => ...)` and reads `values[module.key]` inside the `Obx` builder.
   - Ensure `values` is an `RxMap`/observable; alternatively pass a rebuild callback.
2. Verify both forms:
   - Selecting a new level immediately updates the displayed label.
   - “Use role default”/`__inherit__` immediately displays inherit state and removes override on save.
   - `none` removal for role maps displays “No access”.
3. Tests:
   - Extend `frontend/test/permissions_test.dart` to tap a dropdown and assert the rendered `DropdownButton.value` / visible selected label updates, not just callback.
   - Add test for user form inherit sentinel round-trip.
