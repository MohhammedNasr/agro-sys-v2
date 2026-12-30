# AgroNova

Agronova is a Flutter workspace for company administration and installation contract records. Company administrators manage employees and roles. Administrators and managers can register contracts, set goals, and log dated history. Every signed-in user sees the companies where they have an active membership.

Follow the [Arabic interface design standard](docs/ARABIC_UI_UX_STANDARD.md) for Arabic copy, typography, navigation, forms, and keyboard operation.

Choose a tab on **الرئيسية** for GL, AR, AP, Assets, CM, projects, Inventory, procurement, site operations or company administration. Select an icon below the tabs to open the task. See [Finance setup and journal posting](docs/FINANCE.md), the [Excel implementation template](assets/finance/AgroNova-GL.xlsx), [Assets](docs/FIXED_ASSETS.md), [Inventory](docs/INVENTORY.md), [Project costs](docs/PROJECT_COSTS_QUICKSTART.md) and [Ask AgroNova](docs/WORKFLOW_ASSISTANT.md).

## Employee access

[Open AgroNova](https://agro-sys-v2.vercel.app/) and sign in with your employee account. On Windows, open [Install AgroNova on Windows](https://agro-sys-v2.vercel.app/download/windows) and select **تنزيل لنظام Windows** or **Download for Windows**. Open the downloaded `AgroNovaSetup.exe` once. Running it adds AgroNova to the desktop and Start menu for the current user and opens the workspace in a dedicated Edge or Chrome window. Use the same browser profile on a shared device to preserve its local drafts and attendance queue. Sign out when switching employees.

Successful builds from GitHub’s `main` branch go live on the same address. Opening the app or refreshing loads the latest version. An open session checks for a new release every five minutes while visible and offers a reload. Finish your entry before selecting it. The Windows setup itself is unsigned, so Windows or your organization's software policy may require first-install approval.

Vercel builds the Flutter frontend with `tool/build_hosted_web.sh`. The Windows installer workflow runs on changes to its packaging and verifies installation, app launch and removal on Windows before publishing the download. Database migrations for schema-changing releases are a separate administrator operation.

### Sharing a page

Copy the address bar after opening a page. The [asset register](https://agro-sys-v2.vercel.app/assets) and [item register](https://agro-sys-v2.vercel.app/items) also have **نسخ الرابط** for users in the desktop window. Other useful links include [inventory](https://agro-sys-v2.vercel.app/inventory), [warehouses](https://agro-sys-v2.vercel.app/warehouses), [projects](https://agro-sys-v2.vercel.app/projects) and [daily attendance](https://agro-sys-v2.vercel.app/attendance).

Use **Assets → Asset register** (**الأصول ← سجل الأصول**) for equipment and furniture. The warehouse manager records each asset and its purchase price once. An authorized accountant selects **Accounting** (**المحاسبة**) on the same row to complete the financial details. Books, depreciation, posting and financial reports require separate permissions. Use **Inventory** (**المخزون**) for consumables, spare parts and stock movements.

These links open a page in the recipient’s own authorized workspace. They do not grant permissions or carry unsaved values or search filters. Contract links retain the company and contract IDs. Previously saved hash links still work. The exact `/assets` rewrite must never match Flutter resources below `/assets/`.

## Run on another device

Anyone can clone the repository. This checkout was tested with Flutter 3.41.4 and Dart 3.11.1. Run `flutter doctor` to check the toolchain for your target. The Mac app requires macOS, Xcode and CocoaPods.

```sh
git clone https://github.com/MohhammedNasr/agro-sys-v2.git
cd agro-sys-v2
cp .env.example .env
flutter pub get
flutter run -d macos --dart-define-from-file=.env
```

On Windows, use `Copy-Item .env.example .env` in PowerShell. On Windows or Linux, launch the web app with `flutter run -d chrome --dart-define-from-file=.env`. For Android or iOS, run `flutter devices` and substitute the device ID for `macos`. iOS development requires a Mac.

For the Windows desktop shortcut, install Node.js 18 or newer. After creating `.env` and running `flutter pub get`, run `flutter build web --no-web-resources-cdn --dart-define-from-file=.env` from this folder. Double-click **Start AgroNova.cmd** to open [the local web app](http://127.0.0.1:55540/). Rebuild after changing the source or configuration. The launcher serves the compiled app on this PC and uses the Supabase connection configured at build time.

The template contains the two public values required for the hosted app. Flutter reads them at build time through `--dart-define-from-file`. You can also pass `config/hosted.json` directly. Enter the employee email and password on the app’s sign-in screen. For a Mac used as an attendance station, start the web station with `./'Start AgroNova Cloud.command' --web` and enable the optional `KIOSK_WEB_URL` line in `.env` before running the native app.

Sign in with your existing AgroNova account. The included `config/hosted.json` contains the project URL and publishable client key. The app reads live records directly from Supabase. Cloning on a new device does not require database migrations or a data import. Local drafts and pending offline attendance entries stay on the device that created them. Use a separate Supabase project or the local preview below to experiment with data.

## Open the local Mac preview

The browser preview uses the Flutter SDK, Python 3, Homebrew PostgreSQL 17 and PostgREST on Apple Silicon. The first launch installs a pinned Supabase Auth release into the project’s private local directory. It serves the app only on this Mac.

Double-click **Start Agronova.command** in Finder or run `python3 tool/preview_macos.py` from this folder. Open [the local preview](http://127.0.0.1:55460) and use the password and email in `.local/first-login.txt`. The launcher provisions a local first administrator and keeps the preview database in the ignored `.local/` folder between runs.

To provision another local login while the preview is running, use `python3 tool/preview_macos.py --add-user EMAIL`, with the same email you enter in the employee roster. The command prints that account’s local password. Keep these credentials with the local preview.

## Set up with the Supabase CLI

Run these commands from the project folder. You need the Flutter SDK, a browser, Supabase CLI 3.x and a running Docker-compatible container runtime. This repository includes the CLI configuration and migrations. [Supabase CLI setup](https://supabase.com/docs/guides/local-development/cli/getting-started)

```sh
supabase config validate
supabase start
supabase migration up
supabase status
```

The local API normally runs at `http://127.0.0.1:54321` and Studio at `http://127.0.0.1:54323`. Use the API URL and public publishable key shown by `supabase status`. If your local stack reports an **anon** key, use that as the public key. Open local Studio and follow **Create the first administrator** below. Public sign-up is disabled in the local configuration.

## Set up a hosted Supabase project

1. Create a Supabase project. In its Auth settings, allow email/password sign-in, keep email confirmation enabled, and disable **Allow new users to sign up** and **Allow anonymous sign-ins**. [Auth configuration](https://supabase.com/docs/guides/auth/general-configuration)
2. Link the CLI and inspect the migration list before applying it.

   ```sh
   supabase login
   supabase link --project-ref YOUR_PROJECT_REF
   supabase db push --remote --dry-run
   supabase db push --remote
   ```

3. Get the project URL and publishable key from the hosted project's **Connect** dialog. Open the hosted Dashboard and follow **Create the first administrator** below. [Hosted projects and CLI targets](https://supabase.com/docs/guides/local-development/local-and-hosted-projects)

### Open the hosted workspace on this Mac

On this Mac, double-click the **AgroNova** icon on the Desktop. It opens the native app in `~/Applications/AgroNova.app` and connects to the hosted workspace. Sign in with your existing AgroNova account on first launch. **Start AgroNova Cloud.command** also opens the installed Mac app.

The cloud launcher defaults to `config/hosted.json`. An optional `.local/hosted/client.json` overrides those settings for launcher builds on this machine. To open the browser version or start the web server for the separate attendance camera station on this Mac, run `./'Start AgroNova Cloud.command' --web`. The local demo uses a separate database.

To rebuild the native app from the project folder, quit AgroNova and run:

```sh
flutter build macos --release --dart-define-from-file=config/hosted.json --dart-define=KIOSK_WEB_URL=http://127.0.0.1:55540/kiosk/
ditto build/macos/Build/Products/Release/AgroNova.app "$HOME/Applications/AgroNova.app"
```

To rebuild and serve the hosted workspace from the project folder:

```sh
flutter build web --release --no-web-resources-cdn --dart-define-from-file=config/hosted.json --output=.local/hosted/web
python3 -m http.server 55540 --bind 127.0.0.1 --directory .local/hosted/web
```

### Create the first administrator

1. In Supabase **Authentication → Users**, use **Add user → Create new user** to create the first administrator with an email and password. Confirm the account's email. For a local test account, use the auto-confirm option.
2. Open [supabase/bootstrap.sql](supabase/bootstrap.sql). Replace the four placeholder values with the confirmed account email, administrator name, company name and unique company code.
3. Run the edited script in the target project's SQL Editor as the database owner. Bootstrap runs once against an empty Agronova database. Use **New company** inside the app for subsequent companies.

## Run Flutter

Use the public API URL and public publishable key from the same Supabase project. Keep the service-role key, secret key and database password in trusted server tooling.

```sh
flutter pub get
flutter run -d chrome --web-port=3000 \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT_REF.supabase.co \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=YOUR_PUBLIC_KEY
```

For the CLI stack, substitute the local API URL and its public key. For a release web bundle, use `flutter build web --release` with the same two defines and serve `build/web` over HTTPS. For Android or iOS, use a configured Flutter device or simulator and an API URL reachable from that device. A physical phone can use the hosted HTTPS URL.

Sign in with the confirmed email and password. The company administrator can open **الموظفون → إضافة موظف** and enter a colleague’s name, work email and role. The Supabase operator creates or reuses a confirmed Auth user with that same email. On sign-in, Agronova links pending active memberships to the verified identity. To revoke workspace access, deactivate the membership in Agronova.

Open **الإعدادات** to access contracts, company details, employees (or your own membership) and permissions. In **العقود**, choose **إضافة عقد** to create an installation file. Start a draft with its reference and title. Add the client, scope, and dates as they become available. Client and scope are required when activating or closing the contract. Add goals and dated history with a source reference from the saved contract file.

### مساحة العقد

افتح «الإعدادات ← العقود» ثم ابحث باسم العقد أو رقمه أو العميل وافتح صف العقد. يمكن للمدير والمسؤول الوصول إلى السجل أيضًا من «الرئيسية ← المشروعات ← العقود». لكل عقد رابط ثابت يتضمن معرّف الشركة والعقد والصفحة. يمكن مشاركة الرابط أو تحديث الصفحة والعودة إليها بعد تسجيل الدخول بالحساب المخوّل. يفتح اختيار صف من سجل العقود مساحة العقد نفسها. تعرض قائمة عقد التركيبات بياناته ومراحل سير العمل وأهدافه وسجله. يعيد زر «مساحة الشركة» قائمة الشركة وإعداداتها.

### تجربة لوحة المفاتيح

في «بحث في العقود»، اكتب جزءاً من الرقم أو الاسم واضغط Enter للانتقال إلى النتائج. اختر الصف بالسهمين ↑ و↓، وافتحه بـ Enter. يعيدك Esc إلى نفس الصف مع بقاء البحث والتصفية. على الهاتف افتح العقد بلمسة وعد من سهم الرجوع.

### المسودات والبحث

يحفظ النموذج ما تكتبه على هذا الجهاز أثناء العمل. لاستعادته افتح نفس النموذج في الشركة والحساب نفسيهما خلال سبعة أيام من آخر تعديل، مستخدماً نفس التطبيق أو ملف المتصفح. بعد تحديث صفحة الويب دون اتصال، أعد فتح النموذج عند عودة الشبكة. يكتب زر الحفظ التغييرات في سجل الشركة بعد تأكيد الخادم.

تعرض العقود والموظفون والأهداف وأحداث العقد ٣٠ نتيجة في الصفحة، ويعرض محدد الشركة ٢٠. يشمل البحث جميع النتائج المسموح بها، ويشمل النطاق الزمني يومَي البداية والنهاية. يعتمد سجل الموظفين على يوم الإضافة بتوقيت القاهرة.

## Verify

```sh
flutter analyze
flutter test
bash supabase/tests/local.sh
```

The SQL checks need `rg` and local PostgreSQL tools (`initdb`, `pg_ctl`, `psql`). Set `AGR_PG_BIN` to their bin directory if they are outside `PATH`. The test script runs in a disposable PostgreSQL cluster. See the [Phase 1 acceptance walkthrough](docs/PHASE_1_BUILD_PLAN.md#acceptance-walkthrough) for the signed-in checks across roles and companies.


### Native sign-in smoke test

The integration test signs in to a **loopback development preview**, opens the workspace and contract register, and signs out. Supply a private, ignored JSON file containing SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY, AGR_SMOKE_EMAIL and AGR_SMOKE_PASSWORD. Use a local test account. Keep private defines and any test builds containing them outside deployment artifacts. For Android, use adb reverse tcp:55460 tcp:55460 to reach the loopback preview.

```sh
flutter test integration_test/phase_one_smoke_test.dart -d DEVICE_ID --dart-define-from-file=PRIVATE_LOCAL_FILE
```

## Site workforce

Open **الإعدادات ← العاملون بالموقع** for the site worker register, housing, daily attendance sheet and station administration. Workers have permanent company codes and can clock in without a login. The two site browser stations pair independently and share reconciled records through Supabase. Open `/kiosk/` on the prepared laptop or backup phone. The camera and offline storage require HTTPS or localhost. Serve the complete Flutter web build so that the service worker, fonts and models share its origin. Native Flutter manager builds can open the deployed station with `--dart-define=KIOSK_WEB_URL=https://your-app.example/kiosk/`.

Apply the project migrations in order before serving this build against a new database. The comparison and import utility reads the two original Excel workbooks and the housing Word document. Its default mode prints counts. Pass `--sql` to generate a transactional, repeatable import for a specified company and site. Treat generated import SQL as private employee data. [Arabic operating guide](docs/SITE_WORKFORCE.md)
