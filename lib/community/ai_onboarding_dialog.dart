import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'arena_owner_config.dart';
import 'arena_theme.dart';
import 'community_categories.dart';
import 'community_profile_service.dart';

class AiChatMessage {
  final bool isUser;
  final String text;
  final CommunityCategory? proposedCategory;
  final List<String>? actionChips;
  final DateTime timestamp;

  AiChatMessage({
    required this.isUser,
    required this.text,
    this.proposedCategory,
    this.actionChips,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();
}

class AiOnboardingDialog extends StatefulWidget {
  final VoidCallback onCompleted;
  final bool isCategorySwitch;

  const AiOnboardingDialog({
    super.key,
    required this.onCompleted,
    this.isCategorySwitch = false,
  });

  static Future<void> show(
    BuildContext context, {
    required VoidCallback onCompleted,
    bool isCategorySwitch = false,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      enableDrag: false,
      isDismissible: false,
      builder: (ctx) => AiOnboardingDialog(
        onCompleted: onCompleted,
        isCategorySwitch: isCategorySwitch,
      ),
    );
  }

  @override
  State<AiOnboardingDialog> createState() => _AiOnboardingDialogState();
}

class _AiOnboardingDialogState extends State<AiOnboardingDialog> {
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<AiChatMessage> _messages = [];

  bool _isLanguageSelected = false;
  bool _showProfileSetupStep = false;
  bool _alreadyOnboarded = false;
  String _selectedLanguage = 'bn'; // 'bn' or 'en'
  bool _isLoading = false;

  final TextEditingController _nicknameCtrl = TextEditingController();
  final TextEditingController _customEmojiCtrl = TextEditingController();
  String _selectedEmoji = '🎯';
  String? _myPeerId;
  String? _nicknameError;

  CommunityCategory? _proposedCategory;
  CommunityCategory? _confirmedCategory;

  final String _geminiApiKey = const String.fromEnvironment('GEMINI_API_KEY');

  static const List<Map<String, String>> supportedLanguages = [
    {'code': 'bn', 'native': 'বাংলা', 'name': 'Bengali', 'flag': '🇧🇩'},
    {'code': 'en', 'native': 'English', 'name': 'English', 'flag': '🇺🇸'},
    {'code': 'hi', 'native': 'हिन्दी', 'name': 'Hindi', 'flag': '🇮🇳'},
    {'code': 'ar', 'native': 'العربية', 'name': 'Arabic', 'flag': '🇸🇦'},
    {'code': 'es', 'native': 'Español', 'name': 'Spanish', 'flag': '🇪🇸'},
    {'code': 'fr', 'native': 'Français', 'name': 'French', 'flag': '🇫🇷'},
    {'code': 'de', 'native': 'Deutsch', 'name': 'German', 'flag': '🇩🇪'},
    {'code': 'zh', 'native': '中文', 'name': 'Chinese', 'flag': '🇨🇳'},
    {'code': 'ja', 'native': '日本語', 'name': 'Japanese', 'flag': '🇯🇵'},
    {'code': 'ru', 'native': 'Русский', 'name': 'Russian', 'flag': '🇷🇺'},
    {'code': 'pt', 'native': 'Português', 'name': 'Portuguese', 'flag': '🇧🇷'},
    {'code': 'id', 'native': 'Bahasa Indonesia', 'name': 'Indonesian', 'flag': '🇮🇩'},
    {'code': 'ur', 'native': 'اردو', 'name': 'Urdu', 'flag': '🇵🇰'},
  ];

  @override
  void initState() {
    super.initState();
    _alreadyOnboarded = widget.isCategorySwitch;
    CommunityProfileService.instance.loadProfile().then((p) {
      if (mounted) {
        setState(() {
          _myPeerId = p.peerId;
          _selectedEmoji = p.avatar;
          _alreadyOnboarded = widget.isCategorySwitch || p.onboardingDone;
        });
      }
    });
  }

  @override
  void dispose() {
    _textController.dispose();
    _nicknameCtrl.dispose();
    _customEmojiCtrl.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _chooseLanguage(String lang) {
    setState(() {
      _selectedLanguage = lang;
      _isLanguageSelected = true;

      String welcomeText;
      List<String> initialChips;
      switch (lang) {
        case 'bn':
          welcomeText =
              'ডেঅরা কমিউনিটি অ্যারেনাতে স্বাগতম! 🏆\n\nশুরুতেই জানতে চাই, আপনার বর্তমান প্রধান লক্ষ্য বা অ্যাকাডেমিক পর্যায় কোনটি?';
          initialChips = [
            'শিক্ষার্থী (Student) 🎒',
            'এইচএসসি সম্পন্ন (HSC Passed) 🎯',
            'বিশ্ববিদ্যালয় / অনার্স 🎓',
            'চাকরিপ্রার্থী (Job Seeker) 💼',
            'প্রোগ্রামিং / টেক 💻',
          ];
          break;
        case 'hi':
          welcomeText =
              'DayAura कम्युनिटी एरेना में आपका स्वागत है! 🏆\n\nआपका वर्तमान पेशा या मुख्य कार्य क्या है? (जैसे: छात्र, नौकरी चाहने वाले, पेशेवर, आदि?)';
          initialChips = ['विद्यार्थी 🎒', 'स्नातक / कॉलेज 🎓', 'नौकरी चाहने वाले 💼', 'प्रोग्रामिंग 💻'];
          break;
        case 'ar':
          welcomeText =
              'مرحبًا بك في ساحة مجتمع DayAura! 🏆\n\nما هي مهنتك أو مجالك الحالي؟ (طالب، باحث عن عمل، مهني، إلخ؟)';
          initialChips = ['طالب 🎒', 'خريج جامعة 🎓', 'باحث عن عمل 💼', 'برمجة 💻'];
          break;
        case 'es':
          welcomeText =
              '¡Bienvenido a DayAura Community Arena! 🏆\n\n¿Cuál es tu ocupación o profesión actual? (estudiante, buscador de empleo, etc.)';
          initialChips = ['Estudiante 🎒', 'Universidad 🎓', 'Buscador de empleo 💼', 'Programación 💻'];
          break;
        case 'fr':
          welcomeText =
              'Bienvenue dans DayAura Community Arena ! 🏆\n\nQuelle est votre profession ou occupation actuelle ? (étudiant, chercheur d\'emploi, etc.)';
          initialChips = ['Étudiant 🎒', 'Université 🎓', 'Chercheur d\'emploi 💼', 'Programmation 💻'];
          break;
        case 'de':
          welcomeText =
              'Willkommen in der DayAura Community Arena! 🏆\n\nWas ist Ihr aktueller Beruf oder Ihre Haupttätigkeit?';
          initialChips = ['Student 🎒', 'Universität 🎓', 'Arbeitssuchend 💼', 'Programmierung 💻'];
          break;
        case 'zh':
          welcomeText =
              '欢迎来到 DayAura 社区竞技场！🏆\n\n请问您目前的职业或主要身份是什么？（例如：学生、求职者、在职人员等）';
          initialChips = ['学生 🎒', '大学 / 本科 🎓', '求职者 💼', '编程 / 技术 💻'];
          break;
        case 'ja':
          welcomeText =
              'DayAura コミュニティ アリーナへようこそ！🏆\n\n現在のご職業や主な活動は何ですか？（学生、求職者、社会人など）';
          initialChips = ['学生 🎒', '大学・大学院 🎓', '求職者 💼', 'プログラミング 💻'];
          break;
        case 'ru':
          welcomeText =
              'Добро пожаловать на арену сообщества DayAura! 🏆\n\nКакова ваша текущая профессия или занятие?';
          initialChips = ['Студент 🎒', 'Университет 🎓', 'Соискатель 💼', 'IT / Кодинг 💻'];
          break;
        case 'pt':
          welcomeText =
              'Bem-vindo à DayAura Community Arena! 🏆\n\nQual é a sua ocupação ou profissão atual?';
          initialChips = ['Estudante 🎒', 'Universidade 🎓', 'Buscando emprego 💼', 'Programação 💻'];
          break;
        case 'id':
          welcomeText =
              'Selamat datang di DayAura Community Arena! 🏆\n\nApa profesi atau kesibukan utama Anda saat ini?';
          initialChips = ['Pelajar / Mahasiswa 🎒', 'Universitas 🎓', 'Pencari Kerja 💼', 'Pemrograman 💻'];
          break;
        case 'ur':
          welcomeText =
              'DayAura کمیونٹی ایرینا میں خوش آمدید! 🏆\n\nآپ کا موجودہ پیشہ یا بنیادی مصروفیت کیا ہے؟';
          initialChips = ['طالب علم 🎒', 'یونیورسٹی 🎓', 'ملازمت کے متلاشی 💼', 'پروگرامنگ 💻'];
          break;
        default:
          welcomeText =
              'Welcome to DayAura Community Arena! 🏆\n\nTo help you find your community, what is your current profession or main target? (e.g. Student, HSC Passed, University, Job Seeker, etc.)';
          initialChips = [
            'Student 🎒',
            'HSC Completed 🎯',
            'University / College 🎓',
            'Job Seeker 💼',
            'Tech / Skills 💻',
          ];
      }

      _messages.add(
        AiChatMessage(
          isUser: false,
          text: welcomeText,
          actionChips: initialChips,
        ),
      );
    });
  }

  bool _isUserAffirmative(String text) {
    final lower = text.trim().toLowerCase();
    const yesWords = [
      'হ্যাঁ', 'হ্যা', 'হ্যাঁ চাই', 'হুম', 'হুম চাই', 'ঠিক আছে', 'হবে', 'যুক্ত হতে চাই', 'যোগ দিন', 'এড করুন',
      'yes', 'sure', 'yeah', 'yep', 'ok', 'okay', 'agree', 'confirm', 'join', 'add me'
    ];
    return yesWords.any((w) => lower.contains(w));
  }

  void _handleChipSelected(String chipText) {
    if (chipText.contains('হ্যাঁ') || chipText.contains('Yes') || chipText.contains('হবো')) {
      if (_proposedCategory != null) {
        _confirmCategory(_proposedCategory!);
        return;
      }
    }
    if (chipText.contains('অন্য') || chipText.contains('Choose Another') || chipText.contains('Choose Other')) {
      _openManualCategoryPicker();
      return;
    }
    final cleanInput = chipText.replaceAll(RegExp(r'[\u{1F300}-\u{1F6FF}]|[\u{2600}-\u{26FF}]|[\u{2700}-\u{27BF}]', unicode: true), '').trim();
    _textController.text = cleanInput.isNotEmpty ? cleanInput : chipText;
    _sendMessage();
  }

  bool _isResponseComplete(String text) {
    final trimmed = text.trim();
    if (trimmed.length < 25) return false;
    const terminalPunctuation = ['?', '।', '!', '.', ')', '✅', '🏆', '🚀', '”', '"', ']'];
    final lastChar = trimmed.substring(trimmed.length - 1);
    return terminalPunctuation.contains(lastChar);
  }

  Future<void> _sendMessage() async {
    final text = _textController.text.trim();
    if (text.isEmpty || _isLoading) return;

    _textController.clear();
    setState(() {
      _messages.add(AiChatMessage(isUser: true, text: text));
      _isLoading = true;
    });

    _scrollToBottom();

    // If a category was already proposed and the user said "yes / হ্যাঁ / ঠিক আছে":
    if (_proposedCategory != null && _isUserAffirmative(text)) {
      _confirmCategory(_proposedCategory!);
      setState(() => _isLoading = false);
      _scrollToBottom();
      return;
    }

    try {
      final responseText = await _callGeminiClassifier(text);
      if (_isResponseComplete(responseText)) {
        _handleAiResponse(responseText);
      } else {
        _handleSmartConversationalEngine(text);
      }
    } catch (e) {
      _handleSmartConversationalEngine(text);
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
        _scrollToBottom();
      }
    }
  }

  void _confirmCategory(CommunityCategory category) {
    setState(() {
      _confirmedCategory = category;
      _proposedCategory = null;
      if (_selectedLanguage == 'bn') {
        _messages.add(
          AiChatMessage(
            isUser: false,
            text:
                'অসাধারণ! আপনাকে সফলভাবে "${category.name}" কমিউনিটিতে যুক্ত করা হয়েছে।\n\nনিচের "কমিউনিটিতে প্রবেশ করুন" বাটনে ট্যাপ করে অ্যারেনাতে প্রবেশ করুন! 🚀',
          ),
        );
      } else {
        _messages.add(
          AiChatMessage(
            isUser: false,
            text:
                'Great! You have been successfully joined to the "${category.name}" community.\n\nTap the button below to enter the Arena! 🚀',
          ),
        );
      }
    });
  }

  Future<String> _callGeminiClassifier(String userText) async {
    final isBn = _selectedLanguage == 'bn';

    final conversationHistory = _messages.map((m) {
      return {
        'role': m.isUser ? 'user' : 'model',
        'parts': [{'text': m.text}]
      };
    }).toList();

    final categoriesList = StandardCategories.all
        .map((c) => '- ID: "${c.id}" (${c.name}, ${c.description})')
        .join('\n');

    final systemPrompt = '''
You are the DayAura Smart Academic & Career Counselor AI for student and learner community classification.

AVAILABLE STANDARD CATEGORIES:
$categoriesList

CORE CONVERSATIONAL OBJECTIVE:
Your PRIMARY PURPOSE is to discover the user's specific study or career target by asking step-by-step probing questions!
DO NOT jump to a community recommendation prematurely on the first response!

STEP-BY-STEP PROBING GUIDELINES:
1. STEP 1 (Discover academic stage/class):
   If the user answers with a general profession (e.g. "student", "শিক্ষার্থী", "ছাত্র", "porashona kori", "job seeker", "চাকরিপ্রার্থী"):
   - DO NOT propose a category yet!
   - Ask what class, academic stage, or degree they are currently pursuing or completed (e.g. SSC, HSC 27/28, Honours/BSc, Masters).
   * Bangla example: "খুব সুন্দর! আপনি বর্তমানে কোন ক্লাস বা পর্যায়ে পড়াশোনা করছেন? (যেমন: SSC, HSC, নাকি অনার্স/বিশ্ববিদ্যালয়)?"
   * English example: "Great! Which class or academic stage are you currently studying in? (e.g. SSC, HSC, or University/College)?"

2. STEP 2 (Discover specific target/planning):
   If the user mentions their educational stage without a specific exam (e.g. "varsity theke BSc shesh korechi", "college student", "inter pass", "graduate"):
   - DO NOT propose a category yet!
   - Ask about their current planning or upcoming exam (e.g. BCS/Govt jobs, IELTS for Masters abroad, Medical admission, or IT/software careers).
   * Bangla example: "অভিনন্দন! এখন আপনার পরবর্তী পরিকল্পনা কী? BCS পরীক্ষা দেবেন, নাকি IELTS দিয়ে বিদেশে মাস্টার্স করবেন, নাকি টেক/অন্য কোনো সেক্টরে যাওয়ার ইচ্ছা?"
   * English example: "Congratulations! What is your current plan? Preparing for BCS/Govt exams, IELTS for Masters abroad, or IT/other career?"

3. STEP 3 (Target destination identified):
   Only when the user specifies their destination (e.g. "HSC 30", "HSC 28", "BCS", "IELTS", "Medical", "CSE coding", "SSC 27", "Japanese N4"):
   - If it matches a standard category (e.g. HSC-27, BCS-Preli, IELTS-Prep, Medical-Admission, CSE-Programming):
     Ask user permission:
     * Bangla: "আপনার লক্ষ্য অনুযায়ী আপনাকে '[CATEGORY_NAME]' কমিউনিটিতে যোগ করতে চাই। আপনি কি এই কমিউনিটিতে যুক্ত হতে চান, নাকি অন্য কোনো পছন্দ আছে?"
     * English: "Based on your target, I would like to place you in the '[CATEGORY_NAME]' community. Would you like to join this community, or do you have any other preference?"
     * Append tag: [PROPOSE_CATEGORY: category_id]
   - If it is a new batch or novel target not in our list (e.g. "HSC 30", "SSC 28", "SAT Prep"):
     Dynamically propose it and ask user permission:
     * Bangla: "আমাদের আগের তালিকায় '[CATEGORY_NAME]' ছিল না, তবে আমি আপনার জন্য নতুন '[CATEGORY_NAME]' কমিউনিটি তৈরি করে দিচ্ছি! আপনি কি এই কমিউনিটিতে যুক্ত হতে চান, নাকি অন্য কোনো পছন্দ আছে?"
     * English: "'[CATEGORY_NAME]' was not in our standard list, but I am creating a new '[CATEGORY_NAME]' community for you! Would you like to join this community, or do you have another preference?"
     * Append tag: [PROPOSE_CATEGORY: normalized_id]

4. STEP 4 (User confirms):
   If the user explicitly confirms (e.g. "হ্যাঁ", "হুম", "ঠিক আছে", "yes", "sure", "ok", "confirm"):
   - Warmly confirm the assigned community!
   * Append tag: [CONFIRM_CATEGORY: category_id]

MANDATORY LANGUAGE ENFORCEMENT:
- Selected Language: $_selectedLanguage
- You MUST generate your ENTIRE reply in the natural, polite native script of the selected language (${isBn ? "BANGLA in authentic Bengali Unicode script (বাংলা হরফ)" : "the selected language"}). NEVER use Banglish when language is Bengali!
- Keep replies concise (1 to 2 sentences per question), warm, and focused.
''';

    final url =
        'https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:generateContent?key=$_geminiApiKey';

    final payload = {
      'system_instruction': {
        'parts': [{'text': systemPrompt}]
      },
      'contents': conversationHistory,
      'generationConfig': {
        'temperature': 0.2,
        'maxOutputTokens': 400,
      }
    };

    final client = http.Client();
    try {
      final response = await client
          .post(
            Uri.parse(url),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 4));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final reply = data?['candidates']?[0]?['content']?['parts']?[0]?['text'];
        if (reply != null && reply.toString().trim().isNotEmpty) {
          return reply.toString().trim();
        }
      }
    } finally {
      client.close();
    }

    throw Exception('Gemini classification call failed');
  }

  void _handleAiResponse(String rawResponse) {
    String cleanText = rawResponse;
    CommunityCategory? proposed;
    CommunityCategory? confirmed;
    final isBn = _selectedLanguage == 'bn';

    // Check confirm tag
    final confirmRegex = RegExp(r'\[CONFIRM_CATEGORY:\s*([A-Za-z0-9\-_]+)\]');
    final confirmMatch = confirmRegex.firstMatch(rawResponse);
    if (confirmMatch != null) {
      final catId = confirmMatch.group(1);
      if (catId != null) {
        confirmed = StandardCategories.findById(catId);
        cleanText = cleanText.replaceAll(confirmRegex, '').trim();
      }
    }

    // Check propose tag
    final proposeRegex = RegExp(r'\[PROPOSE_CATEGORY:\s*([A-Za-z0-9\-_]+)\]');
    final proposeMatch = proposeRegex.firstMatch(cleanText);
    if (proposeMatch != null) {
      final catId = proposeMatch.group(1);
      if (catId != null) {
        proposed = StandardCategories.findById(catId);
        cleanText = cleanText.replaceAll(proposeRegex, '').trim();
      }
    }

    final chips = proposed != null
        ? (isBn ? ['হ্যাঁ, যুক্ত হবো ✅', 'অন্য ক্যাটাগরি বেছে নেব 📋'] : ['Yes, Join Now ✅', 'Choose Another Category 📋'])
        : null;

    setState(() {
      _messages.add(
        AiChatMessage(
          isUser: false,
          text: cleanText,
          proposedCategory: proposed,
          actionChips: chips,
        ),
      );

      if (confirmed != null) {
        _confirmedCategory = confirmed;
        _proposedCategory = null;
      } else if (proposed != null) {
        _proposedCategory = proposed;
      }
    });
  }

  void _handleSmartConversationalEngine(String userText) {
    final lower = userText.toLowerCase().trim();
    final isBn = _selectedLanguage == 'bn';

    // 1. If user is confirming previously proposed category:
    if (_proposedCategory != null && _isUserAffirmative(userText)) {
      _confirmCategory(_proposedCategory!);
      return;
    }

    // 2. If user is rejecting or saying no to previously proposed category:
    final isReject = lower == 'na' ||
        lower == 'no' ||
        lower.contains('na bhai') ||
        lower.contains('চাই না') ||
        lower.contains('না') ||
        lower.contains('অন্য') ||
        lower.contains('change') ||
        lower.contains('nobona') ||
        lower.contains('nobonaa');
    if (_proposedCategory != null && isReject) {
      setState(() {
        _proposedCategory = null;
        _messages.add(
          AiChatMessage(
            isUser: false,
            text: isBn
                ? 'কোনো সমস্যা নেই! আপনার আসল পরিকল্পনাটি আমাকে আরেকটু খুলে বলুন—আপনি কোন বিষয়, দেশ বা পরীক্ষার প্রস্তুতি নিতে আগ্রহী?'
                : 'No problem at all! Please tell me a bit more about your main plan—which field, country, or exam are you targeting?',
            actionChips: isBn
                ? [
                    'বিদেশে উচ্চশিক্ষা ✈️',
                    'বিশ্ববিদ্যালয় ভর্তি 🏛️',
                    'মেডিকেল ভর্তি 🩺',
                    'ইঞ্জিনিয়ারিং ভর্তি 🏗️',
                    'বিসিএস / চাকরি 💼',
                    'প্রোগ্রামিং / টেক 💻',
                  ]
                : [
                    'Higher Study Abroad ✈️',
                    'Varsity Admission 🏛️',
                    'Medical Admission 🩺',
                    'Engineering Admission 🏗️',
                    'BCS / Job Prep 💼',
                    'Programming / Tech 💻',
                  ],
          ),
        );
      });
      return;
    }

    // 2.5 Dynamic Match for ANY Custom or Standard Category in StandardCategories.all:
    // (e.g., Online-Marketing, Freelancing, Machine Learning, Japanese, GRE, etc.)
    final cleanInput = lower
        .replaceAll(RegExp(r'[^a-z0-9\s\u0980-\u09FF]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    for (final cat in StandardCategories.all) {
      if (cat.id.toLowerCase() == 'universal') continue;
      final idNorm = cat.id.toLowerCase().replaceAll('-', ' ').replaceAll('_', ' ').trim();
      final nameNorm = cat.name.toLowerCase().replaceAll('-', ' ').replaceAll('_', ' ').trim();

      final matchesExact = cleanInput == idNorm || cleanInput == nameNorm;
      final matchesSubstring = (idNorm.length >= 4 && cleanInput.contains(idNorm)) ||
          (nameNorm.length >= 4 && cleanInput.contains(nameNorm));

      if (matchesExact || matchesSubstring) {
        _proposeCategoryWithChips(
          cat,
          isBn
              ? 'আপনার লক্ষ্য অনুযায়ী আমি আপনাকে "${cat.name}" (${cat.icon}) কমিউনিটিতে যোগ করতে প্রস্তুত! আপনি কি এই কমিউনিটিতে যুক্ত হতে চান, নাকি অন্য কোনো পছন্দ আছে? 🎯'
              : 'Based on your goal, I would like to place you in the "${cat.name}" (${cat.icon}) community! Would you like to join this community, or do you have any other preference? 🎯',
        );
        return;
      }
    }

    // 2.6 Dynamic Custom Category Creation on Demand
    final isCreateRequest = lower.contains('create') ||
        lower.contains('banate chai') ||
        lower.contains('বানাতে চাই') ||
        lower.contains('notun category') ||
        lower.contains('নতুন ক্যাটাগরি');
    if (isCreateRequest) {
      String extractedName = userText
          .replaceAll(RegExp(r'(create|category|banate|chai|notun|নতুন|ক্যাটাগরি|বানাতে|চাই|তৈরি|করতে|add|plz|please|bhai)', caseSensitive: false), '')
          .replaceAll(RegExp(r'[:\-–_]'), '')
          .trim();
      if (extractedName.length >= 2) {
        final newCat = StandardCategories.findById(extractedName);
        _proposeCategoryWithChips(
          newCat,
          isBn
              ? 'আমাদের তালিকায় আগে "$extractedName" ছিল না, তবে আমি এখনই আপনার জন্য নতুন "$extractedName" (${newCat.icon}) কমিউনিটি তৈরি করে দিচ্ছি! আপনি কি এতে প্রবেশ করতে চান? 🚀'
              : 'We didn\'t have "$extractedName" in the list earlier, but I am creating a new "$extractedName" (${newCat.icon}) community for you right now! Would you like to join? 🚀',
        );
        return;
      }
    }

    // 3. STUDY ABROAD / HIGHER EDUCATION: CHINA
    final isChinaMention = lower.contains('china') ||
        lower.contains('চীন') ||
        lower.contains('চাইনা') ||
        lower.contains('chinese') ||
        lower.contains('hsk');

    if (isChinaMention) {
      final isChineseLang = lower.contains('hsk') ||
          lower.contains('language') ||
          lower.contains('ভাষা') ||
          lower.contains('chinese language') ||
          lower.contains('চীনা ভাষা');
      final isIeltsEnglish = lower.contains('ielts') ||
          lower.contains('english') ||
          lower.contains('ইংরেজি');

      if (isChineseLang) {
        final cat = StandardCategories.findById('Chinese-HSK');
        _proposeCategoryWithChips(
          cat,
          isBn
              ? 'চীনে পড়াশোনা ও ফুল-ফান্ডেড স্কলারশিপের জন্য চাইনিজ ভাষা ও HSK প্রস্তুতি সবচেয়ে গুরুত্বপূর্ণ। আপনাকে "${cat.name}" কমিউনিটিতে যুক্ত করতে চাই। আপনি কি এই কমিউনিটিতে যোগ দিতে চান?'
              : 'For studying and scholarships in China, Chinese language and HSK mastery are essential. Would you like to join "${cat.name}"?',
        );
        return;
      }

      if (isIeltsEnglish) {
        final cat = StandardCategories.findById('IELTS-Prep');
        _proposeCategoryWithChips(
          cat,
          isBn
              ? 'চীনে ইংরেজি মাধ্যমে পড়াশোনার জন্য IELTS প্রস্তুতি সেরা মাধ্যম। এই লক্ষ্যে আপনাকে "${cat.name}" কমিউনিটিতে যুক্ত করতে চাই। আপনি কি যুক্ত হতে চান?'
              : 'For English-taught programs in China, IELTS preparation is the best pathway. Would you like to join "${cat.name}"?',
        );
        return;
      }

      // Probing question for China!
      setState(() {
        _messages.add(
          AiChatMessage(
            isUser: false,
            text: isBn
                ? 'চীনে উচ্চশিক্ষার সিদ্ধান্তটি চমৎকার! সেখানে কি আপনি স্কলারশিপ নিয়ে আন্ডারগ্রাজুয়েট/ব্যাচেলরস করতে যাচ্ছেন? আর সেখানে আপনার পড়াশোনার মাধ্যম কী হবে—চীনা ভাষা (HSK) শিখছেন নাকি ইংরেজি মাধ্যমে (IELTS) পড়বেন?'
                : 'Great choice to pursue higher education in China! Are you applying for an undergraduate or graduate degree? And will your study medium be Chinese (HSK) or English (IELTS)?',
            actionChips: isBn
                ? [
                    'চীনা ভাষা (HSK) শিখছি 🇨🇳',
                    'IELTS / ইংরেজি মাধ্যমে ✈️',
                    'আন্ডারগ্রাজুয়েট স্কলারশিপ 🎓',
                    'অন্যান্য দেশ / প্ল্যান 🌐',
                  ]
                : [
                    'Chinese Language (HSK) 🇨🇳',
                    'IELTS / English Medium ✈️',
                    'Scholarship & Admission 🎓',
                    'Other Countries 🌐',
                  ],
          ),
        );
      });
      return;
    }

    // 4. STUDY ABROAD: GERMANY
    final isGermanyMention = lower.contains('germany') ||
        lower.contains('জার্মানি') ||
        lower.contains('জার্মান') ||
        lower.contains('goethe') ||
        lower.contains('deutsch');

    if (isGermanyMention) {
      if (lower.contains('goethe') || lower.contains('language') || lower.contains('ভাষা')) {
        final cat = StandardCategories.findById('German-Goethe');
        _proposeCategoryWithChips(cat, isBn ? 'জার্মান ভাষা ও Goethe পরীক্ষার সেরা প্রস্তুতিতে আপনাকে "${cat.name}" কমিউনিটিতে যুক্ত করতে চাই। আপনি কি যুক্ত হতে চান?' : 'For German language and Goethe exam, would you like to join "${cat.name}"?');
        return;
      }
      if (lower.contains('ielts') || lower.contains('english')) {
        final cat = StandardCategories.findById('IELTS-Prep');
        _proposeCategoryWithChips(cat, isBn ? 'জার্মানিতে ইংরেজি মাধ্যমে উচ্চশিক্ষার জন্য আপনাকে "${cat.name}" কমিউনিটিতে যুক্ত করতে চাই। যুক্ত হতে চান?' : 'For English-taught programs in Germany, join "${cat.name}"?');
        return;
      }
      setState(() {
        _messages.add(
          AiChatMessage(
            isUser: false,
            text: isBn
                ? 'জার্মানিতে উচ্চশিক্ষার সুযোগ অসাধারণ! সেখানে কি আপনি জার্মান ভাষায় (Goethe) পড়াশোনা করবেন, নাকি ইংরেজি মাধ্যমে (IELTS) মাস্টার্স/ব্যাচেলরস করতে চান?'
                : 'Studying in Germany is an amazing opportunity! Will you study in German (Goethe) or English medium (IELTS)?',
            actionChips: isBn
                ? [
                    'জার্মান ভাষা (Goethe) 🇩🇪',
                    'IELTS / ইংরেজি মাধ্যম ✈️',
                    'টিউশন ফ্রি স্কলারশিপ 🎓',
                  ]
                : [
                    'German Language (Goethe) 🇩🇪',
                    'IELTS / English Medium ✈️',
                    'Tuition-Free Study 🎓',
                  ],
          ),
        );
      });
      return;
    }

    // 5. STUDY ABROAD: JAPAN
    final isJapanMention = lower.contains('japan') ||
        lower.contains('জাপান') ||
        lower.contains('jlpt') ||
        lower.contains('nat');

    if (isJapanMention) {
      if (lower.contains('jlpt') || lower.contains('language') || lower.contains('ভাষা')) {
        final cat = StandardCategories.findById('Japanese-JLPT');
        _proposeCategoryWithChips(cat, isBn ? 'জাপানি ভাষা ও JLPT পরীক্ষায় সেরা প্রস্তুতির জন্য আপনাকে "${cat.name}" কমিউনিটিতে যুক্ত করতে চাই। আপনি কি যুক্ত হতে চান?' : 'For Japanese JLPT mastery, would you like to join "${cat.name}"?');
        return;
      }
      if (lower.contains('ielts') || lower.contains('english')) {
        final cat = StandardCategories.findById('IELTS-Prep');
        _proposeCategoryWithChips(cat, isBn ? 'জাপানে ইংরেজি মাধ্যমে পড়াশোনার জন্য আপনাকে "${cat.name}" কমিউনিটিতে যুক্ত করতে চাই। যুক্ত হতে চান?' : 'For English-taught programs in Japan, join "${cat.name}"?');
        return;
      }
      setState(() {
        _messages.add(
          AiChatMessage(
            isUser: false,
            text: isBn
                ? 'জাপানে পড়াশোনা ও ক্যারিয়ারের সুযোগ অসাধারণ! আপনি কি সেখানে জাপানি ভাষায় (JLPT) পড়াশোনা করবেন, নাকি ইংরেজি মাধ্যমে যাওয়ার পরিকল্পনা করছেন?'
                : 'Studying and working in Japan is a great path! Will you be studying in Japanese (JLPT) or English medium?',
            actionChips: isBn
                ? [
                    'জাপানি ভাষা (JLPT) 🇯🇵',
                    'IELTS / ইংরেজি মাধ্যম ✈️',
                    'MEXT স্কলারশিপ 🎓',
                  ]
                : [
                    'Japanese Language (JLPT) 🇯🇵',
                    'IELTS / English ✈️',
                    'MEXT Scholarship 🎓',
                  ],
          ),
        );
      });
      return;
    }

    // 6. GENERAL STUDY ABROAD / HIGHER EDUCATION
    final isAbroadGeneral = lower.contains('higher education') ||
        lower.contains('higher study') ||
        lower.contains('abroad') ||
        lower.contains('bidesh') ||
        lower.contains('বিদেশে') ||
        lower.contains('উচ্চশিক্ষা') ||
        lower.contains('ielts') ||
        lower.contains('gre') ||
        lower.contains('toefl') ||
        lower.contains('sat');

    if (isAbroadGeneral) {
      if (lower.contains('ielts') || lower.contains('toefl') || lower.contains('gre')) {
        final cat = StandardCategories.findById('IELTS-Prep');
        _proposeCategoryWithChips(
          cat,
          isBn
              ? 'বিদেশে উচ্চশিক্ষা ও স্কলারশিপের আন্তর্জাতিক ভাষা দক্ষতার জন্য আপনাকে "${cat.name}" কমিউনিটিতে যুক্ত করতে চাই। আপনি কি এই কমিউনিটিতে যোগ দিতে চান?'
              : 'For international higher education and scholarship preparation, I would like to place you in "${cat.name}". Would you like to join?',
        );
        return;
      }
      setState(() {
        _messages.add(
          AiChatMessage(
            isUser: false,
            text: isBn
                ? 'বিদেশে উচ্চশিক্ষার লক্ষ্যটি অত্যন্ত প্রশংসনীয়! আপনি মূলত কোন ডিগ্রির জন্য যেতে চান এবং কোন পরীক্ষাটির প্রস্তুতি নিচ্ছেন? (যেমন: IELTS, GRE, SAT, নাকি নির্দিষ্ট দেশের ভাষা)?'
                : 'Higher studies abroad is a wonderful goal! Which degree are you targeting, and which exam are you preparing for? (e.g. IELTS, GRE, SAT, or language test)?',
            actionChips: isBn
                ? [
                    'IELTS প্রস্তুতি ✈️',
                    'GRE / মাস্টার্স 📚',
                    'SAT / ব্যাচেলরস 🎓',
                    'চীন / জার্মানি / জাপান 🌐',
                  ]
                : [
                    'IELTS Prep ✈️',
                    'GRE / Masters 📚',
                    'SAT / Bachelors 🎓',
                    'China / Germany / Japan 🌐',
                  ],
          ),
        );
      });
      return;
    }

    // 7. HSC COMPLETED / INTER SHESH (e.g. "2024 sale hsc shes korechi", "hsc pass", "hsc shesh", "inter shesh", "এইচএসসি শেষ", "এইচএসসি সম্পন্ন")
    final isHscPassed = lower.contains('shes') ||
        lower.contains('shesh') ||
        lower.contains('pass') ||
        lower.contains('passed') ||
        lower.contains('complete') ||
        lower.contains('completed') ||
        lower.contains('শেষ') ||
        lower.contains('সম্পন্ন') ||
        lower.contains('পাস');

    if ((lower.contains('hsc') || lower.contains('inter') || lower.contains('এইচএসসি') || lower.contains('ইন্টার')) && isHscPassed) {
      setState(() {
        _messages.add(
          AiChatMessage(
            isUser: false,
            text: isBn
                ? 'দারুণ! এইচএসসি সম্পন্ন করার পর এখন আপনার মূল লক্ষ্য কী? আপনি কি দেশীয় কোনো ভর্তি পরীক্ষা (মেডিকেল, বুয়েট, ভার্সিটি) দিচ্ছেন, নাকি বিদেশে উচ্চশিক্ষা বা অন্য কোনো ক্যারিয়ারের প্রস্তুতি নিচ্ছেন?'
                : 'Great! Having completed HSC, what is your primary focus now? Domestic admission (Medical, BUET, Varsity), studying abroad, or another career?',
            actionChips: isBn
                ? [
                    'মেডিকেল ভর্তি প্রস্তুতি 🩺',
                    'ইঞ্জিনিয়ারিং (BUET) 🏗️',
                    'ভার্সিটি সাধারণ ভর্তি 🏛️',
                    'বিদেশে উচ্চশিক্ষা ✈️',
                    'বিসিএস / চাকরি প্রস্তুতি 💼',
                    'প্রোগ্রামিং / টেক 💻',
                  ]
                : [
                    'Medical Admission 🩺',
                    'Engineering (BUET) 🏗️',
                    'Varsity Admission 🏛️',
                    'Higher Study Abroad ✈️',
                    'BCS / Career Prep 💼',
                    'Programming / Tech 💻',
                  ],
          ),
        );
      });
      return;
    }

    // 8. ADMISSION: MEDICAL
    if (lower.contains('medical') || lower.contains('মেডিকেল') || lower.contains('mat') || lower.contains('mbbs') || lower.contains('ডাক্তার')) {
      final cat = StandardCategories.findById('Medical-Admission');
      _proposeCategoryWithChips(
        cat,
        isBn
            ? 'মেডিকেল ভর্তি পরীক্ষার স্বপ্নপূরণে আপনাকে "${cat.name}" কমিউনিটিতে যুক্ত করতে চাই। আপনি কি এই কমিউনিটিতে যুক্ত হতে চান?'
            : 'To support your dream of medical admission, I would like to place you in "${cat.name}". Would you like to join?',
      );
      return;
    }

    // 9. ADMISSION: ENGINEERING / BUET
    if (lower.contains('buet') || lower.contains('বুয়েট') || lower.contains('engineering') || lower.contains('ইঞ্জিনিয়ারিং') || lower.contains('ckruet')) {
      final cat = StandardCategories.findById('Engineering-Admission');
      _proposeCategoryWithChips(
        cat,
        isBn
            ? 'বুয়েট ও ইঞ্জিনিয়ারিং ভর্তি প্রস্তুতির জন্য আপনাকে "${cat.name}" কমিউনিটিতে যুক্ত করতে চাই। আপনি কি এই কমিউনিটিতে যোগ দিতে প্রস্তুত?'
            : 'For BUET and engineering admission prep, I would like to place you in "${cat.name}". Would you like to join?',
      );
      return;
    }

    // 10. ADMISSION: GENERAL VARSITY (Strict word boundary matching - NO substring false positives like education!)
    final isVarsityAdmission = lower.contains('varsity admission') ||
        lower.contains('ভার্সিটি ভর্তি') ||
        lower.contains('ভার্সিটি') ||
        lower.contains('বিশ্ববিদ্যালয় ভর্তি') ||
        RegExp(r'\b(du|dhaka\s*university|ঢাবি|গুচ্ছ|gst|ru|cu|ju)\b').hasMatch(lower);

    if (isVarsityAdmission && !lower.contains('bidesh') && !lower.contains('china') && !lower.contains('germany')) {
      final cat = StandardCategories.findById('Varsity-General');
      _proposeCategoryWithChips(
        cat,
        isBn
            ? 'বিশ্ববিদ্যালয় সাধারণ ভর্তি প্রস্তুতির জন্য আপনাকে "${cat.name}" কমিউনিটিতে যুক্ত করতে চাই। আপনি কি এই কমিউনিটিতে যুক্ত হতে চান?'
            : 'For university general admission prep, I would like to place you in "${cat.name}". Would you like to join?',
      );
      return;
    }

    // 11. BCS & CIVIL SERVICE
    if (lower.contains('bcs') || lower.contains('বিসিএস') || lower.contains('cadre') || lower.contains('ক্যাডার') || lower.contains('sorkari chakri')) {
      final cat = StandardCategories.findById('BCS-Preli');
      _proposeCategoryWithChips(
        cat,
        isBn
            ? 'বিসিএস ক্যাডার হওয়ার স্বপ্ন পূরণে আপনাকে "${cat.name}" কমিউনিটিতে যুক্ত করতে চাই। আপনি কি এই কমিউনিটিতে যুক্ত হতে চান?'
            : 'To achieve your goal in civil service, I would like to place you in "${cat.name}". Would you like to join?',
      );
      return;
    }

    // 12. PROGRAMMING / CSE / SOFTWARE
    if (lower.contains('code') || lower.contains('coding') || lower.contains('cse') || lower.contains('program') || lower.contains('প্রোগ্রামিং') || lower.contains('python') || lower.contains('developer') || lower.contains('সফটওয়্যার')) {
      final cat = StandardCategories.findById('CSE-Programming');
      _proposeCategoryWithChips(
        cat,
        isBn
            ? 'প্রোগ্রামিং ও সফটওয়্যার ইঞ্জিনিয়ারিংয়ের জন্য আপনাকে "${cat.name}" কমিউনিটিতে যুক্ত করতে চাই। আপনি কি যুক্ত হতে চান?'
            : 'For software engineering and programming, I would like to place you in "${cat.name}". Would you like to join?',
      );
      return;
    }

    // 13. UNIVERSITY / HONOURS / GRADUATE
    final isUniversity = lower.contains('varsity') ||
        lower.contains('university') ||
        lower.contains('honours') ||
        lower.contains('অনার্স') ||
        lower.contains('bsc') ||
        lower.contains('masters') ||
        lower.contains('মাস্টার্স') ||
        lower.contains('গ্র্যাজুয়েট');

    if (isUniversity) {
      setState(() {
        _messages.add(
          AiChatMessage(
            isUser: false,
            text: isBn
                ? 'দারুণ! বিশ্ববিদ্যালয় পর্যায়ে আপনার বর্তমান মূল লক্ষ্য কী? (বিসিএস/সরকারি চাকরি, বিদেশে উচ্চশিক্ষা/IELTS, নাকি প্রোগ্রামিং/সফটওয়্যার ক্যারিয়ার)?'
                : 'Awesome! At university level, what is your primary focus? (BCS/Govt jobs, IELTS for abroad, or Tech/Coding)?',
            actionChips: isBn
                ? [
                    'বিসিএস / চাকরি প্রস্তুতি 💼',
                    'বিদেশে উচ্চশিক্ষা (IELTS) ✈️',
                    'প্রোগ্রামিং / টেক 💻',
                    'সেলফ ডিসিপ্লিন ও সিজিপিএ 🧘',
                  ]
                : [
                    'BCS / Career Prep 💼',
                    'Higher Study (IELTS) ✈️',
                    'Programming / Tech 💻',
                    'Self Discipline 🧘',
                  ],
          ),
        );
      });
      return;
    }

    // 14. JOB SEEKER / CAREER
    final isJob = lower.contains('job') ||
        lower.contains('chakri') ||
        lower.contains('চাকরি') ||
        lower.contains('চাকরিপ্রার্থী') ||
        lower.contains('বেকার');

    if (isJob) {
      setState(() {
        _messages.add(
          AiChatMessage(
            isUser: false,
            text: isBn
                ? 'চমৎকার! আপনি মূলত কোন ক্যারিয়ার বা পরীক্ষার প্রস্তুতি নিচ্ছেন? (যেমন: বিসিএস/সরকারি চাকরি, ব্যাংক জব, নাকি সফটওয়্যার/আইটি)?'
                : 'Great! Which career or exam are you preparing for? (e.g. BCS/Govt jobs, Bank exams, or Software/IT)?',
            actionChips: isBn
                ? [
                    'বিসিএস / সরকারি চাকরি 💼',
                    'ব্যাংক জব প্রস্তুতি 🏦',
                    'সফটওয়্যার / আইটি জব 💻',
                    'বিদেশে ক্যারিয়ার / IELTS ✈️',
                  ]
                : [
                    'BCS / Govt Job 💼',
                    'Bank Job Prep 🏦',
                    'Software / IT Job 💻',
                    'Skills Abroad 🌐',
                  ],
          ),
        );
      });
      return;
    }

    // 15. SPECIFIC HSC & SSC BATCHES
    final hscMatch = RegExp(r'hsc\s*(\d{2,4})', caseSensitive: false).firstMatch(lower);
    final sscMatch = RegExp(r'ssc\s*(\d{2,4})', caseSensitive: false).firstMatch(lower);
    if (hscMatch != null) {
      final y = hscMatch.group(1)!;
      final year = y.length == 4 ? y.substring(2) : y;
      final cat = StandardCategories.findById('HSC-$year');
      _proposeCategoryWithChips(cat, isBn ? 'এইচএসসি ২০$year ব্যাচের সেরা প্রস্তুতিতে আপনাকে "${cat.name}" কমিউনিটিতে যুক্ত করতে চাই। আপনি কি যুক্ত হতে চান?' : 'For HSC 20$year batch, I would like to place you in "${cat.name}". Would you like to join?');
      return;
    }
    if (sscMatch != null) {
      final y = sscMatch.group(1)!;
      final year = y.length == 4 ? y.substring(2) : y;
      final cat = StandardCategories.findById('SSC-$year');
      _proposeCategoryWithChips(cat, isBn ? 'এসএসসি ২০$year ব্যাচের জন্য আপনাকে "${cat.name}" কমিউনিটিতে যুক্ত করতে চাই। আপনি কি যুক্ত হতে চান?' : 'For SSC 20$year batch, I would like to place you in "${cat.name}". Would you like to join?');
      return;
    }
    if (lower.contains('30')) {
      final cat = StandardCategories.findById('HSC-30');
      _proposeCategoryWithChips(cat, isBn ? 'এইচএসসি ২০৩০ ব্যাচের জন্য আপনাকে "${cat.name}" কমিউনিটিতে যুক্ত করতে চাই। আপনি কি যুক্ত হতে চান?' : 'For HSC 2030, would you like to join "${cat.name}"?');
      return;
    }
    if (lower.contains('29')) {
      final cat = StandardCategories.findById('HSC-29');
      _proposeCategoryWithChips(cat, isBn ? 'এইচএসসি ২০২৯ ব্যাচের জন্য আপনাকে "${cat.name}" কমিউনিটিতে যুক্ত করতে চাই। আপনি কি যুক্ত হতে চান?' : 'For HSC 2029, would you like to join "${cat.name}"?');
      return;
    }
    if (lower.contains('28') || lower.contains('inter 1') || lower.contains('একাদশ') || lower.contains('1st year')) {
      final cat = StandardCategories.findById('HSC-28');
      _proposeCategoryWithChips(cat, isBn ? 'এইচএসসি ২০২৮ (১ম বর্ষ) ব্যাচের জন্য আপনাকে "${cat.name}" কমিউনিটিতে যুক্ত করতে চাই। আপনি কি যুক্ত হতে চান?' : 'For HSC 2028 (1st Year), would you like to join "${cat.name}"?');
      return;
    }
    if (lower.contains('27') || lower.contains('inter 2') || lower.contains('দ্বাদশ') || lower.contains('2nd year')) {
      final cat = StandardCategories.findById('HSC-27');
      _proposeCategoryWithChips(cat, isBn ? 'এইচএসসি ২০২৭ (২য় বর্ষ) ব্যাচের জন্য আপনাকে "${cat.name}" কমিউনিটিতে যুক্ত করতে চাই। আপনি কি যুক্ত হতে চান?' : 'For HSC 2027 (2nd Year), would you like to join "${cat.name}"?');
      return;
    }
    if (lower.contains('26')) {
      final cat = StandardCategories.findById('HSC-26');
      _proposeCategoryWithChips(cat, isBn ? 'এইচএসসি ২০২৬ ব্যাচের জন্য আপনাকে "${cat.name}" কমিউনিটিতে যুক্ত করতে চাই। আপনি কি যুক্ত হতে চান?' : 'For HSC 2026, would you like to join "${cat.name}"?');
      return;
    }

    // 16. GENERAL STUDENT
    final isStudent = lower.contains('student') ||
        lower.contains('শিক্ষার্থী') ||
        lower.contains('ছাত্র') ||
        lower.contains('porashona') ||
        lower.contains('পড়াশোনা') ||
        lower.contains('কলেজ');
    if (isStudent) {
      setState(() {
        _messages.add(
          AiChatMessage(
            isUser: false,
            text: isBn
                ? 'খুব সুন্দর! আপনি বর্তমানে কোন ক্লাস বা সেশনে পড়াশোনা করছেন?'
                : 'Great! Which class or academic stage are you currently studying in?',
            actionChips: isBn
                ? [
                    'এসএসসি (দশম শ্রেণি) 🎒',
                    'এইচএসসি ১ম বর্ষ (HSC 28) 📘',
                    'এইচএসসি ২য় বর্ষ (HSC 27) 📗',
                    'এইচএসসি সম্পন্ন (HSC Passed) 🎯',
                    'বিশ্ববিদ্যালয় / অনার্স 🎓',
                  ]
                : [
                    'SSC (Class 10) 🎒',
                    'HSC 1st Year (HSC 28) 📘',
                    'HSC 2nd Year (HSC 27) 📗',
                    'HSC Completed 🎯',
                    'University / Honours 🎓',
                  ],
          ),
        );
      });
      return;
    }

    // 17. AMBIGUOUS / UNCLEAR STATEMENT -> ASK HELPFUL CLARIFYING QUESTION (DO NOT RANDOMLY ASSIGN SELF-DISCIPLINE!)
    setState(() {
      _messages.add(
        AiChatMessage(
          isUser: false,
          text: isBn
              ? 'আপনার পড়াশোনা ও লক্ষ্য সম্পর্কে আরও স্পষ্টভাবে জানতে চাই। আপনি মূলত কোন দিকে এগিয়ে যেতে চান—নিচের কোন অপশনটি আপনার সাথে সবচেয়ে বেশি মিলে?'
              : 'I would love to understand your goal more clearly. Which of the following best matches what you want to achieve?',
          actionChips: isBn
              ? [
                  'বিদেশে উচ্চশিক্ষা (China/Abroad) ✈️',
                  'বিশ্ববিদ্যালয় ভর্তি প্রস্তুতি 🏛️',
                  'এইচএসসি / কলেজ পড়াশোনা 📘',
                  'বিসিএস / চাকরি প্রস্তুতি 💼',
                  'প্রোগ্রামিং ও স্কিলস 💻',
                  'অন্যান্য ক্যাটাগরি 📋',
                ]
              : [
                  'Higher Study Abroad ✈️',
                  'Varsity Admission Prep 🏛️',
                  'College / HSC Studies 📘',
                  'Job / BCS Prep 💼',
                  'Tech & Coding 💻',
                  'Other Categories 📋',
                ],
        ),
      );
    });
  }

  void _proposeCategoryWithChips(CommunityCategory cat, String promptText) {
    final isBn = _selectedLanguage == 'bn';
    setState(() {
      _proposedCategory = cat;
      _messages.add(
        AiChatMessage(
          isUser: false,
          text: promptText,
          proposedCategory: cat,
          actionChips: isBn
              ? ['হ্যাঁ, যুক্ত হবো ✅', 'অন্য ক্যাটাগরি বেছে নেব 📋']
              : ['Yes, Join Now ✅', 'Choose Another Category 📋'],
        ),
      );
    });
  }

  void _openManualCategoryPicker() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final grouped = StandardCategories.groupedCategories();
        final isBn = _selectedLanguage == 'bn';
        return Container(
          height: MediaQuery.of(context).size.height * 0.78,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    isBn ? 'কমিউনিটি ক্যাটাগরি বেছে নিন' : 'Select Community Category',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const Divider(),
              Expanded(
                child: ListView(
                  children: grouped.entries.map((entry) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                            entry.key.toUpperCase(),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: ArenaColors.of(ctx).green,
                              letterSpacing: 1.1,
                            ),
                          ),
                        ),
                        ...entry.value.map((cat) {
                          return ListTile(
                            leading: Text(cat.icon, style: const TextStyle(fontSize: 22)),
                            title: Text(cat.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                            subtitle: Text(cat.description, style: const TextStyle(fontSize: 12)),
                            onTap: () {
                              Navigator.pop(ctx);
                              _confirmCategory(cat);
                              _scrollToBottom();
                            },
                          );
                        }),
                      ],
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _enterCommunity({bool skipProfileStep = false}) async {
    final cat = _confirmedCategory ?? _proposedCategory ?? StandardCategories.findById('HSC-27');
    StandardCategories.registerCustomCategory(cat);

    final shouldSkipProfileSetup = skipProfileStep || _alreadyOnboarded;
    if (!shouldSkipProfileSetup && !_showProfileSetupStep) {
      setState(() {
        _showProfileSetupStep = true;
        _nicknameError = null;
      });
      return;
    }

    final existing = await CommunityProfileService.instance.loadProfile();
    if (!_alreadyOnboarded) {
      final typedNick = _nicknameCtrl.text.trim();
      if (!skipProfileStep && typedNick.isNotEmpty) {
        if (ArenaOwnerConfig.isNameBlockedForUser(typedNick, existing.peerId)) {
          setState(() {
            _nicknameError = _selectedLanguage == 'bn'
                ? '"Arolas Misham" নামটি শুধুমাত্র DayAura Owner-এর জন্য সংরক্ষিত।'
                : '"Arolas Misham" is reserved exclusively for the DayAura owner.';
          });
          return;
        }
      }

      final finalNick = (!skipProfileStep && typedNick.isNotEmpty)
          ? typedNick
          : existing.nickname;
      final finalAvatar = !skipProfileStep ? _selectedEmoji : existing.avatar;

      await CommunityProfileService.instance.updateNicknameAndAvatar(
        finalNick,
        finalAvatar,
      );
    }
    await CommunityProfileService.instance.completeOnboarding(cat.id);
    if (!mounted) return;
    Navigator.of(context).pop();
    widget.onCompleted();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final ac = ArenaColors.of(context);
    final isBn = _selectedLanguage == 'bn';

    return Container(
      height: MediaQuery.of(context).size.height * 0.90,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF101413) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border.all(
          color: ac.green.withValues(alpha: 0.3),
          width: 1.5,
        ),
      ),
      child: Column(
        children: [
          // Drag handle & Header
          Container(
            margin: const EdgeInsets.only(top: 10, bottom: 6),
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.grey.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: ac.green.withValues(alpha: 0.2),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.psychology_rounded, color: ac.green, size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _isLanguageSelected && isBn ? 'ডেঅরা এআই কাউন্সেলর' : 'DayAura AI Counselor',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      Text(
                        _isLanguageSelected && isBn ? 'স্মার্ট কমিউনিটি ক্লাসিফায়ার' : 'Smart Community Classifier',
                        style: TextStyle(
                          fontSize: 11,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!_showProfileSetupStep)
                  TextButton.icon(
                    onPressed: _openManualCategoryPicker,
                    icon: const Icon(Icons.list_alt_rounded, size: 16),
                    label: Text(_isLanguageSelected && isBn ? 'সব ক্যাটাগরি' : 'All Categories', style: const TextStyle(fontSize: 12)),
                  ),
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  tooltip: 'Close / Skip',
                  onPressed: () => _enterCommunity(skipProfileStep: true),
                ),
              ],
            ),
          ),
          const Divider(height: 1),

          // Body: Language selector -> AI Chat -> Nickname & Emoji Profile Setup
          Expanded(
            child: !_isLanguageSelected
                ? _buildLanguageSelectionStep(theme)
                : (_showProfileSetupStep
                    ? _buildProfileSetupStep(theme)
                    : _buildChatView(theme)),
          ),

          // Bottom Bar: Confirmation or Chat Input (hidden during Profile Setup step)
          if (_isLanguageSelected && !_showProfileSetupStep) ...[
            if (_confirmedCategory != null)
              _buildFinalConfirmationCard(theme)
            else
              _buildMessageInputField(theme),
          ],
        ],
      ),
    );
  }

  Widget _buildProfileSetupStep(ThemeData theme) {
    final ac = ArenaColors.of(context);
    final isBn = _selectedLanguage == 'bn';
    final cat = _confirmedCategory ?? _proposedCategory ?? StandardCategories.findById('HSC-27');
    final isOwner = ArenaOwnerConfig.isOwnerPeer(_myPeerId);

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 16, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: ArenaAvatar(
              peerId: _myPeerId,
              emoji: _selectedEmoji,
              radius: 38,
              backgroundColor: ac.green.withValues(alpha: 0.16),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            isBn ? 'আপনার নাম ও অ্যাভাটার ইমোজি সেট করুন' : 'Set Your Nickname & Avatar Emoji',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            isBn
                ? 'ক্যাটাগরি: ${cat.name} • চাইলে স্কিপ করে পরে Profile থেকেও এডিট করতে পারবেন'
                : 'Category: ${cat.name} • Optional: you can skip or edit later in Profile',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 18),
          TextField(
            controller: _nicknameCtrl,
            maxLength: 28,
            onChanged: (_) {
              if (_nicknameError != null) setState(() => _nicknameError = null);
            },
            decoration: InputDecoration(
              labelText: isBn ? 'আপনার নিকনেম (Nickname)' : 'Your Nickname',
              hintText: isBn ? 'যেমন: StudyKnight_27 (খালি রাখলে ডিফল্ট)' : 'e.g. StudyKnight_27 (optional)',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
              prefixIcon: const Icon(Icons.badge_outlined),
              errorText: _nicknameError,
            ),
          ),
          const SizedBox(height: 12),
          if (isOwner)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: ac.bannerSurface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: ac.green.withValues(alpha: 0.35)),
              ),
              child: Text(
                '👑 Owner Account Verified — Exclusive portrait avatar is active for your account.',
                style: TextStyle(fontSize: 12, color: ac.green, fontWeight: FontWeight.w600),
                textAlign: TextAlign.center,
              ),
            )
          else ...[
            Text(
              isBn ? 'পছন্দের ইমোজি বেছে নিন:' : 'Choose Avatar Emoji:',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: ac.green),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: ArenaOwnerConfig.presetEmojis.map((em) {
                final selected = _selectedEmoji == em;
                return InkWell(
                  onTap: () => setState(() {
                    _selectedEmoji = em;
                    _customEmojiCtrl.clear();
                  }),
                  borderRadius: BorderRadius.circular(24),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: selected
                          ? ac.green.withValues(alpha: 0.2)
                          : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: selected ? ac.green : Colors.transparent,
                        width: 2,
                      ),
                    ),
                    child: Text(em, style: const TextStyle(fontSize: 22)),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _customEmojiCtrl,
              onChanged: (val) {
                final trimmed = val.trim();
                if (trimmed.isNotEmpty) {
                  setState(() => _selectedEmoji = trimmed.characters.last);
                }
              },
              decoration: InputDecoration(
                labelText: isBn ? 'অথবা কিবোর্ড থেকে যেকোনো ইমোজি দিন' : 'Or type any emoji from keyboard',
                hintText: isBn ? 'এখানে ট্যাপ করে কিবোর্ডের ইমোজি দিন 😊🚀📚' : 'Tap to pick any emoji 😊🚀📚',
                prefixIcon: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Text(_selectedEmoji, style: const TextStyle(fontSize: 20)),
                ),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                isDense: true,
              ),
            ),
          ],
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
                  onPressed: () => _enterCommunity(skipProfileStep: true),
                  child: Text(isBn ? 'এড়িয়ে যান (Skip)' : 'Skip for now'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.greenAccent.shade700,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: () => _enterCommunity(skipProfileStep: false),
                  icon: const Icon(Icons.rocket_launch_rounded, size: 18),
                  label: Text(
                    isBn ? 'প্রবেশ করুন' : 'Save & Enter Arena',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLanguageSelectionStep(ThemeData theme) {
    final ac = ArenaColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Column(
        children: [
          const SizedBox(height: 8),
          Icon(Icons.language_rounded, size: 40, color: ac.green),
          const SizedBox(height: 8),
          const Text(
            'Select Language',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          Text(
            'Choose your preferred language for the AI Counselor:',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: GridView.builder(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
                childAspectRatio: 2.5,
              ),
              itemCount: supportedLanguages.length,
              itemBuilder: (ctx, idx) {
                final lang = supportedLanguages[idx];
                final isSelected = _selectedLanguage == lang['code'];
                return InkWell(
                  onTap: () => _chooseLanguage(lang['code']!),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? ac.green.withValues(alpha: 0.15)
                          : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isSelected ? ac.green : Colors.grey.withValues(alpha: 0.25),
                        width: isSelected ? 1.5 : 1.0,
                      ),
                    ),
                    child: Row(
                      children: [
                        Text(lang['flag']!, style: const TextStyle(fontSize: 22)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                lang['native']!,
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                lang['name']!,
                                style: TextStyle(
                                  fontSize: 10,
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChatView(ThemeData theme) {
    final isBn = _selectedLanguage == 'bn';

    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      itemCount: _messages.length + (_isLoading ? 1 : 0),
      itemBuilder: (ctx, index) {
        if (index == _messages.length) {
          return Row(
            children: [
              Container(
                margin: const EdgeInsets.symmetric(vertical: 8),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.greenAccent),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      isBn ? 'এআই চিন্তা করছে...' : 'AI is thinking...',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ],
                ),
              ),
            ],
          );
        }

        final msg = _messages[index];
        final isUser = msg.isUser;

        return Column(
          crossAxisAlignment: isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            Align(
              alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                margin: const EdgeInsets.symmetric(vertical: 6),
                constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.85),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                decoration: BoxDecoration(
                  color: isUser
                      ? Colors.greenAccent.shade700
                      : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(16).copyWith(
                    bottomRight: isUser ? const Radius.circular(2) : const Radius.circular(16),
                    bottomLeft: !isUser ? const Radius.circular(2) : const Radius.circular(16),
                  ),
                ),
                child: Text(
                  msg.text,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.4,
                    color: isUser ? Colors.black : theme.colorScheme.onSurface,
                    fontWeight: isUser ? FontWeight.w600 : FontWeight.normal,
                  ),
                ),
              ),
            ),

            // Action Chips attached to AI message
            if (!isUser && msg.actionChips != null && msg.actionChips!.isNotEmpty && _confirmedCategory == null) ...[
              Container(
                margin: const EdgeInsets.only(left: 4, bottom: 8, top: 4),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: msg.actionChips!.map((chipText) {
                    final ac = ArenaColors.of(context);
                    final isConfirm = chipText.contains('হ্যাঁ') || chipText.contains('Yes') || chipText.contains('হবো');
                    return ActionChip(
                      avatar: isConfirm
                          ? Icon(Icons.check_circle_rounded, color: ac.green, size: 16)
                          : null,
                      backgroundColor: isConfirm
                          ? ac.aiConfirmChipBg
                          : theme.colorScheme.surfaceContainerHighest,
                      label: Text(
                        chipText,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: isConfirm ? FontWeight.bold : FontWeight.normal,
                          color: isConfirm ? ac.green : null,
                        ),
                      ),
                      onPressed: () => _handleChipSelected(chipText),
                    );
                  }).toList(),
                ),
              ),
            ] else if (!isUser && msg.proposedCategory != null && _confirmedCategory == null) ...[
              Builder(builder: (context) {
                final ac = ArenaColors.of(context);
                return Container(
                  margin: const EdgeInsets.only(left: 4, bottom: 8, top: 2),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      ActionChip(
                        avatar: Icon(Icons.check_circle_rounded, color: ac.green, size: 18),
                        backgroundColor: ac.aiConfirmChipBg,
                        label: Text(
                          isBn
                              ? '✅ হ্যাঁ, ${msg.proposedCategory!.name}-এ যোগ দিন'
                              : '✅ Yes, Join ${msg.proposedCategory!.name}',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: ac.green),
                        ),
                        onPressed: () => _confirmCategory(msg.proposedCategory!),
                      ),
                      ActionChip(
                        avatar: const Icon(Icons.list_alt_rounded, size: 16),
                        label: Text(
                          isBn ? 'অন্য ক্যাটাগরি' : 'Choose Other',
                          style: const TextStyle(fontSize: 12),
                        ),
                        onPressed: _openManualCategoryPicker,
                      ),
                    ],
                  ),
                );
              }),
            ],
          ],
        );
      },
    );
  }

  Widget _buildFinalConfirmationCard(ThemeData theme) {
    final ac = ArenaColors.of(context);
    final cat = _confirmedCategory!;
    final isBn = _selectedLanguage == 'bn';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: ac.aiConfirmBannerBg,
        border: Border(top: BorderSide(color: ac.green.withValues(alpha: 0.5), width: 1.5)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Text(cat.icon, style: const TextStyle(fontSize: 28)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isBn ? 'নিশ্চিত ক্যাটাগরি: ${cat.name}' : 'Assigned: ${cat.name}',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: ac.green,
                        ),
                      ),
                      Text(
                        cat.description,
                        style: TextStyle(fontSize: 11, color: ac.bodySubtle),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: _openManualCategoryPicker,
                  child: Text(isBn ? 'পরিবর্তন' : 'Change', style: TextStyle(color: ac.bodySubtle)),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.greenAccent.shade700,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: () => _enterCommunity(skipProfileStep: _alreadyOnboarded),
                icon: Icon(_alreadyOnboarded ? Icons.check_circle_rounded : Icons.rocket_launch_rounded),
                label: Text(
                  _alreadyOnboarded
                      ? (isBn ? 'ক্যাটাগরি সেভ করুন' : 'Save Category & Return')
                      : (isBn ? 'পরবর্তী: নাম ও ইমোজি' : 'Next: Nickname & Emoji'),
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMessageInputField(ThemeData theme) {
    final isBn = _selectedLanguage == 'bn';

    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(top: BorderSide(color: theme.dividerColor)),
      ),
      padding: EdgeInsets.fromLTRB(12, 8, 12, MediaQuery.of(context).viewInsets.bottom + 12),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _textController,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _sendMessage(),
              decoration: InputDecoration(
                hintText: isBn
                    ? 'যেমন: চীনে উচ্চশিক্ষা, IELTS, BCS, বুয়েট...'
                    : 'E.g. Study in China, IELTS, BCS, Coding...',
                hintStyle: const TextStyle(fontSize: 13),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                filled: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(24),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filled(
            style: IconButton.styleFrom(
              backgroundColor: Colors.greenAccent.shade700,
              foregroundColor: Colors.black,
            ),
            onPressed: _isLoading ? null : _sendMessage,
            icon: const Icon(Icons.send_rounded, size: 20),
          ),
        ],
      ),
    );
  }
}
