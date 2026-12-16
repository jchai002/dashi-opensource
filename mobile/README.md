# Dashi Mobile

Expo React Native app for the mobile AI post generator.

## Local Testing

Use the repo Node version:

```bash
cd mobile
nvm use 22.22.2
npm test
```

Start Rails from the repo root:

```bash
PGHOST=127.0.0.1 PGUSER=$(id -un) bin/rails server -p 3000 -b 0.0.0.0
```

Run `npm ci`, then copy the example files to `.env.local` and `.env.production`.
Mobile API URLs live in these ignored env files; replace the example domains with hosts you control:

- `.env.local` -> `https://dev.example.com`
- `.env.production` -> `https://app.example.com`

If you are testing OAuth locally, use the Cloudflare tunnel instead of
localhost. Start Rails with the tunnel host, then run the tunnel from another
repo-root terminal:

```bash
DEV_HOST=dev.example.com PGHOST=127.0.0.1 PGUSER=$(id -un) bin/rails server -p 3000 -b 0.0.0.0
TUNNEL_HOSTNAME=dev.example.com bin/tunnel
```

Start Expo from `mobile/`. The default mobile scripts use the tunnel so OAuth
does not accidentally send the simulator to `localhost`:

```bash
npm run ios
```

To point the app at production instead:

```bash
npm run ios:prod
```

For Expo Go on a physical phone, update `.env.local` to a host the phone can
reach, then restart Expo with a clean cache:

```bash
npm run start:local -- --clear --host lan
```

The implemented mobile flow is signup, pending confirmation, login, session
restore, Google OAuth sign-in, onboarding chat, media upload, and logout.

Google OAuth uses the Rails browser flow and redirects back to the app with a
one-time exchange code. In local Expo Go testing, make sure the Google OAuth
client allows the Rails callback URL you are testing with, for example:

```text
https://dev.example.com/auth/google/callback
```

## Build And Publish

The bundle/package id is the placeholder `com.example.dashi`. Change it to your own id,
set the matching `APPLE_CLIENT_ID` on Rails, and initialize your own EAS project.
Set `EAS_PROJECT_ID` and `EXPO_PUBLIC_API_URL` in your EAS environment before building.
No existing app store account or OTA update project is linked to this source.
Preview builds install directly for testing; production builds are for
TestFlight/App Store Connect and Google Play.

```bash
cd mobile
nvm use 22.22.2
npm test
npx eas-cli@latest login
```

Create installable tester builds:

```bash
npm run build:preview:ios
npm run build:preview:android
```

Create store builds:

```bash
npm run build:production:ios
npm run build:production:android
```

Submit the latest production builds:

```bash
npm run submit:ios
npm run submit:android
```

iOS production builds go to App Store Connect/TestFlight first. Android
production builds create an `.aab` for Google Play; the first Play Console
upload may need to be done manually before API submission works.

## Localization

Mobile UI text goes through `t()` from `src/i18n`. Keep new copy in the
translation dictionary for English, simplified Chinese, traditional Chinese,
Spanish, and any other enabled locale.
