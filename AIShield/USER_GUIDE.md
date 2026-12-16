# AI Threat Scan User Guide

_The same guide is in the app under **Settings › How AI Threat Scan Works**._

## 1. Welcome to AI Threat Scan
*What the app protects you from, and what it can't do. (2 min)*

Criminals now use AI to write perfect phishing texts, clone the voices of people you love, and set up fake Wi-Fi networks that quietly read your traffic. AI Threat Scan watches for the traces those attacks leave and explains them in plain language.

### Three layers of protection

- **Network:** checks whether the Wi-Fi or cellular network you're on is intercepting, redirecting or tampering with your connection.
- **Device:** checks whether your iPhone shows signs of being jailbroken, injected with spy tools, or left unprotected.
- **Messages:** checks texts, emails and DMs you paste in for scam tactics and fake links, and an AI investigator digs deeper.

### What it can't do

Apple doesn't let any app read your other apps, listen to calls or see all your traffic. That protects your privacy, and it means AI Threat Scan detects the visible signs of an attack rather than every possible one. A green result is good news, not a guarantee, so keep using common sense.

> 💡 **Tip:** Everything in this guide is also available any time from Settings > How AI Threat Scan Works.


## 2. Reading Your Protection Score
*What the ring, the colors and each result level mean. (3 min)*

The ring on the Scan tab is your **protection score** from 0 to 100. 100 means every check passed. Each problem lowers it: a warning by 12 points, a critical finding by 40.

### The three overall results

**No attack detected (green)**  
Every check passed. Nothing to do.

**Elevated risk (orange)**  
Something makes an attack easier or looks unusual, like a proxy you may not have set up or an out-of-date iOS. Read the warnings and fix what you can.

**Possible active attack (red)**  
At least one check found strong evidence, such as a fake security certificate or DNS answers being rewritten. Follow the steps in the "If You're Under Attack" chapter.

### Each finding has a level

- **Critical:** strong sign of an attack or compromise. Act now.
- **Warning:** risky or unusual. Check it.
- **Info:** context or a manual check, like reviewing installed profiles. Never lowers your score.
- **OK:** the check passed.

Tap any finding to see what it means, exactly what to do, and why it matters for AI-driven attacks.


## 3. Scans & Automatic Monitoring
*When AI Threat Scan checks, and how it alerts you. (2 min)*

### Run a scan yourself

1. Open the **Scan** tab.
2. Tap **Scan Now**, or pull down on the screen.
3. Wait about ten seconds while the ring sweeps. You'll feel a tap when it's done.

### Automatic checks

- **When your network changes:** joining a new Wi-Fi, switching to cellular or toggling a VPN triggers a fresh network scan, because that's when a hostile network shows up.
- **In the background:** iOS lets AI Threat Scan run network checks every few hours.
- **When you open the app:** if the last scan is over six hours old, it scans again.

### Your scan summary

After every scan, a summary card on the **Scan** tab tells you in plain words:

- **What was checked:** all eight checks, what each one looks for, and whether it passed. Tap **What we checked** to see the list.
- **What was found:** "You're safe" when nothing is wrong, "No attack found, but…" for things worth fixing, or a clear alarm when an attack may be happening.
- **What to do:** if something looks wrong, numbered steps to protect yourself right now, plus the harmless explanations (like a work phone or a hotel sign-in page) so you don't panic needlessly.

Every past scan in **History** keeps its summary too.

If a new warning or critical problem appears, you get a notification. Turn any of this on or off in **Settings > Monitoring**.

> 💡 **Tip:** Always scan right after joining Wi-Fi in a hotel, airport or café. Those are the most common places for fake hotspots.


## 4. What Each Check Means
*Plain-language explanations of every detector. (6 min)*

**HTTPS interception**  
When you visit a site, it proves who it is with a certificate. Every scan, AI Threat Scan connects to Google, Apple, Microsoft and GitHub plus six banking, email and payment sites picked at random (so an attacker can't hide by leaving only the usual test sites alone). For each certificate it checks four things: that it comes from the site's real kind of authority, that it's published in the public Certificate Transparency logs every real certificate must be in, that its lifetime is one a public authority is allowed to issue, and that unrelated companies aren't all signed by the same authority. Failing any of these means someone can read your passwords.

**Connection relay**  
AI Threat Scan opens a secure test connection and compares what your iPhone negotiated with what the server says it received. If they differ, something in between is decrypting the connection and passing it on, even if it uses a certificate your phone trusts.

**DNS hijacking**  
DNS is the internet's phone book. AI Threat Scan looks up addresses that never change (Google's 8.8.8.8, for example), compares the network's answers with an encrypted lookup, checks that made-up names aren't answered, and sends a lookup straight to Cloudflare's resolver to see whether someone else intercepts and answers it.

**DNS Deep Dive**  
For the full picture, open **Settings > DNS Deep Dive**, or tap **Deep dive into your DNS** on any DNS result. In about 10 seconds it shows which DNS servers your iPhone uses, who actually does the lookups (and which company owns that address), whether apps can reach Cloudflare and Google directly or your router answers in their place, whether encrypted DNS is blocked, and whether the answers are honest: fixed addresses, made-up names, signature checking (DNSSEC) and banking sites that must prove who they are. It ends with a plain verdict: honest, handled by your router or provider but honest, inventing answers, or giving false answers.

**DNS watch**  
Every scan, including the automatic ones when you change networks and in the background, AI Threat Scan notes who handles DNS on the network you're on and compares it with last time. If your home router's DNS is quietly switched to someone else's server, a new device starts answering lookups, or protections are turned off, you get a warning, even if every answer still looks right. The warning stays until you open it and tap **I made this change**, so an attacker can't make it disappear by waiting.

**Traffic redirection**  
A proxy or proxy script routes all your browsing through another computer. Workplaces use them, and so do attackers who trick people into installing a profile.

**Content injection**  
AI Threat Scan downloads two pages whose content never changes, one from Apple and one from Google. If either arrives altered, the network is editing what you see. That's usually a Wi-Fi sign-in page, but scripts added to it are a red flag.

**Device integrity**  
Looks for jailbreak files (including newer "rootless" jailbreaks), system folders replaced with links, a sandbox that lets apps write anywhere or start programs, jailbreak app stores, hacking tools like Frida loaded into apps, SSH or Frida servers running on the phone, and whether this copy of AI Threat Scan has been cracked or re-signed.

**Device protection**  
Checks you have a passcode, a current iOS version and whether Lockdown Mode is on, and reminds you to review installed profiles and certificates, which iOS doesn't let apps read.

### How we avoid false alarms

When a network check finds something critical, AI Threat Scan runs that check again a moment later. Only problems that show up both times stay critical. A one-off result is shown as **Possible** with a suggestion to scan again.

> ⚠️ **Important:** Work or school iPhones often show HTTPS interception and a proxy on purpose, for company security. If your device is managed, ask your IT team before worrying.


## 5. Checking a Suspicious Message
*Step by step: from a weird text to a clear answer. (3 min)*

Got a text, email or DM that feels off? Or a call where "your grandson" needed money fast? Check it before you reply, pay or tap anything.

1. In the message, press and hold the text, then tap **Copy**. Don't tap any links.
2. Open AI Threat Scan's **Check Message** tab.
3. Tap the **Paste** button. For a phone call, type what the caller said.
4. Tap **Analyze**.
5. Read the verdict (**Likely safe**, **Suspicious** or **Likely scam**), the red flags with the exact phrases that triggered them, and the link checks.
6. Follow **What to do** at the bottom.

### What it looks for

- Pressure and urgency ("within 24 hours", "final notice").
- Requests for gift cards, crypto, wire transfers or one-time codes.
- Pretending to be a bank, Apple, the IRS, a delivery company or your boss.
- "Family emergency" scripts used with AI voice clones.
- Fake links: look-alike names like paypa1.com, hidden characters, brand-new domains.

> 💡 **Tip:** Agree on a family code word. A voice clone can sound exactly like your child, but it won't know the word.


## 6. The AI Investigator
*How the AI decides what to check, and how to read its report. (5 min)*

When a message or scan looks suspicious, an AI investigator takes over like a detective. You don't tell it what to do. It decides which checks will settle the question and runs them on its own.

### It thinks like the attacker

The best way to catch a criminal is to think like one. Before checking anything, the AI asks: **"If I wanted to breach this person, how would I do it?"** It lists the attack paths that fit, such as a fake login link, a cloned voice, a fake Wi-Fi hotspot or a planted security profile, then **goes hunting** for the traces each one would leave. Every path is ruled in or out by evidence, and the report lists them under **Attack paths hunted**.

### Each plan hunts harder

**Free: Focused hunt**  
Apple Intelligence picks the 3 most likely attack paths and runs one strong check for each. Private and on your iPhone.

**Ultra: Deep hunt**  
At least 6 attack paths across the message, its links, your network, your device and your accounts. For each, the AI also asks "what would the attacker do next if you'd already taken the bait?" and looks for early signs, like password-reset texts or a planted profile.

**Max: Exhaustive hunt**  
Every attack path in the playbook, followed through the full attack chain: how they found you, how they got in, how they'd stay hidden, what they'd steal. It then attacks its own conclusion ("how would I slip past the checks I just ran?") and hunts for that too, double-checking everything.

> 💡 **Tip:** The scan summary shows the attacker's move behind each check too. Open **What we checked** on the Scan tab.

### What it can do

- **Inspect links and domains:** how old the website is (scam sites are often days old), whether its address is being tampered with, and whether its security certificate is real. It never opens the page, because that could tell a scammer you clicked.
- **Re-scan your network and device** if the case mentions Wi-Fi, a certificate or a "security profile".
- **Compare with past scans** to see whether a problem is new.
- **Search the web** for reports of the same scam, phone numbers or companies (Ultra with Claude).

### Reading the report

1. Watch the steps appear live as the AI works. Tap **Stop** at any time.
2. Read the verdict and how confident the AI is (High, Medium or Low).
3. Check the evidence. Each point says which check found it.
4. Do the one action on the **Do this** line.

Suspicious messages are investigated automatically. You can turn that off in **Settings > AI Investigator**.

> ⚠️ **Important:** AI can be wrong. When money or accounts are involved, always confirm by contacting the person or company through a number or app you already trust.


## 7. Free, Ultra & Max
*What's free forever, and what Ultra and Max add each month. (3 min)*

**AI Threat Scan is free**: every scan runs 9 attack tests, and investigations with **Apple Intelligence** run privately on your iPhone. **Ultra** adds deeper tests and the most capable AI models. **Max** adds tests aimed at your own sites, a one-tap full audit and Claude Fable investigating with obsessive rigor.

| Feature | Free | Ultra | Max |
|---|:-:|:-:|:-:|
| 9 attack tests: interception, DNS, DNS watch, redirection, injection, device | ✓ | ✓ | ✓ |
| Scan summary: what was checked & what to do | ✓ | ✓ | ✓ |
| Automatic rescans & alerts | ✓ | ✓ | ✓ |
| AI investigations with Apple Intelligence | ✓ | ✓ | ✓ |
| AI thinks like an attacker: 3 likeliest attack paths | ✓ | ✓ | ✓ |
| Test: Full banking sweep (all 20 sites every scan) | – | ✓ | ✓ |
| Test: DNS Deep Dive | – | ✓ | ✓ |
| Test: Password breach check | – | ✓ | ✓ |
| Claude, ChatGPT, Gemini, Grok or Apex AI investigators | – | ✓ | ✓ |
| Live web search for known scams (Claude) | – | ✓ | ✓ |
| Deep hunt: 6+ attack paths & attacker's next moves | – | ✓ | ✓ |
| Test: Watched sites (up to 10 of your own) | – | – | ✓ |
| Test: Full audit | – | – | ✓ |
| Claude Fable, obsessively rigorous mode | – | – | ✓ |
| Exhaustive hunt: full attack chain & evasion tricks | – | – | ✓ |
| Auto-investigate detected attacks | – | – | ✓ |
| Per-investigation spending cap & live cost | – | – | ✓ |

### Tests Ultra adds

**Full banking sweep**  
Free scans check Google, Apple, Microsoft and GitHub plus 6 banking, email and payment sites picked at random. Ultra checks all 20 every scan, so an attacker who only intercepts a few banks can't slip through.

**DNS Deep Dive**  
Settings > DNS Deep Dive explains who answers your lookups (and which company owns that server), whether other DNS services get through, whether encrypted DNS is blocked, and whether every answer is honest.

**Password breach check**  
Checks whether a password appears in known data breaches. Only the first 5 characters of a one-way fingerprint leave your iPhone, never the password.

### Tests Max adds

**Watched sites**  
Add up to 10 sites you use (your bank, work email, crypto exchange). Every scan checks each one's certificate is genuine and its address matches encrypted DNS.

**Full audit**  
One tap runs every network and device test, the banking sweep, your watched sites and the DNS Deep Dive together, re-testing anything serious.

> 💡 **Tip:** None of the tests use AI, so they cost nothing beyond the subscription. Only AI investigations on Ultra and Max are billed by your AI provider. Settings > What Each Plan Tests explains every test.

### How Ultra billing works

- Ultra is an auto-renewing **monthly** subscription through your Apple ID. New subscribers get a **1-week free trial**.
- Ultra lets you connect your own account with Claude (Anthropic), Gemini (Google), Grok (xAI) or Apex AI. That company bills its AI usage directly to your account, separately from Ultra. With Claude Opus 5.5 ($4 per million input tokens, $20 per million output tokens) a typical investigation costs about $0.10–$1. A token is about ¾ of a word.
- Cancel any time in **Settings > [your name] > Subscriptions**. You keep Ultra until the end of the period you paid for.
- If Ultra ends, AI Threat Scan switches back to free Apple Intelligence automatically. Your saved keys stay on your iPhone, and your provider comes back if you resubscribe.
- **Max** is a separate, higher monthly subscription (with a 3-day free trial) that includes everything in Ultra. See **Max** for exactly what it costs.

> 💡 **Tip:** Apple Intelligence needs iOS 26 and a recent iPhone (iPhone 15 Pro or later). On older iPhones, Ultra is how you get AI investigations.


## 8. Setting Up Ultra
*Connect Claude, ChatGPT, Gemini, Grok or Apex AI in about five minutes. (5 min)*

### 1. Subscribe

Open **Settings > AI Investigator**, tap any provider marked **ULTRA**, and start your free trial.

### 2. Get an API key from your chosen provider

**Claude (Anthropic): recommended**  
Go to console.anthropic.com and sign up (separate from a Claude.ai subscription). Under **Billing**, add a payment method and buy prepaid credits (from $5). Under **Settings > Limits**, set a monthly spend limit. Then open **API Keys**, tap **Create Key** and copy it; it starts with "sk-ant-" and is shown only once. **Fees:** $4 per million input tokens and $20 per million output tokens for Claude Opus 5.5, plus $0.01 per web search; about $0.10–$1 per investigation. Claude can also search the web during investigations.

**ChatGPT (OpenAI)**  
Go to platform.openai.com and sign up (separate from a ChatGPT subscription). Under **Settings > Billing**, add a payment method and buy credits; under **Settings > Limits**, set a monthly budget. Then open **API keys**, tap **Create new secret key** and copy it; it starts with "sk-" and is shown only once. **Fees:** OpenAI charges per token at the rates on its pricing page; an investigation usually costs cents to about a dollar.

**Gemini (Google)**  
Go to aistudio.google.com, sign in with your Google account, tap **Get API key**, then **Create API key**. Copy it. **Fees:** Google charges per token at the rates on its pricing page and offers limited free usage; to go beyond it, turn on billing in Google Cloud and set a budget alert. An investigation usually costs cents to about a dollar.

**Grok (xAI)**  
Go to console.x.ai, sign up, add credits under Billing (and set a spending limit), then open **API Keys** and create one. Copy it. **Fees:** xAI charges per token at the rates on its pricing page; an investigation usually costs cents to about a dollar.

**Apex AI**  
From your Apex AI account, copy three things: the **API base URL** (starting with https://), the **model name**, and your **API key**. **Fees:** your provider's own rates.

Each provider's setup screen in AI Threat Scan repeats these steps, the fees and a link to its pricing page.

### 3. Connect it in AI Threat Scan

1. In **Settings > AI Investigator**, tap your provider.
2. Paste your key into **API Key**. If you see **Key saved on this iPhone**, leave the field blank to keep that key. Enter a new key only to replace it.
3. Keep the default **Model** unless your provider gives you another model ID. For Apex AI, enter both the HTTPS base URL and the model ID.
4. To check the key first, tap **Test Key**. The app sends a short test prompt to your provider, which may charge for it. Testing alone leaves a new key unsaved.
5. Read **Your Data**. If you agree, turn on the sharing agreement and tap **Save**. If Save is disabled, the note below the button explains what is missing.
6. Look for **Key saved** in the provider list. The app checks that it can read the key back from this iPhone’s Keychain. A checkmark marks the active provider. If the plan is locked, the key stays saved until you have access.

To change a saved key, swipe left on the provider and tap **Edit**. **Check All Keys** sends one test request per configured provider. Claude and Claude Fable use the same Anthropic key and have separate sharing agreements.

> 💡 **Tip:** Set a monthly spending limit in your provider's billing settings for peace of mind.

> ⚠️ **Important:** Never paste your API key anywhere else, and never share it in a message. Anyone with the key can spend from your provider account.


## 9. Max
*The most rigorous investigator, and every cost explained. (4 min)*

**Max** puts **Claude Fable**, Anthropic's most capable model, on your case and tells it to be **obsessively rigorous**. Where other investigators stop at a likely answer, Max keeps going until more checking couldn't change the verdict.

### What Max does differently

- **Double-checks everything:** every fact the verdict rests on is confirmed by at least two independent checks.
- **Tries to prove itself wrong:** it looks for evidence against its own theory and weighs the innocent explanations before deciding.
- **Inspects every link and sender**, and searches the web (up to 15 times) for every phone number, company and payment handle.
- **Re-runs your scans** when a network attack is possible, and compares them with your history.
- **Hunts exhaustively, like an attacker:** it walks every attack path through the full chain, from how they'd find you to how they'd cash out, then asks how an attacker would slip past its own checks and hunts for that too.
- **Shows its work:** the report lists every attack path hunted, what it verified, what it couldn't, and which innocent explanations it ruled out.
- **Investigates attacks for you:** when a scan you start finds a critical problem, Max can start investigating straight away (turn this off in **Settings > AI Investigator**).

### What it costs: two separate charges

**1. The Max subscription**  
A monthly price shown in the App Store before you buy, billed by Apple to your Apple ID, with a 3-day free trial for new subscribers. Cancel any time in Settings > [your name] > Subscriptions.

**2. Claude usage, billed by Anthropic**  
Max uses your own Anthropic account, the same key as Claude in Ultra. Anthropic charges for the AI's work at its published rates: **$8 per million input tokens** (text the AI reads), **$40 per million output tokens** (text it writes, including its private reasoning), **$0.20 per million** for text it re-reads from its short-term cache, and about **$0.01 per web search**.

### What a typical investigation costs

- A suspicious text or email: usually **$0.50–$2**.
- A possible network attack, with rescans and history: usually **$1–$4**.
- Long or complex cases can cost more, up to the cap you set.

For comparison, Ultra investigations with Claude Opus 5.5 usually cost about $0.10–$1. Max costs more because it thinks longer, writes more and checks far more.

### Staying in control of spending

- **Spending cap:** choose $2, $5, $10 or $20 per investigation in **Settings > AI Investigator > Max** (default $5). Near the cap, the AI stops checking and writes its report with what it found.
- **Live estimate:** while Max works, you see the estimated cost so far, and the final report shows the total.
- **Stop anytime:** tap **Stop** and nothing more is spent.
- **Provider limit:** in console.anthropic.com, set a monthly spend limit under **Billing > Limits**. Anthropic will never charge beyond it.

> 💡 **Tip:** The in-app estimate is calculated from the usage Anthropic reports and its published prices. Your Anthropic console shows the exact amount billed.

> ⚠️ **Important:** Max investigations can take several minutes. Keep AI Threat Scan open while it works.


## 10. Privacy & Your Data
*What stays on your iPhone and what, if anything, leaves it. (2 min)*

### Stays on your iPhone

- Every scan result and your scan history.
- Every message you check with the rule engine.
- Everything Apple Intelligence investigates.
- Your API keys, stored in the Keychain and never synced or backed up.

### Leaves your iPhone only if you choose

With an Ultra provider turned on, the message you investigate, the links in it and a summary of your scan results go to that company using your key. AI Threat Scan's developer never receives them. Every investigation is labeled **On-device** or **Ultra Protection** so you always know.

### Network traffic the checks make

Scans contact a handful of well-known sites (Google, Apple, Microsoft, GitHub, Cloudflare) to test your connection, and investigations look up public domain registration records. No personal information is included.

Delete your history any time from the **History** tab.


## 11. If You're Under Attack
*A calm checklist for red results and scam messages. (2 min)*

### Red network result

1. Stop typing passwords and don't open banking apps.
2. Turn off Wi-Fi and use cellular data, or connect to a VPN you trust.
3. Run a new scan to confirm the problem is gone.
4. Check **Settings > General > VPN & Device Management** and delete any profile you don't recognize.
5. Check **Settings > General > About > Certificate Trust Settings** and turn off roots you didn't add.
6. If you entered a password on that network, change it from a safe connection.

### Red device result

1. Back up your photos.
2. Restore the iPhone: connect it to a computer and use Recovery Mode.
3. Change your Apple ID password and review its trusted devices.

### You already replied to a scam

- **Paid with a card or bank transfer:** call your bank now, using the number on your card.
- **Shared a code or password:** change the password and sign out of other sessions.
- **Sent gift cards:** contact the card's company right away. Funds can sometimes be frozen.
- **Report it:** in the US at reportfraud.ftc.gov, in the UK at actionfraud.police.uk.

> 💡 **Tip:** Scammers rely on panic. It's always OK to hang up, wait ten minutes and call back on a number you trust.


## 12. FAQ
*Quick answers to common questions. (3 min)*

**Why does my work phone show "HTTPS is being decrypted"?**  
Many companies inspect traffic for security. It's expected on managed devices. If the phone is personal, treat it as an attack.

**I got "Network is rewriting web pages" at a hotel.**  
That's almost always the Wi-Fi sign-in page. Sign in, then scan again.

**The investigator says "Apple Intelligence is unavailable".**  
It needs iOS 26, a supported iPhone, and Apple Intelligence turned on in Settings > Apple Intelligence & Siri. Otherwise, Ultra providers work on any iPhone.

**Why do I pay for Ultra and my AI provider?**  
Ultra pays for the app features that connect to and run those AI models. The provider charges for the computing your investigations use. That way you only pay for what you use, at the provider's own rates.

**Does AI Threat Scan read my texts automatically?**  
No. iOS doesn't allow that, and AI Threat Scan only sees what you paste in.

**AI Threat Scan flagged DNS while my VPN was on. Am I being attacked?**  
Probably not. VPNs such as ExpressVPN, NordVPN and Mullvad send all DNS through their own servers to stop leaks, which looks like interception from inside your iPhone. To be sure: 1) check Settings > General > VPN & Device Management lists only a VPN you installed, then 2) turn the VPN off and scan again on the same network. If the warning goes away, your VPN caused it: turn it back on and answer **Yes, it's mine** when AI Threat Scan asks. If it stays with the VPN off, your router or internet provider is answering DNS itself. Run **Settings > DNS Deep Dive** to see who it is and whether the answers are honest. Many routers do this harmlessly; only false answers are dangerous.

**Could DNS interception be an iPhone feature?**  
Not the interception itself. iOS never answers DNS requests on another server's behalf. Three iPhone-side things can make DNS look different, and the DNS Deep Dive names them: iCloud Private Relay and DNS profiles or apps (1.1.1.1, NextDNS, AdGuard) change who does your lookups, and a VPN or ad-blocking app that uses a VPN profile can answer requests meant for other servers. If none of those are on and requests are still answered by someone else, it's your router or internet provider. Many do this harmlessly; the deep dive checks whether the answers are honest.

**Can AI Threat Scan detect government-grade spyware like Pegasus?**  
Honestly, no app can reliably. iOS walls every app off from the rest of the system, and the most advanced spyware hides below that wall. AI Threat Scan catches the attacks most people actually face: hostile networks, interception, jailbreaks and scams. If you could be personally targeted, turn on **Lockdown Mode**, keep iOS updated, take Apple's threat notifications seriously, and ask a digital-security organization to run a forensic check (such as Amnesty's Mobile Verification Toolkit) from a computer.

**Can AI Threat Scan stop an attack?**  
It detects and explains attacks, and tells you exactly what to do. You stay in control: switching networks, removing profiles and so on.

**How do I cancel Ultra or Max?**  
Settings > [your name] > Subscriptions > AI Threat Scan > Cancel Subscription.

**Is Max worth it?**  
For everyday checks, free Apple Intelligence or Ultra is plenty. Max is for when the stakes are high: a message asking for money, a possible network attack, or anything where you want the most certain answer available.

**Why does a Max investigation cost dollars, not cents?**  
Max uses the largest model and makes it verify every claim twice, so it reads, reasons and searches far more. You set a cap per investigation and see the cost as it runs.
