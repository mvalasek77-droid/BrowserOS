# TR-002 · AI Threat Scan subscriptions

**Build 1.0.0 (4) · December 14, 2026**

Apple processed [build 4](https://appstoreconnect.apple.com/apps/6845330231/testflight/ios/935501ba-980b-4b55-9606-bf71369657fa). The existing Internal group shows **Testing** with one tester. The tester flagged the sandbox sign-in under Settings → Developer. The [account setup](../app-store/TESTFLIGHT.md#sandbox-tester-on-iphone) and TestFlight paywall still need confirmation.

## Evidence so far

- The iPhone 17 Pro Max passed 139 unit tests and six UI tests after a clean Debug installation. The UI suite verified the terms checkbox, the route to the paywall and the presence of the app's Close button.
- The clean-run screenshot shows **Ultra & Max**, a single Close button, a $24.99 monthly renewal price and Restore Subscription. It does not establish Ultra trial eligibility or successful transactions.
- The signed App Store package contains both product IDs, `com.aishield.ultra.monthly` and `com.aishield.max.monthly`. No local StoreKit configuration shipped.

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

No cloud key tests or billed investigations have been performed in this run. Record each tested provider, model, key-test result, investigation result and approximate cost here. Keep keys and account identifiers off the report.
