# Security and publication checks

Never commit environment files, Rails master keys or installation credentials, database dumps, uploads, authentication QR codes, logs, trace evidence, or signing material. Use the example files with newly generated values. Ignore rules do not protect files that have already been staged or tracked: review the complete staged file list before committing.

Run `bin/scan-secrets` with Gitleaks 8.30.1 before publishing. CI scans source and all fetched history with redacted output. Scanner success is one check; also review seeds, examples, account identities, binary assets, and diagnostic artifacts manually. Avoid broad scanner allowlists.

The public snapshot deliberately omits the private repository's history. Do not copy or push old branches, tags, Git objects, or the original `.git` directory into a public repository. Publish only this reviewed snapshot with new commits. Recheck the exact files to be published after any changes.

Historical credentials discovered in the private source must be assessed privately. Revoke or rotate any credentials confirmed exposed or still in use before sharing affected materials. Database encryption keys require a backed-up, tested migration that retains decryption of existing rows; replacing their environment values alone can make records unreadable. Changing a session secret invalidates sessions and signed links. No production credential rotation is performed by the source cleanup.

Runtime logs and optional AI evidence can contain private business/customer text even when credential filters are enabled. Keep them private. Demo sheets contain login credentials and QR tokens and belong only in ignored local storage.

Report vulnerabilities privately to the repository owner's security contact or through the hosting provider's private vulnerability-reporting feature when enabled. Do not put credentials or customer data in public issues.
