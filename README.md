# Locked In — Free, Open-Source Digital Addiction Blocker

- **Official Repository:** https://github.com/hemlius-darcot/Locked-In-Open-Source
- **Official APK Download (GitHub Actions CI Releases):** https://github.com/hemlius-darcot/Locked-In-Open-Source/releases/latest
- **CI/CD Build Workflow:** [.github/workflows/release.yml](.github/workflows/release.yml) (runs `flutter test` and builds signed release APKs directly from this public repository)

---

## Why I Built Locked In (The Story & Psychology)

Alongside **DayAura** (a daily routine, task, and study-community app), I built **Locked In** out of personal necessity.

Sometimes I lost control so badly that I wished for a tool that could strictly block everything harmful for a chosen period of time—so strictly that even if I wanted to, I could not unblock it until the timer ended:
- **Google Parental Control** had that strength, but someone else held control over my phone—seeing where I went, how many minutes I spent on apps—which created extra mental stress instead of peace.
- **Play Store blocker apps** were either too weak (you could easily turn off Device Admin and uninstall them in a moment of weakness) or demanded paid subscriptions. As a student without income, I couldn't pay for subscriptions or ask my family for money explaining my addiction.

Locked In is my effort to build the strongest self-control blocker possible—**100% free and open-source**—so the control stays in **your** hands, not someone else's, and nobody has to blindly trust closed-source code.

---

## What Locked In Does

- **Strict Time Lock:** While a Time Lock timer is active, you cannot turn off Device Admin or uninstall the app until the timer finishes.
- **Adult & Gambling Site Blocking + SafeSearch:** Blocks adult/gambling domains and enforces Google SafeSearch (with optional single-browser enforcement for Google Chrome).
- **YouTube Shorts & Distraction App Blocking:** Blocks YouTube Shorts and lets you either fully block distracting apps (`0m`) or enforce strict daily minute quotas.
- **New App Smart Guard:** While locked, newly installed apps are verified so only educational/self-improvement apps are allowed immediately.
- **Two Modes:**
  - **Standard Lock Mode:** Screen Overlay + Accessibility Guard + Device Admin + Battery Exemption (no account logout or Wi-Fi required; Device Admin auto-disables when unlocked).
  - **Optional Hardcore Mode (Device Owner):** Built-in Wireless Debugging pairing enabling grayed-out launcher icon freeze (`setPackagesSuspended`) and OS-level uninstall lock.

### Who Should (and Should Not) Use Locked In
- **Built for:** Serious students (SSC, HSC, University Admission, Medical, Engineering, BCS/Job prep), programmers, researchers, and anyone struggling with severe screen/reel/shorts addiction who needs deep uninterrupted focus.
- **Psychological Warning ⚠️:** If you can already control yourself with basic willpower, **do NOT install Locked In**. It is built strictly for people who cannot maintain self-control through willpower alone.

---

## Architecture: Local Blocking + Purpose of Every Network Call

- **Local On-Device Blocking:** Detecting blocked apps, blocking distracting websites, enforcing daily quotas, and running the Time Lock countdown execute **locally on your phone**. Keystrokes, chats, passwords, and OTPs are **never** logged or sent to any server.
- **Transparent HTTPS Network Features:**
  1. **Smart Install Guard / Ask AI (`Record`):** Only when Time Lock is active and a *new* app is installed (or when you tap `Ask AI` on an approval key), the newly installed package name / your appeal text is sent over HTTPS to verify whether it is a study app.
  2. **DayAura Arena Badge Sync (if linked):** Syncs only a boolean `is_locked_in` (`true`/`false`) badge to your DayAura Arena profile so your study partners know you are in focus mode—zero private blocklists or task data are uploaded.
  3. **Web Shield Family DNS (if enabled by user):** Routes DNS queries strictly to trusted family-filter resolvers (**Cloudflare Family `1.1.1.3`**, **CleanBrowsing Family**, **OpenDNS FamilyShield**) solely to block adult & gambling domains on-device.

---

## Permission Transparency & Cyber Awareness

| Permission | Why Locked In Needs It | Risk in Malicious Apps | How Locked In Keeps You Safe |
|---|---|---|---|
| **1. Screen Overlay** | Shows the visible "Blocked / Time Expired" screen over restricted apps. | **Tapjacking / Phishing:** Fake login overlays over banking/payment apps. | Never draws invisible overlays; never touches banking apps. |
| **2. Accessibility Service** | Detects foreground app package name, browser URL bar, and YouTube Shorts UI to enforce your blocklist. | **Critical:** Can read chats, OTPs, passwords, or click buttons silently. | Checks run locally in RAM; never logs keystrokes or sends screen text anywhere. |
| **3. Device Admin** | Blocks impulsive uninstallation while Time Lock is running. | **Ransomware:** Locks screen or blocks uninstall. | Never sets a PIN or wipes data; auto-disables when unlocked in Standard Mode. |
| **4. Battery Exemption** | Prevents the OS from killing the background guard service. | **Battery drain** if poorly coded. | Lightweight event-driven callbacks only. |
| **5. Device Owner (Optional)** | Gray-icon app freeze (`setPackagesSuspended`) & OS-level uninstall lock. | **Extreme:** Full enterprise device control. | Only freezes apps YOU select; includes "Disable Device Owner (For Uninstall)" with confirmation when unlocked. |

### How to Verify on Mobile (No Coding Needed)
1. Tap **`Copy AI Security Audit Prompt`** inside the app's **Cyber Awareness & Permissions** page and paste it into **ChatGPT, Claude, Gemini, or DeepSeek** on your phone.
2. Check **`Settings -> Apps -> Locked In -> Mobile data & Wi-Fi`** on your phone to see actual network usage.

---

## Building from Source

```bash
flutter pub get
flutter test
flutter build apk --release --split-per-abi
```

*(Note: Release keystore files and backend secrets are intentionally excluded from this public repository; `build.gradle.kts` falls back to debug signing when `key.properties` is absent.)*
