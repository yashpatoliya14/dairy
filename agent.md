# DairyDesk — features, flows and processes

Knowledge base for agents and developers working on DairyDesk. Coding rules live in `AGENTS.md`; this file explains **what the product does and how to ship it**.

## 1. System map

| Part | Where | Stack |
|---|---|---|
| Mobile app (distributor-facing) | this repo `dairy/` → github.com/yashpatoliya14/dairy | Flutter 3.47, Riverpod 3, `http` |
| Backend API | `../dairy-backend` → github.com/yashpatoliya14/dairy-backend | NestJS 12, MikroORM, PostgreSQL |
| Database | Supabase Postgres, **Singapore** (pooler :6543) | ~100 ms per query round trip from India |
| API host | `https://iaj4y-3000.aiccloud.online` (Caddy → Nest on VPS) | gzip via `compression` middleware |
| APK hosting | GitHub Releases on the app repo | `DairyDesk_vX.Y.Z_Update.apk` |

Both repos work on **`main` only**. A push to backend `main` triggers `.github/workflows/deploy.yml` → SSH → `deploy.sh` on the VPS (pulls `origin/main`). Pushing anything else does not deploy.

Flutter SDK on this machine: `D:\flutter\bin\flutter.bat`. `gh` is **not** installed — create releases with the GitHub REST API using the Git Credential Manager token, from **Git Bash** (PowerShell's `bash` is WSL and has no credentials).

## 2. Release process (every app change)

Order matters: installed apps force-update within a minute of the backend going live, so the APK must be downloadable first.

1. Bump version in **all** of:
   - `pubspec.yaml` → `version: X.Y.Z+B`
   - `lib/features/app_update/app_update_service.dart` → `currentVersion`, `currentBuildNumber`
   - `test/milk_reentry_whatsapp_test.dart` (asserts the version)
   - backend `src/app.service.ts` → `latestVersion`, `buildNumber`, `minSupportedVersion`, title, `releaseNotes`, `downloadUrl`
   - backend `src/app.controller.spec.ts`
2. Test: `flutter analyze lib test`, `flutter test`; backend `npx tsc -p tsconfig.build.json --noEmit`, `npx vitest run`.
3. `flutter build apk --release`, copy to `release/app-release.apk`.
4. Commit + push the app to `main`.
5. Create GitHub release `vX.Y.Z` (target `main`), upload asset `DairyDesk_vX.Y.Z_Update.apk`.
6. **Verify** the public download URL returns 200 and the byte size equals the local APK.
7. Only then push backend `main`; poll `GET /app/version?currentVersion=<old>&buildNumber=<old>` until `latestVersion` is the new one and `mustForceUpdate: true`.

Schema changes go in `src/migrations/run-migration.ts` (idempotent SQL, runs at every server start). Validate new SQL against the real DB inside `BEGIN … ROLLBACK` or with `EXPLAIN` before deploying.

## 3. OTA update gate

- App checks `GET /app/version` at startup (blocks the dashboard up to 4 s), on resume, on every dashboard load, and every 5 min.
- If outdated, `AppUpdateService.navigateToUpdateScreen` replaces the whole stack with `AppUpdateScreen`; an outdated APK must never show the dashboard.
- `forceUpdate: true` + `minSupportedVersion = latestVersion` → every older build is forced.

## 4. Features and flows

### Dashboard (`lib/features/dashboard/screens/dashboard_screen.dart`, `DashboardNotifier` / `dashboardProvider`)
- Startup shows **cached** data instantly (`SharedPreferences`), then refreshes via one `GET /customers/bootstrap` (profile, settings, customers with balances, today's summary). Only a first launch waits on the network.
- Four KPI cards: Total Milk, Total Amount, Collection Progress, Messages — values only, no subtitle lines.
- Date switcher (prev / calendar / today / next): sets `dateLoading`, shows `DateSwitchProgressLine`, fades the figures and shows a spinner; a slow response for an older date is dropped.

### Milk entry sheet (`lib/features/entries/widgets/milk_entry_dialog.dart` → `showMilkEntryDialog`)
Shared by Daily Collection and the customer list. Opens from the bottom and scrolls.
- If the customer already has milk that day: **Add Entry** (sum with earlier liters) or **Replace Entry** (set new total). Backend does this in one upsert: `INSERT … ON CONFLICT (cid, entry_date)`.
- Liters stepper (±0.25), price per liter, live "Final Today" preview.
- When **Other items purchase** is on: any number of item rows (name + price, ✕ to remove, **Add item**). **Save Items Only** saves items without milk; **Save Entry** saves milk + items. All saves run in parallel.
- Customer list saves for *today*; Daily Collection saves for the dashboard's selected date.

### Other items purchase
- Toggle: Settings → Dairy configuration → **Other items purchase** (`settings.other_items_enabled`, `PATCH /settings {otherItemsEnabled}`).
- Storage: `other_item_entries` (id, cid, did, uid, entry_date, name ≤120, amount ≥0). `POST /customers/:id/other-items`, `DELETE /customers/:id/other-items/:itemId`.
- Billing: items enter the ledger as `liters = 0` records, so they add to that month's bill, dues and payments but never to liters or delivery days. Bill summaries return `milkBill`, `otherItemsTotal`, `otherItems[]`. The daily WhatsApp month-to-date and previous-due sums include them.

### Bills & balance
- **Ledger** (`dairy-backend/src/customers/billing.utils.ts → calculateCustomerLedger`) walks months oldest → newest: payment first clears older due, then this month; any extra becomes advance used by the next month. Tests in `billing-calculations.spec.ts` pin the carry-forward cases.
- Customer list and monthly bills sum past months **in SQL** (`ledgerEntriesByCustomer`) instead of loading every entry.
- **Balance Overview** (`lib/features/payments/widgets/balance_overview_card.dart`), shown last on the customer page and after the bill boxes on the monthly screen: Previous Due (month) *or* Advance from (month), This Month Bill, Paid This Month — plain amounts, no minus signs — then a line and the resulting **Due** (added to next month) / **Advance** (used next month) / **Settled**.
- **Monthly screen** (`lib/features/entries/screens/monthly_entries_screen.dart`): bill card (Total Liters, Rate, Delivery Days, Total Amount + Send WhatsApp Bill) → Other Items Purchased → Balance Overview → **calendar month grid** (liters per collected day, red dash for missed past days, today circled; tap a date to add/edit). Payment entry is the floating button.

### Customers
- One form for add and edit (`CreateCustomerPage`, `EditCustomerPage` wraps it): Contact (name, phone) and Daily milk (liters, price, live daily amount).
- **Phone rule** (`toIndianMobile`): `+91 98765 43210`, `919876543210`, `098765 43210` → `9876543210`; stored as `+91XXXXXXXXXX`. Stripping happens only past 10 digits, so typing "+91…" key by key ends correct.
- **Search rule** (`lib/features/customers/customer_search.dart`, used by every list): a number (`5`, `#5`, `૫`) matches the assigned customer number exactly (leading zeros ignored) plus names containing that number; plain text matches the name only; phone numbers are never searched.

### Messages (WhatsApp)
- Tabs: Entries Done, Sent, All (+ Failed when any). Opens on Entries Done if any entry is unsent, else Sent.
- Select mode: one **Select all** checkbox; selection is unrestricted. Bulk send queues a background job; the server skips customers without a valid phone (it re-sends already-sent ones).
- Daily and monthly bills use fixed WhatsApp templates (`daily_milk_delivery_update`, `dairy_milk_bill_update`), so item names cannot appear in them — only totals.

### Calendars
Every date picker uses `showAppDatePicker` (`lib/ui/app_date_picker.dart`, app palette, same parameters as `showDatePicker`). Every date/month switcher shows `DateSwitchProgressLine` while loading.

### Languages
English, Hindi, Gujarati via `T.t('English text')` (`lib/core/l10n/app_language.dart`); missing keys fall back to English. Keys must be unique per language map (duplicates break the build).

## 5. Performance rules learned
- Each query costs ~100 ms (DB in Singapore). Prefer one query over several: upserts, `GROUP BY` sums, `Promise.all` for independent reads.
- Never wrap an indexed column in a function (`DATE(entry_date)` disabled the `(did, entry_date)` index). `entry_date` is a `date` column — compare it directly.
- `distributorFor` caches the user → distributor id so MikroORM serves it from the request identity map the auth guard already filled.
- App: show cached data first, refresh in the background; confirm saves after one round trip; log request bodies only in debug builds.

## 6. Known gaps
- No morning/evening shift support — one entry per customer per day.
- Other items can be entered only from the milk entry sheet (not from the monthly calendar day editor).
- Dashboard "Total Amount" is milk only.
