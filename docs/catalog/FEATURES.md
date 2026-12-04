# FEATURES — كتالوج قدرات «المربّي الذكي» (almorabbi)

> **الأهم في الكتالوج.** كل قدرة يراها مستخدم (أب/طفل/مراهق) أو مشغّل، بأين تعيش وحالتها **بحسب الأدلة في الشيفرة** (ربط بنقطة دخول؟ مُشار إليها؟ علم بيئي؟) لا بحسب الادّعاء.
> الأساس: `almorabbi/almorabbi` عند **2.0.5+133** (2026-11-26). يشمل تحديثات **منهج 2.0** (إعادة كتابة الـ205 درسًا وتوسيع «موقف بقرار» إلى 42 موقفًا)، وتحميل ومشاركة البودكاست والفيديو والإنفوجراف (`v2.0.5+133`)، وما كان «فجوة» في كتالوج الأرشيف (1.0.75–1.0.81).

**رموز الحالة:** ✅ يعمل ومربوط بنقطة دخول ويحمل اختبارات · 🟡 جزئي/مشروط (علم بيئي مطفأ افتراضيًا، أو مفعّل بخادم/بناء معيّن، أو قدرة بلا نصف) · ⚠️ غير موصول/ميت (شيفرة بلا مستهلك) · ❓ غير مُتحقَّق منه من الشيفرة وحدها (يتوقف على حالة الإنتاج الحيّة).

**ثوابت المنتج** (من `docs/OPS_RUNBOOK.md` §0): مجاني مدى الحياة، بلا إعلانات ولا اشتراكات؛ الرافعة الاقتصادية الوحيدة المسموحة هي خفض التكلفة. «ادعم المربّي» (مشتريات Play استهلاكية بلا مقابل) استثناء مُعلَن ومطفأ افتراضيًا.

---

## أ) المساعد والمحادثة (قلب المنتج)

مسار السؤال (`routers/assistant.py`): دعم القلق الذاتي ← حظر النوايا ← طوارئ ← حارس العقاب البدني ← حارس الفتوى ← تصنيف المجال ← إعادة صياغة ← استرجاع هجين ← LLM ← حواجز السلامة ← تسجيل. تفاصيل المخطط في `01-architecture.md` و`06-ai.md`.

| # | القدرة | ماذا تفعل للمستخدم | أين تعيش | الحالة |
|---|---|---|---|---|
| A1 | سؤال/جواب مؤصَّل ببث (SSE) | الأب يكتب سؤالًا تربويًا فيصله جواب يُبنى من وحدات المعرفة مع مصادر، قطعةً قطعة | `POST /api/assistant/stream` · `assistant.py` · `screens/chat_screen.dart` · `state/chat_notifier.dart` · `api/tg_client.dart` | ✅ |
| A2 | جواب كامل غير بثّي + مسودّة | نفس السلسلة بلا بث (للتقييم/الأدوات) | `POST /api/assistant/query` و`/draft` · `ops/tools/eval_ollama_models.py` يستعمل `/draft` | ✅ |
| A3 | جلسات المحادثة وتاريخها | إنشاء جلسة بتوكن، سرد الجلسات، استعادة التاريخ، لقطة محلية للمحادثة؛ منذ v37 كل توكن يُوسم بنوع سكّه (`mint_kind`) | `routers/chat.py` · `conversation_store.py` · `tg.chat_snapshot` في الجهاز · `POST /api/chat/restore-key` | ✅ |
| A4 | إيقاف الإجابة + إكمال البث بالخلفية | زر إيقاف؛ ترك التطبيق أثناء الإجابة لا يقتلها | `POST /api/chat/sessions/{id}/stop` · `StreamTracker` · `test/chat_background_stream_test.dart` | ✅ |
| A5 | الرد بلغة السؤال (ar/en/fr) | سؤال إنجليزي يُجاب إنجليزيًا (إصلاح 2026-08-21) | `intent_guard.detect_reply_language` · `llm_service` | ✅ |
| A6 | حظر النوايا الضارة، الطوارئ، الإساءة، الاختصارات الحوارية | يمنع الطلبات الخطرة قبل أي نموذج؛ يُصعِّد الطوارئ (أولويّتها فوق الفقه بعد إصلاح C1) | `services/intent_guard.py` (1408 سطرًا) | ✅ |
| A7 | دعم القلق الذاتي للأهل | يردّ برفق حين يتحدث الأب عن نفسه لا عن ابنه | أول مرحلة في `assistant.py` | ✅ |
| A8 | إحالة طبية بدل التشخيص | لا تشخيص ولا وصف أدوية؛ يوجّه لطبيب | `guardrails.is_medical_query/medical_referral_reply` · `policies.v1.yaml` | ✅ |
| A9 | حارس الفتوى/العقيدة | يحجب أسئلة الأحكام برد آمن ويسجّل في `blocked_fiqh_log` | `services/fiqh_guard.py` | ✅ |
| A10 | نيّة فقهية (ظلّي) | يقيس ما *كان* سيُحجب دون إنفاذ | `services/fiqh_intent.py` · `FIQH_INTENT_MODE=shadow` (الافتراضي off؛ الجدول غير موجود في الإنتاج) | 🟡 |
| A11 | حارس العقاب البدني | المربّي لا يوجّه أبدًا للضرب | `services/discipline_guard.py` | ✅ |
| A12 | مصنّف المجالات | يوجّه السؤال لـطبي/سيبراني/تربوي/تنموي/عقيدة/مساعدة-التطبيق؛ «لماذا خلق الله الشر؟» يذهب للعقيدة أولًا (2026-11) | `services/domain_classifier.py` (مسار سريع + كاش + LLM مساعد) · `test_evil_question_routing.py` | ✅ |
| A13 | إعادة صياغة العامّي | «ابني بيعض» → استعلام بحث أفضل (كاش 90 يومًا) | `services/query_rewriter.py` | ✅ |
| A14 | استرجاع هجين | متجه e5 + BM25 + RRF + Cross-Encoder مع فلترة العمر والمجال | `services/retrieval.py` · `bm25_index.py` · `reranker.py` | ✅ |
| A15 | دمج الساقين عبر المجالات | يمنع أن يطغى مجال على آخر في سؤال متعدّد المجالات | `RETRIEVAL_DOMAIN_FUSION` (global افتراضي؛ `per_domain` للتراجع) | ✅ |
| A16 | توجيه الجودة (سحابي/محلي) | أسئلة عالية الخطورة/مركّبة تذهب لنموذج أقوى | `services/tier_router.py` · `CLOUD_TIER_ENABLED` (افتراضي false) | 🟡 |
| A17 | سلسلة LLM بصمّام أمان | DeepSeek أساسي في الإنتاج؛ Ollama (tg-home) احتياطي؛ صمام شهري fail-closed | `ai_gateway.py` · `llm_config.py` · `LLM_PRIMARY_PROVIDER` | ✅ (الإنتاج على deepseek بحسب فحص 2026-08-11) |
| A18 | كاش الإجابات الدلالي | سؤال متكرر يُجاب فورًا بلا استدلال (أول سؤال في الجلسة فقط، TTL 45 يومًا) | `services/answer_cache.py` · `ANSWER_CACHE_ENABLED` (افتراضي false) · تسخين `warm_answer_cache.py` | ❓ (يتوقف على `.env` الإنتاج) |
| A19 | حصة AI يومية عادلة | 20 طلب/جهاز/يوم برفض لطيف «نستكمل غدًا بإذن الله» | `middleware/rate_limit.py` · `AI_DAILY_LIMIT` | ✅ |
| A20 | ميزانية سحابية دائمة | سقف توكنز شهري يُحجَز ويُسوّى لكل محاولة سلكية | `services/cloud_budget.py` · `CLOUD_BUDGET_ENFORCE` (افتراضي off؛ الجداول تُنشأ كسولًا عند أول معاملة دفتر؛ غائبة في الإنتاج بحسب جرد DB_SCHEMA_OWNERS 2026-10-08 (لم يُعاد التحقق الحيّ)؛ المخطط في `04` §3.1) | 🟡 |
| A21 | آيات وتفسير موثّق داخل الجواب | حين يذكر الأب آية، يُجلب تفسيرها الموثّق ويُدمج | `tafsir_service.resolve_ayah_reference/fetch_tafsir` → Tafsir MCP | ✅ |
| A22 | «مخصّص لـ<الاسم>» | الجواب يستعمل ما يعرفه المربّي عن الطفل (بإخفاء الاسم قبل النموذج) | `child_memory.py` · `privacy.py` · `widgets/personalised_chip.dart` · `CHILD_MEMORY_MIN_BUILD` | ✅ |
| A23 | شريط السلامة | لافتة فوق الرد تعتمد على حقول بنيوية فقط (لا على النص) | `widgets/safety_banner.dart` · حقول `AssistantReply` | ✅ |
| A24 | «سأجرّبها مع …» | خطوة واحدة يعد بها الأب من الجواب فتتحوّل لمتابعة | `features/companion/logic/answer_step.dart` · `noor_assistant_test.dart` | ✅ |
| A25 | تقييم الجواب 👍/👎 | يربط التقييم بالجلسة المملوكة للجهاز (إصلاح ملكية 2026-10) | `POST /api/feedback` · `routers/feedback.py` | ✅ |
| A26 | رؤى تربوية | تحليل نمط الطفل/الأسبوع بنص مولّد | `GET /api/insights/parenting` · `parenting_insights_screen.dart` | ✅ |
| A27 | مجال app_help الداخلي | أسئلة «كيف أستعمل التطبيق» تذهب لوحدات مساعدة لا تُكشف للعميل | `test_app_help_routing.py` · `test_app_help_stays_internal.py` | ✅ |
| A28 | نسخ/مشاركة إجابة نور | زرّان تحت الإجابة المكتملة: نسخ نص عادي (بلا Markdown) ومشاركة النص مع رابط التثبيت وكود الدعوة (1.0.76) | `widgets/message_bubble.dart` · `share/share_service.dart` (`plainAnswer`/`shareAnswer`) · `test/answer_share_test.dart` | ✅ |
| A29 | حارس الحديث على الإجابة | قبل أن تصل الإجابة: حديث الصحيحين بلفظه يُكتب تخريجه؛ حديث السنن الأربعة يبقى إن صحّحه أو حسّنه الألباني ومعه درجته؛ ما سوى ذلك (ومنه لفظ منسوب للنبي ﷺ لا أصل له، وآية لا تطابق المصحف) تُحذف جملته. يعمل على `/stream` و`/draft` وما يُكمَل بعد انقطاع؛ والكاش يخزّن النص بعد الحارس | `services/hadith_guard.py` · `ops/data/hadith_others_index.json.gz` (درجات الألباني) · `test_hadith_guard.py` | ✅ (منذ 2026-11-09) |

---

## ب) المنهج والتعلّم

بيانات: `knowledge_base/curriculum/` — **منهج 2.0**: **43 مسارًا · 205 دروس مُعاد كتابتها (ملخّص + «جرّب هذا» + جملة للوالد + أسئلة للمساعد، عربي + إنجليزي متكافئ؛ `approved_by` فارغ لغياب مراجع شرعي بشري) · 220 نصيحة يومية · 42 موقفًا في «موقف بقرار»**، فوق وحدات معرفة عربية وإنجليزية (مُثرَاة من «المكتبة الشاملة» ومُصنَّفة بـ`reference_type` دقيق في `taxonomy.py` و`knowledge_unit.schema.json`). وسائط الدروس خارج git (rsync إلى VPS).

| # | القدرة | ماذا تفعل للمستخدم | أين تعيش | الحالة |
|---|---|---|---|---|
| B1 | المسارات | قائمة مسارات تربوية بفئات عمرية (0-3…16-18 + 2-3 + الحمل) ومجالات | `GET /api/program/paths` · `paths_screen.dart` | ✅ |
| B2 | تفاصيل المسار «درب المسار» | الدروس بترتيب زجزاج مع تقدّم | `GET /program/paths/{id}` · `path_detail_screen.dart` | ✅ |
| B3 | الدرس (منهج 2.0) | قراءة درس ≈5 دقائق بصياغة منهج 2.0 («جرّب هذا» + جملة الوالد + أسئلة المساعد) + تأمّل + شريط الوسائط السريع ظاهر أعلى الدرس (`2.0.5+133`) | `GET /program/lessons/{id}` · `lesson_screen.dart` | ✅ |
| B4 | «الدرس التالي»/متابعة | زر واحد يفتح الدرس الذي عليه الدور (رفع فتح أول درس 39%→54%) | `GET /program/next-lesson` · `TodayFocusCard` | ✅ |
| B5 | بودكاست الدرس + تحميل ومشاركة | مشغّل صوت (410 ملفات فريدة: 205 عربي / 205 إنجليزي) مع حفظ على الجهاز ومشاركة الملف (`2.0.5+133`) | `GET /program/lesson-assets/{id}` · `podcast_player_screen.dart` · `lesson_media_downloader.dart` · `test/lesson_media_download_test.dart` | ✅ |
| B6 | فيديو الدروس والمسارات + تحميل ومشاركة | مشغّل فيديو للمسارات وللدروس المولَّدة بموجات منهج 2.0 (134 ملفًا فريدًا: 74 عربي / 60 إنجليزي) مع حفظ على الجهاز ومشاركة الملف (`2.0.5+133`) | `video_player_screen.dart` · `lesson_media_downloader.dart` · `docs/path_videos` · `docs/lesson_videos` | ✅ |
| B7 | إنفوجراف + تحميل ومشاركة | عرض مكبَّر قابل للتدوير والتنزيل والمشاركة (205 إحالات عربية / 165 إنجليزية في الفهرس)؛ النسخة المنزَّلة فقط تُختم بعلامة التطبيق الحالية (`logo_mark.svg`) في الركن السفلي الأيمن | `infographic_screen.dart` · `infographic_stamp.dart` | ✅ |
| B8 | تقرير + جدول بيانات | تقرير Markdown وجدول CSV للدرس (160 عربي، **0 إنجليزي**) | `report_screen.dart` · `data_table_screen.dart` | 🟡 |
| B9 | بطاقات فلاش + اختبارات | مراجعة تفاعلية لـ165 درسًا | `GET /program/asset-content/{id}` · `flashcards_screen.dart` · `quiz_screen.dart` | ✅ |
| B10 | كويز «اختبر معلوماتك» | أسئلة عشوائية بمؤقّت ونقاط (مواضع الإجابة موزّعة) | `GET /program/quiz` · `quiz_game_screen.dart` · `quiz_data.py` | ✅ |
| B11 | بحث في المنهج | بحث نصّي بالدروس والمسارات والنصائح | `GET /program/search` · `search_screen.dart` | ✅ |
| B12 | تقدّم الدرس | in_progress/completed لكل طفل | `PATCH /program/lessons/{id}/progress` · `lesson_progress` (مفتاح لكل طفل) | ✅ |
| B13 | المفضلة | حفظ دروس ونصائح محليًا | `favorites_*` · `tg.favorites.v1` | ✅ |
| B14 | الشارات | شارات تُحسب من التقدّم ولا تُخزَّن | `program/data/badges.dart` · `badges_screen.dart` | ✅ |
| B15 | ملاحظات التأمّل | ملاحظة لكل درس (محلية) | `features/reflections/` · `tg.reflections.v1` | ✅ |
| B16 | العمل بلا شبكة | نسخة آخر منهج سليمة + شريط «نسخة محفوظة» | `curriculum_cache.dart` · `app_status_banner.dart` | ✅ |
| B18 | المرشد الاستباقي | بطاقة نصيحة مخصّصة لطفل اليوم تتدهور رشيقًا لنصيحة عادية؛ ضغطة خفيفة تُسجَّل | `GET /program/coach-tip` + `POST …/{id}/tap` · `coach_service.py` · `coach_tip_card.dart` · `COACH_TIP_ENABLED` | 🟡 (افتراضي false؛ الإنتاج مفعّل بحسب ذاكرة 2026-06) |
| B19 | تحدّي الطفل الحالي | الأب يحدد تحديًا (عدواني، نوم…) فتتكيّف النصائح | `GET/PUT/DELETE /children/{id}/challenge` · `journey/data/challenges.dart` | ✅ |
| B20 | تقرير شهري | تقرير تقدّم شهري للطفل | `GET /api/program/monthly-report/{child_id}` · `TgClient.fetchMonthlyReport` · `parenting_insights_screen.dart` | ✅ |
| B21 | المحتوى الإنجليزي | 818 سجلًا مختومًا (دروس/وحدات/نصائح/قصص/مسارات) وفق بوابة تكافؤ بنموذجين | `ops/tools/review_en_parity.py` · `curriculum/i18n/en` · `docs/EN_CONTENT_STATUS.md` | ✅ (مراجعة آلية لا بشرية) |
| B22 | 4 ألعاب تعليمية | Data Defender · Emotion Maze · Healthy Hero · Tree of Deeds (Flame) بمستويات وسقف وقت؛ منذ 1.0.78 تظهر الألعاب بالإنجليزية في ركن الطفل أيضًا، ومواضع الإجابة الصحيحة موزّعة في حزم الألعاب (`balance_quiz_answer_positions.py`) | `features/games/` · `games_screen.dart` · `assets/content/games/*.json` (ar+en) | ✅ |
| B23 | مكتبة القصص «رف الحكايات» | رف كتب ليلي برف لكل سلسلة (الأنبياء · السيرة · الحكايات) — 47 قصة؛ الكتاب التالي غير المقروء يواجه القارئ ويتوهّج، ونجمة على المنتهي (1.0.76)؛ وقارئ بصفحات | `story_bookshelf_screen.dart` → `stories/shelf/magic_shelf.dart` · `read_stories.dart` (`tg.stories.finished`) · `story_reader_screen.dart` · `mobile/assets/data/stories(.en).json` · `test/magic_shelf_test.dart` | ✅ |
| B24 | «صورة حيّة» | لوحات القصص القديمة تتحرك (14 قصة) مع تجربة A/B ثابت/متحرك؛ والقصص الـ28 الجديدة لها لوحات ومشاهد (young/older) في `living_picture_catalog.dart`/`story_scene_catalog.dart`، وحُسم وضع الإطلاق بـ`STORY_MOTION_MODE=motion` (`docs/catalog/VISUAL_UNIFICATION_2_0.md`) | `features/stories/living/` · `experiment/` · `POST /api/stories/events` · `STORY_MOTION_MODE` | ✅ |
| B25 | «اسمعها من نور» | سرد صوتي صفحة-صفحة مع تظليل الجملة؛ أرقام الأحاديث بين قوسين تُعرض ولا تُقرأ (`word_cues.unspokenRanges`) | `features/stories/narration/` · `mobile/tool/gen_story_narration.py` | ✅ |
| B26 | روتين النوم | ثلاثة أذكار قبل النوم (لم تعد بوابة إجبارية أمام القصة)؛ مع نطق لاتيني ومعنى إنجليزي لكل ذكر (1.0.78) | `bedtime_routine_screen.dart` | ✅ |
| B27 | مولّد القصص المخصّصة | قصة قيمية بطلها الطفل — تُنفق عملات (توليد ذكاء اصطناعي) | `POST /api/program/story` · `coins/story_screen.dart` · كاش `story_cache` | ✅ (`STORY_AUTH_ENFORCE` مطفأ ⇒ هوية اختيارية) |
| B28 | المصحف + ورد | 114 سورة، ورد يومي، أخذ مكان آخر قراءة | `features/quran/` · `assets/data/quran.json` | ✅ |
| B29 | استماع آية-آية | 4 قرّاء (الحصري، المنشاوي، المعيقلي، الغامدي) من everyayah.com | `quran/models/reciters.dart` | ✅ (تبعية خارجية) |
| B30 | تفسير الآية | ورقة تفسير موثّق عند الضغط على آية | `quran/widgets/tafsir_sheet.dart` · `GET /api/tafsir/{surah}/{ayah}` (+`/nuzool`) | ✅ |
| B31 | تتبّع حفظ القرآن | قائمة 114 سورة لكل طفل؛ وبجانب كل سورة زر «تسميع» (B40) وعدد المواضع التي تحتاج مراجعة | `journey/screens/quran_memorization_screen.dart` | ✅ |
| B32 | أذكار/محتوى الأسرة | 281 عنصرًا (142 آية، 124 نصيحة، 15 حديثًا) تصفّح + إشعار يومي واحد؛ ومعنى إنجليزي ومصدر إنجليزي تحت النص العربي، والبحث يشملهما (1.0.78) | `features/adhkar/` · `assets/content/adhkar/*.json` | ✅ |
| B33 | مسبحة | عدّاد محلي بهدف يُحفظ | `tools/screens/tasbeeh_screen.dart` | ✅ |
| B34 | محوّل هجري↔ميلادي | حساب جدولي محلي | `tools/screens/hijri_converter_screen.dart` | ✅ |
| B35 | بدائل بلا شاشة | أنشطة بديلة يُحال إليها الطفل عند منع الشاشة؛ شرائح العمر مترجمة | `offscreen/offscreen_activities_screen.dart` · `assets/data/offscreen_activities*.json` | ✅ |
| B36 | بحوث قرآنية لغوية (API) | جذور/آيات الجذر/مواضيع/قراءات | `/api/quranic-linguistics/*` · `quranic_linguistics_service.py` (Bahouth MCP) | 🟡 API عام بلا عميل (اختبارات للخدمة لا للراوتر) |
| B38 | «قصص الأنبياء من القرآن» | 20 قصة (10 قصص × young/older): يونس، سليمان والنمل، نوح، إبراهيم والنار، البيت، تابوت موسى، البحر، يوسف، أيوب، زكريا — لا يُقال عن نبي إلا ما قاله القرآن، بلا تصوير أشخاص | سلسلة `anbiya_quran` في `stories.json` · `story_models.dart` (`kAnbiyaSeries`) · `docs/stories/anbiya_*` · حارس `check_anbiya_stories.py` · `/methodology#prophets` | ✅ (بلا مراجع بشري — مُعلَن في المنهجية) |
| B39 | «من السيرة النبوية» (الموسم الثاني) | 8 قصص (4 × young/older): الغار، المسجد، الجذع، أبو عمير — القرآن والصحيحان فقط، والحديث حرفيًا برقمه | سلسلة `sira_sahih` · `kSiraSeries` · `docs/stories/sira_*` · حارس `check_sira_stories.py` · `/methodology#seerah` · `test/seerah_stories_test.dart` | ✅ |
| B40 | «تسميع مع الوالد» | الطفل يقرأ من حفظه والوالد يتابع المصحف ويلمس الكلمة التي تعثّر عندها ويختار النوع (نسيها · زاد · أبدلها · تردّد)؛ خلاصة ثم حفظ، وموعد مراجعة للمواضع؛ بلا احتفال ولا عملات | `journey/screens/tasmee_screen.dart` · `journey/data/tasmee_store.dart` (محلي) · `docs/TASMEE_WITH_PARENT.md` | ✅ (1.0.81) |
| B41 | فوازير نور العائلية وفوازير قناديل رمضان | 16 فزورة ورق مقصوص طوال العام + 30 فزورة موسمية لليالي رمضان ثنائية اللغة في 4 مهارات ذهنية (الفروق، التفكير الجانبي، التركيب الهندسي، مسار الماء) مع «همسة للمربّي»، وصوت حكواتي اختياري، ونشاط بلا شاشة، وتوهّج قنديل الليلة في رمضان | الألعاب + المزيد + اليوم + بطاقة يوم رمضان | ✅ |
| B42 | «روضة البيت» (روضة منزلية ٤–٦) | برنامج لسنتين يقوده الوالدان: مستويان × 36 أسبوعًا × 5 أيام. بطاقة يوم (قرآن بمرجع يفتح القارئ القائم، قصة من مكتبة التطبيق بنصها الشرعي منسوخًا حرفيًا، عربي، حساب، وخيط دوّار: علوم/إنجليزي/فن)، أوراق عمل مطبوعة مولَّدة بمفاتيحها (منها جدول عادة الأسبوع، وكل ورقة مربوطة بفقرتها بتعليمة مشتقة من مهامها)، «يوم مضغوط» (ثلاث فقرات من بطاقة اليوم نفسها تكفي ليُحسب اليوم)، مربع إنجاز لكل فقرة يحفظ موضع التوقف ولا يحكم على اليوم، وضع الفتح المباشر والأيقونة المختصرة ورابط `/kg`، تقييم أسبوعي بثلاث علامات، و«جاهزية الصف الأول» بثلاثين مخرجًا لكلٍّ بنوده، تُعدّ لمستوى الطفل فقط ومصادرها مطويّة تحت «عن المعايير». غير رسمي بتنويه ظاهر؛ لا عملات ولا سلاسل؛ الطفل ليس على الشاشة وسياسة سطحه لم تتغيّر | `routers/kg_home.py` · `services/kg_home.py` · `services/kg_sheets.py` · `GET /print/kg/{week_id}` · `knowledge_base/curriculum/kg_home/` · `mobile/lib/features/kg_home/` · `docs/KG_HOME.md` · MOBILE_API §13 · `test_kg_home*.py` | ✅ (2.1.0؛ خلف `KG_HOME_ENABLED` ومفعَّل في الإنتاج؛ 637 أصلًا صوتيًا وبصريًا وفيديو معتمدًا؛ عربي أولًا) |

---

## ج) الأطفال ووضع الطفل (سطح الطفل)

| # | القدرة | ماذا تفعل للمستخدم | أين تعيش | الحالة |
|---|---|---|---|---|
| C1 | ملفات أطفال متعدّدة | إضافة/تعديل/حذف/تبديل الطفل النشط، أفاتار | `children.py` · `children_list_screen.dart` · `add/edit_child_screen.dart` | ✅ |
| C2 | تصفير التقدّم/حذف الطفل | يمسح كل ما يخص الطفل (P3 review) | `DELETE /children/{id}[/progress]` | ✅ |
| C3 | شهر الميلاد الاختياري | يضبط توقيت المراحل دون يوم، مع خيار سريع في التهيئة وحساب ديناميكي لـ`effective_age_group` بالخادم والعميل | `widgets/birth_month_field.dart` · `onboarding_screen.dart` · `programs_common.effective_age_group` · `child_profiles.birth_month` | ✅ |
| C4 | «حِساب اليوم» (0–6) | تسجيل رضاعة/نوم/حفاض + ملخّص | `daily_routine.py` · `daily_routine_screen.dart` | ✅ |
| C5 | «ميزان العادات» (7–18) | عادات حسب العمر + قوالب مخصّصة + سلسلة + شريط 7 أيام | `value_tracking.py` · `habit_templates.py` · `habit_customize_screen.dart` | ✅ |
| C6 | وضع الطفل + PIN | يسلّم الأب الجهاز لطفل في واجهة بسيطة؛ الخروج بـPIN محلي | `routine/screens/child_mode_lock_screen.dart` · `child_mode_secure_storage.dart` | ✅ |
| C7 | ميزانية وقت الشاشة (خادم) | حدّ يومي يُحسب من النبض لا من ساعة الجهاز، مع أرضية 24 ساعة | `services/child_budget.py` · `POST /value-tracking/child-mode/{heartbeat,session-end}` | ✅ (`CHILD_SURFACE_ENABLED` مفتاح قتل) |
| C8 | بوابة العمر للأسطح | أي أسطح يراها كل فئة عمرية — يُنفَّذ بالخادم وتُطابقه نسخة العميل | `guardrails/child_surface.v1.yaml` · `child_surface_policy.dart` | ✅ |
| C9 | باب التسليم + شاشة العودة | مكان واحد يسلّم فيه الأب الجهاز وينتهي عنده كل سطح | `features/handover/` | ✅ |
| C10 | ركن الطفل | مشهد ورق مقصوص: قصة وحدة ولعبة واحدة اليوم + «شمعة وقتك» | `features/child_corner/` | ✅ |
| C11 | بطاقة المهمة بعيدًا عن الشاشة | 60 ثانية شاشة مقابل 15 دقيقة نشاط؛ لا تكرار 3 أسابيع؛ بطاقة واحدة اليوم | `child_missions.py` · `missions/child_mission_screen.dart` · `curriculum/missions/*.json` | ✅ |
| C12 | تأكيد المساء + كلمة طيبة | الأب يؤكد مهام الطفل مرة واحدة مساءً ويرسل كلمة طيبة | `missions/pending_missions_screen.dart` · `GET/POST /children/missions/{pending,confirm}` · `praise_header.dart` | ✅ |
| C13 | ملخّص المساء | إشعار واحد 21:00 للأب | `services/mission_digest.py` (في حلقة `main.py`) | ✅ |
| C14 | الاتفاقية الأسرية للإعلام | بنود مزدوجة أهل/طفل، توقيع لكل بند ثم لكل شخص، تصدير كصورة | `family_agreement.py` · `features/agreement/` · `AGREEMENT_REQUIRED` (إلزامها مطفأ) | 🟡 (موجودة، وإلزام التوقيع مطفأ) |
| C15 | رخصة الإنترنت (مستوى 1) | مواقف تدريبية (غريب على الإنترنت…) ثم «حديث الأسرة» ثم منح (لا صلاحية فعلية) | `child_license.py` · `features/license/` · `curriculum/license/*.json` · إشعار `license_alert` | ✅ |
| C16 | صفحة المراهق عبر QR | الأب يولّد رمزًا (120ث، مرة واحدة) فيفتح المراهق صفحة ويب بلا تطبيق | `child_mode_web.py` · `backend/static/child_mode/` · `child_web_claims` | ✅ (إصلاح `?claim=` 2026-10-18) |
| C17 | يوم الأب/يوم الطفل | ما يراه الأب عن اليوم (شاشة ≠ استماع كصفّين) | `features/parent_day/` · `GET /children/{id}/today` | ✅ |
| C18 | استماع بشاشة مطفأة | تشغيل صوت دون شاشة (يحلّ التوتر بين وقت الشاشة والاستماع) | `features/screen_off/` | 🟡 يتوقف عند خلفية Android (مقصود بعد سحب `just_audio_background`) |
| C19 | تسجيل صوت الأب لقصة | يسجّل الأب قصة بصوته ويحتفظ بها على الجهاز | `screen_off/record_narration_screen.dart` · `narration_store.dart` | ✅ |
| C20 | «مهمة اليوم» للوالد بلا تسليم الجهاز | صف في «اليوم»: أخبر طفلك بالمهمة، وعلّم عليها حين يُنجزها، مع كلمة طيبة اختيارية يقرؤها لاحقًا؛ العرض لا يكتب صفًّا، وصف الطفل نفسه له الأولوية | `GET /children/{id}/mission/today` · `POST …/mission/today/done` · `missions/today_mission_row.dart` | ✅ (1.0.80) |

---

## د) برامج الأسرة والمرافقة («نور والقناديل»)

| # | القدرة | ماذا تفعل للمستخدم | أين تعيش | الحالة |
|---|---|---|---|---|
| D1 | «نور يتذكّر» | جملة واحدة حقيقية كل فتحة من بيانات الأسرة (مهمة تنتظر، متابعة، مناسبة) بعقل حتمي | `features/companion/` · `companion_brain.dart` | ✅ |
| D2 | درب اليوم + سماء | ثلاث محطات تحت سماء تتغيّر مع الوقت (فجر/نهار/مغرب/ليل) | `home/widgets/today_road.dart` · `sky_band.dart` | ✅ |
| D3 | قناديل الأسبوع | قنديل يُضاء لكل فعل تربوي حقيقي (عدّاد صادق، لا «فاتك») + ورقة الأفعال | `GET /api/family/week` · `family_actions.py` · `features/lanterns/` | ✅ |
| D4 | حصاد الجمعة | بطاقة نور الجمعة تُشارَك كصورة | `lanterns/widgets/friday_harvest.dart` | ✅ |
| D5 | درب الأسرة + «على الأفق» | طريق الأسرة مع الطفل والبوابات القادمة وما أضأتموه | `features/family_road/` | ✅ |
| D6 | المتابعات «جرّبت النصيحة؟» | سؤال متابعة مسائي 19:00 بتوقيت الأسرة + «ذكّرني غدًا»؛ المصدر `lesson` أو `mawqif` (D21) | `followups` · `followup_push.py` · `child_memory/widgets/followup_sheet.dart` | ✅ |
| D7 | خطة الأسبوع | تركيز واحد + 3 أفعال + عمل عبادة، علامات إنجاز؛ منذ 1.0.80 الأفعال الثلاثة تُعلَّم بضغطة واحدة والبطاقة مطويّة (ومع شريط الملخّص المطوي `summaryCollapsed` على الرئيسية المبسّطة يتعطّل كشف يوم الاثنين التلقائي عمدًا حتى يضغط الوالد)، مع لحظة «اكتمل الأسبوع» بلا عملات | `GET /children/{id}/weekly-plan` · `PUT`/`DELETE /children/{id}/weekly-plan/marks` · `weekly_plan.py` · `today_weekly_plan_card.dart` | ✅ |
| D8 | ذاكرة الطفل | حقائق عن الطفل يعدّلها الأب ويحذفها؛ مفتاح تشغيل/إيقاف للجهاز | `child_memory.py` · `child_memory_screen.dart` · `memory_switch_tile.dart` | ✅ (يتطلب إثبات الجهاز) |
| D9 | «رمضان العائلة» والموسم المتكامل 2.0 | برنامج رمضان ٣٠ يومًا + عشر الاستقبال في شعبان (١٠ محطات على الرئيسية وشاشة رمضان) + التناغم القنديلي المشترك بين الأب والأم عبر `origin_hash` + فوازير القناديل الـ ٣٠ + حكواتي قبل المدفع (٥ حكايات بلا شاشة) و١٠ كبسولات للمربّي الصائم + وصية العشر لشوال + عيدية العائلة الورقية الخالية من الأسماء | `ramadan_program.py` · `ramadan_companion.*.json` · `features/programs/` · `shaban_welcome_card.dart` · `ramadan_audio_shelf.dart` · `eid_greeting_card.dart` | ✅ (الموعد الصلب ≈ 8 فبراير 2027) |
| D10 | سلّم الصيام | تدرّج صيام الطفل مع إرشاد سلامة ظاهر دائمًا | `fasting_ladder_screen.dart` · `ramadan_fasting` | ✅ |
| D11 | رحلة الصلاة | مراحل تدريب الطفل على الصلاة بمهام يومية (بلا عقاب ولا رجوع مُسجَّل) | `prayer_journey.py` · `prayer_journey_screen.dart` · `child_prayer_card.dart` | ✅ |
| D12 | المراحل الاستباقية | «ابنك هيكمّل ٧ سنين الشهر الجاي» + إشعار قبل شهر 20:00 | `milestones.py` · `milestone_push.py` · `milestones_screen.dart` | 🟡 الإشعار مشروط بـ`MILESTONES_MIN_BUILD` (غير مضبوط افتراضيًا) |
| D13 | لحظة العيد + لحظة اكتمال البدر + لحظة مرحلة الصلاة | لحظات احتفال هادئة | `eid_moment.dart` · `full_moon_moment.dart` · `prayer_stage_moment.dart` | ✅ |
| D14 | رحلة الطفل | سجل معالم روحية محلي لكل طفل (شهادات/صور شارات) | `features/journey/` · `tg.journey.v1` | ✅ |
| D15 | العملات والعهود والشارات الحصرية | عملة محلية؛ العهد = مكافأة واقعية يتفق عليها الأهل خارج الشاشة؛ الشارات تُكتسب لا تُشترى | `features/coins/` | ✅ |
| D16 | هدية اليوم + احتفالات | لحظة فرح عند أول درس/شارة/عملة بمستويين صوتًا | `daily_gift_moment.dart` · `celebration_overlay.dart` | ✅ |
| D17 | جولة أول تشغيل | تسليط ضوء على التبويبات (يدوية) | `features/tour/` | ✅ |
| D18 | التهيئة السريعة | عمر (+ شهر ميلاد اختياري) + اسم الطفل في <90 ثانية، مع تهيئة مسبقة لخطة الأسبوع الأول | `onboarding_screen.dart` (1320) | ✅ |
| D19 | الشاشة الرئيسية «اليوم» حول الطفل (`HomeScreen` + `ChildWeeklyHome`) | تبويب «اليوم» في ٣ محطات هادئة عبر `child_home_v2` (افتراضي الخادم `v2`، تجربة A/B، وكلاسيكي): رأس أسبوع الطفل + شارة أسبوع البداية + المحطة ١ (خطوة اليوم فوق الطية حتى عند 200%، خانة متابعة أو «موقف بقرار»، وشريط ملخّص خطة الأسبوع مطويًّا بـ`summaryCollapsed` مع تعطيل كشف الاثنين التلقائي حتى يضغط الأهل) + المحطة ٢ (مهمة الطفل، الفوازير العائلية، وركن الطفل الآمن) + المحطة ٣ (نداء شهر الميلاد، لافتة حصاد الجمعة، قناديل الأسبوع، وشريط تقدّم هادئ) | `mobile/lib/screens/home_screen.dart` · `features/home/widgets/child_weekly_home.dart` · `features/home/experiment/child_home_experiment.dart` · `child_weekly_home_test.dart` · `today_three_blocks_test.dart` | ✅ |
| D20 | تبويب «المزيد» (`HubScreen`) | فهرس مسطّح مجمَّع بأيقونات لما خارج الحلقة اليومية في 5 مجموعات (الطفل · الألعاب · الإنجازات · المكتبة · المساعدة) و15–17 بطاقة مع زر مساعدة سياقي؛ تُخفى العناصر بحسب العمر/توفّر البرامج وقائمة `hub_hidden_items` من الخادم | `features/hub/screens/hub_screen.dart` · `features/hub/data/hub_catalog.dart` · `widgets/hub_group_card.dart` · `widgets/help_sheet.dart` · `test/hub_catalog_test.dart` | ✅ |
| D21 | «موقف بقرار» | بطاقة في «اليوم» (≈4 دقائق): موقف من يوم الوالد ← ثلاثة ردود معقولة لكلٍّ «الآن» و«بعد ذلك» بلا «إجابة صحيحة» ← دليل شرعي (آية من المصحف أو حديث من الصحيحين) ← خطوة واحدة؛ «سأجرّبها» تفتح متابعة عادية. **42 موقفًا** (7 لكل فئة عمرية من 2-3…16-18، عربي + إنجليزي متكافئ)؛ البطاقة تختفي بلا مواقف أو عند فشل أو خادم قديم أو بعد المرور عليها | `GET /api/program/mawaqif` · `services/mawaqif.py` · `features/mawaqif/` · `curriculum/mawaqif/mawaqif.json` (+en) · `docs/MAWAQIF.md` | ✅ (وُسِّعت إلى 42 موقفًا في 2.0) |

---

## هـ) النمو والتوزيع

| # | القدرة | ماذا تفعل | أين تعيش | الحالة |
|---|---|---|---|---|
| E1 | كود دعوة شخصي + مطالبة | كل أب يدعو بكوده؛ يُحسب «أثر دعوتك» | `routers/referral.py` · `invite_screen.dart` | ✅ |
| E2 | أكواد الحملات | `/go?ref=DA01` (حرفان+رقمان) تُقرأ كحملة وتُسجَّل `campaign#CODE` | `attribution.py` · `ops/data/campaign_codes.md` · OPS_RUNBOOK §6.5 | ✅ |
| E3 | إسناد التثبيت | Play referrer + مطابقة IP خلال 24 ساعة (`via=auto`) | `services/attribution.py` · `referral_service.dart` | ✅ |
| E4 | صفحة الهبوط | عربي/إنجليزي سينمائي، أزرار تنقل `utm_*` إلى Google Play؛ وقسم «أسئلة يسألها الآباء والأمهات» (ستة أسئلة بـ`<details>`، كل جواب يحيل إلى صفحة تثبته) | `routers/web.py` · `frontend/cinematic*.html` | ✅ |
| E5 | صفحات مشاركة الدرس/المسار | `/l/{id}` `/p/{id}` بـOG — بالعربية أو الإنجليزية حسب لغة الزائر (1.0.78، `Vary: Accept-Language`) | `web.py` | ✅ |
| E6 | صفحات SEO + منهجية | أسئلة الألم الشائعة + «منهجيتنا ومصادرنا» على alsaba.cloud؛ والمنهجية تشرح قصص الأنبياء والسيرة (`#prophets`، `#seerah`) | `seo.py` · `methodology.py` | ✅ (عبر وكيل analytics_nginx) |
| E7 | روابط تطبيق Android | `https://tg-api.alsaba.cloud/{go,l,p}` تفتح التطبيق | `.well-known/assetlinks.json` · `deep_link_handler.dart` | ✅ |
| E8 | بطاقات المشاركة | تحويل أي لحظة إلى صورة PNG | `features/share/` | ✅ |
| E9 | بطاقة «ادعُ صديقًا» | تظهر عند لحظات الفخر فقط (سلسلة ≥7 أيام) | `referral/pride_invite_card.dart` | ✅ |
| E10 | «يربّون بثقة معنا» | عدّاد مجتمع عام | `GET /api/stats/community` · `community_proof_card.dart` | 🟡 الرقم منفوخ (يعدّ كل جهاز سجّل طفلًا؛ الإصلاح مؤجّل ≈2026-11-21) |
| E11 | طلب تقييم المتجر | مرة واحدة بعد لحظات إيجابية | `program/data/review_prompt.dart` | ✅ |
| E12 | «الجديد في التحديث» + شاشة إيه الجديد؟ | تُخبر من لديهم التطبيق بما تغيّر (بدل دفع الجميع) | `whats_new/` · `update_splash_screen.dart` | ✅ |
| E13 | التحديث الإجباري | `minimum_build_number` من الخادم؛ تُغلق بوابة التطبيق على بناء أقدم | `GET /api/app-config` · `main.dart ForceUpdateScreen` · `ops/scripts/min_build.sh` | ✅ (الحدّ يُقرَّر بالتعداد) |
| E14 | دفع لطيف للتحديث | إشعار لمن هم تحت بناء معيّن | `ops/scripts/send_update_push.py` | ✅ |
| E15 | روابط «تابعنا» | قنوات التطبيق الرسمية (حسابات المربّي الرسمية؛ YouTube وX مضافان) | `program/widgets/follow_us_row.dart` · `core/social_links.dart` | ✅ |
| E16 | تقارير النمو | حملات، قمع، فجوات معرفة، GA4 cohorts | `ops/scripts/*report*.py` · `scripts/ga4_cohort_report.py` | ✅ |
| E17 | ردود تعليقات Play | مسودات ردود للتعليقات | `scripts/play_reviews.py` · `ops/reports/PLAY_REVIEW_REPLIES.md` | ✅ |
| E18 | بطاقة «نسخة جديدة متاحة» | بطاقة اختيارية قابلة للإغلاق في «اليوم» لمن بناؤه أقدم من آخر بناء — لا جدار إجباري؛ تُغلق مرة لكل بناء | `whats_new/widgets/update_available_card.dart` · `home_screen.dart` · `latest_build_number` في `GET /api/app-config` ← `LATEST_BUILD_NUMBER` | 🟡 (افتراضي 0 = لا تظهر؛ تتوقف على قيمة المتغير في الإنتاج) |
| E19 | إشعارات إعادة التفاعل | أول درس (2–36 ساعة) → اليوم الثاني (18–42 ساعة) → «السلسلة في خطر» (36 ساعة–7 أيام) → «اشتقنا لك» (7–60 يومًا)؛ سقوف لكل غياب وفاصل 7 أيام، بلغة الأسرة (ar/en) — توقف إزعاج الأجهزة المنقطعة (2026-11-06) | `ops/scripts/cron_push_triggers.py` (كرون 17:00 UTC) · `test_cron_push_triggers.py` | ✅ |
| E20 | حزمة رمضان المطبوعة وعدّة القناديل الورقية | 12 ورقة A4 في `/print/ramadan` (`PR01`/`PR02`) + 3 أوراق حرفية في `/print/lantern-craft` (`PR03`/`PR04`: فانوس ثلاثي الأبعاد وخريطة القناديل الـ 30 للثلاجة وبطاقات سفرة الإفطار بالألوان أو لتوفير الحبر) + شاشة تخصيص محلية بأسماء الأطفال دون إرسال أي اسم للخادم (`RamadanPrintKitScreen`) | `GET /print/ramadan` · `GET /print/lantern-craft` · `routers/print_pack.py` · `print_craft_sheets.py` · `ramadan_print_kit_screen.dart` · `frontend/assets/print/` | ✅ |

---

## و) الحساب والخصوصية والأمان

| # | القدرة | ماذا تفعل | أين تعيش | الحالة |
|---|---|---|---|---|
| F1 | هوية مجهولة بجهاز | لا حسابات؛ `device_id` يُمنح جلسة بتوكن مُجزَّأ ينقضي منزلقًا؛ منذ v37 يُسجَّل نوع السكّ (new/proof/restore/bare)، و«العاري» يورَّث | `chat.py` · `conversation_store.py` · `tg_client.dart` | ✅ |
| F2 | إثبات الجهاز (FCM) | تحدّي صامت يثبت أن الجلسة تحمل الهاتف قبل مسارات الذاكرة/الحذف | `device_proof.py` · `core/proof.py` · `device_proof_service.dart` | ✅ (15 مسارًا؛ `SESSION_MINT_ENFORCE` مطفأ افتراضيًا — مع تفعيله يصبح السكّ العاري جهازًا جديدًا فارغًا للبنايات ≥117 و401 لما قبلها) |
| F3 | ربط Google اختياري | «احفظ تقدّمك» — المدخل أُخفي في 1.0.76 (لا عميل OAuth لمفتاح توقيع Play) وعاد في 1.0.77؛ التأكيد يرفض الجلسة «العارية» ويتطلب وصولًا لا رجعة فيه | `identity.py` · `identity_screen.dart` · `identity/identity_entry.dart` (`kGoogleAccountEntryEnabled = true`) · `test/google_account_entry_test.dart` | ✅ |
| F4 | دمج عائلات عبر الأجهزة | دمج عائلة الجهاز القديم في الحساب؛ صار يحترم شواهد الحذف (ما حذفه الوالد لا يعود) ومفتاح ذاكرة الجهاز الهدف | `IDENTITY_CROSS_DEVICE` · `services/merge_tombstones.py` · `ops/tools/bare_mint_readiness.py` (قرار التفعيل) | 🟡 مطفأ (يُفعَّل مع `SESSION_MINT_ENFORCE` بعد أن يقول مقياس الجاهزية ذلك) |
| F5 | إخفاء أسماء الأطفال | تُستبدل بعناصر نائبة قبل أي نص يغادر لنموذج | `services/privacy.py` | ✅ |
| F6 | حذف ذاكرة الأطفال | زر «انسَ كل شيء عن أطفالي» | `DELETE /api/privacy/memory` | ✅ |
| F7 | حذف الحساب داخل التطبيق | حذف كامل + مسح محلي + إنهاء التطبيق (شرط Play) | `DELETE /api/privacy/account?confirm=true` · `account_deletion_screen.dart` · `/delete-account` | ✅ |
| F8 | حذف بالبريد | لمن بلا تطبيق | `ops/scripts/delete_account.py` | ✅ |
| F9 | سياسة الاحتفاظ | تنفيذ يومي: 90 يومًا لسجلات البحث، 45 للكاش، 7 لنقرات الإحالة… | `services/retention.py` (ضمن `cron_push_triggers.py`) | ✅ |
| F10 | إصلاح «توائم الجهاز» | معرّفان لتثبيت واحد (محرّكا Flutter) تُدمج صفوفهما | `device_twins.py` · `ops/tools/repair_device_twins.py` | ✅ |
| F11 | سجل الأجهزة المحذوفة | الحساب المحذوف يبقى محذوفًا | `erased_devices.py` | ✅ |
| F12 | نسخ/استعادة محلي | تصدير واستيراد JSON لبيانات الجهاز | `program/data/backup_service.dart` · settings | ✅ |
| F14 | ادعم المربّي | شراء Play استهلاكي لا يفتح شيئًا + صفحة شفافية بالتكلفة | `donations.py` · `support.py` · `features/support/` | 🟡 `DONATIONS_ENABLED` مطفأ (بانتظار ملف التاجر/المنتجات/حساب خدمة مقيّد) |
| F15 | ملاحظات المستخدم | نص أو صوت (8MB) → تلجرام؛ ردّ تلجرام يصل داخل التطبيق | `feedback.py` · `feedback_screen.dart` · `feedback_replies_section.dart` | ✅ |
| F16 | إشعارات | تسجيل FCM + قنوات + إشعار محلي يومي + تنبيه فقدان التوكن؛ تغيّر التوكن بلا إثبات يُلغي تأكيد روابط Google | `push.py` · `push_service.dart` · `device_alerts.py` | ✅ |
| F17 | مقاييس تشغيل | p95، توكنز/مزوّد، نسبة الكاش، استهلاك الصمام | `GET /api/stats/ops-llm` (`X-Ops-Token`) | ✅ |
| F18 | إرسال إشعار يدوي | لجهاز واحد | `POST /api/admin/send-push` (`X-Admin-Key`) | ✅ |
| F19 | مفتاح الاستعادة | بعد إعادة التثبيت من نسخة أندرويد الاحتياطية يثبت الجهاز هويته بمفتاح `tgr_…` (الخادم يحفظ بصمته فقط) فتعود العائلة دون فتح «السكّ العاري» (1.0.77) | `POST /api/chat/restore-key` · `services/restore_keys.py` · `device_restore_keys` · `tg_client.dart` (`ensureRestoreKey`، ترويسة `X-Device-Restore`) · `backup_rules.xml` · `test_bare_mint_closure.py` · `test/restore_key_test.dart` | ✅ |
| F20 | ترويسات الأمان | كل رد يحمل nosniff و`X-Frame-Options` و`Referrer-Policy` و`Permissions-Policy` وHSTS | `middleware/security_headers.py` · `test_security_headers.py` | ✅ (منذ 2026-11-09) |
| F21 | حساب الأسرة (ربط الوالدَين) | مشاركة بيانات الأطفال والتقدّم والخطط والذاكرة بين هاتفَي الأب والأم برمز دعوة مؤقت (15 دقيقة) من جلسات موثّقة غير عارية؛ يحفظ الاسم المعروض والدور لكل عضو وتأكيدات الحذف المتبادل (مفصول خلفيًا بـ`FAMILY_SHARING_ENABLED` و`SESSION_MINT_ENFORCE`) | `families.py` · `services/families_service.py` · `init_db.py` (v38) · `family_account_screen.dart` · `test_families.py` | 🟡 `FAMILY_SHARING_ENABLED` مطفأ افتراضيًا (يتطلّب `SESSION_MINT_ENFORCE=1` ونشر عميل 1.3) |

---

## ز) خطوط المحتوى والتشغيل (للمشغّل — خارج مسار المستخدم)

| # | القدرة | ما تفعله | أين تعيش | الحالة |
|---|---|---|---|---|
| G1 | حارس سلامة قاعدة المعرفة | يقارن الوحدات ↔ schema ↔ taxonomy ↔ Chroma | `ops/tools/check_kb_integrity.py` · `check.sh` · pre-commit · CI | ✅ |
| G2 | حرّاس المحتوى الشرعي | مطابقة الآيات بالمصحف، الأحاديث بالصحيحين، منع ترجمة القرآن، تغطية كل نص شرعي، أصالة الأذكار؛ وبطاقات «موقف بقرار» سطح محروس (`content_surfaces.py`) | `check_quran_*`, `check_hadith_citations`, `check_scripture_coverage`, `check_adhkar_integrity`, `scripture_scan` | ✅ (لا تُعطَّل self-tests) |
| G3 | بوابة تكافؤ الإنجليزي | ترجمة بنموذج + مراجعة عدائية بنموذج من عائلة أخرى + ختم | `review_en_parity.py` (2545 سطرًا) · `translate_*.py` | ✅ |
| G4 | أمانة الوحدات لمصدرها | يكشف الوحدات المنحرفة عن مصدرها ويحجرها (210 وحدة حُجرت 2026-10-04) | `check_kb_fidelity.py` · `ops/data/kb_fidelity/` | ✅ |
| G5 | تعميق المسارات | دروس مكتوبة من الوحدات بمراجعة عائلة نموذج أخرى | `ops/tools/deepen_paths.py` | ✅ |
| G6 | خط وسائط الدروس وختم النسخ | تحويل الدروس إلى NotebookLM ثم بودكاست/فيديو/إنفوجراف/تقرير/جدول؛ وأداة الختم الصوتي/المرئي `brand_lesson_media.py` ترفض الاستبدال في المكان إلا بعد حفظ الأصل خارج مجلد الخدمة مع التحقق بـSHA-256 (أو الكتابة إلى `--output-dir` منفصل) | `scripts/*podcast*`, `generate_missing_*`, `cron_gen_*.sh`, `lib/nblm_session.sh`, `ops/tools/brand_lesson_media.py`, `backend/tests/test_brand_lesson_media.py` | ✅ (حصص يومية؛ جلسة تنتهي) |
| G7 | مصنع الريلز | قصّ بودكاست/فيديو إلى 9:16 + نشر Buffer؛ ريلز حملة «نور» بـRemotion؛ شارة الركن وبطاقة النهاية بالعلامة الحالية `remotion-reels/public/noor/app_logo_round.png` (لا الشعار القديم — `test_marketing_logo.py`) | `scripts/reel_from_video.py`, `podcast_to_reel.py`, `publish_reels_to_buffer.py`, `remotion-reels/` | ✅ |
| G8 | نشر اجتماعي آلي | نصائح + صور إلى Buffer وقناة تلجرام | `ops/tools/social_media_autoposter.py` | ✅ |
| G9 | رفع Google Play | AAB موقَّع، قائمة المتجر، التحقق والنشر 100%، ردود التعليقات | `scripts/play_upload.py`, `release_play_*.py`, `play_listing_upload.py`, `release-play.yml` | ✅ (`play_upload.py` يرفع مقطّعًا CHUNK_BYTES بعد إصلاح مهلة الحزم الكبيرة) |
| G10 | نشر الباكند | gate→image→deploy على VPS (runner `vps-tg`) مع تراجع تلقائي؛ الصورة `ghcr.io/almorabbi/almorabbi-backend` تُسحب بتوكن المهمة؛ الـgate لا يعمل إلا في `almorabbi/almorabbi` مع `vars.CUTOVER_DONE == true` (مضبوط) | `.github/workflows/deploy.yml` | ✅ |
| G11 | تقارير تلجرام الأسبوعية | داشبورد + قمع + فجوات معرفة؛ الداشبورد يقرأ مقاييس LLM من `127.0.0.1` داخل الحاوية (العنوان العام كان يرد 403 من Cloudflare)، وفيه قسم «مهام الأسرة» | `ops/scripts/weekly_*.py` | ✅ |
| G12 | نسخ احتياطي يومي | sqlite online backup + integrity_check | `ops/scripts/backup_user_data.sh` | ✅ |
| G13 | E2E على المحاكي | رحلات Maestro fresh×14/upgrade×4 + تجربة رمضان + معرض لقطات | `e2e/` · `mobile-e2e.yml` | ✅ |
| G13b | لقطات صفحة المتجر من الـCI | مهمة `listing`: تثبيتان نظيفان (عربي/إنجليزي) يلتقطان شاشات Play السبع بطفل له اسم حقيقي بلغة المجموعة وشهر ميلاد (يُضاف بجوار طفل الاختبار المُعلَّم) وبسؤال مكتوب بلغة المجموعة (عن وقت الشاشة: المجال الوحيد الذي لا تسبق إجابتَه لافتةُ المراجعة)؛ `shot.yaml` يرفض أي لقطة فيها اسم الاختبار أو لافتة «راجع مختصًا» أو كلام بلغة أخرى (`guards.js`)، والمهمة حمراء إن نقصت خانة | `e2e/listing.sh` · `e2e/flows/listing/` · `e2e_tool.py listing-check` · `docs/brand/tools/store_listing.py` | ✅ خارج بوابة الدمج |
| G14 | تقييم جودة الإجابات | مجموعة ذهبية، تقييم نماذج، تقرير CI غير حاجب | `ops/tools/golden_ci.py`, `eval_answers.py`, `build_golden_set.py` | ✅ |
| G15 | ضبط/تقطير نموذج | بيانات QA، Kaggle/Colab LoRA لـcommand-r7b-arabic | `ops/kaggle/`, `ops/colab/`, `ops/tools/push_kaggle_v6_*.py` | ❓ تاريخي (الإنتاج على DeepSeek) |
| G16 | تجارب Chroma 1.x | قياس استدعاء/تشغيل/ترحيل فهرس Chroma 1.x | `ops/tools/chroma_*_probe.py` · workflows `chroma-1x-*` | 🟡 تجارب يدوية (الإنتاج مثبّت على <1) |
| G17 | تشخيص جاهزية وقت التشغيل | تقرير مشفّر يُقرأ فقط | `runtime_readiness_report.py` · `runtime-readiness.yml` | ✅ |
| G19 | حارسا قصص الأنبياء والسيرة | يمنعان الالتزام/الدمج إن خالفت قصة مصادرها: حوار مخترع، اسم/رقم غير موجود، حديث غير حرفي، جملة لم تدعمها عائلتا نماذج | `ops/tools/check_anbiya_stories.py` · `check_sira_stories.py` · `.githooks/pre-commit` · `backend.yml` | ✅ (exit 2 = اختباراته الذاتية) |
| G20 | توثيق المصادر ومراجعة الأمانة للقصص | جلب الآيات/الميسّر/أحاديث الصحيحين إلى `ops/data/{anbiya,sira}/`، ثم حكم جملةً جملة بعائلتين | `anbiya_sources.py` · `sira_sources.py` · `anbiya_fidelity.py` | ✅ يدوي (يحتاج `OLLAMA_API_KEY` للحكم) |
| G21 | مقياس جاهزية إغلاق السكّ العاري | أعداد فقط: أجهزة نشطة بمفتاح استعادة، وجلسات يومية حسب `mint_kind` | `ops/tools/bare_mint_readiness.py` | ✅ يدوي |
| G22 | حارس نسبة الأقوال لأهل العلم | أي «قال فلان» في نص يقرؤه الوالد يحتاج سندًا: كتاب العالم نفسه، أو اسمه في نص المصدر، أو موضعًا مسجَّلًا بالكتاب والصفحة من turath.io. سُحبت به أربع «فتاوى» بلا مصدر | `ops/tools/check_scholar_quotes.py` (`check` على pre-commit وCI بلا شبكة؛ `verify` يدوي) · `ops/data/scholar_quotes/verified.json` | ✅ (منذ 2026-11-09) |
| G23 | فاحص بوابات الترقية إلى 2.0 وجرد الاستعمال (م٠) | فحص القراءة فقط لبوابات 2.0.0 الأربع (عناوين الإنتاج، فعل D7 خلال 4 أسابيع عند N≥150، نسبة مفتاح الاستعادة وقفل الهوية، قدرات `⚠️` في الكتالوج) وجرد استعمال الجداول والانحراف العمري وجاهزية مخطط الأسرة | `ops/scripts/v2_gate_check.py` · `ops/scripts/feature_usage_audit.py` · `backend/tests/test_v2_gate_check.py` · `backend/tests/test_feature_usage_audit.py` | ✅ يدوي |
| G24 | خط محتوى «روضة البيت» وحارسه | تتابع حتمي للسنتين ← بنوك كلمات مشكولة مراجَعة ← مسودات نموذج ← مراجعة نموذج من عائلة أخرى بتصحيحات معنونة ← تركيب ← مدقّق: مرجع القرآن داخل سورته ولا نص قرآني في الملفات، النص الشرعي مطابق لقصة التطبيق ببصمته، كلمات القراءة لا تحمل إلا ما دُرِّس، كل عملية حسابية صحيحة، كل ورقة تُبنى بمفتاحها ومربوطة بفقرة تعليمتها مشتقة من مهامها، كل كلمة حرف تبدأ بصوت أسبوعها، كل مخرج له بند تقييم، لا إملاء في أول وحدة قراءة، ولا عامية ولا شاشة ولا شرعيات بقلم نموذج (١٧ تخريبًا مزروعًا). الأسبوع الذي لم يُراجَع لا يُكتب | `ops/tools/kg_home/` (README) · `ops/data/kg_home/` · `.githooks/pre-commit` · `backend.yml` · `content_surfaces.py` (سطح `kg_home`) · `test_kg_home_content.py` | ✅ (exit 2 = اختباراته الذاتية) |

---

## ملخّص الحالات

- **✅ يعمل:** الأغلبية الساحقة من سطح المنتج (المساعد، المنهج، سطح الطفل، البرامج، النمو، الخصوصية).
- **🟡 مشروط بعلم/نشر:** A10 A16 A20 B8 B18 B36 B42 C14 C18 D12 E10 E18 F4 F14 F21 G16.
- **⚠️ غير موصول/ميت:** لا يوجد — 0 قدرات في الكتالوج (حُذفت B17 وB37 وF13 وG18 ووُصلت B20 في المعلَم 1؛ والملفات الميتة السابقة و`.bak` حُذفت 2026-11-08).
- **❓ يتوقف على الحيّ:** A18 G15 (+ قيم الأعلام الفعلية على VPS).
