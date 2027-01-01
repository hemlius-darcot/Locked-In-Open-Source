# Locked In — Free, Open-Source Digital Addiction Blocker

- **Official Repository:** https://github.com/hemlius-darcot/Locked-In-Open-Source
- **Official APK Download (GitHub Actions CI Releases):** https://github.com/hemlius-darcot/Locked-In-Open-Source/releases/latest
- **CI/CD Build Workflow:** [.github/workflows/release.yml](.github/workflows/release.yml) (runs `flutter test` and builds signed release APKs directly from this public repository)

---

## Important Notice: Who Should (and Should NOT) Install Locked In

Other developers encourage everyone to install their apps. **I actively discourage you from installing Locked In** if you have even minimal self-control.

- **Do NOT install Locked In** if you can already manage your screen time with basic willpower. Instead, use ordinary productivity tools for daily routine building, routine tracking, distraction tracking, exam tracking, and consistency tracking (such as **DayAura**).
- **Locked In is NOT for everyone.** It is built **ONLY** for people who cannot control their digital addiction and want to lock their subconscious impulses inside their own self-created timer and rules **without any second person's interference** (unlike Google Parental Control)—especially serious students (SSC, HSC, University Admission, Medical, Engineering, BCS/Job prep), programmers, researchers, and anyone whose life or studies are being harmed by reels, shorts, social media, or harmful websites.
- **Psychological Warning ⚠️:** Locked In is **not** a gentle reminder app—once a Time Lock starts, you cannot pause, cancel, or uninstall it until the timer ends. More importantly, **your mental peace comes first**: even though Locked In never reads your files, if having strict system permissions (`Accessibility`, `Device Admin`, `Device Owner`) on the same phone where you keep sensitive personal information or documents causes you **any mental pressure or anxiety**, do **NOT** install it on that phone (use a secondary/study phone instead, or inspect & build the open-source code yourself).
- **Your Personal Files & Documents Are Safe (No Mental Stress):** Locked In does **not** request `Contacts`, `Camera`, `Microphone`, `Location`, or broad `Storage` permissions, and **never** reads, scans, or uploads your personal photos, documents, or files. You do not need to worry about keeping your personal documents on the same phone. Because this is a free, non-commercial open-source project with no business motive, the developer may not always have time for instant bug fixes or dedicated support—so anyone is welcome to inspect the code and build their own personal APK directly from this repository.

---

## Why I Built Locked In (The Story & Psychology)

Alongside **DayAura** (a daily routine, task, and study-community app), I built **Locked In** out of personal necessity.

Sometimes I lost control so badly that I wished for a tool that could strictly block everything harmful for a chosen period of time—so strictly that even if I wanted to, I could not unblock it until the timer ended:
- **Google Parental Control** had that strength, but someone else held control over my phone—seeing where I went and how many minutes I spent on apps—which created extra mental stress instead of peace.
- **Play Store blocker apps** were either too weak (you could easily turn off Device Admin and uninstall them in a moment of weakness, because Google Play Protect disallows hardcore self-lock enforcement) or demanded paid subscriptions. As a student without income, I couldn't pay for subscriptions or ask my family for money explaining my addiction.

Locked In is my effort to build the strongest self-control blocker possible—**100% free and open-source**—so control stays in **your** hands, not someone else's, and nobody has to blindly trust closed-source code.

---

## What Locked In Does

- **Strict Time Lock & 2-Hour Decision Window:**
  - I never want to force anyone to use Locked In. When you start a Time Lock, you get a **2-hour window** to get familiar with it and decide if you truly want to stay consistent—within those first 2 hours, an Emergency Unlock PIN is shown on screen so you can unlock freely if you change your mind.
  - After 2 hours, the on-screen PIN is hidden and replaced with an **encrypted code** so you do not break your commitment in a weak moment—normally, you wait until your chosen timer finishes. However, nobody is ever trapped: if you change your mind after 2 hours or need to unlock early, you can message me with that encrypted code and I can generate an unlock PIN to help you unlock anytime.
- **Adult & Gambling Site Blocking + SafeSearch:** Blocks adult/gambling domains and enforces SafeSearch (with `Other Browsers` permanently blocked so only Google Chrome is usable).
- **YouTube Shorts & Distraction App Blocking:** Blocks YouTube Shorts and lets you either fully block distracting apps (`0m`) or enforce strict daily minute quotas.
- **New App Smart Guard:** While locked, newly installed apps are verified so only educational/self-improvement apps are allowed immediately.
- **Two Modes:**
  - **Standard Lock Mode:** Screen Overlay + Accessibility Guard + Device Admin + Battery Exemption + On-Device Web Shield DNS Filter (easy phone-only setup; Settings tampering is guarded by Accessibility & Watchdog, though Android OS itself only guarantees 100% OS-level unbreakable uninstall lock in Hardcore Mode).
  - **Optional Hardcore Mode (Device Owner):** Built-in Wireless Debugging pairing (`LocalWirelessAdbHelper.kt`, `WirelessAdbPairingReceiver.kt`) enabling grayed-out launcher icon freeze (`setPackagesSuspended`), OS-level uninstall lock (`setUninstallBlocked`), `DISALLOW_CONFIG_VPN`, `DISALLOW_APPS_CONTROL`, `DISALLOW_CONFIG_DATE_TIME`, and `DISALLOW_SAFE_BOOT`.

---

## Architecture: Offline Core + Exact Behavior of Every Permission & Network Feature

Core app/website blocking, daily usage quotas, and Time Lock enforcement run **locally on your phone**. Below is the exact, transparent mapping between every permission/network feature and the real code in this repository:

### 1. Permission Transparency & Exact Code Mapping

| Permission | Dangerous Capability in Malicious Hands | Exact Code & Commands in Locked In | Safety Guarantee |
|---|---|---|---|
| **1. Screen Overlay** (`SYSTEM_ALERT_WINDOW`) | **Phishing / Tapjacking:** Can draw invisible or fake login screens over banking/payment apps to steal credentials. | `DayAuraAccessibilityService.kt` / `DayAuraOverlayService` displays a visible full-screen "Blocked / Time Expired" warning overlay when a restricted app/site is opened. | Never draws invisible overlays; never targets banking/payment apps. |
| **2. Accessibility Service** (`DayAuraAccessibilityService.kt`) | **Critical:** Can read chats (WhatsApp/Messenger), passwords, OTPs, or silently click buttons. | Uses `onAccessibilityEvent()`, `rootInActiveWindow`, and `extractAllText()` **strictly in RAM** to: (a) read foreground package names and browser URLs, (b) detect `#shorts` / `remix` UI overlays on YouTube or fallback browser keywords when the address bar is hidden, and (c) detect Settings/Package Installer anti-uninstall tampering during an active Time Lock. | Zero keylogging; zero chat/OTP/password collection; screen text inspected by `extractAllText()` is **never** saved to disk or sent to any server. |
| **3. Device Admin** (`DayAuraDeviceAdminReceiver.kt`) | **Ransomware / Lockout:** Can wipe device data (`wipeData()`), set a lock PIN, or lock the user out of their phone. | Prevents uninstallation while Time Lock is active (`onDisableRequested()` / `onDisabled()` schedule `DayAuraWatchdogReceiver` to keep protection active). | **Never** calls `wipeData()`, **never** locks the screen (`lockNow()`), and **never** sets or changes your PIN/password; auto-disables when unlocked in Standard Mode. |
| **4. Battery Exemption** | **Battery Drain / Hidden Persistence:** Allows background execution even when the screen is off. | `DayAuraAccessibilityService.kt`, `DayAuraWatchdogReceiver.kt`, and the foreground guardian service ensure Android OS battery killers cannot silently stop an active Time Lock or block guard. | Runs only for lock protection and active blocking checks. |
| **5. Device Owner — Optional Hardcore Mode** (`DayAuraDeviceAdminReceiver.kt`, `LocalWirelessAdbHelper.kt`, `WirelessAdbPairingReceiver.kt`) | **Extreme Enterprise Control:** Can freeze apps, lock VPN/app settings, and block uninstallation at the OS level. | Activated only if the user explicitly pairs via built-in Wireless Debugging. Uses `setPackagesSuspended()` (freezes **only** user-selected distracting packages, excluding Locked In itself), `setUninstallBlocked()`, `DISALLOW_CONFIG_VPN`, and `DISALLOW_APPS_CONTROL`. | Only freezes apps YOU select; includes **"Disable Device Owner (For Uninstall)"** with a confirmation dialog when unlocked. |

### 2. Optional HTTPS Network Features (Not 100% Offline When Enabled)

While the core Time Lock & blocking engine works offline, the following optional features use the internet transparently. **(Note: 100% of the Android & Flutter client code is open-source in this repo so anyone can verify what data leaves the phone; only the server-side `dayaura-bot` Edge Function and Supabase keys are kept private in GitHub Secrets to prevent API abuse and lock-bypass tampering.)**

1. **Smart Install Guard & Ask AI (`lib/distraction_service.dart`):**
   - `verifyAndProcessInstalledApp()` runs only when Time Lock is active and a *new* app is installed, sending **only** `action: 'verify_app'`, `packageName`, and `appName` over HTTPS (no `Device ID`) to check if it is an educational app.
   - `_uploadApprovalRequestToServer()` sends `Device ID`, `packageName`, `appName`, and `approvalKey` (plus `userExplanation` if submitted) when creating or updating an approval request.
   - `askAiForAppReview()` runs only when you explicitly tap `Ask AI`, sending `requestKey`, `deviceId` (a randomly generated in-app Guard ID, **not** your hardware IMEI/serial), `phase` (`inspect` / `appeal`), `userExplanation`, `localReason`, and `localCategory` over HTTPS for review. **Never** sends passwords, OTPs, chats, or screenshots.
   - **Zero Permanent Server Storage (Gemini API):** The `dayaura-bot` backend uses the **Gemini API** solely to verify whether an app or Ask AI appeal is study-related. We do **not** store personal user data on our server—as soon as an approval decision is completed, the temporary request record is completely removed from the database/server.
2. **Web Shield DNS Filter & SafeSearch Enforcer (`DayAuraDnsVpnService.kt`):**
   - This is a **DNS-level Family Filter & SafeSearch Enforcer — NOT an encrypted privacy VPN (DoH/DoT)**.
   - It uses Android `VpnService` to inspect DNS queries locally on-device, sinkhole blocked/adult/gambling domains, and enforce SafeSearch.
   - For allowed domains, DNS queries are forwarded over standard **UDP Port 53** (`DatagramSocket`) to trusted external family-safe resolvers: **Cloudflare Family (`1.1.1.3`)**, **CleanBrowsing Family (`185.228.168.168`)**, and **OpenDNS FamilyShield (`208.67.222.123`)**.
   - **Anti-Bypass Enforcement:** To prevent common DNS/browser bypasses, `Other Browsers` are permanently blocked so only Google Chrome (with SafeSearch) is usable, `DayAuraAccessibilityService.kt` handles URL-path blocking (such as `youtube.com/shorts` and `facebook.com/reel`), `DayAuraDnsVpnService.kt` blocks known DoH/DoT bypass hosts/IPs, and in **Hardcore Mode (Device Owner)** `DayAuraDeviceAdminReceiver.kt` applies `DISALLOW_CONFIG_VPN` and kernel-level Private DNS (`family.cloudflare-dns.com`).
3. **DayAura Arena Badge Sync (if linked):**
   - Syncs only a boolean `is_locked_in` (`true`/`false`) badge to your DayAura Arena profile—zero private blocklists or task data are uploaded.

### Note on Google Play Store & Play Protect
- Android does **not** require disabling Play Protect to run Device Admin or Device Owner. However, because Google Play Store policies restrict consumer apps with hardcore anti-uninstall and Device Owner enforcement, Locked In is distributed via GitHub Releases rather than the Play Store—and sideloading an APK with Accessibility/Device Admin permissions from outside Google Play may trigger a standard Play Protect scan/warning.

---

## How to Verify on Mobile (No Coding Needed)

1. Open **Cyber Awareness & Permissions** inside Locked In, tap **`Copy AI Security Audit Prompt`**, and paste it into **ChatGPT, Claude, Gemini, or DeepSeek** on your phone.
2. Check **`Settings -> Apps -> Locked In -> Mobile data & Wi-Fi`** on your phone to inspect actual network usage.

---

## Building from Source

```bash
flutter pub get
flutter test
flutter build apk --release --split-per-abi
```

*(Note: Release keystore files and backend secrets are intentionally excluded from this public repository; `build.gradle.kts` falls back to debug signing when `key.properties` is absent.)*
