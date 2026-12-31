import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

class CommunityCategory {
  final String id;
  final String name;
  final String group;
  final String icon;
  final String description;

  const CommunityCategory({
    required this.id,
    required this.name,
    required this.group,
    required this.icon,
    required this.description,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'group': group,
        'icon': icon,
        'description': description,
      };

  factory CommunityCategory.fromJson(Map<String, dynamic> json) =>
      CommunityCategory(
        id: json['id'] as String? ?? 'Universal',
        name: json['name'] as String? ?? 'Universal',
        group: json['group'] as String? ?? 'General',
        icon: json['icon'] as String? ?? '🌍',
        description: json['description'] as String? ?? '',
      );
}

class StandardCategories {
  static const CommunityCategory universal = CommunityCategory(
    id: 'Universal',
    name: 'Universal',
    group: 'Global',
    icon: '🌍',
    description: 'Global leaderboard across all categories and learners.',
  );

  static final List<CommunityCategory> _customCategories = [];

  static List<CommunityCategory> get all => [..._builtIn, ..._customCategories];

  static Future<File> _getCustomCategoriesFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/custom_categories.json');
  }

  static Future<void> loadCustomCategories() async {
    try {
      final file = await _getCustomCategoriesFile();
      if (await file.exists()) {
        final content = await file.readAsString();
        final list = jsonDecode(content) as List<dynamic>;
        for (final item in list) {
          final cat = CommunityCategory.fromJson(Map<String, dynamic>.from(item as Map));
          if (!_customCategories.any((c) => c.id.toLowerCase() == cat.id.toLowerCase())) {
            _customCategories.add(cat);
          }
        }
      }
    } catch (e) {
      debugPrint('Error loading custom categories: $e');
    }
  }

  static Future<void> saveCustomCategories() async {
    try {
      final file = await _getCustomCategoriesFile();
      final list = _customCategories.map((c) => c.toJson()).toList();
      await file.writeAsString(jsonEncode(list), flush: true);
    } catch (e) {
      debugPrint('Error saving custom categories: $e');
    }
  }

  static void registerCustomCategory(CommunityCategory cat) {
    if (!all.any((c) => c.id.toLowerCase() == cat.id.toLowerCase())) {
      _customCategories.add(cat);
      saveCustomCategories();
    }
  }

  static const List<CommunityCategory> _builtIn = [
    // Academic (Schools & Colleges)
    CommunityCategory(
      id: 'HSC-27',
      name: 'HSC-27',
      group: 'Academic',
      icon: '🎓',
      description: 'HSC 2027 batch students focus and consistency group.',
    ),
    CommunityCategory(
      id: 'HSC-28',
      name: 'HSC-28',
      group: 'Academic',
      icon: '🎯',
      description: 'HSC 2028 batch students focus and consistency group.',
    ),
    CommunityCategory(
      id: 'HSC-26',
      name: 'HSC-26',
      group: 'Academic',
      icon: '📖',
      description: 'HSC 2026 batch candidates study group.',
    ),
    CommunityCategory(
      id: 'SSC-26',
      name: 'SSC-26',
      group: 'Academic',
      icon: '🎒',
      description: 'SSC 2026 examination candidates group.',
    ),
    CommunityCategory(
      id: 'SSC-27',
      name: 'SSC-27',
      group: 'Academic',
      icon: '📝',
      description: 'SSC 2027 examination candidates group.',
    ),

    // Admissions
    CommunityCategory(
      id: 'Medical-Admission',
      name: 'Medical Admission',
      group: 'Admission',
      icon: '🏥',
      description: 'Medical college admission test aspirants.',
    ),
    CommunityCategory(
      id: 'Engineering-Admission',
      name: 'Engineering Admission',
      group: 'Admission',
      icon: '⚙️',
      description: 'BUET, CKET & engineering university admission test aspirants.',
    ),
    CommunityCategory(
      id: 'Varsity-General',
      name: 'Varsity Admission',
      group: 'Admission',
      icon: '🏛️',
      description: 'Public university general admission test aspirants.',
    ),

    // Career & Govt
    CommunityCategory(
      id: 'BCS-Preli',
      name: 'BCS Preli & Cadre',
      group: 'Career & Govt',
      icon: '🇧🇩',
      description: 'Bangladesh Civil Service (BCS) aspirants study group.',
    ),
    CommunityCategory(
      id: 'Bank-Job-Prep',
      name: 'Bank Job Prep',
      group: 'Career & Govt',
      icon: '💼',
      description: 'Government and private bank job preparation group.',
    ),
    CommunityCategory(
      id: 'Govt-Job-Prep',
      name: 'Govt Job Prep',
      group: 'Career & Govt',
      icon: '📋',
      description: 'Combined govt job preparation aspirants.',
    ),

    // Higher Studies & Languages
    CommunityCategory(
      id: 'IELTS-Prep',
      name: 'IELTS Prep',
      group: 'Higher Study & Language',
      icon: '✈️',
      description: 'IELTS preparation and abroad higher study aspirants.',
    ),
    CommunityCategory(
      id: 'GRE-TOEFL',
      name: 'GRE & TOEFL',
      group: 'Higher Study & Language',
      icon: '📚',
      description: 'GRE, GMAT and TOEFL aspirants.',
    ),
    CommunityCategory(
      id: 'Japanese-JLPT',
      name: 'Japanese (JLPT)',
      group: 'Higher Study & Language',
      icon: '🇯🇵',
      description: 'Japanese language study (N5 to N1) and Japan career group.',
    ),
    CommunityCategory(
      id: 'Chinese-HSK',
      name: 'Chinese (HSK)',
      group: 'Higher Study & Language',
      icon: '🇨🇳',
      description: 'Chinese language study (HSK 1-6) and China scholarship.',
    ),
    CommunityCategory(
      id: 'German-Goethe',
      name: 'German (A1-B2)',
      group: 'Higher Study & Language',
      icon: '🇩🇪',
      description: 'German language learning and Germany higher study.',
    ),

    // Tech & Skills
    CommunityCategory(
      id: 'CSE-Programming',
      name: 'CSE & Coding',
      group: 'Tech & Skills',
      icon: '💻',
      description: 'Computer Science, coding, algorithms & software development.',
    ),
    CommunityCategory(
      id: 'Design-Creative',
      name: 'Design & Creative',
      group: 'Tech & Skills',
      icon: '🎨',
      description: 'UI/UX design, graphics, video editing and creative skills.',
    ),
    CommunityCategory(
      id: 'Freelance-Skills',
      name: 'Freelancing',
      group: 'Tech & Skills',
      icon: '🌐',
      description: 'Freelancing, digital marketing and remote careers.',
    ),

    // General Discipline
    CommunityCategory(
      id: 'Self-Discipline',
      name: 'Self-Discipline & Focus',
      group: 'General',
      icon: '⚡',
      description: 'Personal habit building, deep work and daily focus discipline.',
    ),
  ];

  static CommunityCategory findById(String id) {
    if (id.toLowerCase() == 'universal') return universal;
    return all.firstWhere(
      (c) => c.id.toLowerCase() == id.toLowerCase(),
      orElse: () => all.firstWhere(
        (c) => c.name.toLowerCase() == id.toLowerCase(),
        orElse: () {
          final isHsc = id.toUpperCase().contains('HSC');
          final isSsc = id.toUpperCase().contains('SSC');
          final newCat = CommunityCategory(
            id: id,
            name: id,
            group: (isHsc || isSsc) ? 'Academic' : 'Custom Community',
            icon: isHsc ? '🎓' : (isSsc ? '🎒' : '🎯'),
            description: '$id community study & consistency group.',
          );
          registerCustomCategory(newCat);
          return newCat;
        },
      ),
    );
  }

  static Map<String, List<CommunityCategory>> groupedCategories() {
    final map = <String, List<CommunityCategory>>{};
    for (final cat in all) {
      map.putIfAbsent(cat.group, () => []).add(cat);
    }
    return map;
  }
}
