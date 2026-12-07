/// Base educational game models and shared configuration.
///
/// Unified around the «ورق مقصوص» (Paper-Cut) Montessori Co-Play visual world.
library;

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

import 'paper_game_art.dart';

/// Difficulty tier for a level along the 10-station paper trail.
enum GameTier {
  easy('سهل', 'Easy', Color(0xFF0F6B5C)),
  normal('عادي', 'Normal', Color(0xFF12806D)),
  hard('صعب', 'Hard', Color(0xFFD97706)),
  expert('خبير', 'Expert', Color(0xFFD9826F));

  final String label;
  final String labelEn;
  final Color color;
  const GameTier(this.label, this.labelEn, this.color);

  String labelForLocale(String languageCode) {
    final base = languageCode.trim().toLowerCase().split(RegExp(r'[_-]')).first;
    return base == 'en' ? labelEn : label;
  }

  String localizedLabel(BuildContext context) =>
      labelForLocale(Localizations.localeOf(context).languageCode);
}

/// Theme and localized metadata for one of the four Montessori Co-Play games.
///
/// Live surfaces read their ground and ink colours from `context.colors` so
/// light and dark mode stay in lockstep; the paper tokens below give each
/// studio its warm tactile accent (sprout, gold, coral, emerald) without
/// neon backgrounds or vendor emoji glyphs.
class EduGameTheme {
  final String id;
  final String name;
  final String? nameEn;
  final String heroEmoji;
  final String description;
  final String? descriptionEn;
  final Color backgroundColor;
  final Color surfaceColor;
  final Color accentColor;
  final Color textColor;

  const EduGameTheme({
    required this.id,
    required this.name,
    this.nameEn,
    this.heroEmoji = '',
    required this.description,
    this.descriptionEn,
    this.backgroundColor = unifiedBackground,
    this.surfaceColor = unifiedSurface,
    this.accentColor = unifiedAccent,
    this.textColor = unifiedText,
  });

  MontessoriStudioKind get studioKind => MontessoriStudioKind.fromGameId(id);

  static const Map<String, String> _defaultNamesEn = {
    'data_defender': 'Data Defender',
    'healthy_hero': 'Smart Habits Hero',
    'emotion_maze': 'Emotion Maze',
    'tree_of_deeds': 'Tree of Character',
  };

  static const Map<String, String> _defaultDescriptionsEn = {
    'data_defender':
        'Learn how to protect your data and family privacy from viruses and suspicious links.',
    'healthy_hero': 'Smart daily habits and life skills for your child.',
    'emotion_maze':
        'Learn how to handle emotions and resolve family moments calmly.',
    'tree_of_deeds':
        'Choices that build noble character and bring us closer to Allah.',
  };

  String nameForLocale(String languageCode) {
    final base = languageCode.trim().toLowerCase().split(RegExp(r'[_-]')).first;
    if (base == 'en') {
      return nameEn ?? _defaultNamesEn[id] ?? name;
    }
    return name;
  }

  String descriptionForLocale(String languageCode) {
    final base = languageCode.trim().toLowerCase().split(RegExp(r'[_-]')).first;
    if (base == 'en') {
      return descriptionEn ?? _defaultDescriptionsEn[id] ?? description;
    }
    return description;
  }

  String localizedName(BuildContext context) =>
      nameForLocale(Localizations.localeOf(context).languageCode);

  String localizedDescription(BuildContext context) =>
      descriptionForLocale(Localizations.localeOf(context).languageCode);

  /// Warm «ورق مقصوص» defaults (emerald header ground + warm ivory paper ink).
  static const unifiedBackground = Color(0xFF094A40);
  static const unifiedSurface = Color(0xFF0F6B5C);
  static const unifiedPrimary = Color(0xFF0F6B5C);
  static const unifiedPrimarySoft = Color(0xFFFBF1DE);
  static const unifiedAccent = Color(0xFFF7C548);
  static const unifiedText = Color(0xFFFBF1DE);

  // ── Per-studio «ورق مقصوص» identities (zero emoji, zero neon) ─────────────
  static const dataDefender = EduGameTheme(
    id: 'data_defender',
    name: 'حارس البيانات',
    nameEn: 'Data Defender',
    description: 'تعلّم كيف تحمي بياناتك وخصوصية بيتك بهدوء وحكمة.',
    descriptionEn:
        'Learn how to protect your data and family privacy calmly and wisely.',
    accentColor: PaperCraftTokens.coral,
  );

  static const healthyHero = EduGameTheme(
    id: 'healthy_hero',
    name: 'بطل العادات الذكية',
    nameEn: 'Smart Habits Hero',
    description: 'ميزان العافية وعادات يومية متوازنة لطفلك.',
    descriptionEn: 'Smart daily habits and balanced life skills for your child.',
    accentColor: PaperCraftTokens.sprout,
  );

  static const emotionMaze = EduGameTheme(
    id: 'emotion_maze',
    name: 'متاهة المشاعر',
    nameEn: 'Emotion Maze',
    description: 'تعلّم كيف تتعامل مع المشاعر وتستعيد السكينة الأسرية بهدوء.',
    descriptionEn:
        'Learn how to handle emotions and restore family calm together.',
    accentColor: unifiedAccent,
  );

  static const treeOfDeeds = EduGameTheme(
    id: 'tree_of_deeds',
    name: 'شجرة الأخلاق',
    nameEn: 'Tree of Character',
    description: 'مواقف طيبة تزهر بها شجرة الأخلاق وتقربنا من الله.',
    descriptionEn:
        'Choices that build noble character and bring us closer to Allah.',
    accentColor: PaperCraftTokens.sprout,
  );
}

/// One situational prompt inside an educational Montessori studio.
class EduQuestion {
  final String id;
  final String question;
  final String? context;
  final List<EduOption> options;
  final String? emoji;
  final String? category;

  const EduQuestion({
    required this.id,
    required this.question,
    required this.options,
    this.context,
    this.emoji,
    this.category,
  });
}

/// One tactile action piece for a situational prompt.
class EduOption {
  /// Stable, position-independent handle — `a`..`d`.
  final String key;
  final String text;
  final bool isCorrect;
  final String rationale;

  const EduOption({
    required this.text,
    required this.isCorrect,
    this.key = '',
    this.rationale = '',
  });
}

/// One game's questions, loaded from `assets/content/games/<game>.<lang>.json`.
class EduQuestionPack {
  final String game;
  final Map<int, List<EduQuestion>> _byLevel;

  const EduQuestionPack._(this.game, this._byLevel);

  static const empty = EduQuestionPack._('', <int, List<EduQuestion>>{});

  List<EduQuestion> forLevel(int level) =>
      _byLevel[level] ?? _byLevel[1] ?? const <EduQuestion>[];

  bool get isEmpty => _byLevel.isEmpty;

  int get questionCount =>
      _byLevel.values.fold(0, (sum, qs) => sum + qs.length);

  factory EduQuestionPack.fromJson(
    Map<String, dynamic> json, {
    EduQuestionPack? canonical,
  }) {
    final game = json['game'] as String? ?? '';
    final canonicalVerdicts = <String, Map<String, bool>>{};
    if (canonical != null) {
      for (final qs in canonical._byLevel.values) {
        for (final q in qs) {
          canonicalVerdicts[q.id] = {
            for (final o in q.options) o.key: o.isCorrect,
          };
        }
      }
    }
    final byLevel = <int, List<EduQuestion>>{};
    for (final raw in (json['levels'] as List<dynamic>? ?? const [])) {
      final level = raw as Map<String, dynamic>;
      final number = (level['level'] as num).toInt();
      byLevel[number] = [
        for (final q in (level['questions'] as List<dynamic>? ?? const []))
          _questionFromJson(
            q as Map<String, dynamic>,
            canonicalVerdicts: canonicalVerdicts,
          ),
      ];
    }
    return EduQuestionPack._(game, byLevel);
  }

  static EduQuestion _questionFromJson(
    Map<String, dynamic> q, {
    Map<String, Map<String, bool>> canonicalVerdicts = const {},
  }) {
    final id = q['id'] as String;
    final verdicts = canonicalVerdicts[id];
    return EduQuestion(
      id: id,
      question: q['question'] as String,
      emoji: q['emoji'] as String?,
      category: q['category'] as String?,
      context: q['context'] as String?,
      options: [
        for (final o in (q['options'] as List<dynamic>? ?? const []))
          () {
            final map = o as Map<String, dynamic>;
            final key = map['key'] as String? ?? '';
            return EduOption(
              key: key,
              text: map['text'] as String,
              isCorrect: map['is_correct'] as bool? ?? verdicts?[key] ?? false,
              rationale: map['rationale'] as String? ?? '',
            );
          }(),
      ],
    );
  }
}

/// Loads and caches the four question packs.
class EduGameContent {
  EduGameContent._();

  static final Map<String, EduQuestionPack> _cache = {};

  static String _normalizeLocale(String locale) {
    final base = locale.trim().toLowerCase().split(RegExp(r'[_-]')).first;
    return base == 'en' ? 'en' : 'ar';
  }

  static String assetPath(String game, {String locale = 'ar'}) {
    final code = _normalizeLocale(locale);
    return 'assets/content/games/$game.$code.json';
  }

  /// Visible for tests; also lets a failed load be retried.
  static void resetCacheForTesting() => _cache.clear();

  static Future<EduQuestionPack> load(
    String game, {
    String locale = 'ar',
  }) async {
    final code = _normalizeLocale(locale);
    final cacheKey = '$game.$code';
    final cached = _cache[cacheKey];
    if (cached != null) return cached;

    final arCached = _cache['$game.ar'];
    final EduQuestionPack arPack;
    if (arCached != null) {
      arPack = arCached;
    } else {
      final arRaw = await rootBundle.loadString(assetPath(game, locale: 'ar'));
      arPack =
          EduQuestionPack.fromJson(jsonDecode(arRaw) as Map<String, dynamic>);
      _cache['$game.ar'] = arPack;
    }
    if (code == 'ar') return arPack;

    final raw = await rootBundle.loadString(assetPath(game, locale: code));
    final pack = EduQuestionPack.fromJson(
      jsonDecode(raw) as Map<String, dynamic>,
      canonical: arPack,
    );
    _cache[cacheKey] = pack;
    return pack;
  }
}

/// Result of a single play session.
class EduGameResult {
  final int level;
  final int score;
  final int correctAnswers;
  final int totalQuestions;
  final bool completed;
  final int stars;

  const EduGameResult({
    required this.level,
    required this.score,
    required this.correctAnswers,
    required this.totalQuestions,
    required this.completed,
    required this.stars,
  });
}

/// Per-level persisted progress.
class GameLevelProgress {
  final int bestScore;
  final int bestStars;
  final bool unlocked;
  final int attempts;

  const GameLevelProgress({
    this.bestScore = 0,
    this.bestStars = 0,
    this.unlocked = true,
    this.attempts = 0,
  });

  Map<String, dynamic> toJson() => {
        'bestScore': bestScore,
        'bestStars': bestStars,
        'unlocked': unlocked,
        'attempts': attempts,
      };

  factory GameLevelProgress.fromJson(Map<String, dynamic> json) =>
      GameLevelProgress(
        bestScore: (json['bestScore'] as num?)?.toInt() ?? 0,
        bestStars: (json['bestStars'] as num?)?.toInt() ?? 0,
        unlocked: json['unlocked'] as bool? ?? true,
        attempts: (json['attempts'] as num?)?.toInt() ?? 0,
      );
}

/// Persisted progress for one of the four games.
class EduGameProgress {
  final String gameId;
  final int totalScore;
  final int gamesPlayed;
  final Map<int, GameLevelProgress> levels;

  const EduGameProgress({
    required this.gameId,
    this.totalScore = 0,
    this.gamesPlayed = 0,
    this.levels = const {},
  });

  int get highestUnlockedLevel {
    int maxLevel = 1;
    for (final entry in levels.entries) {
      if (entry.value.unlocked && entry.key > maxLevel) {
        maxLevel = entry.key;
      }
    }
    for (int i = 1; i <= 10; i++) {
      final p = levels[i];
      if (p != null && (p.unlocked || p.bestStars > 0)) {
        maxLevel = maxLevel < i ? i : maxLevel;
      }
    }
    return maxLevel;
  }

  EduGameProgress recordGame(int level, EduGameResult result) {
    final nextLevels = Map<int, GameLevelProgress>.from(levels);
    final current = nextLevels[level] ?? const GameLevelProgress();
    nextLevels[level] = GameLevelProgress(
      bestScore:
          result.score > current.bestScore ? result.score : current.bestScore,
      bestStars:
          result.stars > current.bestStars ? result.stars : current.bestStars,
      unlocked: true,
      attempts: current.attempts + 1,
    );

    if (result.completed && level < 10) {
      final next = nextLevels[level + 1] ?? const GameLevelProgress();
      if (!next.unlocked) {
        nextLevels[level + 1] = GameLevelProgress(
          bestScore: next.bestScore,
          bestStars: next.bestStars,
          unlocked: true,
          attempts: next.attempts,
        );
      }
    }

    return EduGameProgress(
      gameId: gameId,
      totalScore: totalScore + result.score,
      gamesPlayed: gamesPlayed + 1,
      levels: nextLevels,
    );
  }

  Map<String, dynamic> toJson() => {
        'gameId': gameId,
        'totalScore': totalScore,
        'gamesPlayed': gamesPlayed,
        'levels': levels.map(
          (k, v) => MapEntry(k.toString(), v.toJson()),
        ),
      };

  factory EduGameProgress.fromJson(Map<String, dynamic> json) {
    final rawLevels = (json['levels'] as Map<String, dynamic>?) ?? {};
    return EduGameProgress(
      gameId: (json['gameId'] as String?) ?? '',
      totalScore: (json['totalScore'] as num?)?.toInt() ?? 0,
      gamesPlayed: (json['gamesPlayed'] as num?)?.toInt() ?? 0,
      levels: rawLevels.map(
        (k, v) => MapEntry(
          int.parse(k),
          GameLevelProgress.fromJson(v as Map<String, dynamic>),
        ),
      ),
    );
  }
}

/// Simple JSON persistence for game progress.
class EduGameProgressService {
  EduGameProgressService._();
  static final EduGameProgressService instance = EduGameProgressService._();

  String _key(String gameId) => 'edu_game_progress_$gameId';

  Future<EduGameProgress> load(String gameId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key(gameId));
    if (raw == null || raw.isEmpty) {
      return EduGameProgress(gameId: gameId);
    }
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return EduGameProgress.fromJson(map);
    } catch (_) {
      return EduGameProgress(gameId: gameId);
    }
  }

  Future<void> save(EduGameProgress progress) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(progress.toJson());
    await prefs.setString(_key(progress.gameId), encoded);
  }
}
