# Dairy Desk – Bug List (11 Dec 2026)

Owner: Yash · App repo: `yashpatoliya14/dairy` (Flutter) · Backend repo: `yashpatoliya14/dairy-backend` (NestJS)
Base for this list: the `development` branch of both repos (app 1.1.39, build 101).

---

## READ THIS FIRST (instructions for Claude)

1. **Audit before you fix.** Before touching the list below, research the code yourself:
   - **Payment flow** (app `lib/views/plans_screen.dart`, backend `src/payments/*`): order → Razorpay → verify → webhook → plan turned on. Check prices, credit math, double-apply, failed/abandoned payments.
   - **Customer bill flow** (entries → monthly bill → carry-over balance → payments received → WhatsApp/PDF bill): check the totals are right and match what a dairy actually does every month.
   - **Database, services and APIs**: wrong data, missing validation, missing transactions, data that can be lost.
   If you find a bug at the database, service or API level, **add it to the "Found by Claude" table at the end and fix it one by one, without asking.**
2. **Then fix the bugs below, one by one, in priority order** (P0 first).
3. **Fix only what each item says.** Do not "improve" other screens, rename things or change other behaviour. If an item is unclear, keep the current behaviour and write the question in the final report.
4. **Follow `AGENTS.md`** in the app repo (version bump in `pubspec.yaml` + `app_update_service.dart`, backend version config in `src/app.service.ts`, update tests).
5. **At the end, write a final report** (also as a PDF): for every item, *Before* (what was wrong) → *After* (what you changed, which files), and how it was tested. Include anything you could not do and why.

Words used in this list: **panel** = one of the five bottom-bar sections (Dashboard, Customers, Mic, Messages, Settings). **Distributor** = the dairy person using the app.

---

## Summary

| # | Priority | Area | Title |
|---|---|---|---|
| 1 | P0 | Login | Google sign-in creates the account before setup is finished |
| 2 | P0 | Login | Existing email/password account cannot log in with Google |
| 3 | P0 | Login | Google user never knows a password, so later login is blocked |
| 4 | P0 | Mic | Mic auto-saves the entry with default milk; must show a list and let the user choose |
| 5 | P0 | Mic | Mic keeps closing/reopening and captures broken words |
| 6 | P0 | Mic | Remove English/Gujarati/Hindi choice; one mic for all languages |
| 7 | P0 | Mic | Mic must find a customer by number ("10") as well as by name |
| 8 | P0 | Buttons | Sometimes a tap on Entry / Add customer / other buttons does nothing |
| 9 | P1 | Payment | Buying the same plan again shows "pay only ₹1" |
| 10 | P1 | Customers | Mobile number must be optional when adding a customer |
| 11 | P1 | Customers | Tap on a customer row should open the Entry popup (not details) |
| 12 | P1 | Customers | "Add customer" button hides the last customer in the list |
| 13 | P1 | Data refresh | New customer (and other data) does not show until pull-to-refresh |
| 14 | P1 | WhatsApp | Manual send works only with normal WhatsApp, not WhatsApp Business |
| 15 | P1 | WhatsApp | Customer details → WhatsApp message form: buttons hidden at the bottom of a long scroll |
| 16 | P1 | Settings / Onboarding | New account must be asked for default milk (liters) and price first |
| 17 | P2 | Bulk add | Milk card scan reads wrong / mixed-up details |
| 18 | P2 | Messages | "Select all" is not visible directly |
| 19 | P2 | Dashboard | Dashboard scrolls although nothing is below; make it fixed |
| 20 | P2 | Dashboard | Small arrows on "Collection progress" / "Message" cards do not look like buttons |
| 21 | P2 | Bottom bar | "Dashboard" and "Customers" labels are too long and look crowded |
| 22 | New feature | Signup | Verify mobile number with SMS OTP |

---

## P0 – Login (Google sign-in)

### 1. Google sign-in creates the account before setup is finished

**Steps:** New Gmail → *Continue with Google* → pick account → the "Dairy Desk" setup page (name, dairy name, mobile) opens → close the app without filling it → open again → *Continue with Google* with the same account.

**Now:** The account is already created at step 1 (with a trial plan and a dummy dairy name "*FirstName* Dairy"). The user goes through the setup page again, but the account exists with broken/incomplete data.

**Expected:** The account is created **only when the setup page is submitted**. If the user cancels, nothing is saved, and next time they start fresh. (If an incomplete account already exists from an older version, the setup page must be shown until it is completed, and it must not create a second account.)

**Where:** backend `src/auth/auth.service.ts` → `googleLogin()` (calls `createAccount()` immediately and returns `needsSetup: true`); app `lib/main.dart` (`GoogleSetupPage`, `res['needsSetup']` around line 492).

**Hint:** `/auth/google` for a new email should return "setup needed" plus a short-lived signed token holding the verified Google email, and a new endpoint (e.g. `/auth/google/complete`) creates user + distributor + trial in one transaction when the setup form is submitted.

### 2. Existing email/password account cannot log in with Google

**Steps:** Account created 15 days ago with email + password → log out → *Continue with Google* with the same Gmail.

**Now:** Error "Email is already registered. Please log in with your email and password."

**Expected:** Google sign-in works for **any** account with that email. Google has verified the email belongs to this person, so log them in (and remember Google is linked).

**Where:** backend `src/auth/auth.service.ts` → `googleLogin()` (`if (user.authProvider !== 'google') throw ConflictException`).

**Security note:** if the existing account's email was **never verified** (`emailVerified = false`), someone else may have registered it. In that case, on Google login, mark the email verified and invalidate the old password (force reset) so the real owner gets the account.

### 3. Google user never knows a password, so later login is blocked

**Steps:** Create account with *Continue with Google* (no password is ever typed) → some days later log out → log in again.

**Now:** User is told to use email + password, but they never set a password; the only way is *Forgot password*.

**Expected:** *Continue with Google* always works for them (fixed by #1 and #2). Also, on the email/password login screen, if the account was created with Google and the user tries a password, show "This account uses Google sign-in. Tap Continue with Google." (Optional: let them set a password from Settings → Profile.)

**Where:** backend `googleLogin()` and `login()` in `src/auth/auth.service.ts`; app login screen in `lib/main.dart`.

---

## P0 – Microphone (voice entry)

Files: `lib/widgets/voice_entry_sheet.dart`, `lib/services/voice_entry_parser.dart`, `lib/services/customer_search.dart`.

### 4. Mic auto-saves the entry with default milk

**Now:** Say "Haresh" → Haresh is found → after a 3-second countdown the **default** liters (e.g. 2 L) are saved automatically. But today Haresh may need 10 L.

**Expected:** Never save automatically. After speaking, show the **list of matching customers** (all Hareshes). For each one show two buttons:
- **Default entry** – saves the default liters/price for that customer.
- **Edit** – opens a small popup with default liters and price filled in, editable, then Save.
The user picks the customer; nothing is saved until they tap.

**Where:** `_autoSaveDelay`, `_countdown` and `_save()` in `voice_entry_sheet.dart`.

### 5. Mic keeps closing/reopening and captures broken words

**Now:** Speaking one sentence gives broken words; the mic starts, stops after 1–2 seconds, starts again, again and again. Wrong customer is found.

**Likely cause:** Android's recognizer ends after a short pause (`pauseFor: 3s`), and the sheet restarts listening every 300 ms (`_relisten()` calls `_listen()`, which also re-runs `_speech.initialize()` every time). A result is taken from partial words when the session ends (`_onStatus` → `_handle([_heard])`).

**Expected:** The mic stays open smoothly while the user speaks a full sentence; the full sentence is captured; no flicker/beep loop. Test on a real Android phone.

### 6. Remove the language choice (English / ગુજરાતી / हिंदी)

**Now:** The mic popup shows three language options and listens only in the chosen language (`_locales`, `_langLabels`, `localeId: _locales[_lang]`).

**Expected:** Remove the three options. Tap mic → speak in any of the three languages → customer found. (E.g. listen with `en_IN` and/or try alternates in `gu_IN`/`hi_IN`; the parser already understands all three scripts.)

### 7. Mic must find a customer by number

**Now:** Saying "10" does not find customer number 10 — it is taken as liters, or searched as a name. Only "number 10" works.

**Expected:** Search works both ways: a spoken customer number finds that customer, and a spoken name finds by name — same as the search box in the Customers panel.

---

## P0 – Buttons sometimes do nothing

### 8. Tap shows ripple but nothing opens (Entry, Add customer, others)

**Now:** Sometimes tapping **Entry** shows the tap animation but the entry form does not open. Same seen with **Add customer** and some other buttons. It happens only sometimes.

**Expected:** Every tap always opens its screen. Find the root cause and fix it in the shared code (not one button at a time).

**Places to check:**
- `lib/main.dart` ~line 2087: Add customer button has `onPressed: controller.loading.value ? null : ...` — it is disabled while *any* background load is running (resume refresh, pull-to-refresh).
- GetX navigation (`Get.to`, `Get.back`) while a `Get.snackbar` is open: `Get.back()` may close the snackbar instead of the page/dialog, and a new route may be blocked.
- Bottom sheets opened while another is still closing; awaiting network calls before opening the sheet.
- Tap target of the Entry button is very small (~26 px high; see #11).

---

## P1 – Payment

### 9. Buying the same plan again shows "pay only ₹1"

**Steps (test server):** Buy the ₹99 plan with Razorpay → success → open Plans again → choose the same ₹99 plan.

**Now:** It shows "your remaining credit" and **pay only ₹1**.

**What really happens (backend `src/payments/plan-selection.ts`):** buying the same plan is treated like an *upgrade*. `upgradeCredit()` gives credit for the unused days of the current plan (₹98 right after buying), so pay-now = ₹99 − ₹98 = ₹1, and `applySelection()` starts a **new full month from today** and gives the plan's messages again (minus the unused share). Near the end of the month the credit is close to ₹0, so the price is close to ₹99 — but the flow is still confusing and wrong for a "same plan" purchase.

**Expected (decide and apply one rule):**
- Choosing the **same plan** (same tier, same customers, same period) while it is active must **not** be an upgrade with credit. Either block it ("You are already on this plan. It renews on [date].") or treat it as a **renewal at full price that starts after the current period ends** (`renewsAt`), keeping the old days.
- Credit is only for a real upgrade (higher tier / more customers / monthly → yearly).
- Check also: a pending plan payment and the Razorpay webhook cannot apply twice; the app shows the correct plan right after payment.

**Where:** backend `upgradeQuote()`, `downgradeReason()`, `applySelection()` in `src/payments/plan-selection.ts`; `src/payments/payments.service.ts`; app `lib/views/plans_screen.dart`, `lib/widgets/plan_widgets.dart`. Update `plan-selection` tests.

---

## P1 – Customers panel

### 10. Mobile number must be optional when adding a customer

**Why:** Dairy owners say some customers have no mobile number. They still want to track the record and, at month end, show the bill screen/screenshot to the customer in person.

**Now:** App and backend require a mobile number.

**Expected:** Mobile number optional everywhere a customer is created/edited (single add, edit, bulk add). If it's empty: customer is saved; WhatsApp/SMS send for that customer is disabled with a clear note ("No mobile number"), and bulk send skips them. Everything else (entries, bill, PDF) works.

**Where:** backend `src/customers/dto/create-customer.dto.ts` (`@IsNotEmpty() phoneNumber`), any uniqueness/notification code that assumes a phone; app `lib/main.dart` `_validateCustomerPhone(...)` (~line 5594, `required`), messaging screens that send to the phone.

### 11. Tap on a customer row should open the Entry popup

**Now:** In the customer list, the **Entry** button is small; a tap slightly outside it opens **customer details**. Distributors are in a hurry, so they go back and tap again carefully. Slow.

**Expected:** Tapping anywhere on the customer row opens the **Entry popup** for that customer. Customer details open from a separate, clear control (e.g. the name/avatar or a "Details" / ⋮ button). The Entry button itself stays and is bigger (at least 48 dp).

**Where:** `lib/main.dart` customer card: `_openDetails()` (~line 2241) and `_addMilk()` (~line 2152), Entry button (~line 2593).

### 12. "Add customer" button hides the last customer

**Now:** The floating "Add customer" button at the bottom right covers the last customer's details.

**Expected:** Move it to a place that does not cover the list (e.g. an "Add" button in the Customers panel header/app bar, next to search), or add enough bottom padding so the last row is fully visible. Keep it easy to find.

**Where:** `lib/main.dart` ~line 2087 (`floatingActionButton`).

### 13. New data does not show until pull-to-refresh

**Now:** After adding a customer, the new customer is not in the list until the user pulls to refresh. The same "must pull to see new data" problem happens in one or two other panels.

**Expected:** After any add/edit/delete/entry/payment, every panel that shows that data updates by itself, immediately. Pull-to-refresh stays only as an extra.

**Where to start:** `lib/main.dart` `_openAddCustomer()` (~line 1837; reloads only when the page returns `true`), `DashboardController` (`lib/controllers/dashboard_controller.dart`), `lib/services/resume_refresh.dart`. Check each panel (Dashboard, Customers, Messages, Settings, customer details, monthly entries).

---

## P1 – WhatsApp (manual send)

### 14. Works only with normal WhatsApp, not WhatsApp Business

**Now:** "Open in WhatsApp" / "Send on WhatsApp" (manual, not API) opens normal WhatsApp. A user who has only **WhatsApp Business** sees "please install WhatsApp" and is stuck.

**Expected:** When both are installed, ask once: **WhatsApp** or **WhatsApp Business** (remember the choice, changeable in Settings). When only one is installed, use that one. Works for text messages **and** PDF bills.

**Where:** text: `lib/widgets/whatsapp_messaging_screen.dart` (~line 287, `whatsapp://send` / `wa.me`), `lib/widgets/send_whatsapp_bill_sheet.dart` (~line 534); PDF: `android/app/src/main/kotlin/com/example/dairy/MainActivity.kt` (`sendFileToWhatsApp`, always tries `com.whatsapp` first), `lib/services/milk_card_send_io.dart`. Manifest already lists both packages.

### 15. Customer details → "WhatsApp message" form: buttons at the bottom of a long scroll

**Now:** The form looks good but the user must scroll every time to reach **Send on WhatsApp** / **Open in WhatsApp**.

**Expected:** Keep all current functions. Make it fit one screen; if content is too long, keep the scroll but put the action buttons **fixed at the top (or fixed, always visible)** so the user never has to scroll to send.

**Where:** `lib/widgets/send_whatsapp_bill_sheet.dart`. Change only this form.

---

## P1 – Settings / first-time setup

### 16. Ask default milk and price on a new account

**Now:** Default milk (liters) and default price live in Settings; a new user may not know and adds customers with wrong defaults.

**Expected:** Right after a new account is created (email signup or Google setup), show a simple form: "Enter your default milk per customer (liters) and price for 1 liter." Save it to Settings. Then new customers get these values filled automatically.

**Where:** app signup / `GoogleSetupPage` flow in `lib/main.dart`, Settings save (`defaultLiters`, `defaultPrice`), backend `src/settings/settings.service.ts`.

---

## P2 – Other bugs

### 17. Bulk add: milk card scan reads wrong details

**Now:** Uploading milk cards in Bulk add does not pick the information correctly. Uploading a different (non-milk-card) image still "finds" customers with random/ambiguous data.

**Expected:** Correct name/number/liters/price from real milk cards; a photo that is not a milk card is rejected with a clear message, and low-confidence rows are marked for the user to check before saving.

**Where:** backend `src/customers/customers.service.ts` → `scanCards()` (Tesseract OCR `eng+guj+hin`) and `parseScannedCardText()`; app `lib/views/bulk_add_customers_screen.dart`. Test with real card photos.

### 18. Messages panel: "Select all" is not visible directly

**Now:** "Select all" appears only after entering selection mode (`_selectionMode`).

**Expected:** "Select all" is always visible at the top of the customer list in the Messages panel, so the user can tap it and send the WhatsApp message to everyone straight away.

**Where:** `lib/widgets/whatsapp_messaging_screen.dart` (~line 1283).

### 19. Dashboard scrolls although nothing is below

**Expected:** When the content fits the screen, the dashboard does not scroll (fixed). It may scroll only if content is really taller than the screen (small phones). Keep pull-to-refresh working.

**Where:** `lib/widgets/dashboard_screen.dart` (`ListView` ~line 123).

### 20. Dashboard: arrows on "Collection progress" and "Message" cards

**Now:** The two small arrows at the top right of these cards are not recognised as buttons.

**Expected:** Make it obvious they open something: e.g. a clear "View ›" / "Open" label or a bigger button style, and the whole card tappable.

**Where:** `lib/widgets/dashboard_screen.dart` (`showTapArrow` / grey `arrowUpRight` icon, ~line 526).

### 21. Bottom bar: "Dashboard" and "Customers" labels too long

**Now:** Five items: Dashboard, Customers, Mic, Messages, Settings. The first two labels are long and look crowded.

**Expected:** Shorter labels (e.g. "Home", "Customers" → in all three app languages, keep them short) or smaller font so all five have equal, comfortable spacing.

**Where:** `lib/main.dart` `_navTabLabels` (~line 1738) and translations in `lib/services/app_language.dart`.

---

## New feature

### 22. Verify mobile number with SMS OTP

**Goal:** At signup (and when the mobile number is changed), the backend sends an OTP by SMS; the number is saved only after the OTP is entered correctly.

**Blocker:** Indian SMS providers need DLT registration, which needs a registered business document. We do not have a business yet.

**Plan:** Build it behind a switch so it can be turned on later. Options to evaluate: Firebase Phone Authentication (Google sends the SMS; check current India pricing/limits), OTP over WhatsApp using our existing WhatsApp API, or a DLT SMS provider once the business is registered. Do not block signup until a provider is live.

---

## Found by Claude (fill in while working)

| # | Area (DB / service / API / payment / bill flow) | Problem found | Fix made (files) | Tested how |
|---|---|---|---|---|
| | | | | |

## Final report (fill in at the end)

| # | Before | After | Files changed | Tested |
|---|---|---|---|---|
| 1–22 | | | | |
