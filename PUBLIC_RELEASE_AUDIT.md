# Public source cleanup report

## Result

This checkout is a sanitized source snapshot with newly initialized Git metadata. It has no commits, branches containing old commits, remote URLs, or imported Git objects. No commit, push, publication, deployment, or production credential rotation was performed. The original source checkout remains unchanged.

## Findings addressed

- The private source tracked database credentials and three database encryption settings in deployment secrets; older deployment script revisions also contained them. These files/history were not imported into public Git metadata. Deployment configuration now requires your own environment values.
- Historical seeds contained Meta access tokens. The public snapshot includes no historical seed revisions.
- Current seeds contained personal account identities, predictable passwords, an automatic administrator, and a personal notification destination. They were replaced with opt-in fictional, non-admin data with notifications disabled; production demo seeding is prohibited.
- Demo tasks used a shared password. Both tasks now require a supplied password, verify existing-account credentials, and avoid logging passwords. Login sheets remain private artifacts in ignored temporary storage.
- Server addresses, personal SSH defaults, private identity examples, mobile store ownership, and the mobile OTA project linkage were removed or replaced by explicit configuration/example values. The browser extension defaults to localhost.
- Existing encrypted Rails credentials, production environment files, filesystem metadata, and the original private operational notes were omitted. Nested environment files, keys, backups, dumps, and diagnostic artifacts are ignored.

Public Dashi branding and marketing/legal links remain. Installations must supply their own infrastructure and provider credentials.

## Verification

- Gitleaks 8.30.1: no findings in the publishable source snapshot. The scanner includes tracked files even if ignore rules later change, plus non-ignored untracked source; it excludes ignored runtime artifacts and dependencies.
- Exact comparison against 34 distinct local credential values: no matches in publishable files. No credential values appear in this report.
- Manual checks: no remaining original personal identity strings, personal email addresses, original deployment hosts, or original mobile project/store identifiers in publishable text files.
- Scanner probe: a newly generated private key placed in an untracked publishable file was detected; the probe was then removed and the source scan passed again.
- RSpec: 1,134 examples, zero failures, using the separate `dashi_public_test` database with external HTTP mocked.
- JavaScript: 66 tests passed. Mobile: two configuration tests passed and TypeScript checking passed.
- Rails development boot passed without provider credentials. Production boot passed with synthetic configuration and all HTTP blocked. Zeitwerk check passed, with the existing warning about the separately configured jobs concerns directory.
- Shell syntax checks passed. Five deployment guard scenarios failed before network access, as intended.

## Before publication

Review the exact files selected for the first commit and rerun `bin/scan-secrets`. Keep the original repository/history private and never import its branches, tags, or Git objects. The source cleanup does not establish whether historical tokens remain active. Assess those credentials privately; rotate or revoke any still-used/exposed credentials using a controlled process. Database encryption-key rotation requires preserving decryption of existing records.
