# Dashi

Dashi is an AI assistant for small businesses. It drafts customer replies using a business knowledge base, supports owner approval through messaging channels, and includes booking and content creation workflows.

The web app uses Rails 8.1, Hotwire, Tailwind CSS v4, DaisyUI v5, PostgreSQL, Solid Queue, and Solid Cable. You can run it locally without any API keys: text AI uses canned mock responses, uploaded files stay on disk, and email is saved locally.

## Run the web app locally

Run the project commands below from the repository root. The system installation examples use macOS with Homebrew, rbenv, and nvm; on Linux, install the equivalent dependencies, including PostgreSQL development headers for the `pg` gem.

### 1. Install dependencies and select the correct Ruby and Node versions

Required:

| Dependency | Version / purpose |
| --- | --- |
| Ruby | **3.3.7**, specified in `.ruby-version` |
| Bundler | **2.5.22**, specified in `Gemfile.lock` |
| Node.js | **22.22.2**, specified in `.nvmrc`; use **npm** |
| PostgreSQL | Version 16 is tested; the local role must be able to create databases |
| libvips | Image processing and upload previews |

If these system packages are not installed:

```sh
brew install rbenv ruby-build postgresql@16 vips pkgconf
brew services start postgresql@16
export PATH="$(brew --prefix postgresql@16)/bin:$PATH"
```

If you already have a running PostgreSQL server, use that server instead of starting another one on the same port.

Select Ruby in your current shell before running any `gem`, `bundle`, or Rails commands. For zsh with rbenv:

```sh
eval "$(rbenv init - zsh)"
rbenv install -s 3.3.7
ruby -v
gem install bundler -v 2.5.22
```

`ruby -v` must report **3.3.7**. Add your Ruby manager's initialization to your shell configuration if it is not already there; macOS system Ruby will not run this app.

With nvm installed and loaded in your shell:

```sh
nvm install
nvm use
node -v
```

Both nvm commands read `.nvmrc` from the repository root. If you use another version manager, select the same versions.

### 2. Configure local environment and database access

```sh
cp .env.example .env
export PGHOST=127.0.0.1
export PGPORT=5432
export PGUSER="$(id -un)"
unset DATABASE_URL
psql -d postgres -c 'SELECT current_user;'
```

Keep an existing `.env` if you have already configured one. The default example is sufficient for local startup: leave integration credentials blank and keep `APP_HOST=http://localhost:3000`. No Rails master key or encrypted credentials file is needed for basic local development.

`PGUSER` above matches a typical Homebrew PostgreSQL installation. If your database uses a different role, export that role instead, for example `export PGUSER=postgres`. Set `PGPASSWORD` if your server requires password authentication. Run `psql` successfully before continuing.

The app uses these separate databases:

- `dashi_public_development` — local application data, jobs, and Turbo Stream messages.
- `dashi_public_test` — disposable RSpec data.

Leave `DATABASE_URL` **unset** for this setup so it does not override the development/test database names. Keep the PostgreSQL variables exported in each terminal where you run Rails, or put your local connection settings in the ignored `.env` file.

### 3. Install project packages and prepare the database

```sh
bundle install
npm ci
bin/setup --skip-server
```

`bin/setup --skip-server` prepares the development database and clears local logs and temporary files. It does not create a login by default. Do not add `--reset` unless you intend to discard local data.

The root `npm ci` installs the Tailwind/DaisyUI dependencies. The mobile app and renderer have separate packages and are optional for running the web app.

### 4. Create a local demo login

Edit `.env` and set `DEMO_PASSWORD` to a password of your choice with at least **12 characters**. Then run:

```sh
SEED_DEMO_DATA=true bin/rails db:seed
```

This creates:

- Email: **`owner@example.test`**
- Password: the `DEMO_PASSWORD` you supplied
- Business: **Example Cafe**

The account is already confirmed, has no administrator privileges, and has notifications disabled. Re-running seeds preserves an existing account; changing `DEMO_PASSWORD` later does not reset that account's password.

Alternatively, register at `/signup`. With `RESEND_API_KEY` blank, confirmation emails are written to **`tmp/mail/`** instead of being sent. Open the generated mail file and visit its `http://localhost:3000/confirm?token=...` link to activate the account. Password reset emails are saved there too.

### 5. Start the application

```sh
bin/dev
```

Keep this running in an interactive terminal. It starts three processes from `Procfile.dev`:

| Process | What it runs |
| --- | --- |
| `web` | Rails/Puma at **http://localhost:3000** |
| `css` | Tailwind/DaisyUI CSS watcher |
| `jobs` | Solid Queue background workers |

`bin/dev` installs Foreman if needed. The CSS watcher requires an interactive terminal; in a non-interactive session it can exit and cause Foreman to stop the other processes. Use **Ctrl-C** to stop everything.

Open **http://localhost:3000/login** and sign in. The health endpoint at **http://localhost:3000/up** should return HTTP 200.

A new account first opens contact setup. For the demo account, choose SMS and enter the reserved example number **`+14155550123`** to continue without using a real phone number. Its notifications remain disabled. You can then try the text business assistant and browse the app. With no AI keys configured, responses are canned examples rather than real model output.

For later starts, select the same Ruby/Node versions, restore your PostgreSQL connection settings, and run `bin/dev` again. There is no need to rerun setup or seeds each time.

## Enable optional features locally

Restart `bin/dev` after editing `.env`.

| Feature | Additional setup |
| --- | --- |
| Real text AI | Set your own `GEMINI_API_KEY` or `ANTHROPIC_API_KEY`. Gemini takes precedence when both are set. |
| Voice onboarding | Requires your own Gemini key and access to the configured Live model, plus browser microphone permission. |
| Google sign-in | Set `GOOGLE_CLIENT_ID` and `GOOGLE_CLIENT_SECRET`; register `http://localhost:3000/auth/google/callback` in your OAuth client. Google Business Profile connection is a separate OAuth flow. |
| Facebook, Instagram, Google reviews | Configure the corresponding provider settings from `.env.example` and connect your own accounts. Webhooks require a reachable callback URL. |
| SMS, WhatsApp, Telegram | Configure your own channel credentials. Leave demo notifications disabled until you want real delivery. |
| Email delivery | Set `RESEND_API_KEY` and a verified `MAIL_FROM`; otherwise mail stays in `tmp/mail/`. |
| Cloud uploads | Configure the `STORAGE_*` variables; otherwise uploads stay in local `storage/`. |
| Billing | Use your own Stripe test keys and test webhook configuration. Not required to boot or explore the app. |

For an HTTPS development tunnel, first install and authenticate `cloudflared` for a domain you control. Set `DEV_HOST` to the hostname and `APP_HOST` to its full HTTPS origin in `.env`, then start `bin/dev`. In another terminal:

```sh
TUNNEL_HOSTNAME=dev.example.com bin/tunnel
```

Replace `dev.example.com` with your actual hostname. The tunnel helper creates/configures a named Cloudflare tunnel and its DNS route. Update provider callback URLs to the same hostname.

**Media generation is not fully offline.** FFmpeg is used for media processing. You can install the renderer packages and explore Remotion Studio locally:

```sh
brew install ffmpeg
npm ci --prefix video_renderer
cd video_renderer
npm start
```

The Rails video export path currently invokes **Remotion Lambda**, so installing FFmpeg and the Node packages alone does not enable end-to-end local video export. It also needs your own AWS/Remotion resources and credentials. A normal web startup does not require these.

## Mobile app and browser extension

For the mobile app, keep Rails running. In another terminal:

```sh
cd mobile
npm ci
cp .env.local.example .env.local
npm run ios
```

The local example points to `http://localhost:3000`, suitable for the iOS Simulator on the same Mac; running it requires Xcode and a simulator. For the Android emulator use `http://10.0.2.2:3000`. A physical phone needs your computer's reachable LAN address or an HTTPS tunnel, and Rails must listen on an interface the device can reach. See [mobile setup](mobile/README.md) for OAuth details.

For the browser extension, enable developer mode in Chrome's extension manager and use **Load unpacked** to select `extension/`. Its backend defaults to `http://localhost:3000`. Set `DASHI_EXTENSION_ID` in `.env` to the unpacked extension's ID if you want the web app to communicate with it, then restart Rails.

## Run tests

From the repository root, with the same PostgreSQL variables exported:

```sh
RAILS_ENV=test bin/rails db:prepare
bundle exec rspec
npm test
```

To check the mobile app:

```sh
npm ci --prefix mobile
npm test --prefix mobile
```

RSpec mocks external APIs. The optional live evaluation and provider-judge commands make real AI requests and are not part of the basic local setup.

## Common local setup issues

| Symptom | Check |
| --- | --- |
| Ruby 2.6, missing Bundler, or Rails version errors | Run `ruby -v` and `which ruby`; initialize your version manager and select Ruby 3.3.7 before installing gems. |
| PostgreSQL connection refused | Start PostgreSQL and confirm `PGHOST`/`PGPORT` match your server. |
| Database role does not exist or cannot create databases | Set `PGUSER` to an existing local role with database-creation permission, then retry the `psql` check. |
| Missing tables or pending migrations | Run `bin/rails db:prepare` with the same connection settings as `bin/dev`. |
| Missing or stale styling | Run root `npm ci` and use `bin/dev` so the CSS watcher runs. |
| All processes stop immediately | Use an interactive terminal and inspect which Foreman process exited first. |
| No confirmation/reset email in your inbox | With no SMTP key, read the generated files in `tmp/mail/`. |
| Port 3000 is occupied | Stop the other server before running `bin/dev`; the default app and local email links use port 3000. |

Local environment files, uploaded files, mail, and diagnostic artifacts are ignored by Git. See [SECURITY.md](SECURITY.md) before sharing them. If Gitleaks 8.30.1 and Python 3 are installed, run `bin/scan-secrets` to check the publishable source files.
