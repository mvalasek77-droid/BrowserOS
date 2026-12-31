# TR-002 · AI Threat Scan subscriptions

**Build 1.0.0 (4) · December 14, 2026**

Apple processed [build 4](https://appstoreconnect.apple.com/apps/6845330231/testflight/ios/935501ba-980b-4b55-9606-bf71369657fa). The existing Internal group shows **Testing** with one tester. The tester flagged the sandbox sign-in under Settings → Developer. The [account setup](../app-store/TESTFLIGHT.md#sandbox-tester-on-iphone) and TestFlight paywall still need confirmation.

## Evidence so far

- The iPhone 17 Pro Max passed 139 unit tests and six UI tests after a clean Debug installation. The UI suite verified the terms checkbox, the route to the paywall and the presence of the app's Close button.
- The clean-run screenshot shows **Ultra & Max**, a single Close button, a $24.99 monthly renewal price and Restore Subscription. It does not establish Ultra trial eligibility or successful transactions.
- The signed App Store package contains both product IDs, `com.aishield.ultra.monthly` and `com.aishield.max.monthly`. No local StoreKit configuration shipped.

## Local StoreKit test · December 16, 2026

A temporary macOS test app loaded `AIShield.storekit` explicitly with `SKTestSession` and used the project's `SubscriptionManager.swift` and `PlanTier.swift`. The original configuration returned no products. Changing just the format version or just the two introductory offer IDs also returned no products. With the version 4 format and a distinct local ID on each offer, StoreKit returned both plans. Product IDs, prices and trial periods stayed the same.

The local test verified the one-week Ultra offer, Free → Ultra → Max, Max after calling Restore, Free after expiration and Max after resubscribing. It checked the cached plan at each transition. The asynchronous test purchase API returned an unknown error in this host, so the successful run used the synchronous StoreKit test API. This run did not cover reinstalling the app or making TestFlight purchases on the phone.

## TestFlight results

| Check | Expected on the phone | Result |
| --- | --- | --- |
| Fresh install | Tutorial appears. Accept & Continue stays disabled until the terms box is checked. | Pending |
| Free plan | Settings → AI Investigator → Claude shows both plans with prices. | Pending |
| Ultra | Eligible accounts see one week free. The app unlocks Ultra after the sandbox transaction. | Pending |
| Ultra features | Test list unlocks, DNS Deep Dive finishes, the sample “password123” returns a breach match, and the full banking sweep runs. | Pending |
| Max upgrade | Watched Sites, Full Audit and Claude Fable unlock. | Pending |
| Restore | Reinstalling and using Settings → Restore Purchases restores the current plan. | Pending |
| Expiration | Free returns. A previously selected cloud provider falls back to Apple Intelligence with an explanation. | Pending |
| Resubscription | The saved provider choice returns automatically. | Pending |

## AI investigators

### December 16, 2026 · Local changes after build 4

The tester reported that setup failed to save API keys. The original form could accept whitespace, dismiss, and leave no key stored. It also deleted the old key before attempting a replacement. The exact failure on the tester’s phone remains unconfirmed.

Setup now checks the key, model and endpoint before saving. A replacement updates the Keychain item in place. The app reads back the result before dismissing setup. Reopening Edit shows a saved indicator and leaves the secret field blank. **Test Key** remains separate from **Save**.

| Check | Result |
| --- | --- |
| iOS 26.1 simulator, temporary test app with its own Keychain access | All 144 unit tests passed, including five new provider tests. |
| Close and reopen | One test process saved disposable values. A second process verified their digests, models and sharing choices across all six options. Claude and Claude Fable shared a key, with separate consent. |
| Claude, Claude Fable, ChatGPT, Gemini, Grok and Apex AI | Each request used the fixed test prompt and received a simulated provider response. Additional ChatGPT fixtures covered rejected credentials, an HTML login page, empty responses and an error echoing the test value. |
| Generic iOS Release build | Built and passed signature verification. No installation or upload. |
| Setup screen on iPhone | Pending. The simulator’s graphics service failed before the app could launch. |

No personal keys, live provider requests or billed investigations were used. For the next phone run, record the provider, model, Test Key result, saved status after relaunch, investigation result and approximate charge. Keep keys and account identifiers out of the report.

### December 16, 2026 · Build 5

| Check | Result |
| --- | --- |
| Device tests, iPhone 17 Pro Max | 144 unit and 6 UI tests passed, 0 failures. |
| Release build on the phone | Installed for manual scans. |
| Upload | 1.0.0 (5) uploaded; processed (VALID), added to the Internal TestFlight group. Includes the key-saving fix (90ff39e), the single Close button on the paywall (401e088) and the StoreKit file as a project member. |
| Subscription descriptions (en-US) | Ultra: "Deeper scans, DNS Deep Dive, your own cloud AI". Max: "Ultra plus watched sites, full audit, Claude Fable". Both subscriptions READY_TO_SUBMIT. |
| Free trials | Ultra 1 week and Max 3 days, each active in 175 territories. |
| Pending on the phone | Max paywall line shows the 3-day trial; keys save and survive a relaunch; one investigation per provider. |
