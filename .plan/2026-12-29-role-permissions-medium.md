# Medium-Severity Fix Plan — Role Permissions Review

**Status:** Done

## 1. Add self-lockout protection and recovery

Problem:
- Admin can set Admin role `permissions = {}` (`backend/app/crud/role/role.py:45-50`) or self override `{"role":"none"}` (`backend/app/crud/user/user.py:62-63`), locking all admins out; seeder only restores `None`, not `{}` (`backend/app/seeders/create_admin_user.py:56`).

Plan:
- Backend:
  - Before committing role/user permission updates, prevent revoking the last accessible admin path: detect if change would leave zero active users with `role`/`user` full access (or specifically block removing own `role`/`user` full unless another active admin remains).
  - Return clear 400/409 error.
  - Allow explicit CLI/seeder recovery: add a seeder/admin reset path that can restore built-in defaults when `--reset-permissions` or similar explicit flag is used; keep idempotent default behavior unchanged.
- Frontend:
  - Show confirm/warning when editing own role or own special permissions; optionally disable own role/user permission removal for non-owner.
- Tests:
  - Backend test attempting to empty last Admin role permissions returns error.
  - Seeder recovery test for explicit `{}` with explicit reset flag.

## 2. Gate Unit table row tap

Problem:
- `frontend/lib/screen/unit/widget/unit_table_widget.dart:124-126` opens edit form on row tap without `RoleAccess.canEdit('unit')`.

Plan:
- Change `DataRow.onSelectChanged` to:
  ```dart
  onSelectChanged: RoleAccess.canEdit('unit')
      ? (_) => controller.onEditUnit(item['id'], context)
      : null,
  ```
- Add widget test: stored `unit: view` in table layout, tapping row does not open edit form; edit icon hidden.
- Check similar table widgets for ungated row taps (`customer`, `currency`, `payment_type`, `warehouse`, `stock_*`); keep view-row navigation only where intended.

## 3. Gate Add Customer in Sale POS picker

Problem:
- `frontend/lib/screen/sale/widget/select_customer_card_widget.dart:139-146,198,233` allows Add Customer regardless of `customer` permission.

Plan:
- Gate both Add Customer buttons with `RoleAccess.canEdit('customer')` (or `canFull` if customer creation is full-only; backend POST uses `edit`, so use `canEdit`).
- Guard `_addCustomer` at top with same permission check.
- Optionally add controller guard in `CustomerController.addCustomer` for defense in depth.
- Add widget test with stored permissions `{'sale':'edit','customer':'view'}` verifying Add Customer is absent and `_addCustomer` is a no-op.

## 4. Enforce `report` permission consistently (frontend + backend)

Problem:
- `report` is in `PERMISSION_MODULES` (`backend/app/core/permissions.py:26`) but no backend router maps it; dashboard/recent/product-category use only `get_current_user` (`backend/main.py:62-66`). Frontend report subroutes are missing from `routeModules` (`frontend/lib/utils/role_access.dart:34-56`), and unknown routes return `true` at `:202`; `ReportController.goTo` (`frontend/lib/controllers/report_controller.dart:115-117`) has no check.

Plan:
- Frontend:
  - Add report route constants (`saleReport`, `salePaymentReport`, `purchaseReport`, `purchasePaymentReport`, `stockLedgerReport`, `profitAndLossReport`) to `routeModules` mapped to `report`.
  - Make unknown/missing route modules default `false` for stored permissions, or explicitly whitelist detail/profile routes.
  - Guard `ReportController.goTo` with `RoleAccess.canView('report')` and show snackbar/redirect on deny.
- Backend:
  - Decide whether report permission should enforce dashboard/report data APIs. If yes, add `require_permission("report")` to dashboard/report-specific routers, or map dashboard router to `report` with view; keep home recent endpoints mapped to `purchase`/`sale` or explicit safe policy.
  - If dashboard/home must remain available to all authenticated users, document that `report` permission is UI-only and remove server misconception; at minimum protect report-source endpoints by their underlying module (`purchase`/`sale`/`warehouse`).
- Tests:
  - Frontend: stored permissions `{}` → `canAccessRoute(saleReport)` false; report hidden; direct `goTo` blocked.
  - Backend: custom role without `report` cannot call chosen report endpoints (200/403 matrix).

## 5. Fix WarehouseStockActions gating

Problem:
- `frontend/lib/screen/stock/warehouse_stock/widget/warehouse_stock_card_widget.dart:23` early-returns when `!canEdit('warehouse')`, hiding Stock Transfer/Stock Adjustment navigation that is separately gated at `:36-47`; edit-only role with no transfer/adjustment perms and qty>0 gets empty popup.

Plan:
- Remove outer early return; compute booleans:
  - `canTransfer = canAccessRoute(AppRoutes.stockTransfer)`
  - `canAdjust = canAccessRoute(AppRoutes.stockAdjustment)`
  - `canDelete = id != null && qty == 0 && canFull('warehouse')`
- Build item list from these; if all false return `SizedBox.shrink()`; otherwise render `PopupMenuButton`.
- Keep delete/transfer actions independent of warehouse edit where appropriate (transfer/adjust route access controls navigation).
- Add widget tests for view-only warehouse + stock transfer edit, and edit warehouse with no transfer/adjust perms.

## 6. Refresh permissions after admin changes

Problem:
- Stored login permissions map is never refreshed (`frontend/lib/controllers/login_controller.dart:69-75`, `role_access.dart:145-174`); active sessions keep stale UI gates after role/override edits.

Plan:
- Backend: add authenticated `GET /auth/me` (or extend profile response) returning current `role` and `effective_permissions(user)`.
- Frontend:
  - Persist refreshed permissions after login and on app startup/resume or after user/role mutations affecting current user.
  - Update storage user map preserving token; `RoleAccess` reads fresh map.
  - Optionally have `ApiService` refresh on 403 due to revoked permission or fetch after successful role/user save when editing own account.
- Tests:
  - Backend test `/auth/me` returns updated effective permissions after role update.
  - Frontend controller test updates stored permissions and RoleAccess reflects new gates without logout.

## 7. (Low/Medium) Fix Customer empty-state hint for view-only users

Problem:
- `frontend/lib/screen/customer/customer_screen.dart:239-272` shows “Try a different search or clear the filter.” when list is empty and user lacks edit permission.

Plan:
- Only show search/filter hint when a search/filter is active or list non-empty; otherwise show a neutral read-only empty message (e.g., “No customers yet”) without the misleading search text/action.
- Add widget test for stored `customer: view` with empty list.
