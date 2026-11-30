# Inventory management system audit and action plan

**Ready for a supervised demo.** A configured installation can take a purchase through receipt, sale, payment, and history. Sale warehouse allocation, retry-safe checkout, and stock-history protections are implemented and verified on the `improvement` branch. Supplier settlement remains an open risk for daily reconciliation.

## What works today

The [README](README.md) describes eleven business areas. Suppliers, customers, and warehouses support basic CRUD. Referenced customers and warehouses can show generic deletion errors. Product search and scanning, category management, transfers, adjustments, sales, purchases, payments, users, and roles are connected, with the limitations below. The app also includes purchase requests, units, currencies, payment types, configuration, audit history, a dashboard, and six report destinations. [Flutter routes](frontend/lib/routes/app_routes.dart)

Keep the existing login timeout feedback, landing-page retry, checkout confirmation and busy states, receipts, deletion confirmation, labeled Back navigation, and profile, language, theme, and logout controls.

## Implementation order

Each step pairs the change with a check. Steps 1–6 address high-severity findings. Step 7 covers a high-priority missing workflow. Steps 8–10 cover medium-severity findings.

1. **Sale warehouse allocation — complete on `improvement`.** Product detail and the POS show the total and the balance per warehouse, including balances split across several stock rows. Cashiers can sell the same product from two warehouses on separate cart lines. Sold-out products and products with missing allocation data cannot be added. Refreshing the catalog updates each cart line’s stock limit and preserves the cashier’s requested quantity. [Catalog](backend/app/routes/api/product_category.py) · [POS cart](frontend/lib/controllers/sale/sale_controller.dart)

   Each new sale line records its source warehouse and quantity. Replacing lines restores the old allocation before deducting the new one. Deleting a sale restores stock to its recorded warehouse. Historical invoices remain readable and allow header edits. If the original warehouse is unknown or its balance row is missing, reversal returns a review message and preserves the invoice, payments, and stock. [Sale persistence](backend/app/crud/sale/sale.py) · [Stock-flow tests](backend/tests/test_stock_flows.py)

   **Rollout order.** Apply migration `6e8b1a0dc249`, deploy the backend, then deploy Flutter. An older client can omit the warehouse only when the product has exactly one assigned warehouse. [Migration](backend/alembic/versions/6e8b1a0dc249_sale_item_warehouse.py)

2. **Atomic, retry-safe checkout — implemented on `improvement`.** The sale, initial payment, warehouse stock deduction, and receipt are committed together. After a timeout, the cashier can retry with the same checkout ID and recover the original receipt. The cart caps quantities by warehouse, shows stock errors, and uses the recorded invoice, lines, and total for the receipt and PDF. Implementation commits are `1d679a4`, `09345ce`, and `e1ffc56`, with review fixes in `470f035`. [Implementation plan](2026-11-23-atomic-checkout.md) · [Checkout API](backend/app/crud/sale/checkout.py) · [Receipt](frontend/lib/screen/sale/widget/payment_success_widget.dart)

   **Verification.** Discarding a successful checkout response on disposable MySQL and retrying returned the original receipt with one invoice, one initial payment, and one stock deduction. All 100 backend tests and 136 focused Flutter checks passed. The full Flutter suite reproduced 73 baseline failures, and the analyzer reported 17 findings outside the changed files. A physical POS trial remains pending. [Checkout tests](backend/tests/test_checkout.py) · [MySQL concurrency tests](backend/tests/test_checkout_mysql.py)

   **Rollout order.** Apply the database migrations, deploy the API, then deploy the Flutter POS. Recovery is available when the POS uses the atomic endpoint. [Migration](backend/alembic/versions/2cb6e932ad07_add_pos_checkouts.py)

3. **Protect stock history — complete on `improvement` at `58f07ad`.** Receipt edits and deletions validate the net whole-unit change per product and warehouse against locked balances. Rejected changes preserve the receipt, payments, and stock, and Flutter displays the server’s explanation. Product edits preserve warehouse assignments. Stock moves use transfers, corrections require a reason, and warehouse assignment deletion is limited to zero balances without recorded history. [Implementation plan](2026-11-23-protect-stock-history.md) · [Purchases](backend/app/crud/purchase/purchase.py) · [Products](backend/app/crud/product/product.py) · [Balances](backend/app/crud/warehouse/warehouse_stock.py) · [Adjustments](backend/app/crud/stock/stock_adjustment.py)

   **Verification.** On disposable MySQL 8.4, receipt deletion waited for a concurrent eight-unit sale to commit, then returned HTTP 409 with “2 available, 8 short.” The live Flutter check displayed the shortage and retained the ten-unit receipt and two-unit warehouse balance. An API check confirmed that a product rename preserved the balance and a reasoned adjustment recorded the change. All 138 backend tests and 130 focused Flutter tests passed. The full Flutter suite recorded 1,204 passes, one web-only test skipped on the VM, and the same 73 failures as baseline `797f4b7`. Flutter analysis reported the same 17 baseline findings. [Stock-flow tests](backend/tests/test_stock_flows.py) · [Warehouse balance tests](backend/tests/test_warehouse_stock_guards.py) · [Purchase detail tests](frontend/test/purchase_redesign_test.dart)

4. **Settle supplier invoices in their recorded currency.** Store invoice currency. Accept matching payments or store the applied exchange rate and converted amount. Check a KHR invoice with a USD payment so raw amounts can never be summed across currencies. In both currency forms, bind Default and Status to their respective fields and validate a finite positive rate on client and server. [Implementation plan](2026-11-23-supplier-invoice-currency.md) · [Payment calculation](backend/app/crud/purchase/purchase_payment.py) · [Currency forms](frontend/lib/screen/currency/widget)

5. **Align permissions and login.** Define access for Admin, Supervisor, Cashier, and Stock Manager across API operations, routes, menus, and Home shortcuts. Check Cashier access to Suppliers and Owner visibility of admin actions. Protect the last administrator against role changes, including renaming Admin. Resolve duplicate usernames before enforcing uniqueness, reject disabled accounts before issuing tokens, and replace fixed seed passwords with installation-specific credentials. [Authorization](backend/app/security.py) · [Login](backend/app/services/auth_service.py) · [Shortcuts](frontend/lib/screen/home/widget/quick_action_widget.dart)

6. **Verify installation and sales reporting before daily use.**
   - **Install from an empty database.** Correct the README's SQLite assumption and dependency filename. Document venv creation, MySQL, `DATABASE_URL`, `SECRET_KEY`, `pip install -r requirements.txt`, and `python -m alembic upgrade head`. Seed default data before the admin account, then start Uvicorn. Document Dart `>=3.11.4 <4.0.0`, Supabase URL and anon key, a device-reachable `API_URL`, and Flutter setup. Walk through first login to first sale, including warehouse and currency selection. Verify the promised Khmer default on a fresh install, which the audit found opened in English. [Backend settings](backend/.env.example) · [Frontend settings](frontend/assets/.env.example) · [Language](frontend/lib/controllers/language_controller.dart)
   - **Reconcile the sales report.** Use the start of the next business day as the exclusive upper bound. Include a late sale on the selected end date and exclude one at the next midnight in both totals and export. Use recorded currencies and translated column labels. [Sales report](frontend/lib/screen/report/all_report/sales_report_screen.dart)

7. **Add linked returns and refunds.** Let a cashier return a quantity against an original invoice line. Record warehouse, quantity, refund amount, and reason. Check that a partial refund preserves the original sale and payment history. [Sale deletion](backend/app/crud/sale/sale.py)

8. **Make interrupted work recoverable.** Save purchase-request header and lines in one transaction and verify an interrupted edit leaves the prior order intact. Bound protected HTTP requests, distinguish Payment Types fetch errors from an empty list, and provide retry. Decouple Telegram delivery from category creation so notification failure still shows a successful save. [Purchase requests](frontend/lib/controllers/purchase/purchase_request_controller.dart) · [HTTP client](frontend/lib/services/api_service.dart) · [Categories](backend/app/crud/category/category.py)

9. **Make reporting and audit history trustworthy.** Hide the five title-only reports until usable. Prioritize Stock Ledger, Sale Payment, and Purchase Payment, then Purchase and Profit and Loss. Verify refresh and filtering wherever offered. Generate append-only audit entries in each business transaction. Include products without warehouse rows in low-stock results as zero or explicitly unassigned. [Report menu](frontend/lib/controllers/report_controller.dart) · [Audit API](backend/app/routes/audit_logs/audit_logs.py) · [Dashboard](backend/app/routes/dashboard/dashboard.py)

10. **Verify web, iOS, and accessibility.** Use browser file bytes for exports and product/customer photo editing. Reload product and configuration detail URLs directly. Resolve dependencies and fetch by ID, with recovery for missing records. Add the iOS camera usage description and test scanning. Test the Payment Type form on a narrow screen with Khmer, large text, and the keyboard open. Use a scrollable form, label the Add icon, raise the 45 dp Save target to at least 48 dp, and bring status text contrast from approximately 2.47:1 and 3.22:1 to at least 4.5:1. [Export](frontend/lib/services/export_service.dart) · [Routes](frontend/lib/routes/app_pages.dart) · [iOS configuration](frontend/ios/Runner/Info.plist) · [Payment Type widgets](frontend/lib/screen/payment_type/widget)

## Follow-up workflows

- **Medium — physical stocktake.** Add count sessions with expected and counted quantities, review, and batch posting of approved variances as adjustments.
- **Medium — replenishment.** Support reorder points per product and warehouse, with the configured global threshold as fallback.
- **Low — account recovery.** The login screen directs users to an administrator. Add verified self-service reset if deployments require it.

## Verification on record

The original audit traced Flutter screens through backend persistence. It recorded **64 backend tests passed and 2 HTTP cache tests skipped** because their test-client dependency was unavailable. In-memory checks reproduced the split-warehouse sale rejection and failed purchase reversal. At the time of the audit, Flutter tests, live MySQL, browser rendering, iOS behavior, and device accessibility remained unverified.

**Step 1 verification on `improvement` at `1e1de7b`**

- On a disposable MySQL 8.4 installation, the Flutter POS sold three units from Branch. Product detail and the database agreed at every step. Main stayed at one unit throughout. Branch moved from four to one after checkout and returned to four after reversal.
- Two independent checkouts attempted to buy the same last three units. One succeeded, the other received a shortage, and the final balance was zero. A pre-migration invoice remained readable after upgrade, and attempting to reverse it returned HTTP 409.
- The backend suite recorded **72 passed and 2 skipped**. The Flutter suite recorded **1,213 passed, 1 skipped, and 1 failed**. The device-preview-enabled test also failed on the starting commit, `f72639e`. Flutter analysis reported the same 17 findings on both revisions. [Device-preview test](frontend/test/device_preview_test.dart)
