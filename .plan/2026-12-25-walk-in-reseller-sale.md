# Walk-in / Reseller Sale Mode Plan

## Goal

On the Current Sale screen, cashier chooses **Walk-in** (default) or **Reseller**:

- **Walk-in**: no customer selection, checkout allowed immediately, full payment only, receipt/history shows "Walk-in Customer".
- **Reseller**: must pick an existing customer or add one inline, then checkout.
- Switching Reseller → Walk-in **clears** the selected reseller.
- Under the hood every sale still points to a seeded system **Walk-in Customer** row in the database, so `sale.customer_id` stays non-null and existing sale/report screens keep working.

## Scope

In scope:
- System Walk-in customer row + `is_walk_in` flag.
- Backend resolves missing `customer_id` to the Walk-in customer.
- Walk-in sales cannot have unpaid balance.
- Current Sale customer card with Walk-in / Reseller selector.
- Customer picker only for Reseller; hides system Walk-in row.
- Tests and localization updates.

Out of scope for this step:
- Reseller credit/due balances and credit limits (existing sale `due_amount` stays available for future).
- Wholesale price tiers / discount rules.
- Multi-warehouse split sales.

## Backend

### 1. Customer model + migration
- `backend/app/models/customer.py`: add `is_walk_in: bool = Field(default=False, nullable=False)`.
- New Alembic revision: add `is_walk_in` boolean to `customers`, non-null, server default false; preserve existing customers as `false`.
  - Current migration graph has one head: `e3c7a1b9d4f2` (`add_login_lockout_fields`). New migration must use `down_revision = "e3c7a1b9d4f2"`.
  - Graph has 19 revisions starting at `335f7d063d4f`, with merge revision `d4ab91e3b82c` (`a13c9d5e27b1` + `efa0fcb67158`) and a linear path after it to the head.
- Optional index on `is_walk_in` not required for this table size; skip unless needed.

### 2. Schemas
- `backend/app/schemas/customer/customer.py`:
  - Add `is_walk_in: bool = False` to `CustomerRead` and `CustomerSimple`.
  - Do **not** add it to `CustomerCreate`/`CustomerUpdate` (clients cannot create/edit system customers).
- `backend/app/schemas/sale/sale.py`:
  - Make `SaleCreate.customer_id: Optional[int] = None` (inherited by `SaleCheckoutCreate` and `ConvertedSaleCheckoutCreate`).
  - Keep everything else unchanged.

### 3. Walk-in customer helper + seeder
- `backend/app/crud/customer/customer.py`:
  - Add `ensure_walk_in_customer(session)`: find customer with `is_walk_in == True`; if missing, create one with:
    - `name="Walk-in Customer"`, `phone=""`, `address=""`, `photo=""`, `is_active=True`, `is_walk_in=True`.
    - Commit + refresh and return it.
  - Guard against duplicates: first match wins; API cannot create another because flag is not writable.
  - `get_all_customer(session)`: return only `is_walk_in == False` so Customers management screen never shows it.
  - `get_customer`, `update_customer`, `delete_customer`: if target has `is_walk_in == True`, raise `HTTPException(400, "The Walk-in customer is managed by the system.")` (or return None for GET by id). Update/delete must be blocked.
- `backend/app/seeders/create_default_data.py`:
  - Call `ensure_walk_in_customer(session)` idempotently during seeding (import from crud).
- Mention in plan/docs: existing test DBs created from metadata will auto-create walk-in on first missing-customer sale through the helper; production migration adds the column and seeding creates the row.

### 4. Sale creation rules
- `backend/app/crud/sale/sale.py`:
  - `_add_sale`:
    - If `sale.customer_id` is None → resolve with `ensure_walk_in_customer(session)`; set `sale_data["customer_id"] = walk_in.id`.
    - Else: load `Customer`; if missing raise 404/400; if customer is inactive reject? At minimum reject missing; keep existing behavior otherwise. (Existing sales may use any customer; for new reseller sale require an existing non-walk-in customer.)
    - Store whether resolved customer is walk-in.
  - After `_set_sale_totals(db_sale)`:
    - If customer is walk-in and `db_sale.due_amount > 0` (or `paid_amount != total_amount`): raise `HTTPException(400, "Walk-in sales must be fully paid.")`.
  - `update_sale`: after recalculating totals, apply same walk-in rule for resulting `customer_id` (prevent changing a sale to walk-in with due balance, or adding items that leave due > 0 for walk-in).
  - `backend/app/crud/sale/sale_payment.py`: `_recalculate_sale` can lower `paid_amount` (payment delete/update) or raise total (payment moved) and create a due balance on a walk-in sale. Enforce the same rule there: if the sale's customer is walk-in and `due_amount > 0`, raise `HTTPException(400, "Walk-in sales must be fully paid.")` (and rollback). Apply on create/update/delete payment paths that call `_recalculate_sale`.
  - Checkout endpoints (`create_sale_checkout`, `create_converted_sale_checkout`) already pay full total, so they satisfy the rule automatically; no checkout payment logic changes.
  - Cache behavior unchanged (`_clear_sale_caches` still runs in routes).

### 5. Backend tests
Add `backend/tests/test_walk_in_customer.py` (or extend sale tests):
- Missing `customer_id` in `SaleCreate`/checkout resolves the same Walk-in row and sale reads back with `is_walk_in=True`; second sale reuses the same row (no duplicates).
- Walk-in sale with unpaid/due amount (`create_sale` with partial paid) raises and changes nothing.
- Checkout with missing customer succeeds and deducts stock from the sale warehouse.
- Reseller customer id still used as before and appears on SaleRead.
- `get_all_customer` omits the Walk-in row.
- Updating/deleting the Walk-in row via CRUD raises 400.
- Idempotent seeder/helper test.
- Existing backend tests must keep passing (`python -m pytest tests/`), including currency checkout and stock flow tests.
- If adding a migration test like existing `test_warehouse_migration_preserves_legacy_sales`, verify existing customers get `is_walk_in=false` after upgrade and downgrade works.

## Frontend

### 6. SaleController state
File: `frontend/lib/controllers/sale/sale_controller.dart`

- Add mode state, e.g. `SaleCustomerMode` (`walkIn`, `reseller`) and `final customerMode = SaleCustomerMode.walkIn.obs;`.
- Methods:
  - `selectWalkInMode()`: `customerMode.value = walkIn; selectedCustomer.value = null;` (also clear picker selection if any).
  - `selectResellerMode()`: `customerMode.value = reseller;` keep `selectedCustomer` null unless a reseller is picked (since switching to walk-in cleared it, switching back starts with no reseller selected).
  - `selectCustomer(customer)`: set `customerMode.value = reseller; selectedCustomer.value = customer;`.
- `loadCustomers`:
  - Do **not** auto-select `customers.first` anymore (`selectedCustomer` starts null / stays null for walk-in).
  - On refresh, keep `selectedCustomer` only if its id still exists; otherwise null.
  - Filter out `is_walk_in == true` rows from `customers` defensively (backend already hides them).
  - Customer load errors must not block walk-in checkout.
- `canCheckout`:
  - Cart/payment/warehouse/currency conditions as now.
  - Replace mandatory `selectedCustomer.value != null` with: `customerMode.value == walkIn || selectedCustomer.value != null`.
- `onPayment`:
  - Validate: if reseller mode and no customer → error toast; if walk-in mode no customer needed.
  - Confirmation dialog customer name: reseller selected customer name; walk-in localized "Walk-in Customer".
  - Sale payload: include `'customer_id': selectedCustomer.value['id']` **only** in reseller mode; omit `customer_id` in walk-in mode so backend resolves the system row.
  - Receipt argument `customer`: reseller name or localized "Walk-in Customer".
  - After successful checkout: reset `cart`, selection, mode back to `walkIn` (and selectedCustomer null), as now.
- Keep the existing `Add Customer` flow for reseller mode: creating a customer sets mode reseller and selects it.

### 7. Customer card UI
File: `frontend/lib/screen/sale/widget/select_customer_card_widget.dart`

- Keep `AppSectionCard(title: 'Customer', ...)`.
- Add a two-option selector at top of card: **Walk-in** | **Reseller** using existing shared UI kit/theme tokens (e.g. `SegmentedButton` styled via theme or existing kit components; follow `AGENTS.md` — no hardcoded colors/radii/spacing; use `AppSpacing`/`AppTokens`; add tokens if truly needed).
  - Default selected: Walk-in.
  - Disabled when `enabled == false` / checkout busy.
- Walk-in mode content:
  - Helper text: localized "No customer account needed — pay in full."
  - No customer tile, no chevron, no picker, no customer load error/retry UI.
- Reseller mode content:
  - Reuse existing customer row (avatar, name/phone or localized placeholder "Select reseller customer", chevron).
  - Tapping opens existing `_CustomerPicker`.
  - If customer load error: show localized message + Retry (only in reseller mode).
  - `_CustomerPicker`:
    - Search existing behavior; Add Customer button existing behavior.
    - Only real customers listed; hide any `is_walk_in` row defensively.
    - Empty state offers Add Customer (and Retry when load failed).
    - Selecting a customer calls controller `selectCustomer` and closes picker.
- Switching Reseller → Walk-in calls `selectWalkInMode()` which clears `selectedCustomer`.
- At sale start, card shows Walk-in selected; no need to load/select a customer.
- Ensure `SelectCustomerCardWidget` doesn't depend on customer list to render in walk-in mode.

### 8. Localization
Files: `frontend/lib/localization/en_us.dart`, `frontend/lib/localization/km_kh.dart`

Add keys and Khmer translations (terms used by card/placeholder/pay dialog; keep consistent with existing customer vocabulary):
- `Walk-in`
- `Walk-in Customer`
- `Reseller`
- `No customer account needed — pay in full.`
- `Select reseller customer`
- `Walk-in sales must be fully paid.` (if surfaced in frontend; backend message may be enough)
- Any updated toast/confirmation wording.

### 9. Frontend tests
Update existing tests that assume every sale needs a customer:
- Add/adjust controller tests:
  - default mode walkIn allows `canCheckout`/`onPayment` without customer; request payload has no `customer_id`.
  - reseller mode without customer blocks checkout.
  - reseller mode with customer sends `customer_id` and receipt name.
  - `selectWalkInMode()` clears selected reseller; switching back to reseller starts unselected.
  - `loadCustomers` does not auto-select first customer; preserves selected reseller across refresh.
  - customer load failure doesn't block walk-in checkout.
- Update widget tests:
  - `customer_selector_test.dart`: card defaults to Walk-in helper text; switch to Reseller shows picker; Add Customer in picker creates + selects reseller; switching back to Walk-in clears; picker search/dismiss behaviors.
  - `current_sale_redesign_test.dart`, `sales_integration_test.dart`, `sales_navigation_test.dart`, `sale_review_regressions_test.dart`, `sale_controller_test.dart`, `sale_currency_conversion_test.dart`, `sales_localization_test.dart`, `sales_ui_compliance_test.dart`: set reseller mode explicitly where tests exercise customer selection/payment; add a walk-in checkout case.
  - Localization test includes new strings.
- Run `flutter test` and `flutter analyze`.

## Acceptance Criteria

1. Current Sale opens with **Walk-in** selected; cashier can add products + payment and click Payment with no customer chosen.
2. Walk-in sale saves with the system Walk-in Customer row, fully paid, and lists/receipts show "Walk-in Customer".
3. Switching to **Reseller** reveals customer selector; Payment is blocked until a real customer is selected; picker excludes the system Walk-in row; Add Customer creates and selects a real customer.
4. Switching Reseller → Walk-in clears the selected reseller, and checkout uses Walk-in.
5. Customer load failure shows retry only for Reseller and never blocks Walk-in sales.
6. Walk-in customer cannot be edited/deleted/hidden-list-managed through customer APIs/screens; backend rejects unpaid Walk-in sales with 400.
7. Existing sales/customer tests updated and green; new backend and frontend tests cover the rules above.

## Verified Findings (2026-12-25)

- Migration: single head `e3c7a1b9d4f2`, 19 revisions total; merge revision `d4ab91e3b82c` combines `a13c9d5e27b1` and `efa0fcb67158`. New migration should point at `e3c7a1b9d4f2`.
- Only create-sale callers:
  - Frontend `SaleController.onPayment` → `SaleService.createCheckout` → `POST /sale/checkout-converted/`; it is the only live UI call. `SaleService.createSale` and `SaleModel` have no other callers.
  - Backend `create_sale`, `create_sale_checkout`, `create_converted_sale_checkout`, and tests passing `customer_id` explicitly.
- No hidden screen requires `customer_id` in the request:
  - Sale list/table/card/detail, payment controller/table/card, and sales report read the embedded `sale.customer` object from `SaleRead`, which will always be the Walk-in customer row; `CustomerSimple.phone` is handled by seeding Walk-in with `phone=""`.
  - Dashboard recent sales uses `LEFT JOIN customers ON cu.id = s.customer_id`; Walk-in gives `customer_name = "Walk-in Customer"`.
  - `SaleCreate.customer_id` is the only required-input block (schema line 13); making it optional + resolving in `_add_sale` covers all checkout schemas.
- Hidden rule gap found: `sale_payment.py` recalculates paid/due on payment create/update/delete; this can create a due balance on a Walk-in sale unless guarded (added above).
- Frontend tests directly assigning `selectedCustomer`: 9 files need mode/expectation updates:
  `sale_controller_test.dart`, `current_sale_redesign_test.dart`, `customer_selector_test.dart`, `sales_integration_test.dart`, `sale_review_regressions_test.dart`, `sale_currency_conversion_test.dart`, `sales_ui_compliance_test.dart`, `sales_navigation_test.dart`, `sales_localization_test.dart`.
  Specific old expectations to flip: auto-selecting `customers.first`, `loadCustomers` failure keeps selection null, and "missing customer blocks payment" (must become reseller-mode behavior).

## Notes / Risks

- Slight semantic change to `SaleCreate.customer_id` (optional); existing callers passing ids are unaffected.
- Frontend tests currently set `selectedCustomer` directly; they need mode updates because Walk-in mode ignores it by design.
- Walk-in row is created lazily and by seeder; if a database has no walk-in row yet, the first walk-in checkout creates it (needs a commit inside `_add_sale`'s existing transaction; make sure rollback on failed sale does not leave half state or handle creation inside same transaction cleanly).
- No migration of existing customer rows needed beyond default flag false.
