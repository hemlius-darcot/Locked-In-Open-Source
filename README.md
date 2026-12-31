# Locked In — Open-Source Distraction Blocker & Cyber Awareness

**Repository:** https://github.com/hemlius-darcot/Locked-In-Open-Source

Locked In is a strict Android focus & distraction-blocking app with:
- **Standard Lock Mode:** Screen Overlay + Accessibility Guard + Device Admin + Battery Exemption (no account logout or Wi-Fi required; Device Admin auto-disables on unlock).
- **Optional Hardcore Mode (Device Owner):** Built-in phone-only Wireless Debugging pairing (no external Shizuku app required) enabling grayed-out launcher icon freeze (`setPackagesSuspended`) and OS-level uninstall protection.
- **Bilingual UI:** Switch anytime between **English** and **বাংলা** from the top bar.

---

## Permission Transparency & Cyber Awareness

We believe every user should understand what Android permissions do—and why you should **never** grant sensitive permissions to untrusted apps:

| Permission | Why Locked In Needs It | Risk in Malicious Apps | How Locked In Keeps You Safe |
|---|---|---|---|
| **1. Screen Overlay** | Shows the visible "Blocked / Time Expired" screen over restricted apps. | **Tapjacking / Phishing:** Fake login overlays over banking/payment apps. | Never draws invisible overlays; never touches banking apps. |
| **2. Accessibility Service** | Detects foreground app package name & browser URL to enforce your blocklist. | **Critical:** Can read chats, OTPs, passwords, or click buttons silently. | Runs 100% locally in RAM; never logs keystrokes or sends screen text anywhere. |
| **3. Device Admin** | Blocks impulsive uninstallation while Time Lock is running. | **Ransomware:** Locks screen or blocks uninstall. | Never sets a PIN or wipes data; auto-disables when unlocked in Standard Mode. |
| **4. Battery Exemption** | Prevents the OS from killing the background guard service. | **Battery drain** if poorly coded. | Lightweight event-driven callbacks only. |
| **5. Device Owner (Optional)** | Gray-icon app freeze (`setPackagesSuspended`) & OS-level uninstall lock. | **Extreme:** Full enterprise device control. | Only freezes apps YOU select; includes "Disable Device Owner (For Uninstall)" when unlocked. |

### How to Verify Yourself
1. **Audit this repository:** Inspect [DayAuraAccessibilityService.kt](android/app/src/main/kotlin/com/dayaura/lock/DayAuraAccessibilityService.kt), [DayAuraDeviceAdminReceiver.kt](android/app/src/main/kotlin/com/dayaura/lock/DayAuraDeviceAdminReceiver.kt), and [permission_awareness_screen.dart](lib/permission_awareness_screen.dart).
2. **Check Network Usage on Your Phone:** `Settings -> Apps -> Locked In -> Mobile data & Wi-Fi` — app/site blocking works 100% offline.

---

## Building from Source

```bash
flutter pub get
flutter test
flutter build apk --release --split-per-abi
```

*(Note: Release keystore files are intentionally excluded from this public repository; `build.gradle.kts` automatically falls back to debug signing when `key.properties` / release keystore is absent.)*
