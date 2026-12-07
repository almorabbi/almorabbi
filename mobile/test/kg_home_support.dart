// Fixtures and a fake client for the «روضة البيت» tests.
//
// The payloads copy the shapes in MOBILE_API.md §13 (backend schema v40) and
// the sentences of the real week files, trimmed to what the screens read —
// plus the two things a contract test must carry: a strand this build has
// never heard of, and segments that leave every optional field out.
// Not a test file itself (no `_test` suffix): the kg_home_*_test.dart files
// import it.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:almorabbi/api/tg_client.dart';
import 'package:almorabbi/features/kg_home/providers/kg_home_media_player.dart';
import 'package:almorabbi/features/kg_home/widgets/kg_home_widgets.dart';
import 'package:almorabbi/features/onboarding/data/onboarding_storage.dart';
import 'package:almorabbi/features/onboarding/providers/onboarding_providers.dart';
import 'package:almorabbi/features/program/data/story_models.dart';
import 'package:almorabbi/features/program/providers/progress_providers.dart';
import 'package:almorabbi/features/quran/providers/quran_providers.dart';
import 'package:almorabbi/l10n/app_localizations.dart';
import 'package:almorabbi/state/chat_notifier.dart';
import 'package:almorabbi/theme/app_theme.dart';

import 'programs_support.dart';

export 'programs_support.dart'
    show kChildId, kChildName, kStory, scrollTo, settle;

const kKgBaseUrl = 'http://fake.invalid';
const kKgWeekId = 'kg1-w04';

const kKgDisclaimer =
    'روضة البيت برنامج منزلي غير رسمي: لا شهادة فيه ولا اعتماد من أي جهة '
    'تعليمية، ولا يغني عن تسجيل طفلكم في المدرسة عند سنّ الإلزام.';

/// `stories.json#abdullah_bismillah.islamicValue`, as the week file carries it.
const kKgScripture =
    'قال رسول الله ﷺ: «يا غلام، سمِّ الله، وكل بيمينك، وكل مما يليك» '
    '(صحيح البخاري — حديث ٥٣٧٦).';

/// What the fixture mushaf holds in place of ayah text. A day card that ever
/// draws it is rendering Qur'an text it was never given.
const kKgMushafMarker = 'MUSHAF-FIXTURE';

const kKgChallenge =
    'تحدي الذكر: تذكر أن تقول «بسم الله» قبل كل وجبة طعام وشربة ماء وقبل أن '
    'تبدأ أي نشاط اليوم.';

Map<String, dynamic> _weekEntry(
  String id,
  int level,
  int week, {
  int unit = 1,
  String kind = 'teach',
  String? title,
  bool available = true,
  List<int> done = const [],
  bool assessed = false,
}) => {
  'id': id,
  'level': level,
  'week': week,
  'unit': unit,
  'kind': kind,
  'title': title ?? 'عنوان الأسبوع $week',
  'available': available,
  'days_done': done,
  'complete': done.length >= 5,
  'assessed': assessed,
};

/// §13.1. [level] null = not started (`enrolment` and `current` are null).
Map<String, dynamic> kgOverviewJson({
  int? level = 1,
  int? suggested = 1,
  bool recommended = true,
  List<int> week4Done = const [1],
}) => {
  'program': {
    'id': 'kg_home',
    'version': '1.0.0',
    'title': 'روضة البيت',
    'subtitle': 'روضة منزلية يقودها الوالدان: جلسة قصيرة كل يوم',
    'description': 'برنامج لسنتين تقودونه أنتم مع طفلكم في البيت.',
    'disclaimer': kKgDisclaimer,
    'how_to': [
      'اختاروا وقتًا ثابتًا كل يوم يكون فيه طفلكم مرتاحًا، خمسة أيام في الأسبوع.',
      'اقرؤوا بطاقة اليوم قبل الجلسة وجهّزوا أدواتها من البيت.',
    ],
    'levels': [
      {
        'level': 1,
        'title': 'المستوى الأول',
        'age': '٤–٥ سنوات',
        'weeks': 36,
        'daily_minutes': 26,
        'summary': 'اثنتا عشرة سورة، والحروف بأصواتها، والأعداد إلى عشرة.',
      },
      {
        'level': 2,
        'title': 'المستوى الثاني',
        'age': '٥–٦ سنوات',
        'weeks': 36,
        'daily_minutes': 34,
        'summary': 'تسع سور أخرى، وقراءة الكلمات والجمل، والجمع والطرح.',
      },
    ],
    'strands': [
      {'id': 'quran', 'title': 'القرآن', 'priority': 1},
      {'id': 'arabic', 'title': 'العربية', 'priority': 2},
    ],
    'pending_human_audio': ['أصوات الحروف (ينطقها الوالد الآن).'],
  },
  'child': {'id': kChildId, 'name': kChildName, 'age_group': '4-6'},
  'recommended': recommended,
  'suggested_level': suggested,
  'enrolment': level == null
      ? null
      : {'level': level, 'started_at': '2026-12-01T08:00:00+00:00'},
  'current': level == null ? null : {'week_id': kKgWeekId, 'day': 2},
  'weeks': [
    _weekEntry(
      'kg1-w03',
      1,
      3,
      title: 'حرف الألف (الهمزة) · أكثر وأقل',
      done: const [1, 2, 3, 4, 5],
      assessed: true,
    ),
    _weekEntry(
      kKgWeekId,
      1,
      4,
      title: 'حرف الباء · العددان ١ و٢',
      done: week4Done,
    ),
    _weekEntry('kg1-w06', 1, 6, kind: 'review', title: 'مراجعة الوحدة ١'),
    _weekEntry('kg1-w07', 1, 7, unit: 2, title: 'حرف الميم · العدد ٣'),
    // Not built yet: listed, shown as «قريبًا», never opened.
    _weekEntry('kg2-w01', 2, 1, title: 'مراجعة الحروف', available: false),
  ],
  'counts': {'available': 4, 'complete': 1, 'total': 5},
};

/// §13.4 — a teaching week. Day 1 has a segment of every shape the day screen
/// branches on; day 5 is the tasmee / check-list day.
Map<String, dynamic> kgWeekJson({
  List<int> done = const [1],
  Map<String, dynamic>? marks,
  String? worksheetsUrl = '/print/kg/kg1-w04',
}) => {
  'week': {
    'schema': 'kg_home.week/1',
    'id': kKgWeekId,
    'level': 1,
    'week': 4,
    'unit': 1,
    'kind': 'teach',
    'title': 'حرف الباء · العددان ١ و٢',
    'parent_note': 'هذا الأسبوع نتعرّف حرف الباء ونعدّ إلى اثنين.',
    'prep': ['بطاقة حرف الباء', 'أزرار ملونة'],
    'focus': {
      'quran': {
        'surah': 1,
        'name': 'الفاتحة',
        'from': 1,
        'to': 2,
        'completes_surah': false,
      },
      'story': {'id': 'abdullah_bismillah', 'title': 'عبد الله وباسم الله'},
      'arabic': {
        'stage': 'letter',
        'letter': 'ب',
        'name': 'الباء',
        'sound': 'بَ',
        'words': ['بَابْ', 'بَيْتْ', 'بَطَّة', 'بَقَرَة'],
      },
    },
    'days': [
      {
        'day': 1,
        'minutes': 26,
        'segments': [
          {
            'strand': 'quran',
            'mode': 'listen_repeat',
            'title': 'استماع وترديد',
            'minutes': 5,
            'ref': {'surah': 1, 'name': 'الفاتحة', 'from': 1, 'to': 2},
            'review': [
              {'surah': 112, 'name': 'الإخلاص'},
            ],
            'steps': [
              'افتحوا سورة الفاتحة في مصحف التطبيق، واستمعوا إلى الآيتين.',
              'يردّد طفلكم بعد القارئ آيةً آية.',
            ],
          },
          {
            'strand': 'faith',
            'kind': 'story',
            'minutes': 4,
            'title': 'قصة الأسبوع: عبد الله وباسم الله',
            'story_id': 'abdullah_bismillah',
            'story_title': 'عبد الله وباسم الله',
            'steps': ['افتحوا القصة من رف الحكايات واقرؤوها على طفلكم.'],
            'questions': ['ماذا يحدث لطعامنا حين نبدؤه باسم الله؟'],
            'scripture': {
              'text': kKgScripture,
              'source':
                  'mobile/assets/data/stories.json#abdullah_bismillah.islamicValue',
              'sha256':
                  '076c91eb1de0c74e1c1c950be3b0096dec285cbcc6250c8cd560092f9dcc7061',
            },
          },
          {
            'strand': 'arabic',
            'minutes': 7,
            'title': 'حرف الباء',
            'materials': ['بطاقة حرف الباء', 'قلم تلوين'],
            'steps': ['اعرضوا البطاقة وانطقوا صوت الحرف: بَ.'],
            'say': 'أحسنت، هذا حرف الباء.',
            'tip': 'إن صعب عليه النطق، أعيدوا الصوت ببطء ثلاث مرات.',
            'worksheet': 'kg1-w04-ar',
          },
          // Every optional field left out.
          {
            'strand': 'math',
            'minutes': 5,
            'title': 'العددان ١ و٢',
            'steps': ['عدّوا مع طفلكم زرًّا ثم زرّين.'],
          },
          // A strand a later server may add: must render, not crash.
          {
            'strand': 'cooking',
            'minutes': 5,
            'title': 'نخبز معًا',
            'steps': ['اعجنوا العجين مع طفلكم.'],
            'future_field': {'x': 1},
          },
        ],
      },
      {
        'day': 2,
        'minutes': 26,
        'segments': [
          {
            'strand': 'faith',
            'kind': 'challenge',
            'minutes': 4,
            'title': 'تحدّي القصة',
            'story_id': 'abdullah_bismillah',
            'story_title': 'عبد الله وباسم الله',
            'steps': ['اقرؤوا عليه تحدّي القصة واتفقوا متى يفعله اليوم.'],
            'challenge': {
              'text': kKgChallenge,
              'source':
                  'mobile/assets/data/stories.json#abdullah_bismillah.actionChallenge',
              'sha256':
                  '713a01d2bc26d6c8f5c5dcde45eadd861416271ffef87d7137fca293bf89a45c',
            },
          },
        ],
      },
      {'day': 3, 'minutes': 26, 'segments': <Map<String, dynamic>>[]},
      {'day': 4, 'minutes': 26, 'segments': <Map<String, dynamic>>[]},
      {
        'day': 5,
        'minutes': 27,
        'segments': [
          {
            'strand': 'quran',
            'mode': 'tasmee',
            'title': 'تسميع الأسبوع',
            'minutes': 5,
            'ref': {'surah': 1, 'name': 'الفاتحة', 'from': 1, 'to': 2},
            'review': <Map<String, dynamic>>[],
            'steps': ['افتحوا «تسميع مع الوالد» في التطبيق.'],
          },
          {
            'strand': 'assessment',
            'minutes': 5,
            'title': 'تقييم الأسبوع',
            'steps': ['راجعوا مع طفلكم بنود الأسبوع واحدًا واحدًا.'],
            'items': ['kg1-w04-a1', 'kg1-w04-a2', 'kg1-w04-a3'],
          },
          {
            'strand': 'free_play',
            'minutes': 0,
            'title': 'لعب حر',
            'steps': ['لعبة يختارها هو.'],
          },
        ],
      },
    ],
    'worksheets': [
      {
        'id': 'kg1-w04-ar',
        'type': 'letter_trace',
        'title': 'حرف الباء',
        'params': <String, dynamic>{},
      },
    ],
    'assessment': [
      {
        'id': 'kg1-w04-a1',
        'strand': 'quran',
        'outcome': 'Q1',
        'text': 'يقرأ من حفظه سورة الفاتحة من أولها إلى الآية ٢.',
      },
      {
        'id': 'kg1-w04-a2',
        'strand': 'arabic',
        'outcome': 'A1',
        'text': 'يسمّي حرف الباء حين يراه وينطق صوته.',
      },
      {
        'id': 'kg1-w04-a3',
        'strand': 'math',
        'outcome': 'M2',
        'text': 'يعدّ شيئين ويربطهما بالعدد ٢.',
      },
    ],
  },
  'progress': {
    'days_done': done,
    'complete': done.length >= 5,
    'assessment': marks ?? <String, dynamic>{},
  },
  'worksheets_url': worksheetsUrl,
};

/// §13.4 — a teaching week with optional human audio, partial word cards
/// (2 images + 1 word audio + 2 plain-text cards), and a Day-1 letter video.
Map<String, dynamic> kgWeekWithMediaJson() {
  final doc = kgWeekJson();
  final arabic =
      ((doc['week'] as Map)['focus'] as Map)['arabic'] as Map<String, dynamic>;
  arabic['letter_sound_audio'] = 'docs/kg_home/audio/letters/ba_sound.m4a';
  arabic['letter_name_audio'] = 'docs/kg_home/audio/letters/ba_name.m4a';
  arabic['word_cards'] = [
    {
      'word': 'بَابْ',
      'image': 'docs/kg_home/words/bab.webp',
      'audio': 'docs/kg_home/audio/words/bab.m4a',
    },
    {
      'word': 'بَيْتْ',
      'image': 'docs/kg_home/words/bayt.webp',
    },
    {'word': 'بَطَّة'},
    {'word': 'بَقَرَة'},
  ];
  arabic['letter_video'] = {
    'file': 'docs/kg_home/videos/ba_letter.mp4',
    'poster': 'docs/kg_home/videos/ba_poster.webp',
    'duration_s': 72,
  };
  final day2 = ((doc['week'] as Map)['days'] as List)[1] as Map<String, dynamic>;
  day2['segments'] = [
    ...(day2['segments'] as List),
    {
      'strand': 'arabic',
      'minutes': 7,
      'title': 'صيد صوت الباء',
      'steps': ['ابحثوا في البيت عن أشياء تبدأ بصوت الباء.'],
    },
  ];
  return doc;
}

/// Records every human-audio clip played or stopped in widget tests (zero
/// native audio plugin calls on the test host).
class FakeKgAudioBackend implements KgAudioBackend {
  final List<Uri> played = [];
  int stopCount = 0;
  Object? playError;
  void Function()? _onCompleted;

  @override
  Future<void> play(Uri uri, {required void Function() onCompleted}) async {
    if (playError != null) throw playError!;
    played.add(uri);
    _onCompleted = onCompleted;
  }

  void completeCurrent() {
    final cb = _onCompleted;
    _onCompleted = null;
    cb?.call();
  }

  @override
  Future<void> stop() async {
    stopCount++;
    _onCompleted = null;
  }

  @override
  Future<void> dispose() async {
    _onCompleted = null;
  }
}

/// A review week (§13.4): no reference to learn, the surahs so far to recite,
/// a retold story, and nothing to print.
Map<String, dynamic> kgReviewWeekJson() => {
  'week': {
    'id': 'kg1-w06',
    'level': 1,
    'week': 6,
    'unit': 1,
    'kind': 'review',
    'title': 'مراجعة الوحدة ١',
    'days': [
      {
        'day': 5,
        'minutes': 27,
        'segments': [
          {
            'strand': 'quran',
            'mode': 'tasmee_all',
            'title': 'تسميع الوحدة',
            'minutes': 5,
            'ref': null,
            'review': [
              {'surah': 1, 'name': 'الفاتحة'},
              {'surah': 112, 'name': 'الإخلاص'},
            ],
            'steps': ['سمّعوا لطفلكم كل ما حفظه حتى الآن، سورةً سورة.'],
          },
          {
            'strand': 'faith',
            'kind': 'retell',
            'minutes': 4,
            'title': 'أحكي قصة: عبد الله وباسم الله',
            'story_id': 'abdullah_bismillah',
            'story_title': 'عبد الله وباسم الله',
            'steps': ['اطلبوا من طفلكم أن يحكي القصة من ذاكرته.'],
          },
        ],
      },
    ],
    'worksheets': <Map<String, dynamic>>[],
    'assessment': <Map<String, dynamic>>[],
  },
  'progress': {
    'days_done': <int>[],
    'complete': false,
    'assessment': <String, dynamic>{},
  },
  'worksheets_url': null,
};

/// A level-2 reading week (§13.4): `focus.arabic` also carries sentences and
/// a short text with its comprehension questions — the words of kg2-w35.
Map<String, dynamic> kgReadingWeekJson() => {
  'week': {
    'id': 'kg2-w35',
    'level': 2,
    'week': 35,
    'unit': 6,
    'kind': 'teach',
    'title': 'قراءة حرة لنص جديد وعلامتا النقطة والاستفهام',
    'focus': {
      'arabic': {
        'stage': 'reading',
        'words': ['الْقِرَاءَةُ', 'سُؤَالٌ', 'الْمَدْرَسَةُ', 'الْمَكْتَبَةُ'],
        'sentences': [
          'فَتَحَ الْوَلَدُ الْبَابَ.',
          'لَعِبَتِ الْبِنْتُ فِي الْحَدِيقَةِ.',
        ],
        'text': {
          'title': 'فِي الْمَكْتَبَةِ',
          'sentences': [
            'ذَهَبَ الْوَلَدُ إِلَى الْمَكْتَبَةِ مَعَ أُمِّهِ.',
            'رَأَى كِتَابًا كَبِيرًا.',
            'سَأَلَ أُمَّهُ: مَا هَذَا الْكِتَابُ؟',
          ],
          'questions': ['من ذهب إلى المكتبة؟', 'ماذا رأى الولد؟'],
        },
      },
    },
    'days': [
      {'day': 1, 'minutes': 34, 'segments': <Map<String, dynamic>>[]},
    ],
    'worksheets': <Map<String, dynamic>>[],
    'assessment': <Map<String, dynamic>>[],
  },
  'progress': {
    'days_done': <int>[],
    'complete': false,
    'assessment': <String, dynamic>{},
  },
  'worksheets_url': '/print/kg/kg2-w35',
};

/// §13.8.
Map<String, dynamic> kgReadinessJson() => {
  'outcomes': [
    {
      'id': 'Q1',
      'strand': 'quran',
      'text': 'يحفظ الفاتحة وعشرين سورة قصيرة ويقرؤها من حفظه.',
      'benchmark': '',
      'sources': [
        {'id': 'own', 'label': 'منهج روضة البيت', 'url': null, 'status': 'own'},
      ],
      'items': {'mastered': 3, 'trying': 1, 'not_yet': 0, 'unrated': 24},
      'state': 'in_progress',
    },
    {
      'id': 'A1',
      'strand': 'arabic',
      'text': 'يسمّي الحروف الثمانية والعشرين وينطق أصواتها.',
      'benchmark': 'يطابق مؤشر نهاية الروضة في القراءة التأسيسية.',
      'sources': [
        {
          'id': 'sa_g1',
          'label': 'لغتي — الصف الأول',
          'url': 'https://example.invalid/g1',
          'status': 'verified',
        },
        {
          'id': 'ccss_ela',
          'label': 'Common Core — القراءة التأسيسية للروضة',
          'url': 'https://example.invalid/ela',
          'status': 'verified',
        },
      ],
      'items': {'mastered': 0, 'trying': 0, 'not_yet': 0, 'unrated': 28},
      'state': 'unrated',
    },
    {
      'id': 'A2',
      'strand': 'arabic',
      'text': 'يذكر أول صوت في كلمة يسمعها.',
      'sources': <Map<String, dynamic>>[],
      'items': {'mastered': 2, 'trying': 0, 'not_yet': 0, 'unrated': 1},
      'state': 'mostly',
    },
    {
      // Its items all sit in level 2; this family has only worked in level 1.
      'id': 'A3',
      'strand': 'arabic',
      'text': 'يقرأ كلمات مشكولة فيها مدّ وسكون.',
      'sources': <Map<String, dynamic>>[],
      'items': {'mastered': 0, 'trying': 0, 'not_yet': 0, 'unrated': 0},
      'state': 'other_level',
    },
  ],
  'levels': [1],
  'strands': [
    {'id': 'quran', 'title': 'القرآن', 'priority': 1},
    {'id': 'arabic', 'title': 'العربية', 'priority': 2},
  ],
  'summary': {'mastered': 0, 'mostly': 1, 'in_progress': 1, 'unrated': 1, 'other_level': 1},
  'disclaimer': kKgDisclaimer,
};

/// Answers the eight kg-home calls from the maps above and remembers what it
/// was asked. A change is applied to the fixtures, so the refresh that
/// follows it shows the new state — as the server would.
class FakeKgClient extends FakeProgramsClient {
  Map<String, dynamic> overview = kgOverviewJson();
  Map<String, Map<String, dynamic>> weeks = {
    kKgWeekId: kgWeekJson(),
    'kg1-w06': kgReviewWeekJson(),
    'kg2-w35': kgReadingWeekJson(),
  };
  Map<String, dynamic> readiness = kgReadinessJson();

  /// Thrown by the reads / by marking a day / by saving the check-list.
  Object? readError;
  Object? dayError;
  Object? assessmentError;

  /// The `items` body of every check-list save.
  final List<Map<String, String?>> assessmentBodies = [];

  @override
  Future<Map<String, dynamic>> fetchKgHome(int childId) async {
    calls.add('kg:overview');
    if (readError != null) throw readError!;
    return overview;
  }

  @override
  Future<Map<String, dynamic>> setKgHomeLevel(int childId, int level) async {
    calls.add('kg:level:$level');
    overview = kgOverviewJson(level: level);
    return {'level': level};
  }

  @override
  Future<Map<String, dynamic>> leaveKgHome(int childId) async {
    calls.add('kg:leave');
    overview = kgOverviewJson(level: null);
    return {'deleted': 3};
  }

  @override
  Future<Map<String, dynamic>> fetchKgHomeWeek(int childId, String weekId) async {
    calls.add('kg:week:$weekId');
    if (readError != null) throw readError!;
    final week = weeks[weekId];
    if (week == null) {
      throw const TgApiError(404, 'x', code: 'week_not_found');
    }
    return week;
  }

  List<int> _daysDone(String weekId) => List<int>.from(
    ((weeks[weekId]!['progress'] as Map)['days_done'] as List).cast<int>(),
  );

  Map<String, dynamic> _setDays(String weekId, List<int> days) {
    days.sort();
    (weeks[weekId]!['progress'] as Map)['days_done'] = days;
    return {'week_id': weekId, 'days_done': days, 'complete': days.length >= 5};
  }

  @override
  Future<Map<String, dynamic>> markKgHomeDay(int childId, String weekId, int day) async {
    calls.add('kg:day_done:$weekId:$day');
    if (dayError != null) throw dayError!;
    return _setDays(weekId, {..._daysDone(weekId), day}.toList());
  }

  @override
  Future<Map<String, dynamic>> unmarkKgHomeDay(int childId, String weekId, int day) async {
    calls.add('kg:day_undone:$weekId:$day');
    if (dayError != null) throw dayError!;
    return _setDays(weekId, _daysDone(weekId)..remove(day));
  }

  @override
  Future<Map<String, dynamic>> saveKgHomeAssessment(
    int childId,
    String weekId,
    Map<String, String?> items,
  ) async {
    calls.add('kg:assessment:$weekId');
    assessmentBodies.add(Map.of(items));
    if (assessmentError != null) throw assessmentError!;
    final marks = Map<String, dynamic>.from(
      (weeks[weekId]!['progress'] as Map)['assessment'] as Map,
    );
    items.forEach((id, status) {
      if (status == null) {
        marks.remove(id);
      } else {
        marks[id] = status;
      }
    });
    (weeks[weekId]!['progress'] as Map)['assessment'] = marks;
    return {'week_id': weekId, 'assessment': marks};
  }

  @override
  Future<Map<String, dynamic>> fetchKgHomeReadiness(int childId) async {
    calls.add('kg:readiness');
    if (readError != null) throw readError!;
    return readiness;
  }

  List<String> get kgCalls => [
    for (final c in calls)
      if (c.startsWith('kg:')) c,
  ];
}

/// Every route pushed, in order — to check where a button leads without
/// mounting the screen it leads to (the mushaf's reader and the story reader
/// start an audio player, which a host test has no plugin for).
class RouteLog extends NavigatorObserver {
  final List<Route<dynamic>> pushed = [];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushed.add(route);
  }

  /// The widget [route] would build.
  Widget pageOf(Route<dynamic> route, BuildContext context) =>
      (route as MaterialPageRoute<dynamic>).builder(context);

  /// Takes [route] back off the stack before it is ever built.
  void discard(Route<dynamic> route) => navigator!.removeRoute(route);
}

/// Pumps [home] with the fake client, an active 4–6 child, a small mushaf
/// (Al-Fatiha and Al-Ikhlas, as placeholders — no ayah text) and one story.
Future<ProviderContainer> pumpKg(
  WidgetTester tester,
  Widget home, {
  required FakeKgClient client,
  Locale locale = const Locale('ar'),
  double textScale = 1.0,
  Size phone = const Size(400, 860),
  List<Override> overrides = const [],
  bool activeChild = true,
  String ageGroup = '4-6',
  RouteLog? routes,
  List<Uri>? opened,
  FakeKgAudioBackend? audio,
}) async {
  tester.view.physicalSize = phone * 3.0;
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({
    if (activeChild) ...{
      OnboardingStorage.keyActiveChildId: kChildId,
      OnboardingStorage.keyActiveChildName: kChildName,
      OnboardingStorage.keyActiveChildAgeGroup: ageGroup,
    },
    OnboardingStorage.keyOnboardingCompleted: true,
  });
  final prefs = await SharedPreferences.getInstance();
  final audioBackend = audio ?? FakeKgAudioBackend();
  final container = ProviderContainer(
    overrides: [
      tgClientProvider.overrideWithValue(client),
      sharedPreferencesProvider.overrideWith((_) async => prefs),
      storiesProvider.overrideWith((ref) async => <Story>[kStory]),
      quranDataProvider.overrideWith(
        (ref) async => {
          '1': [
            for (var v = 1; v <= 7; v++)
              {'chapter': 1, 'verse': v, 'text': '$kKgMushafMarker $v'},
          ],
          '112': [
            for (var v = 1; v <= 4; v++)
              {'chapter': 112, 'verse': v, 'text': '$kKgMushafMarker $v'},
          ],
        },
      ),
      kgHomeOpenUrlProvider.overrideWithValue((uri) async {
        opened?.add(uri);
        return true;
      }),
      kgHomeAudioBackendProvider.overrideWithValue(audioBackend),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  await container.read(sharedPreferencesProvider.future);
  if (activeChild) {
    container.read(activeChildIdProvider.notifier).state = kChildId;
  }
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: locale,
        theme: AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        navigatorObservers: [?routes],
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: home,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  return container;
}

AppLocalizations kgL10n([String lang = 'ar']) =>
    lookupAppLocalizations(Locale(lang));
