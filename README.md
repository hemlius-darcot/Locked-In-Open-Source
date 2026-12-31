# Locked In — Open-Source Distraction Blocker & Cyber Awareness

- **Official Repository:** https://github.com/hemlius-darcot/Locked-In-Open-Source
- **Official APK Download (GitHub Actions CI Releases):** https://github.com/hemlius-darcot/Locked-In-Open-Source/releases/latest
- **CI/CD Build Workflow:** [.github/workflows/release.yml](.github/workflows/release.yml) (runs `flutter test` and builds signed release APKs directly from this public repository)

Locked In is a student focus and digital-addiction control app built to help students block distracting apps/websites and stay disciplined with a self-imposed Time Lock:
- **Standard Lock Mode:** Screen Overlay + Accessibility Guard + Device Admin + Battery Exemption (no account logout or Wi-Fi required; Device Admin auto-disables on unlock).
- **Optional Hardcore Mode (Device Owner):** Built-in phone-only Wireless Debugging pairing (no external Shizuku app required) enabling grayed-out launcher icon freeze (`setPackagesSuspended`) and OS-level uninstall protection.
- **Bilingual UI:** Switch anytime between **English** and **বাংলা** from the top bar.

---

## Architecture: Local Blocking + HTTPS Server Features

- **Local On-Device Blocking:** Detecting blocked apps, blocking distracting websites, enforcing daily app quotas, and running the Time Lock countdown execute **locally on your phone**. Keystrokes, chats, passwords, and OTPs are **never** logged or sent to any server.
- **HTTPS Network Features:**
  1. **Smart Install Guard / Ask AI (`Record`):** When Time Lock is active and a *new* app is installed (or when you tap `Ask AI` on an approval key), the newly installed package name / your appeal text is sent over HTTPS to verify whether it is a study app.
  2. **DayAura Arena Badge Sync (if linked):** Syncs only a boolean `is_locked_in` (`true`/`false`) badge to your DayAura Arena profile—no private blocklists or task data are uploaded.
  3. **Web Shield DNS (if enabled by user):** Routes DNS queries to Cloudflare / CleanBrowsing / OpenDNS FamilyShield to block adult & gambling domains.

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
