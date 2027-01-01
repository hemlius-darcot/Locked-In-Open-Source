import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'locked_in_i18n.dart';

const String kLockedInOpenSourceUrl =
    'https://github.com/hemlius-darcot/Locked-In-Open-Source';

String buildMobileAiAuditPrompt({required bool isBangla}) {
  if (isBangla) {
    return '$kLockedInOpenSourceUrl\n'
        'শুধু এই GitHub রিপোজিটরির README.md এবং সম্পূর্ণ সোর্স কোড (android/app/src/main/kotlin/com/dayaura/lock/ ও lib/ ফোল্ডারের সব ফাইল) পরীক্ষা করে সহজ বাংলায় উত্তর দাও। (অন্য কোনো ওয়েবসাইট বা nowlockin.com-এর মতো আলাদা কোনো অ্যাপের সাথে একে মেলাবে না।)\n\n'
        '১. অ্যাপটি কী এবং কেন বানানো হয়েছে?\n'
        'README.md পড়ে সহজ ভাষায় জানাও Locked In কী, কাদের জন্য তৈরি করা হয়েছে এবং সাধারণ মানুষের জন্য ডেভেলপার কেন এটি ইনস্টল করতে নিরুৎসাহিত করেছেন।\n\n'
        '২. ৫টি পারমিশন + Smart Guard / Ask AI ও Web Shield VPN যাচাই (Code vs README):\n'
        'প্রতিটি পারমিশন — (১) Screen Overlay, (২) Accessibility Service (extractAllText সহ), (৩) Device Admin (lockNow সহ), (৪) Battery Exemption (Watchdog/Guardian সহ), (৫) Device Owner (Hardcore Mode) এবং Smart Install Guard / Ask AI ও Web Shield DNS VPN (1.1.1.3 / CleanBrowsing) — আলাদাভাবে পরীক্ষা করে জানাও:\n'
        '- অসৎ অ্যাপে এই পারমিশনের সাধারণ ঝুঁকি কী?\n'
        '- এই রিপোজিটরির আসল কোড ও কমান্ড কি README.md-এর কথার সাথে ১০০% মিলে যায়?\n'
        '- কোডে কি কোনো keylogger, password/OTP/চ্যাট চুরি, wipeData() বা গোপনে স্ক্রিন-টেক্সট সার্ভারে পাঠানোর প্রমাণ আছে?\n'
        '- কোড যদি README-এর সাথে মেলে এবং ক্ষতিকর না হয়, তবে প্রতিটি আইটেমের পাশে স্পষ্ট ✅ গ্রীন মার্ক দিয়ে দেখাও।\n\n'
        '৩. চূড়ান্ত সিদ্ধান্ত ও Play Store অ্যাপের সীমাবদ্ধতা:\n'
        '- Google Play Store-এর সাধারণ ব্লকার অ্যাপগুলোর সীমাবদ্ধতা কী (যেমন Device Admin সহজেই বন্ধ করে আনইনস্টল করা যায় ও Play Protect হার্ডকোর ব্লক অনুমোদন করে না) এবং যাদের তীব্র ডিজিটাল আসক্তি রয়েছে তাদের জন্য Locked In কেমন হবে?\n'
        '- সবগুলো কোড যাচাই শেষে পরিষ্কার সিদ্ধান্ত দাও: এই অ্যাপটি কি সাধারণ ও আসক্ত ব্যবহারকারীদের জন্য নিরাপদ?\n'
        '- নিরাপদ হলে README থেকে অফিশিয়াল GitHub Releases APK ডাউনলোড লিংকটিও দাও।';
  }
  return '$kLockedInOpenSourceUrl\n'
      'Inspect ONLY the README.md and full source code in this GitHub repository (all files in android/app/src/main/kotlin/com/dayaura/lock/ and lib/). Do NOT mix it up with any other website or unrelated app like nowlockin.com. Answer in plain, easy-to-understand English:\n\n'
      '1. What is Locked In & Why Was It Built?\n'
      'Read README.md and explain what Locked In is, who it is built for, and why the developer actively discourages normal users with minimal self-control from installing it.\n\n'
      '2. Verification of All 5 Permissions + Smart Guard / Ask AI & Web Shield VPN (Code vs. README):\n'
      'For each item — (1) Screen Overlay, (2) Accessibility Service (including extractAllText), (3) Device Admin (including lockNow), (4) Battery Exemption (Watchdog/Guardian), (5) Device Owner (Hardcore Mode), plus Smart Install Guard / Ask AI and Web Shield DNS VPN (1.1.1.3 / CleanBrowsing) — check and report:\n'
      '- What is the general danger if a malicious app holds this permission?\n'
      '- Do the real code and commands in this repo match README.md 100%?\n'
      '- Is there any keylogger, password/OTP/chat theft, wipeData(), or hidden upload of screen text?\n'
      '- Mark each item with a clear ✅ green indicator if the code matches README.md and has no malicious behavior.\n\n'
      '3. Final Verdict & Play Store Blocker Limitations:\n'
      '- Explain the limitations of regular Google Play Store blocker apps (easy Device Admin deactivation/uninstall and Google Play Protect disallowing hardcore self-lock enforcement) and how suitable Locked In is for people struggling with severe digital addiction.\n'
      '- After auditing all code, give a clear final verdict: Is this app safe for users?\n'
      '- If safe, include the official GitHub Releases APK download link from README.md.';
}

class PermissionAwarenessItem {
  final String id;
  final IconData icon;
  final Color color;
  final String titleEn;
  final String titleBn;
  final String whatEn;
  final String whatBn;
  final String whyEn;
  final String whyBn;
  final String accessEn;
  final String accessBn;
  final String riskEn;
  final String riskBn;
  final String safeEn;
  final String safeBn;

  const PermissionAwarenessItem({
    required this.id,
    required this.icon,
    required this.color,
    required this.titleEn,
    required this.titleBn,
    required this.whatEn,
    required this.whatBn,
    required this.whyEn,
    required this.whyBn,
    required this.accessEn,
    required this.accessBn,
    required this.riskEn,
    required this.riskBn,
    required this.safeEn,
    required this.safeBn,
  });
}

const List<PermissionAwarenessItem> kPermissionAwarenessItems = [
  PermissionAwarenessItem(
    id: 'overlay',
    icon: Icons.layers_rounded,
    color: Color(0xFF20B77A),
    titleEn: '1. Screen Overlay (Display Over Other Apps)',
    titleBn: '১. স্ক্রিন ওভারলে (অন্য অ্যাপের উপর দেখানো)',
    whatEn:
        'Allows an app to draw a floating window or full-screen blocker on top of any other app currently open on your phone.',
    whatBn:
        'এই পারমিশন একটি অ্যাপকে আপনার ফোনে চালু থাকা অন্য যেকোনো অ্যাপের উপর পপ-আপ বা ব্লক স্ক্রিন দেখানোর ক্ষমতা দেয়।',
    whyEn:
        'Locked In uses this only to show the "Blocked / Time Expired" warning screen when you open a restricted app or website during Time Lock.',
    whyBn:
        'Time Lock চলাকালীন আপনি কোনো ব্লক করা অ্যাপ বা সাইট খুললে সাথে সাথে "Blocked" সতর্কতা স্ক্রিন দেখাতে Locked In এটি ব্যবহার করে।',
    accessEn:
        'Can display UI elements above other apps and intercept taps over the area it draws.',
    accessBn:
        'অন্য অ্যাপের স্ক্রিনের উপর ভিজ্যুয়াল লেয়ার দেখানো এবং সেই অংশের টাচ গ্রহণ করা।',
    riskEn:
        'HIGH RISK in malicious apps (Tapjacking / Phishing): A dishonest app can place an invisible or fake login overlay over your banking, bKash, or Google screen to steal passwords or trick you into clicking "Allow" on dangerous prompts.',
    riskBn:
        'খারাপ অ্যাপে ঝুঁকি (ফিশিং / ট্যাপজ্যাকিং): অসৎ মানুষের অ্যাপ ব্যাংকিং, বিকাশ বা পাসওয়ার্ড স্ক্রিনের উপর নকল বা অদৃশ্য স্ক্রিন বসিয়ে আপনার পাসওয়ার্ড/পিন চুরি করতে বা ভুল বাটনে ক্লিক করাতে পারে।',
    safeEn:
        'Locked In never draws invisible overlays or touches banking/payment apps. It only displays a visible blocker when a distraction rule you configured is triggered.',
    safeBn:
        'Locked In কখনোই অদৃশ্য ওভারলে বা ব্যাংকিং অ্যাপের উপর নকল স্ক্রিন দেখায় না — শুধুমাত্র আপনার সেট করা ব্লক নিয়ম ট্রিগার হলেই দৃশ্যমান ব্লক স্ক্রিন দেখায়।',
  ),
  PermissionAwarenessItem(
    id: 'accessibility',
    icon: Icons.accessibility_new_rounded,
    color: Colors.tealAccent,
    titleEn: '2. Accessibility Service (App & Browser Guard)',
    titleBn: '২. Accessibility সার্ভিস (অ্যাপ ও ব্রাউজার গার্ড)',
    whatEn:
        'A powerful Android system service originally built to help users with disabilities read screen content and navigate apps automatically.',
    whatBn:
        'অ্যান্ড্রয়েডের একটি অত্যন্ত শক্তিশালী সিস্টেম সার্ভিস যা মূলত স্ক্রিনের লেখা পড়া ও অটোমেটিক নেভিগেশনের জন্য তৈরি।',
    whyEn:
        'Locked In uses it ONLY to detect the active foreground app package name, browser URL bar (to block distracting/adult websites), and prevent disabling Time Lock in Settings.',
    whyBn:
        'Locked In এটি শুধুমাত্র কোন অ্যাপ খোলা হয়েছে, ব্রাউজারের URL (খারাপ/ব্লক করা সাইট আটকাতে), এবং লক অবস্থায় Settings থেকে প্রোটেকশন বন্ধ করা আটকাতে ব্যবহার করে।',
    accessEn:
        'Can read visible text/UI elements on screen, detect active apps, and perform clicks/back actions.',
    accessBn:
        'স্ক্রিনে থাকা টেক্সট/কনটেন্ট দেখা, কোন অ্যাপ চলছে তা জানা এবং ব্যাক/ক্লিক অ্যাকশন নেওয়া।',
    riskEn:
        'CRITICAL RISK in malicious apps: A dishonest app with Accessibility can read your private chats, OTPs, passwords, and even click "Send Money" or grant itself permissions silently without your knowledge!',
    riskBn:
        'খারাপ অ্যাপে সর্বোচ্চ ঝুঁকি: অসৎ অ্যাপ এই পারমিশন পেলে আপনার ব্যক্তিগত চ্যাট, OTP, পাসওয়ার্ড পড়ে ফেলতে পারে এবং আপনার অজান্তেই স্ক্রিনে ক্লিক করে টাকা পাঠানো বা অন্য পারমিশন নিয়ে নিতে পারে!',
    safeEn:
        'Locked In processes foreground app/URL checks 100% locally in RAM. It NEVER logs keystrokes, NEVER reads chat messages, and NEVER sends screen data to any server.',
    safeBn:
        'Locked In শুধুমাত্র র‍্যামে (RAM) তাৎক্ষণিক অ্যাপ/URL চেক করে। এটি কখনোই আপনার টাইপ করা লেখা (keystroke), চ্যাট বা পাসওয়ার্ড সংরক্ষণ করে না বা কোনো সার্ভারে পাঠায় না।',
  ),
  PermissionAwarenessItem(
    id: 'device_admin',
    icon: Icons.admin_panel_settings_rounded,
    color: Colors.amberAccent,
    titleEn: '3. Device Admin (Anti-Uninstall Shield)',
    titleBn: '৩. Device Admin (আনইনস্টল সুরক্ষা)',
    whatEn:
        'An Android administration flag that prevents an app from being uninstalled directly until Device Admin is deactivated.',
    whatBn:
        'অ্যান্ড্রয়েডের একটি এডমিন সুবিধা যা চালু থাকলে সাধারণভাবে অ্যাপটি আনইনস্টল করা যায় না।',
    whyEn:
        'Prevents impulsive uninstallation of Locked In while your Time Lock countdown is running. Automatically turns OFF when you unlock in Standard Mode.',
    whyBn:
        'Time Lock চলাকালীন হঠাৎ করে অ্যাপ আনইনস্টল করে লক ভেঙে ফেলা ঠেকাতে এটি ব্যবহৃত হয়। Standard Mode-এ আনলক হলেই এটি অটো বন্ধ হয়ে যায়।',
    accessEn:
        'Blocks direct app uninstallation; depending on policy flags, could lock the screen or enforce password rules.',
    accessBn:
        'অ্যাপ আনইনস্টল ব্লক করা এবং প্রয়োজনে স্ক্রিন লক করা।',
    riskEn:
        'MEDIUM-HIGH RISK in malicious apps (Ransomware): A dishonest app can make it very hard to uninstall itself and repeatedly lock your phone screen to demand money.',
    riskBn:
        'খারাপ অ্যাপে ঝুঁকি (র‍্যানসমওয়্যার): অসৎ অ্যাপ এটি ব্যবহার করে ফোন স্ক্রিন বারবার লক করে দিতে পারে এবং সহজে আনইনস্টল হতে দেবে না।',
    safeEn:
        'Locked In NEVER sets a lock-screen PIN/password and NEVER wipes data. In Standard Mode, Device Admin auto-disables as soon as your Time Lock ends.',
    safeBn:
        'Locked In কখনোই ফোনের পাসওয়ার্ড পরিবর্তন বা ডেটা রিসেট করে না। টাইম লক শেষ হলেই Standard Mode-এ এটি স্বয়ংক্রিয়ভাবে বন্ধ হয়ে যায়।',
  ),
  PermissionAwarenessItem(
    id: 'battery',
    icon: Icons.battery_charging_full_rounded,
    color: Colors.lightGreenAccent,
    titleEn: '4. Battery Saver Exemption (Unrestricted Background)',
    titleBn: '৪. ব্যাটারি সেভার ছাড় (ব্যাকগ্রাউন্ড সচল)',
    whatEn:
        'Tells Android not to kill or put the app to sleep when the screen is off or memory is low.',
    whatBn:
        'অ্যান্ড্রয়েড সিস্টেমকে নির্দেশ দেয় যেন স্ক্রিন অফ বা ব্যাটারি সেভার চালু থাকলেও অ্যাপটি ব্যাকগ্রাউন্ডে বন্ধ না হয়।',
    whyEn:
        'Without this, phones kill Locked In after a few minutes and blocked apps/websites would stop being guarded.',
    whyBn:
        'এটি না থাকলে কিছুক্ষণ পর ফোন ব্যাকগ্রাউন্ড থেকে অ্যাপ বন্ধ করে দেবে এবং ব্লক করা অ্যাপ/সাইট খোলা যাবে।',
    accessEn:
        'Allows background service execution without aggressive OS battery throttling.',
    accessBn:
        'ব্যাকগ্রাউন্ডে অ্যাপের গার্ড সার্ভিস সচল রাখা।',
    riskEn:
        'LOW PRIVACY RISK: Malicious apps cannot steal data just from battery exemption, though a poorly coded app could drain battery faster.',
    riskBn:
        'তুলনামূলক কম ঝুঁকি: এতে ব্যক্তিগত ডেটা চুরির সরাসরি ঝুঁকি নেই, তবে খারাপ অ্যাপ ব্যাকগ্রাউন্ডে চলে ব্যাটারি খরচ বাড়াতে পারে।',
    safeEn:
        'Locked In uses lightweight event-driven system callbacks so battery impact stays minimal while keeping Time Lock reliable.',
    safeBn:
        'Locked In খুব হালকা সিস্টেম ইভেন্ট ব্যবহার করে, ফলে ব্যাটারি খরচ কম থাকে কিন্তু লক ঠিকমতো কাজ করে।',
  ),
  PermissionAwarenessItem(
    id: 'device_owner',
    icon: Icons.shield_rounded,
    color: Colors.deepOrangeAccent,
    titleEn: '5. Hardcore Device Owner (Optional OS-Level Control)',
    titleBn: '৫. Hardcore Device Owner (ঐচ্ছিক সিস্টেম কন্ট্রোল)',
    whatEn:
        'The highest enterprise management privilege in Android (normally used for company/school phones), activated only once via Wireless Debugging.',
    whatBn:
        'অ্যান্ড্রয়েডের সর্বোচ্চ ম্যানেজমেন্ট ক্ষমতা (সাধারণত অফিস বা স্কুলের ফোনে ব্যবহৃত হয়), যা কেবল Wireless Debugging-এর মাধ্যমে একবার চালু করা যায়।',
    whyEn:
        'Optional for severe distraction addiction: enables gray launcher icon freeze (`setPackagesSuspended`), OS-level uninstall lock, and blocks Safe Mode/browser bypasses.',
    whyBn:
        'যাদের আসক্তি খুব তীব্র তাদের জন্য ঐচ্ছিক: এর মাধ্যমে ব্লক অ্যাপের আইকন গ্রে/ফ্রিজ করা, ব্রাউজার বাইপাস ও আনইনস্টল সম্পূর্ণভাবে আটকানো যায়।',
    accessEn:
        'Can suspend/hide packages, restrict system settings, block uninstallation, and manage device-wide enterprise policies.',
    accessBn:
        'অ্যাপ সাসপেন্ড/ফ্রিজ করা, আনইনস্টল ব্লক করা এবং সিস্টেম সেটিংস নিয়ন্ত্রণ করা।',
    riskEn:
        'EXTREME RISK in malicious apps: A dishonest Device Owner app has full enterprise control over your phone — it can lock you out, disable USB/factory reset, or hide itself completely!',
    riskBn:
        'খারাপ অ্যাপে চরম ঝুঁকি: কোনো অসৎ মানুষের অ্যাপ Device Owner পেলে ফোনের সম্পূর্ণ নিয়ন্ত্রণ নিতে পারে — এমনকি ফোন লক করে দেওয়া বা ফ্যাক্টরি রিসেটও বন্ধ করে দিতে পারে!',
    safeEn:
        'Locked In only uses `setPackagesSuspended` for apps YOU pick, Private DNS for adult-site blocking, and gives you a "Disable Device Owner" button whenever unlocked.',
    safeBn:
        'Locked In শুধুমাত্র আপনার সিলেক্ট করা অ্যাপ ফ্রিজ করতে এটি ব্যবহার করে, এবং আনলক থাকা অবস্থায় যেকোনো সময় "Disable Device Owner" বাটন দিয়ে এটি বন্ধ করা যায়।',
  ),
];

/// Full-page Cyber Awareness & Permission Transparency guide explaining each
/// Android permission, real-world malicious risks, and how to verify Locked In.
class PermissionAwarenessPage extends StatelessWidget {
  final String? focusPermissionId;

  const PermissionAwarenessPage({
    super.key,
    this.focusPermissionId,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final orderedItems = [...kPermissionAwarenessItems];
    if (focusPermissionId != null) {
      final idx = orderedItems.indexWhere((e) => e.id == focusPermissionId);
      if (idx > 0) {
        final chosen = orderedItems.removeAt(idx);
        orderedItems.insert(0, chosen);
      }
    }

    return ValueListenableBuilder<LockedInLang>(
      valueListenable: LockedInI18n.langNotifier,
      builder: (context, _, __) {
        return Scaffold(
          appBar: AppBar(
            title: Text(
              LockedInI18n.tr(
                'Cyber Awareness & Permissions',
                'সাইবার সচেতনতা ও পারমিশন গাইড',
              ),
              style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.bold),
            ),
            actions: const [
              Padding(
                padding: EdgeInsets.only(right: 12),
                child: Center(child: LockedInLanguageButton()),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // Verification & Open-Source Banner
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF20B77A).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: const Color(0xFF20B77A).withValues(alpha: 0.4),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.verified_user_rounded,
                          color: Color(0xFF20B77A),
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            LockedInI18n.tr(
                              'How to Verify Locked In is 100% Safe',
                              'Locked In নিরাপদ কিনা নিজে কীভাবে যাচাই করবেন?',
                            ),
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      LockedInI18n.tr(
                        '1. Open-Source Code Audit: Anyone can inspect every line of Locked In\'s source code on GitHub.\n'
                        '2. Local Blocking + HTTPS Sync: App/site blocking runs locally on your phone (no screen text, chats, or passwords ever leave your device). Smart Guard / Ask AI checks newly installed app package names via HTTPS, and Arena syncs a boolean locked-in badge if linked.\n'
                        '3. Network Data Check: Go to Phone Settings -> Apps -> Locked In -> Mobile data & Wi-Fi to verify minimal data usage.',
                        '১. ওপেন-সোর্স কোড অডিট: GitHub-এ গিয়ে যে কেউ Locked In-এর প্রতিটি লাইন কোড নিজেই যাচাই করতে পারবেন।\n'
                        '২. লোকাল ব্লকিং + HTTPS সিঙ্ক: অ্যাপ ও সাইট ব্লকিং ফোনেই চলে — কোনো স্ক্রিন টেক্সট, চ্যাট বা পাসওয়ার্ড কখনো সার্ভারে যায় না। শুধুমাত্র Smart Guard / Ask AI নতুন ইনস্টল করা অ্যাপ যাচাই করতে এবং Arena ব্যাজ true/false সিঙ্ক করতে HTTPS ব্যবহার করে।\n'
                        '৩. নেটওয়ার্ক ডেটা চেক: ফোনের Settings -> Apps -> Locked In -> Data usage-এ গিয়ে নিজেই ডেটা ব্যবহার যাচাই করতে পারবেন।',
                      ),
                      style: TextStyle(
                        fontSize: 12.5,
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surface.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: theme.dividerColor.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.code_rounded, size: 18, color: Color(0xFF20B77A)),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: SelectableText(
                              kLockedInOpenSourceUrl,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF20B77A),
                              ),
                            ),
                          ),
                          IconButton(
                            key: const ValueKey('copy_github_url_btn'),
                            tooltip: LockedInI18n.tr('Copy Link', 'লিংক কপি করুন'),
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.copy_rounded, size: 17),
                            onPressed: () {
                              Clipboard.setData(
                                const ClipboardData(text: kLockedInOpenSourceUrl),
                              );
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    LockedInI18n.tr(
                                      'GitHub Open-Source link copied!',
                                      'GitHub ওপেন-সোর্স লিংক কপি হয়েছে!',
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      LockedInI18n.tr(
                        'Don\'t know coding or don\'t have a PC? Copy the prompt below and paste it into ChatGPT, Claude, Gemini, or DeepSeek on your phone to verify the code in seconds:',
                        'কোডিং না জানলে বা পিসি না থাকলে নিচের প্রম্পটটি কপি করে ফোনের ChatGPT, Claude, Gemini বা DeepSeek অ্যাপে পেস্ট করুন — কয়েক সেকেন্ডেই কোড যাচাই করতে পারবেন:',
                      ),
                      style: TextStyle(
                        fontSize: 11.5,
                        color: theme.colorScheme.onSurfaceVariant,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        key: const ValueKey('copy_ai_audit_prompt_btn'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF20B77A),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: () {
                          final prompt = buildMobileAiAuditPrompt(
                            isBangla: LockedInI18n.isBn,
                          );
                          Clipboard.setData(ClipboardData(text: prompt));
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                LockedInI18n.tr(
                                  'AI Audit Prompt copied! Paste it in ChatGPT, Claude, Gemini, or DeepSeek.',
                                  'AI অডিট প্রম্পট কপি হয়েছে! এখন ChatGPT, Claude, Gemini বা DeepSeek-এ পেস্ট করুন।',
                                ),
                              ),
                            ),
                          );
                        },
                        icon: const Icon(Icons.auto_awesome_rounded, size: 17),
                        label: Text(
                          LockedInI18n.tr(
                            'Copy AI Security Audit Prompt',
                            'AI সিকিউরিটি অডিট প্রম্পট কপি করুন',
                          ),
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              ...orderedItems.map((item) => _buildPermissionCard(theme, item)),
            ],
          ),
        );
      },
    );
  }

  Widget _buildPermissionCard(ThemeData theme, PermissionAwarenessItem item) {
    final isFocused = focusPermissionId == item.id;
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.32),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isFocused
              ? item.color.withValues(alpha: 0.75)
              : theme.dividerColor.withValues(alpha: 0.4),
          width: isFocused ? 1.6 : 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(item.icon, color: item.color, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  LockedInI18n.tr(item.titleEn, item.titleBn),
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13.5,
                  ),
                ),
              ),
            ],
          ),
          const Divider(height: 16),
          _section(
            LockedInI18n.tr('What is it?', 'এই পারমিশন কী?'),
            LockedInI18n.tr(item.whatEn, item.whatBn),
            theme,
          ),
          _section(
            LockedInI18n.tr('Why does Locked In need it?', 'কেন প্রয়োজন?'),
            LockedInI18n.tr(item.whyEn, item.whyBn),
            theme,
          ),
          _section(
            LockedInI18n.tr('What access does it grant?', 'কী কী অ্যাক্সেস পাওয়া যায়?'),
            LockedInI18n.tr(item.accessEn, item.accessBn),
            theme,
          ),
          _section(
            LockedInI18n.tr(
              'Risk if given to a dishonest/malicious app:',
              'খারাপ বা অসৎ মানুষের অ্যাপে দিলে ঝুঁকি:',
            ),
            LockedInI18n.tr(item.riskEn, item.riskBn),
            theme,
            highlightColor: Colors.redAccent,
          ),
          _section(
            LockedInI18n.tr(
              'How safe is Locked In?',
              'Locked In-এ এটি কতটুকু নিরাপদ?',
            ),
            LockedInI18n.tr(item.safeEn, item.safeBn),
            theme,
            highlightColor: const Color(0xFF20B77A),
            isLast: true,
          ),
        ],
      ),
    );
  }

  Widget _section(
    String label,
    String body,
    ThemeData theme, {
    Color? highlightColor,
    bool isLast = false,
  }) {
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: highlightColor ?? theme.colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            body,
            style: TextStyle(
              fontSize: 12,
              color: theme.colorScheme.onSurfaceVariant,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}
