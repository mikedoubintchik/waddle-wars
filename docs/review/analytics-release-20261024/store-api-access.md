# Waddle Wars store access

Verified October24: dedicated Apple and Google API authentication, read200 each. No build uploaded by bootstrap.

Credentials remain outside Git under `~/Library/Application Support/WaddleWarsSecrets/release/`: `apple-release.json` references the ES256 `.p8`; `google-play-release.json` contains the Google service identity. Never print these files or access tokens. Do not reuse Chancey or RevenueCat credentials.

Apple: sign short-lived ES256 JWT, issuer/key ID from local metadata, audience appstoreconnect-v1. API base https://api.appstoreconnect.apple.com. Pin app6818416048 and bundle com.blubberandbyte.waddlewars; team key has App Manager scope across Apple team.

Google: sign service-account RS256 assertion for https://oauth2.googleapis.com/token with androidpublisher scope. API base https://androidpublisher.googleapis.com. Pin package com.blubberandbyte.waddlewars. App-only grant includes13permissions; no account-wide access. Keep global gcloud login unchanged.

Use API/CLI/Fastlane for supported operations. Authenticate once per bounded operation, keep tokens in process memory, save redacted receipts. Read target build/version before upload; existing local release/pre-push gates still apply. Access grants do not themselves authorize new releases, financial actions or policy changes. Some platform actions may lack public APIs; identify exact limitation before browser fallback.
