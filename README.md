# RPC Builders Supply — mobile app (Flutter)

Android / iOS app for RPC Builders Supply, built on the same backend API as the web app
(`Backend/`). One sign-in screen serves everyone. **What you see depends on who signs in:**

| Account | Lands in | Look & feel |
|---|---|---|
| Website customer | Shopping app: home, products, quote cart / RFQ, my orders, account | Website theme: navy + site orange, **Baloo 2** headings, **Inter** body, **IBM Plex Mono** codes |
| Panel user (staff, admin, vendor) | ERP workspace: dashboard + only the modules their role and designation allow | Panel theme: **Outfit**, light / dark mode |

The login screen opens on staff sign-in, which uses the panel login `POST /auth/user/login`, so
staff logins still appear in the activity log. A **Sign in as customer** text link under the button
switches to customer sign-in (`POST /auth/customer/login`), and **Sign in as staff** switches back; the
last choice is remembered. If the credentials belong to the other kind of account, the app switches
to the right sign-in and asks the user to tap Sign in again;
a staff account is never given a customer session.

Like the web login, the sign-in screen has a **moon / sun button** next to the Secure badge: light mode
is a white card on navy, dark mode a navy card on a deeper navy. The choice is the same light / dark
setting the staff workspace uses, and the splash screen follows it too. The Android launch screen is
navy (deeper navy in system dark mode) so the app never opens on a white flash.

## Run it

```bash
cd mobile_app
flutter pub get

# Production server (default): https://rpc.askeva.io/api
flutter run

# Dev server: https://rcpdev.askeva.io/api
flutter run --dart-define=ENV=dev

# Local backend (npm run dev in Backend/)
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:5005/api      # Android emulator
flutter run --dart-define=API_BASE_URL=http://<your-PC-LAN-IP>:5005/api  # physical phone, same Wi-Fi
```

| Server | URL | Command |
|---|---|---|
| Production (default) | `https://rpc.askeva.io/api` | `flutter run` |
| Dev | `https://rcpdev.askeva.io/api` | `flutter run --dart-define=ENV=dev` |

In VS Code, Run and Debug (Ctrl+Shift+D) has **RPC app · Production**, **RPC app · Dev** and
**RPC app · Production (release)**. When the app is not on production, the sign-in screen shows a
small badge naming the server.

- **Long-press the logo on the sign-in screen** to change the server at runtime: one tap for Production or
  Dev, or type any URL. The setting is saved on the device (Reset returns to the build default), and
  `/api` is appended if you leave it out.
- Debug builds allow plain HTTP. Release builds on Android require HTTPS.

### Release build

```bash
flutter build apk --release                                                     # production
flutter build apk --release --dart-define=ENV=dev                                 # dev
```
Before publishing, set up release signing (`android/app/build.gradle.kts`). The app icon is generated from `assets/icon/app_icon.png` (`dart run flutter_launcher_icons`).

```bash
flutter analyze   # static checks
flutter test      # permission-engine tests (ported from the web)
```

## Customer app

- **Home**: hero banners (`/hero-banners`), quick links, categories, deals, stats, bulk-quote panel, reviews.
- **Products**: categories → sub-category chips, brand filter, sort, search, deals filter.
  - Prices show once signed in, with the same rate rules as the website: spec-option rates, then
    brand + grade combos, then base price, plus GST when the product is tax-exclusive.
- **Quote cart → RFQ**: saved on the device and submitted with `POST /rfqs`. The confirmation shows the RFQ number.
- **Bulk quote**: `POST /rfqs` with `quotationType: bulk`.
- **My Orders**: Current / Past tabs, progress timeline, payment status, cancel while pending, and rate after delivery.
- **Account**: delivery details (district, pincode, address), change password, sign out.

## Staff workspace

The menu is filtered with a Dart port of the panel's permission rules
(`permissionUtils.js`, `designationAccess.js`, `useAdminAuth.js`), so it shows the same modules as the web:

- Super admin sees everything.
- The designation sets the maximum modules a user can reach.
- The role decides the exact actions. View never grants create, update or delete.

Every module is built natively and follows the web page's flow, with the same APIs. The app never
opens the web panel; external links are only phone, WhatsApp, email and uploaded files.

| Menu | Screens |
|---|---|
| Dashboard | Designation-aware KPIs, date range, module cards, revenue and lead charts, top clients, recent activity |
| CRM & Sales | CRM dashboard; Activities; Lead assignment rules; Lead Management (Table / Card / Kanban / Calendar views, Sales Rankings, Leads History, Import, Export, Deleted History, Inactivity); Customers (Import, Export); Customer RFQ (quotation to order, credit requests); Companies; Contacts; Agents |
| Order Management | Orders dashboard, order flow, orders, dispatch manager, tracking, payments and approvals |
| Vendor Management | Vendor dashboard, vendors (add / edit, assignments, ratings) |
| Inventory | Inventory dashboard, items and stock |
| HR | HR dashboard, staff, attendance, payroll, incentives |
| Accounts | Accounts dashboard, purchase, sales, expenses, payments, approvals |
| Website | Website dashboard, home, about, services, products, deals, blogs, footer, with image uploads |
| Operations | Documents, vehicles (expenses, reminders), planning (leads, work orders, job worker tasks), lab, reports |
| Administration | Users, roles and permission matrix, activity log, system settings (integrations, configurations, invoice) |
| Notifications | Paged list, unread filter, mark read / mark all; each notification opens its native screen |
| Profile | Edit name / phone, change password, dark mode, sign out |

Import reads `.xlsx` or `.csv`; Export saves an `.xlsx` file with the web's columns.

## Code layout

```
lib/
  core/        config (API URL), network (Dio client), theme (web + panel), utils, secure session storage
  data/        models and repositories (catalog, customer, staff)
  state/       AuthController, QuoteCart, ThemeController, NotificationCenter (socket + polling)
  features/
    auth/      splash, unified login, customer register, server settings
    customer/  website experience
    staff/     permissions.dart, staff_nav.dart, dashboard, CRM, orders, ops, notifications, profile
  router.dart  go_router; redirects by session type
  app.dart     providers + theme switch (website vs panel)
```

## Backend notes

These were found while building the app and are still open on the backend:

1. **Order cancel reason is dropped.** The cancel validator keeps `cancelReason`, but the controller reads `reason`.
   The app sends both, but the backend should read one consistent field.
2. **`PUT /auth/profile` can change a password without checking the current one.**
   The app only uses `PUT /auth/change-password`, which does check it.
3. **The Socket.IO `authenticate` event trusts the `userId` the client sends.** Any client can join another
   user's room. The server should verify the JWT on the socket handshake.
4. **Customers have no endpoint to list their own RFQs.** The app confirms submission with the RFQ number only.
5. **The service-enquiry route exists but is not mounted in `server.js`.**
6. **Socket.IO is not proxied on the hosted servers.** On `rcpdev.askeva.io` and `rpc.askeva.io`,
   `/socket.io/` returns the website page. nginx needs a `location /socket.io/` block that proxies to
   the Node backend with the `Upgrade` / `Connection` headers. Until then, the app updates the unread
   badge by polling every 60 seconds.
