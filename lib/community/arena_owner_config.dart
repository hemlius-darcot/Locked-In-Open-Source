import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// Shared owner protection, avatar rendering, bounded cache, and Arena formatting.
class ArenaOwnerConfig {
  ArenaOwnerConfig._();

  static const String ownerPeerId = 'jdp2go3saqbp';
  static const String ownerDisplayId = 'DA-JDP2GO3SAQBP';
  static const String ownerReservedName = 'Arolas Misham';
  static const String ownerAssetPath = 'assets/avatar/owner_arolas.jpg';

  static bool isAvatarImageUrl(String? raw) {
    if (raw == null) return false;
    final t = raw.trim().toLowerCase();
    return t.startsWith('https://') || t.startsWith('http://');
  }

  static double avatarBaseCoverScale({
    required int imageWidth,
    required int imageHeight,
    required double cropBoxSize,
  }) {
    if (imageWidth <= 0 || imageHeight <= 0 || cropBoxSize <= 0) return 1.0;
    return math.max(cropBoxSize / imageWidth, cropBoxSize / imageHeight);
  }

  static Offset clampAvatarPanOffset({
    required int imageWidth,
    required int imageHeight,
    required double cropBoxSize,
    required double zoom,
    required Offset offset,
  }) {
    final safeZoom = zoom.clamp(1.0, 4.0);
    final baseScale = avatarBaseCoverScale(
      imageWidth: imageWidth,
      imageHeight: imageHeight,
      cropBoxSize: cropBoxSize,
    );
    final dispW = imageWidth * baseScale * safeZoom;
    final dispH = imageHeight * baseScale * safeZoom;
    final maxDx = math.max(0.0, (dispW - cropBoxSize) / 2.0);
    final maxDy = math.max(0.0, (dispH - cropBoxSize) / 2.0);
    return Offset(
      offset.dx.clamp(-maxDx, maxDx).toDouble(),
      offset.dy.clamp(-maxDy, maxDy).toDouble(),
    );
  }

  static ({double left, double top, double width, double height})
      computeNormalizedAvatarCropRect({
    required int imageWidth,
    required int imageHeight,
    required double cropBoxSize,
    required double zoom,
    required double offsetX,
    required double offsetY,
  }) {
    if (imageWidth <= 0 || imageHeight <= 0 || cropBoxSize <= 0) {
      return (left: 0.0, top: 0.0, width: 1.0, height: 1.0);
    }
    final safeZoom = zoom.clamp(1.0, 4.0);
    final baseScale = avatarBaseCoverScale(
      imageWidth: imageWidth,
      imageHeight: imageHeight,
      cropBoxSize: cropBoxSize,
    );
    final dispW = imageWidth * baseScale * safeZoom;
    final dispH = imageHeight * baseScale * safeZoom;
    final clamped = clampAvatarPanOffset(
      imageWidth: imageWidth,
      imageHeight: imageHeight,
      cropBoxSize: cropBoxSize,
      zoom: safeZoom,
      offset: Offset(offsetX, offsetY),
    );
    final visLeft = (dispW - cropBoxSize) / 2.0 - clamped.dx;
    final visTop = (dispH - cropBoxSize) / 2.0 - clamped.dy;
    final left = (visLeft / dispW).clamp(0.0, 1.0);
    final top = (visTop / dispH).clamp(0.0, 1.0);
    final width = (cropBoxSize / dispW).clamp(0.01, 1.0 - left);
    final height = (cropBoxSize / dispH).clamp(0.01, 1.0 - top);
    return (left: left, top: top, width: width, height: height);
  }

  static const List<String> presetEmojis = [
    '🎯', '🔥', '🦁', '🦉', '🚀', '⚡',
    '🎓', '💻', '🩺', '🏛️', '🌟', '💎',
    '👑', '📚', '🧠', '🦊', '🐼', '🦅',
  ];

  static bool isOwnerPeer(String? peerId) {
    if (peerId == null) return false;
    final norm = peerId.trim().toLowerCase().replaceAll('peer_', '').replaceAll('da-', '');
    return norm == ownerPeerId;
  }

  /// Returns true if [rawName] tries to impersonate "Arolas Misham" from a
  /// non-owner peerId. Other users are free to share any non-reserved name.
  static bool isNameBlockedForUser(String rawName, String? peerId) {
    if (isOwnerPeer(peerId)) return false;
    final compact = rawName
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]'), '');
    final reservedCompact = 'arolasmisham';
    return compact == reservedCompact || compact.contains(reservedCompact);
  }

  static String formatExactTimeWithSeconds(DateTime dt) {
    final local = dt.toLocal();
    final h12 = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final m = local.minute.toString().padLeft(2, '0');
    final s = local.second.toString().padLeft(2, '0');
    final ampm = local.hour >= 12 ? 'PM' : 'AM';
    return '$h12:$m:$s $ampm';
  }

  static String formatArenaLastActive(DateTime? dt) {
    if (dt == null) return 'Last active: Recently';
    final local = dt.toLocal();
    final now = DateTime.now();
    final timeStr = formatExactTimeWithSeconds(local);
    final isSameDay = local.year == now.year &&
        local.month == now.month &&
        local.day == now.day;
    if (isSameDay) {
      return 'Last active: $timeStr';
    }
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    final dayMonth = '${local.day} ${months[local.month - 1]}';
    return 'Last active: $dayMonth, $timeStr';
  }

  static String formatChatListTime(DateTime? dt) {
    if (dt == null) return '';
    final local = dt.toLocal();
    final now = DateTime.now();
    final isSameDay = local.year == now.year &&
        local.month == now.month &&
        local.day == now.day;
    if (isSameDay) {
      final h = local.hour % 12 == 0 ? 12 : local.hour % 12;
      final m = local.minute.toString().padLeft(2, '0');
      final ampm = local.hour >= 12 ? 'PM' : 'AM';
      return '$h:$m $ampm';
    }
    final yesterday = now.subtract(const Duration(days: 1));
    if (local.year == yesterday.year &&
        local.month == yesterday.month &&
        local.day == yesterday.day) {
      return 'Yesterday';
    }
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${local.day} ${months[local.month - 1]}';
  }
}

/// Bounded 5 MB LRU disk + memory cache so even 10,000+ Arena users never
/// consume excessive phone storage.
class ArenaAvatarCache {
  ArenaAvatarCache._();
  static final ArenaAvatarCache instance = ArenaAvatarCache._();

  static const int maxMemoryEntries = 120;
  static const int maxDiskBytes = 5 * 1024 * 1024; // 5 MB hard cap
  static const int maxDiskFiles = 250;
  static const int maxSingleAvatarBytes = 153600; // 150 KB safety cap

  final LinkedHashMap<String, Uint8List> _memory = LinkedHashMap<String, Uint8List>();
  final Map<String, Future<Uint8List?>> _inFlight = <String, Future<Uint8List?>>{};
  Directory? _cachedDir;

  Future<Directory> _resolveCacheDir([Directory? overrideDir]) async {
    if (overrideDir != null) {
      if (!await overrideDir.exists()) {
        await overrideDir.create(recursive: true);
      }
      return overrideDir;
    }
    if (_cachedDir != null) return _cachedDir!;
    final temp = await getTemporaryDirectory();
    final dir = Directory('${temp.path}/arena_avatars_cache');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _cachedDir = dir;
    return dir;
  }

  static String _cacheKey(String url) =>
      sha256.convert(utf8.encode(url.trim())).toString();

  Uint8List? getCachedSync(String url) {
    final existing = _memory.remove(url);
    if (existing != null) {
      _memory[url] = existing;
    }
    return existing;
  }

  void _putMemory(String url, Uint8List bytes) {
    _memory.remove(url);
    _memory[url] = bytes;
    while (_memory.length > maxMemoryEntries) {
      _memory.remove(_memory.keys.first);
    }
  }

  Future<void> put(
    String url,
    Uint8List bytes, {
    Directory? overrideCacheDir,
  }) async {
    if (url.isEmpty || bytes.isEmpty || bytes.length > maxSingleAvatarBytes) {
      return;
    }
    _putMemory(url, bytes);
    try {
      final dir = await _resolveCacheDir(overrideCacheDir);
      final file = File('${dir.path}/${_cacheKey(url)}.jpg');
      await file.writeAsBytes(bytes, flush: true);
      await enforceDiskBudget(dir);
    } catch (_) {}
  }

  Future<void> enforceDiskBudget(
    Directory dir, {
    int maxBytes = maxDiskBytes,
    int maxFiles = maxDiskFiles,
  }) async {
    try {
      if (!await dir.exists()) return;
      final entities = await dir.list().toList();
      final files = <_CachedFileEntry>[];
      int totalBytes = 0;

      for (final entity in entities) {
        if (entity is File) {
          final stat = await entity.stat();
          totalBytes += stat.size;
          files.add(_CachedFileEntry(entity, stat.size, stat.modified));
        }
      }

      if (files.length <= maxFiles && totalBytes <= maxBytes) return;

      // Oldest accessed/modified files evicted first (LRU)
      files.sort((a, b) => a.modified.compareTo(b.modified));
      int remainingFiles = files.length;
      for (final entry in files) {
        if (remainingFiles <= maxFiles && totalBytes <= maxBytes) break;
        try {
          await entry.file.delete();
          totalBytes -= entry.size;
          remainingFiles--;
        } catch (_) {}
      }
    } catch (_) {}
  }

  Future<Uint8List?> getOrFetch(
    String url, {
    Directory? overrideCacheDir,
  }) async {
    if (!ArenaOwnerConfig.isAvatarImageUrl(url)) return null;
    final memHit = getCachedSync(url);
    if (memHit != null) return memHit;

    final pending = _inFlight[url];
    if (pending != null) return pending;

    final future = _fetchAndCache(url, overrideCacheDir: overrideCacheDir);
    _inFlight[url] = future;
    try {
      return await future;
    } finally {
      _inFlight.remove(url);
    }
  }

  Future<Uint8List?> _fetchAndCache(
    String url, {
    Directory? overrideCacheDir,
  }) async {
    try {
      final dir = await _resolveCacheDir(overrideCacheDir);
      final file = File('${dir.path}/${_cacheKey(url)}.jpg');
      if (await file.exists()) {
        final bytes = await file.readAsBytes();
        if (bytes.isNotEmpty && bytes.length <= maxSingleAvatarBytes) {
          try {
            await file.setLastModified(DateTime.now());
          } catch (_) {}
          _putMemory(url, bytes);
          return bytes;
        }
      }

      final resp = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode == 200 &&
          resp.bodyBytes.isNotEmpty &&
          resp.bodyBytes.length <= maxSingleAvatarBytes) {
        final bytes = resp.bodyBytes;
        _putMemory(url, bytes);
        try {
          await file.writeAsBytes(bytes, flush: true);
          await enforceDiskBudget(dir);
        } catch (_) {}
        return bytes;
      }
    } catch (_) {}
    return null;
  }
}

class _CachedFileEntry {
  final File file;
  final int size;
  final DateTime modified;
  _CachedFileEntry(this.file, this.size, this.modified);
}

/// Renders either an uploaded profile picture (cached <= 5MB), the owner's
/// default portrait asset, or an emoji avatar.
class ArenaAvatar extends StatefulWidget {
  final String? peerId;
  final String emoji;
  final double radius;
  final Color? backgroundColor;
  final Uint8List? previewBytes;

  const ArenaAvatar({
    super.key,
    required this.peerId,
    required this.emoji,
    this.radius = 20,
    this.backgroundColor,
    this.previewBytes,
  });

  @override
  State<ArenaAvatar> createState() => _ArenaAvatarState();
}

class _ArenaAvatarState extends State<ArenaAvatar> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _syncOrLoad();
  }

  @override
  void didUpdateWidget(covariant ArenaAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.emoji != widget.emoji ||
        oldWidget.previewBytes != widget.previewBytes) {
      _syncOrLoad();
    }
  }

  void _syncOrLoad() {
    if (widget.previewBytes != null) {
      _bytes = widget.previewBytes;
      return;
    }
    if (!ArenaOwnerConfig.isAvatarImageUrl(widget.emoji)) {
      _bytes = null;
      return;
    }
    final memHit = ArenaAvatarCache.instance.getCachedSync(widget.emoji);
    if (memHit != null) {
      _bytes = memHit;
      return;
    }
    _bytes = null;
    final targetUrl = widget.emoji;
    ArenaAvatarCache.instance.getOrFetch(targetUrl).then((fetched) {
      if (mounted &&
          fetched != null &&
          widget.emoji == targetUrl &&
          widget.previewBytes == null) {
        setState(() => _bytes = fetched);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final activeBytes = widget.previewBytes ?? _bytes;
    final diameter = widget.radius * 2;

    if (activeBytes != null && activeBytes.isNotEmpty) {
      return CircleAvatar(
        radius: widget.radius,
        backgroundColor: widget.backgroundColor ?? Colors.black26,
        child: ClipOval(
          child: Image.memory(
            activeBytes,
            width: diameter,
            height: diameter,
            cacheWidth: 160,
            cacheHeight: 160,
            fit: BoxFit.cover,
            gaplessPlayback: true,
          ),
        ),
      );
    }

    if (ArenaOwnerConfig.isAvatarImageUrl(widget.emoji)) {
      return CircleAvatar(
        radius: widget.radius,
        backgroundColor: widget.backgroundColor ?? Colors.black26,
        child: Text('🎯', style: TextStyle(fontSize: widget.radius * 0.92)),
      );
    }

    if (ArenaOwnerConfig.isOwnerPeer(widget.peerId)) {
      return CircleAvatar(
        radius: widget.radius,
        backgroundColor: widget.backgroundColor ?? Colors.black26,
        backgroundImage: const AssetImage(ArenaOwnerConfig.ownerAssetPath),
      );
    }

    return CircleAvatar(
      radius: widget.radius,
      backgroundColor: widget.backgroundColor,
      child: Text(
        widget.emoji.isNotEmpty ? widget.emoji : '🎯',
        style: TextStyle(fontSize: widget.radius * 0.92),
      ),
    );
  }
}

/// Recursively counts all completed nodes (`done == true`) across tasks,
/// subtasks, and sub-subtasks from serialized task JSON maps.
int countCompletedTaskMapTree(List<dynamic>? rawTasks) {
  if (rawTasks == null || rawTasks.isEmpty) return 0;
  var total = 0;
  for (final item in rawTasks) {
    if (item is! Map) continue;
    if (item['done'] == true) {
      total += 1;
    }
    final children = item['children'];
    if (children is List) {
      total += countCompletedTaskMapTree(children);
    }
  }
  return total;
}

/// Packs and unpacks [months12, years5, (optional taskCounts4), (optional meta), days7]
/// inside Supabase `recent_progress` so older clients reading the last 7 elements
/// stay 100% compatible with zero SQL changes.
class ArenaProgressCodec {
  static const int daysCount = 7;
  static const int monthsCount = 12;
  static const int yearsCount = 5;
  static const int taskCountsCount = 4;
  static const int metaCount = 1; // [0] = isLockedIn (1.0 / 0.0)
  static const int packedLength = monthsCount + yearsCount + daysCount;
  static const int packedLengthWithTasks =
      monthsCount + yearsCount + taskCountsCount + daysCount;
  static const int packedLengthWithMeta =
      packedLengthWithTasks + metaCount;

  static const List<String> shortMonths = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  static const List<String> fullMonths = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];

  static List<double> _fitLength(List<double> input, int len) {
    if (input.length == len) return List<double>.from(input);
    if (input.length > len) return input.sublist(input.length - len);
    return List<double>.filled(len - input.length, 0.0, growable: true)..addAll(input);
  }

  static List<int> _fitIntLength(List<int> input, int len) {
    final normalized = input.map((v) => v < 0 ? 0 : v).toList();
    if (normalized.length == len) return normalized;
    if (normalized.length > len) return normalized.sublist(normalized.length - len);
    return List<int>.filled(len - normalized.length, 0, growable: true)..addAll(normalized);
  }

  static List<double> pack({
    required List<double> days7,
    required List<double> months12,
    required List<double> years5,
    List<int>? taskCounts4,
    bool? isLockedIn,
  }) {
    final includeTasks = taskCounts4 != null || isLockedIn != null;
    final tasks = taskCounts4 ?? const [0, 0, 0, 0];
    return [
      ..._fitLength(months12, monthsCount),
      ..._fitLength(years5, yearsCount),
      if (includeTasks)
        ..._fitIntLength(tasks, taskCountsCount).map((v) => v.toDouble()),
      if (isLockedIn != null) isLockedIn ? 1.0 : 0.0,
      ..._fitLength(days7, daysCount),
    ];
  }

  static ({
    List<double> days7,
    List<double> months12,
    List<double> years5,
    List<int> tasks4,
    bool isLockedIn,
  }) unpack(
    List<double> raw,
  ) {
    if (raw.length >= packedLengthWithMeta) {
      final tasksStart = monthsCount + yearsCount;
      final tasksEnd = tasksStart + taskCountsCount;
      return (
        months12: raw.sublist(0, monthsCount),
        years5: raw.sublist(monthsCount, tasksStart),
        tasks4: raw
            .sublist(tasksStart, tasksEnd)
            .map((e) => e.isFinite ? e.round().clamp(0, 1000000000) : 0)
            .toList(),
        isLockedIn: raw[tasksEnd].isFinite && raw[tasksEnd] >= 0.5,
        days7: raw.sublist(raw.length - daysCount),
      );
    }
    if (raw.length >= packedLengthWithTasks) {
      final tasksStart = monthsCount + yearsCount;
      final tasksEnd = tasksStart + taskCountsCount;
      return (
        months12: raw.sublist(0, monthsCount),
        years5: raw.sublist(monthsCount, tasksStart),
        tasks4: raw
            .sublist(tasksStart, tasksEnd)
            .map((e) => e.isFinite ? e.round().clamp(0, 1000000000) : 0)
            .toList(),
        isLockedIn: false,
        days7: raw.sublist(raw.length - daysCount),
      );
    }
    if (raw.length >= packedLength) {
      return (
        months12: raw.sublist(0, monthsCount),
        years5: raw.sublist(monthsCount, monthsCount + yearsCount),
        tasks4: const [0, 0, 0, 0],
        isLockedIn: false,
        days7: raw.sublist(raw.length - daysCount),
      );
    }
    return (
      months12: List<double>.filled(monthsCount, 0.0),
      years5: List<double>.filled(yearsCount, 0.0),
      tasks4: const [0, 0, 0, 0],
      isLockedIn: false,
      days7: _fitLength(raw, daysCount),
    );
  }

  /// Computes the 12 monthly percentages for [year] matching Home 1M chart
  /// (divides total month seconds by total calendar days in that full month).
  static List<double> computeMonths12({
    required int year,
    required int currentMonth,
    required Map<int, double> monthSeconds,
  }) {
    return List<double>.generate(monthsCount, (idx) {
      final m = idx + 1;
      if (m > currentMonth) return 0.0;
      final monthDays = DateTime(year, m + 1, 0).day;
      final totalSec = monthSeconds[m] ?? 0.0;
      return (totalSec / (math.max(1, monthDays) * 86400.0) * 100.0).clamp(0.0, 100.0);
    });
  }

  /// Computes the 5 yearly percentages ending at [runningYear] matching Home 1Y
  /// chart (divides total year seconds by 365, or 366 for leap years).
  static List<double> computeYears5({
    required int runningYear,
    required Map<int, double> yearSeconds,
  }) {
    return List<double>.generate(yearsCount, (idx) {
      final y = runningYear - (yearsCount - 1) + idx;
      final totalSec = yearSeconds[y] ?? 0.0;
      final isLeap = (y % 4 == 0 && y % 100 != 0) || (y % 400 == 0);
      final yearDays = isLeap ? 366 : 365;
      return (totalSec / (yearDays * 86400.0) * 100.0).clamp(0.0, 100.0);
    });
  }

  static List<String> yearLabels(int runningYear) =>
      List<String>.generate(yearsCount, (i) => '${runningYear - (yearsCount - 1) + i}');
}
