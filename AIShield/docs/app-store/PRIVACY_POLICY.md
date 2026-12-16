# AI Threat Scan Privacy Policy

_Last updated: December 16, 2026_

AI Threat Scan checks your iPhone and the network it's on for signs of attack, and checks messages for scams. It's built so that **we, the makers of AI Threat Scan, never receive your data.** We have no servers that collect it, no accounts, no analytics and no advertising.

This policy explains what stays on your iPhone, what the app sends to other services to do its checks, and the choices you have.

## 1. What stays on your iPhone

These are stored only on your device and are deleted when you delete the app:

- **Scan results and history:** findings, scores and dates.
- **Remembered networks for DNS watch:** for up to 30 networks, the DNS servers your iPhone was given, the company that handled your lookups, and how those lookups behaved. These let AI Threat Scan notice when a network's DNS changes. You can clear them in Settings → DNS Deep Dive → Forget remembered networks.
- **Your settings:** your answers (for example, whether a VPN is yours), the sites you chose to watch, your plan and the date you accepted the terms.
- **AI provider keys:** if you add an API key for Claude, ChatGPT, Gemini, Grok or another provider, it's kept in the iOS Keychain on your iPhone. It is sent only to that provider, to make requests you ask for.

AI Threat Scan does not read your contacts, photos, location, messages, call history or other apps' data. It sees a message only when you paste or share it into the app.

## 2. What the app sends to other services

To check your network, AI Threat Scan has to talk to services on the internet. None of these requests include your name, email, Apple ID or anything else that identifies you. As with any internet connection, each service sees your IP address.

| Service | What it receives | Why |
|---|---|---|
| Public DNS services (Cloudflare 1.1.1.1, Google 8.8.8.8, Akamai) | DNS lookups for test names and well-known sites | To check whether your DNS answers are honest and who is answering them |
| rdap.org | An IP address or domain name | To find which company runs a DNS server, or how old a website's domain is |
| Banking and other high-value websites, Apple and Google connectivity checks | A secure connection, without loading or sending anything | To check that their security certificates are genuine and haven't been replaced |
| Have I Been Pwned (api.pwnedpasswords.com) | Only the **first 5 characters of a scrambled code** (a SHA-1 hash) of a password you choose to check. Never the password itself or the full hash. | To tell you whether that password has appeared in known data breaches |
| Websites in a message you ask the AI to investigate | A secure connection to check the site's certificate. The page is not opened. | To check whether a link is a known scam pattern |

## 3. AI investigations

- **Apple Intelligence (default)** runs on your iPhone. Nothing is sent anywhere.
- **Cloud AI (Claude, ChatGPT, Gemini, Grok or a provider you configure)** is used only if you add your own API key and agree to the on-screen notice for that provider. When you then start an investigation, the app sends that provider the message you asked about or a summary of your scan results, plus the results of checks the AI asks for.

  That request goes **directly from your iPhone to the provider, under your own account.** It is governed by your agreement with that provider and their privacy policy. The provider bills you directly. We never see these requests or their answers.

  To stop, remove the key in Settings → AI Investigator.

## 4. Purchases

Subscriptions are handled entirely by Apple through the App Store. We receive no payment details. Apple tells the app only which plan is active.

## 5. Notifications and background checks

If you allow notifications, AI Threat Scan alerts you when a scan finds something. Background scans run on your iPhone, and their results stay on your iPhone.

## 6. Children

AI Threat Scan isn't directed at children under 13 and doesn't knowingly collect any information from anyone.

## 7. Your choices

- Delete scan history (History tab → Delete History), remembered networks (Settings → DNS Deep Dive) or AI keys (Settings → AI Investigator) at any time.
- Use AI Threat Scan without any cloud AI provider.
- Delete the app to remove everything it stored on your iPhone.

Because we don't collect your data, we have nothing to export or delete on our side. If you used a cloud AI provider, contact them about any data they keep.

## 8. Changes

If this policy changes, we'll update the date above. If a change affects what leaves your iPhone, the app will show it to you before it takes effect.

## 9. Contact

Questions about this policy or AI Threat Scan: mvalasek77@gmail.com. Support: https://mvalasek77-droid.github.io/BrowserOS/ai-threat-scan/support.html
