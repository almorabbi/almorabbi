/// Typed views of the «روضة البيت» payloads (MOBILE_API §13).
///
/// Every sentence a parent reads on these screens comes from the server, so
/// the models only shape the JSON; they never make content up. Parsing is
/// lenient on purpose, like the family programs: an unknown strand becomes
/// [KgStrand.other] (the day screen draws a generic card), an unknown field is
/// ignored, and a missing optional one is simply not shown — never a crash on
/// a parent's phone.
///
/// Two things are kept exactly as sent: a story's `scripture.text` and a
/// `challenge.text` (§13.0: render as given, never edit or translate). And one
/// thing is never here at all: Qur'an text. A Qur'an segment carries a
/// surah/ayah reference only; the app's own mushaf renders it.
library;

// ── Lenient readers ─────────────────────────────────────────────────────────

String? _str(Object? v) => v is String && v.trim().isNotEmpty ? v : null;
int? _int(Object? v) =>
    v is num ? v.toInt() : (v is String ? int.tryParse(v) : null);
Map<String, dynamic>? _map(Object? v) =>
    v is Map ? Map<String, dynamic>.from(v) : null;
List<Map<String, dynamic>> _maps(Object? v) => v is List
    ? v.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
    : const [];
List<String> _strings(Object? v) =>
    v is List ? v.map(_str).whereType<String>().toList() : const [];
List<int> _ints(Object? v) =>
    v is List ? v.map(_int).whereType<int>().toList() : const [];

// ── Enums ───────────────────────────────────────────────────────────────────

/// A segment's strand. [other] is any id this build does not know.
enum KgStrand {
  quran('quran'),
  faith('faith'),
  habit('habit'),
  arabic('arabic'),
  math('math'),
  science('science'),
  english('english'),
  art('art'),
  assessment('assessment'),
  freePlay('free_play'),
  other('');

  const KgStrand(this.wire);
  final String wire;

  static KgStrand fromWire(Object? v) {
    for (final s in values) {
      if (s != other && s.wire == v) return s;
    }
    return other;
  }
}

/// A check-list mark. No mark at all is `null`, never a fourth value.
enum KgMark {
  mastered('mastered'),
  trying('trying'),
  notYet('not_yet');

  const KgMark(this.wire);
  final String wire;

  static KgMark? fromWire(Object? v) {
    for (final m in values) {
      if (m.wire == v) return m;
    }
    return null;
  }
}

/// Where the child stands on one outcome. Anything unknown reads as
/// [unrated] — "say so, never a guess" (§13.8).
enum KgOutcomeState {
  unrated,
  inProgress,
  mostly,
  mastered,

  /// Every check-list item of this outcome sits in a level the family has not
  /// worked in: it is not counted, and it is not "not rated yet" either.
  otherLevel;

  static KgOutcomeState fromWire(Object? v) => switch (v) {
    'in_progress' => inProgress,
    'mostly' => mostly,
    'mastered' => mastered,
    'other_level' => otherLevel,
    _ => unrated,
  };
}

// ── 13.1 overview ───────────────────────────────────────────────────────────

/// `{id, title, priority}` — a strand as the programme names it.
class KgStrandInfo {
  const KgStrandInfo({required this.id, this.title});
  final String id;
  final String? title;

  static List<KgStrandInfo> listFrom(Object? v) => [
    for (final j in _maps(v))
      if (_str(j['id']) != null)
        KgStrandInfo(id: j['id'] as String, title: _str(j['title'])),
  ];
}

class KgLevel {
  const KgLevel({
    required this.level,
    this.title,
    this.age,
    this.weeks,
    this.dailyMinutes,
    this.summary,
  });

  final int level;
  final String? title;
  final String? age;
  final int? weeks;
  final int? dailyMinutes;
  final String? summary;

  static List<KgLevel> listFrom(Object? v) => [
    for (final j in _maps(v))
      if (_int(j['level']) != null)
        KgLevel(
          level: _int(j['level'])!,
          title: _str(j['title']),
          age: _str(j['age']),
          weeks: _int(j['weeks']),
          dailyMinutes: _int(j['daily_minutes']),
          summary: _str(j['summary']),
        ),
  ];
}

class KgProgram {
  const KgProgram({
    this.title,
    this.subtitle,
    this.description,
    this.disclaimer,
    this.howTo = const [],
    this.levels = const [],
    this.strands = const [],
  });

  final String? title;
  final String? subtitle;
  final String? description;

  /// Unofficial, no accreditation, does not replace school — shown on the
  /// programme's first screen, always (§13.0).
  final String? disclaimer;
  final List<String> howTo;
  final List<KgLevel> levels;
  final List<KgStrandInfo> strands;

  KgLevel? levelOf(int level) {
    for (final l in levels) {
      if (l.level == level) return l;
    }
    return null;
  }

  factory KgProgram.fromJson(Map<String, dynamic>? j) => KgProgram(
    title: _str(j?['title']),
    subtitle: _str(j?['subtitle']),
    description: _str(j?['description']),
    disclaimer: _str(j?['disclaimer']),
    howTo: _strings(j?['how_to']),
    levels: KgLevel.listFrom(j?['levels']),
    strands: KgStrandInfo.listFrom(j?['strands']),
  );
}

/// One of the 72 weeks as the overview lists it.
class KgWeekSummary {
  const KgWeekSummary({
    required this.id,
    required this.level,
    required this.week,
    this.unit,
    this.kind,
    this.title,
    this.available = false,
    this.daysDone = const [],
    this.complete = false,
    this.assessed = false,
  });

  final String id;
  final int level;
  final int week;
  final int? unit;

  /// `teach` or `review` (every sixth week).
  final String? kind;
  final String? title;

  /// False for a week not built yet: shown as «قريبًا» and never opened.
  final bool available;
  final List<int> daysDone;
  final bool complete;
  final bool assessed;

  bool get isReview => kind == 'review';

  static List<KgWeekSummary> listFrom(Object? v) => [
    for (final j in _maps(v))
      if (_str(j['id']) != null)
        KgWeekSummary(
          id: j['id'] as String,
          level: _int(j['level']) ?? 0,
          week: _int(j['week']) ?? 0,
          unit: _int(j['unit']),
          kind: _str(j['kind']),
          title: _str(j['title']),
          // Only an explicit `true` opens a week.
          available: j['available'] == true,
          daysDone: _ints(j['days_done']),
          complete: j['complete'] == true,
          assessed: j['assessed'] == true,
        ),
  ];
}

/// `{week_id, day}` — where the child is in the chosen level.
class KgCurrent {
  const KgCurrent({required this.weekId, required this.day});
  final String weekId;
  final int day;

  static KgCurrent? fromJson(Object? v) {
    final j = _map(v);
    final weekId = _str(j?['week_id']);
    final day = _int(j?['day']);
    if (weekId == null || day == null) return null;
    return KgCurrent(weekId: weekId, day: day);
  }
}

class KgOverview {
  const KgOverview({
    required this.program,
    this.childName,
    this.recommended = true,
    this.suggestedLevel,
    this.enrolledLevel,
    this.current,
    this.weeks = const [],
  });

  final KgProgram program;
  final String? childName;

  /// False when the child's age group is not 4–6.
  final bool recommended;

  /// Null when the child has no birth month: the parent picks.
  final int? suggestedLevel;

  /// Null before a level is chosen.
  final int? enrolledLevel;
  final KgCurrent? current;
  final List<KgWeekSummary> weeks;

  bool get enrolled => enrolledLevel != null;

  KgWeekSummary? weekById(String id) {
    for (final w in weeks) {
      if (w.id == id) return w;
    }
    return null;
  }

  factory KgOverview.fromJson(Map<String, dynamic> j) => KgOverview(
    program: KgProgram.fromJson(_map(j['program'])),
    childName: _str(_map(j['child'])?['name']),
    // Absent means "say nothing", not "not for this child".
    recommended: j['recommended'] != false,
    suggestedLevel: _int(j['suggested_level']),
    enrolledLevel: _int(_map(j['enrolment'])?['level']),
    current: KgCurrent.fromJson(j['current']),
    weeks: KgWeekSummary.listFrom(j['weeks']),
  );
}

// ── 13.4 a week ─────────────────────────────────────────────────────────────

/// `{surah, name, from, to}` — a reference, never text.
class KgQuranRef {
  const KgQuranRef({
    required this.surah,
    required this.from,
    required this.to,
    this.name,
  });

  final int surah;
  final int from;
  final int to;
  final String? name;

  static KgQuranRef? fromJson(Object? v) {
    final j = _map(v);
    final surah = _int(j?['surah']);
    if (j == null || surah == null || surah < 1 || surah > 114) return null;
    final from = _int(j['from']) ?? 1;
    final to = _int(j['to']) ?? from;
    return KgQuranRef(
      surah: surah,
      from: from < 1 ? 1 : from,
      to: to < from ? from : to,
      name: _str(j['name']),
    );
  }
}

/// `{surah, name}` — a surah to review.
class KgSurahRef {
  const KgSurahRef({required this.surah, this.name});
  final int surah;
  final String? name;

  static List<KgSurahRef> listFrom(Object? v) => [
    for (final j in _maps(v))
      if ((_int(j['surah']) ?? 0) >= 1 && (_int(j['surah']) ?? 0) <= 114)
        KgSurahRef(surah: _int(j['surah'])!, name: _str(j['name'])),
  ];
}

/// `{text, source, sha256}` — copied verbatim from the app's own stories.
/// [text] is the string exactly as the server sent it.
class KgQuote {
  const KgQuote({required this.text, this.source});
  final String text;
  final String? source;

  static KgQuote? fromJson(Object? v) {
    final j = _map(v);
    final text = j?['text'];
    if (text is! String || text.trim().isEmpty) return null;
    return KgQuote(text: text, source: _str(j?['source']));
  }
}

class KgSegment {
  const KgSegment({
    required this.strand,
    required this.strandId,
    this.index = 0,
    this.mode,
    this.kind,
    this.title,
    this.minutes,
    this.reference,
    this.review = const [],
    this.steps = const [],
    this.materials = const [],
    this.say,
    this.tip,
    this.worksheet,
    this.storyId,
    this.storyTitle,
    this.questions = const [],
    this.scripture,
    this.challenge,
    this.items = const [],
  });

  final KgStrand strand;

  /// The id as sent — kept for a strand this build does not know.
  final String strandId;

  /// Qur'an: `listen_repeat`, `join_recite`, `review_game`, `tasmee`,
  /// `tasmee_all`.
  final String? mode;

  /// Faith: `story`, `challenge`, `retell`.
  final String? kind;
  final String? title;
  final int? minutes;
  final KgQuranRef? reference;
  final List<KgSurahRef> review;
  final List<String> steps;
  final List<String> materials;
  final String? say;
  final String? tip;

  /// A sheet id from `week.worksheets`, when the segment has one.
  final String? worksheet;
  final String? storyId;
  final String? storyTitle;
  final List<String> questions;
  final KgQuote? scripture;
  final KgQuote? challenge;

  /// Assessment: ids from `week.assessment`.
  final List<String> items;

  bool get isTasmee => mode == 'tasmee';
  bool get isTasmeeAll => mode == 'tasmee_all';
  bool get opensStory =>
      storyId != null && (kind == 'story' || kind == 'retell');

  /// Where this segment sits in its day's card as the server lists it. The
  /// compact day and the per-segment ticks name segments by this position, so
  /// it survives showing only some of them.
  final int index;

  static List<KgSegment> listFrom(Object? v) => [
    for (final (i, j) in _maps(v).indexed)
      KgSegment(
        strand: KgStrand.fromWire(j['strand']),
        strandId: _str(j['strand']) ?? '',
        index: i,
        mode: _str(j['mode']),
        kind: _str(j['kind']),
        title: _str(j['title']),
        minutes: _int(j['minutes']),
        reference: KgQuranRef.fromJson(j['ref']),
        review: KgSurahRef.listFrom(j['review']),
        steps: _strings(j['steps']),
        materials: _strings(j['materials']),
        say: _str(j['say']),
        tip: _str(j['tip']),
        worksheet: _str(j['worksheet']),
        storyId: _str(j['story_id']),
        storyTitle: _str(j['story_title']),
        questions: _strings(j['questions']),
        scripture: KgQuote.fromJson(j['scripture']),
        challenge: KgQuote.fromJson(j['challenge']),
        items: _strings(j['items']),
      ),
  ];
}

class KgDay {
  const KgDay({required this.day, this.minutes, this.segments = const []});
  final int day;
  final int? minutes;
  final List<KgSegment> segments;

  /// This day with only the segments at [positions] (their [KgSegment.index]),
  /// in card order — «يوم مضغوط».
  KgDay only(List<int> positions, {int? minutes}) => KgDay(
    day: day,
    minutes: minutes ?? this.minutes,
    segments: [
      for (final s in segments)
        if (positions.contains(s.index)) s,
    ],
  );

  static List<KgDay> listFrom(Object? v) => [
    for (final j in _maps(v))
      if (_int(j['day']) != null)
        KgDay(
          day: _int(j['day'])!,
          minutes: _int(j['minutes']),
          segments: KgSegment.listFrom(j['segments']),
        ),
  ];
}

/// One line of the week's check-list.
class KgAssessmentItem {
  const KgAssessmentItem({
    required this.id,
    required this.text,
    required this.strand,
    required this.strandId,
    this.outcome,
  });

  final String id;
  final String text;
  final KgStrand strand;
  final String strandId;
  final String? outcome;

  static List<KgAssessmentItem> listFrom(Object? v) => [
    for (final j in _maps(v))
      if (_str(j['id']) != null && _str(j['text']) != null)
        KgAssessmentItem(
          id: j['id'] as String,
          text: j['text'] as String,
          strand: KgStrand.fromWire(j['strand']),
          strandId: _str(j['strand']) ?? '',
          outcome: _str(j['outcome']),
        ),
  ];
}

/// `{"<item id>": "mastered" | "trying" | "not_yet"}` — unknown values and
/// nulls are simply "no mark".
Map<String, KgMark> kgMarksFrom(Object? v) {
  final out = <String, KgMark>{};
  if (v is Map) {
    v.forEach((key, value) {
      final mark = KgMark.fromWire(value);
      if (key is String && mark != null) out[key] = mark;
    });
  }
  return out;
}

/// `focus.arabic.text` — a short reading text (level 2) with its
/// comprehension questions.
class KgReadingText {
  const KgReadingText({
    this.title,
    this.sentences = const [],
    this.questions = const [],
  });

  final String? title;
  final List<String> sentences;
  final List<String> questions;

  static KgReadingText? fromJson(Object? v) {
    final j = _map(v);
    if (j == null) return null;
    final text = KgReadingText(
      title: _str(j['title']),
      sentences: _strings(j['sentences']),
      questions: _strings(j['questions']),
    );
    return text.title == null && text.sentences.isEmpty ? null : text;
  }
}

/// One word card from `focus.arabic.word_cards` (§13.4).
///
/// [word] is kept verbatim with its diacritics (never trimmed or edited).
/// [image] and [audio] are repo-relative `docs/kg_home/…` paths, present only
/// when the server verified the asset on disk — absent fields stay null.
class KgWordCard {
  const KgWordCard({
    required this.word,
    this.image,
    this.audio,
    this.pointToBody = false,
  });

  final String word;
  final String? image;
  final String? audio;

  /// True for the 10 body-part words that deliberately carry no picture:
  /// mobile shows «أشِرْ إلى … في جِسْمِك» instead of an image.
  final bool pointToBody;

  bool get hasMedia => image != null || audio != null || pointToBody;

  static List<KgWordCard> listFrom(Object? v) => [
    for (final j in _maps(v))
      if (j['word'] is String && (j['word'] as String).trim().isNotEmpty)
        KgWordCard(
          word: j['word'] as String,
          pointToBody: j['point_to_body'] == true,
          image: j['point_to_body'] == true ? null : _str(j['image']),
          audio: _str(j['audio']),
        ),
  ];
}

/// Optional short letter video from `focus.arabic.letter_video` (§13.4).
///
/// Shown ONLY as a single tile on Day 1 («شاهدوا معًا»), played on tap only,
/// stopping cleanly at the end (no autoplay, no loop, no auto-next).
class KgLetterVideo {
  const KgLetterVideo({
    required this.file,
    this.poster,
    this.durationSeconds,
  });

  final String file;
  final String? poster;
  final int? durationSeconds;

  static KgLetterVideo? fromJson(Object? v) {
    final j = _map(v);
    final file = _str(j?['file']);
    if (file == null) return null;
    final dur = _int(j?['duration_s']);
    return KgLetterVideo(
      file: file,
      poster: _str(j?['poster']),
      durationSeconds: dur != null && dur > 0 ? dur : null,
    );
  }
}

/// `focus.arabic` — «كلمات الأسبوع»: the week's words and, in level 2, its
/// sentences and reading text when it has any (§13.4), plus optional human
/// audio, word cards, and letter video when present in the manifest. Fully
/// vowelled, and kept exactly as sent: a dropped haraka changes what the child
/// reads.
class KgWeekWords {
  const KgWeekWords({
    this.stage,
    this.letter,
    this.letterName,
    this.sound,
    this.words = const [],
    this.sentences = const [],
    this.text,
    this.letterSoundAudio,
    this.letterNameAudio,
    this.wordCards = const [],
    this.letterVideo,
  });

  final String? stage;
  final String? letter;
  final String? letterName;
  final String? sound;
  final List<String> words;
  final List<String> sentences;
  final KgReadingText? text;
  final String? letterSoundAudio;
  final String? letterNameAudio;
  final List<KgWordCard> wordCards;
  final KgLetterVideo? letterVideo;

  bool get isEmpty => words.isEmpty && sentences.isEmpty && text == null;

  bool get hasLetterAudio =>
      letterSoundAudio != null || letterNameAudio != null;

  bool get hasDayContent =>
      !isEmpty ||
      (stage == 'letter' && letter != null) ||
      hasLetterAudio ||
      letterVideo != null;

  /// Word cards for display: uses server `word_cards` when present, otherwise
  /// falls back to plain-text cards from `words` (no images, no audio buttons).
  List<KgWordCard> get displayCards => wordCards.isNotEmpty
      ? wordCards
      : [for (final w in words) KgWordCard(word: w)];

  factory KgWeekWords.fromJson(Map<String, dynamic>? j) => KgWeekWords(
    stage: _str(j?['stage']),
    letter: _str(j?['letter']),
    letterName: _str(j?['name']),
    sound: _str(j?['sound']),
    words: _strings(j?['words']),
    sentences: _strings(j?['sentences']),
    text: KgReadingText.fromJson(j?['text']),
    letterSoundAudio: _str(j?['letter_sound_audio']),
    letterNameAudio: _str(j?['letter_name_audio']),
    wordCards: KgWordCard.listFrom(j?['word_cards']),
    letterVideo: KgLetterVideo.fromJson(j?['letter_video']),
  );
}

/// `focus.math` — optional weekly math focus (`{id, title}`).
class KgMathFocus {
  const KgMathFocus({required this.id, this.title});
  final String id;
  final String? title;

  static KgMathFocus? fromJson(Object? v) {
    final j = _map(v);
    final id = _str(j?['id']);
    if (id == null) return null;
    return KgMathFocus(id: id, title: _str(j?['title']));
  }
}

/// `focus.habit` — optional weekly habit focus (`{id, title}`).
class KgHabitFocus {
  const KgHabitFocus({required this.id, this.title});
  final String id;
  final String? title;

  static KgHabitFocus? fromJson(Object? v) {
    final j = _map(v);
    final id = _str(j?['id']);
    if (id == null) return null;
    return KgHabitFocus(id: id, title: _str(j?['title']));
  }
}

class KgWeek {
  const KgWeek({
    required this.id,
    this.level,
    this.week,
    this.unit,
    this.kind,
    this.title,
    this.parentNote,
    this.prep = const [],
    this.words = const KgWeekWords(),
    this.mathFocus,
    this.habitFocus,
    this.days = const [],
    this.assessment = const [],
  });

  final String id;
  final int? level;
  final int? week;
  final int? unit;
  final String? kind;
  final String? title;
  final String? parentNote;
  final List<String> prep;

  /// From `focus.arabic`; empty for a week with no reading focus (a review
  /// week).
  final KgWeekWords words;

  /// Optional `focus.math` (`{id, title}`).
  final KgMathFocus? mathFocus;

  /// Optional `focus.habit` (`{id, title}`).
  final KgHabitFocus? habitFocus;
  final List<KgDay> days;
  final List<KgAssessmentItem> assessment;

  bool get isReview => kind == 'review';

  KgDay? dayOf(int day) {
    for (final d in days) {
      if (d.day == day) return d;
    }
    return null;
  }

  factory KgWeek.fromJson(Map<String, dynamic>? j, {String fallbackId = ''}) {
    final focus = _map(j?['focus']);
    return KgWeek(
      id: _str(j?['id']) ?? fallbackId,
      level: _int(j?['level']),
      week: _int(j?['week']),
      unit: _int(j?['unit']),
      kind: _str(j?['kind']),
      title: _str(j?['title']),
      parentNote: _str(j?['parent_note']),
      prep: _strings(j?['prep']),
      words: KgWeekWords.fromJson(_map(focus?['arabic'])),
      mathFocus: KgMathFocus.fromJson(focus?['math']),
      habitFocus: KgHabitFocus.fromJson(focus?['habit']),
      days: KgDay.listFrom(j?['days']),
      assessment: KgAssessmentItem.listFrom(j?['assessment']),
    );
  }
}

/// `GET …/kg-home/weeks/{week_id}`: the week, this child's progress in it and
/// where its printable sheets live.
class KgWeekView {
  const KgWeekView({
    required this.week,
    this.daysDone = const [],
    this.complete = false,
    this.marks = const {},
    this.worksheetsUrl,
    this.compact = const {},
    this.compactDays = const [],
    this.segmentsDone = const {},
  });

  final KgWeek week;
  final List<int> daysDone;
  final bool complete;
  final Map<String, KgMark> marks;

  /// Day number → its compact version («يوم مضغوط»): which of the card's own
  /// segments, and how long they take. Empty from a server that has none.
  final Map<int, KgCompactDay> compact;

  /// The days in [daysDone] that were done as the compact day.
  final List<int> compactDays;

  /// Day number → the positions of the segments the parent ticked on that
  /// day's card. Place-markers only: they say nothing about the day being done.
  final Map<int, List<int>> segmentsDone;

  /// [day] as the family did it: its compact version when it was done as the
  /// compact day (so a list of days shows the minutes they spent), else as is.
  KgDay asDone(KgDay day) {
    final plan = compact[day.day];
    if (plan == null || !compactDays.contains(day.day)) return day;
    return day.only(plan.segments, minutes: plan.minutes);
  }

  /// Relative to the API host; null for a review week (nothing to print).
  final String? worksheetsUrl;

  factory KgWeekView.fromJson(Map<String, dynamic> j, {String weekId = ''}) {
    final progress = _map(j['progress']);
    return KgWeekView(
      week: KgWeek.fromJson(_map(j['week']), fallbackId: weekId),
      daysDone: _ints(progress?['days_done']),
      complete: progress?['complete'] == true,
      marks: kgMarksFrom(progress?['assessment']),
      worksheetsUrl: _str(j['worksheets_url']),
      compact: KgCompactDay.byDay(j['compact']),
      compactDays: _ints(progress?['compact_days']),
      segmentsDone: kgSegmentsDoneFrom(progress?['segments_done']),
    );
  }
}

/// `{"<day>": [positions]}` → day number → positions; anything else is dropped.
Map<int, List<int>> kgSegmentsDoneFrom(Object? v) {
  final out = <int, List<int>>{};
  if (v is! Map) return out;
  v.forEach((key, value) {
    final day = _int(key);
    final ticked = _ints(value);
    if (day != null && ticked.isNotEmpty) out[day] = ticked;
  });
  return out;
}

/// `{segments: [positions], minutes}` — the compact version of one day card.
class KgCompactDay {
  const KgCompactDay({this.segments = const [], this.minutes = 0});

  /// Positions in the day's `segments`, in card order.
  final List<int> segments;
  final int minutes;

  static Map<int, KgCompactDay> byDay(Object? v) {
    final out = <int, KgCompactDay>{};
    if (v is! Map) return out;
    v.forEach((key, value) {
      final day = _int(key);
      final j = _map(value);
      if (day == null || j == null) return;
      final segments = _ints(j['segments']);
      if (segments.isEmpty) return;
      out[day] = KgCompactDay(segments: segments, minutes: _int(j['minutes']) ?? 0);
    });
    return out;
  }
}

/// The answer to marking or un-marking a day (§13.5–13.6).
class KgDayResult {
  const KgDayResult({
    this.daysDone = const [],
    this.complete = false,
    this.compactDays = const [],
  });
  final List<int> daysDone;
  final bool complete;
  final List<int> compactDays;

  factory KgDayResult.fromJson(Map<String, dynamic> j) => KgDayResult(
    daysDone: _ints(j['days_done']),
    complete: j['complete'] == true,
    compactDays: _ints(j['compact_days']),
  );
}

// ── 13.8 readiness ──────────────────────────────────────────────────────────

class KgSource {
  const KgSource({required this.label, this.url, this.status});
  final String label;
  final String? url;
  final String? status;

  static List<KgSource> listFrom(Object? v) => [
    for (final j in _maps(v))
      if (_str(j['label']) != null)
        KgSource(
          label: j['label'] as String,
          url: _str(j['url']),
          status: _str(j['status']),
        ),
  ];
}

/// How many of an outcome's check-list items carry each mark — counts of what
/// the parent marked, never a percentage.
class KgItemCounts {
  const KgItemCounts({
    this.mastered = 0,
    this.trying = 0,
    this.notYet = 0,
    this.unrated = 0,
  });

  final int mastered;
  final int trying;
  final int notYet;
  final int unrated;

  int get total => mastered + trying + notYet + unrated;

  factory KgItemCounts.fromJson(Map<String, dynamic>? j) => KgItemCounts(
    mastered: _int(j?['mastered']) ?? 0,
    trying: _int(j?['trying']) ?? 0,
    notYet: _int(j?['not_yet']) ?? 0,
    unrated: _int(j?['unrated']) ?? 0,
  );
}

class KgOutcome {
  const KgOutcome({
    required this.id,
    required this.text,
    required this.strandId,
    this.benchmark,
    this.sources = const [],
    this.items = const KgItemCounts(),
    this.state = KgOutcomeState.unrated,
  });

  final String id;
  final String text;
  final String strandId;
  final String? benchmark;
  final List<KgSource> sources;
  final KgItemCounts items;
  final KgOutcomeState state;

  static List<KgOutcome> listFrom(Object? v) => [
    for (final j in _maps(v))
      if (_str(j['text']) != null)
        KgOutcome(
          id: _str(j['id']) ?? '',
          text: j['text'] as String,
          strandId: _str(j['strand']) ?? '',
          benchmark: _str(j['benchmark']),
          sources: KgSource.listFrom(j['sources']),
          items: KgItemCounts.fromJson(_map(j['items'])),
          state: KgOutcomeState.fromWire(j['state']),
        ),
  ];
}

/// `{mastered, mostly, in_progress, unrated, other_level}` — outcomes per state.
class KgReadinessSummary {
  const KgReadinessSummary({
    this.mastered = 0,
    this.mostly = 0,
    this.inProgress = 0,
    this.unrated = 0,
    this.otherLevel = 0,
  });

  final int mastered;
  final int mostly;
  final int inProgress;
  final int unrated;
  final int otherLevel;

  factory KgReadinessSummary.fromJson(Map<String, dynamic>? j) =>
      KgReadinessSummary(
        mastered: _int(j?['mastered']) ?? 0,
        mostly: _int(j?['mostly']) ?? 0,
        inProgress: _int(j?['in_progress']) ?? 0,
        unrated: _int(j?['unrated']) ?? 0,
        otherLevel: _int(j?['other_level']) ?? 0,
      );
}

/// «جاهزية الصف الأول».
class KgReadiness {
  const KgReadiness({
    this.outcomes = const [],
    this.strands = const [],
    this.summary = const KgReadinessSummary(),
    this.levels = const [],
    this.disclaimer,
  });

  final List<KgOutcome> outcomes;
  final List<KgStrandInfo> strands;
  final KgReadinessSummary summary;

  /// The levels whose check-lists are counted here (the enrolled level, plus
  /// any level that already holds a mark).
  final List<int> levels;
  final String? disclaimer;

  /// The published standards the outcomes were written against, each once, in
  /// order of appearance. The programme's own goals (`status: own`) are not a
  /// standard and are left out: this list sits behind «عن المعايير», never on
  /// an outcome's own tile.
  List<KgSource> get standards {
    final seen = <String>{};
    return [
      for (final o in outcomes)
        for (final s in o.sources)
          if (s.status != 'own' && seen.add(s.label)) s,
    ];
  }

  /// The outcomes under each strand, in the server's strand order; a strand
  /// the `strands` list does not name comes after, in order of appearance.
  List<(String strandId, List<KgOutcome> outcomes)> get byStrand {
    final order = <String>[
      for (final s in strands) s.id,
      for (final o in outcomes)
        if (!strands.any((s) => s.id == o.strandId)) o.strandId,
    ];
    final seen = <String>{};
    return [
      for (final id in order)
        if (seen.add(id) && outcomes.any((o) => o.strandId == id))
          (id, [for (final o in outcomes) if (o.strandId == id) o]),
    ];
  }

  String? strandTitle(String id) {
    for (final s in strands) {
      if (s.id == id) return s.title;
    }
    return null;
  }

  factory KgReadiness.fromJson(Map<String, dynamic> j) => KgReadiness(
    outcomes: KgOutcome.listFrom(j['outcomes']),
    strands: KgStrandInfo.listFrom(j['strands']),
    summary: KgReadinessSummary.fromJson(_map(j['summary'])),
    levels: _ints(j['levels']),
    disclaimer: _str(j['disclaimer']),
  );
}
