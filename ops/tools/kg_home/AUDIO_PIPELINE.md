# عدّة صوت «روضة البيت» — الحروف والكلمات العربية

## القاعدة الذهبية (حدّ لا يُكسر)
- **القرآن الكريم:** تلاوة قرّاء حقيقيين فقط عبر قارئ القرآن في التطبيق؛ **ممنوع منعًا باتًّا أي آية أو تلاوة بصوت مولَّد** (`kg_audio_kit.py` يرفض أي نص فيه `﴿...﴾` أو رصدته بوابة `scripture_scan`).
- **الحروف والكلمات العربية:** يُستخدم صوت واحد ثابت هو نفس صوت راوي القصص المعتمد في التطبيق (`gemini-3.8-flash-tts` / الصوت `Algieba`، المثبت في `mobile/tool/gen_story_narration.py`) بنبرة هادئة وبطيئة، أو تسجيل بشري اختياري (`source: "human"` + كود مسجِّل محايد `reciter-01` بلا أسماء أشخاص).

## نطاق القائمة (`kg_audio_kit.py inventory`)
1. **أصوات الحروف الـ28 وأسماؤها (١٤٠ مقطعًا):** لكل حرف خمسة مقاطع: الفتحة (`بَ`)، الضمة (`بُ`)، الكسرة (`بِ`)، السكون (`بْ` بصيغة القاعدة النورانية `أَبْ`)، واسم الحرف (`بَاءْ`).
2. **كلمات البنك النهائي:** جميع كلمات `ops/data/kg_home/banks/l1_words.json` (١١٢ كلمة)، ومع خيار `--include-l2` تُضاف كلمات القراءة الفريدة من `l2_reading.json` (٢٢٩ كلمة إضافية = ٣٤١ كلمة إجمالًا).

## دورة الإنتاج والاعتماد الأذني
1. **عيّنة أولى قبل أي توليد بالجملة:** `--pilot` يولّد ٢١ مقطعًا (`ب، م، ع` × ٥ + كلمتان لكل حرف) تُرسل للمراجعة الأذنية مقطعًا مقطعًا مع نصها المشكول. **لا يبدأ أي توليد بالجملة إلا بعد اعتماد العيّنة الأولى، وعلى نفس الصوت والسرعة المعتمَدين.**
2. **المعالجة الصوتية الإلزامية (`process`):**
   - قص الصمت من البداية والنهاية (`-45 dB`) مع إبقاء هامش `80 ms` قبل و`200 ms` بعد حتى لا يُبتر الحرف ويبقى المقطع القصير أعلى من نافذة قياس `EBU R128`.
   - ضبط الجهارة بتمريرتَي `loudnorm` إلى **`-16 LUFS`** وسقف قمة حقيقية **`-2 dBFS`**.
   - التشفير إلى AAC أحادي (`96 kbps`, `.m4a`, `+faststart`) وحساب البصمة `sha256`.
3. **بوابة القبول الأذني المربوطة بسجل جامع تليجرام (التفريغ الآلي لا يكفي لأن الحركات لا تُضبط آليًا):**
   - **ممنوع تسجيل قبول `approve` من سطر الأوامر وحده (`record-decision --decision approve` مرفوض).**
   - تُقرأ القرارات حصرًا عبر `sync-decisions` من سجل جامع تليجرام (`--collector-log`) مطابَقًا مع `telegram_sent.json` (`--sent-map`) ومعرّف محادثة المراجع (`--reviewer-chat-id`):
     - في عيّنة الـ٢١ الأولى: ردّ المراجع (`reply_to_message_id == message_id` المقطع) بـ«تمام» يعتمد المقطع (`approval_card_id` = رقم رسالة ردّ المراجع، `approved_on` = تاريخها)، وردّ «لا + السبب» يرفضه. أي رد غير واضح يبقى معلَّقًا في `clarification_needed` ويُستوضح عنه ولا يُؤوَّل أبدًا.
     - ابتداءً من الدفعة التالية: يُرسل كل مقطع عبر `send-review-batch` بزراري `✅ قبول` و`❌ رفض` (`inline keyboard`)، وتُسجَّل الضغطة بالربط نفسه على `message_id` المقطع.
   - عند الترقية (`register-approved`) والتحقق (`verify` و`check_kg_home.py --approval-log`) يُرفض أي مقطع `tts` لا يطابق ردًا أو ضغطة موثَّقة في سجل جامع تليجرام.
4. **سقف الإعادة عند الرفض:** يُعاد توليد المقطع المرفوض **مرتين كحد أقصى** بصياغة مختلفة (`3` محاولات إجمالًا)؛ وإن رُفض بعدها ينتقل تلقائيًا إلى قائمة `text_only_list` ويبقى في التطبيق نصًّا بلا صوت.
5. **قناة صوت فيديو الحرف:** لا يجوز إدراج أي صوت في فيديو حرف إلا من المقاطع المعتمدة المسجَّلة في `manifest.json` نفسها.

## أوامر سريعة
```bash
# قائمة المقاطع (الكاملة أو العيّنة الأولى)
python3 ops/tools/kg_home/kg_audio_kit.py inventory --pilot
python3 ops/tools/kg_home/kg_audio_kit.py inventory --include-l2 --out /tmp/kg_audio_inventory.json

# معالجة ملف خام واحد (بلا شبكة)
python3 ops/tools/kg_home/kg_audio_kit.py process raw.wav out.m4a

# إرسال دفعة مراجعة بزراري قبول/رفض (من الدفعة التالية)
python3 ops/tools/kg_home/kg_audio_kit.py send-review-batch --state /tmp/state.json --sent-map /tmp/telegram_sent.json

# مزامنة قرارات المراجع الفعلية من سجل جامع تليجرام فقط
python3 ops/tools/kg_home/kg_audio_kit.py sync-decisions --state /tmp/state.json \
  --collector-log /tmp/tg_events.jsonl --sent-map /tmp/telegram_sent.json --reviewer-chat-id "$KG_REVIEWER_CHAT_ID"

# ترقية المقاطع المقبولة أذنيًا فقط (مع التحقق من سجل تليجرام) ثم الفحص الشامل
python3 ops/tools/kg_home/kg_audio_kit.py register-approved --state /tmp/state.json \
  --collector-log /tmp/tg_events.jsonl --sent-map /tmp/telegram_sent.json --reviewer-chat-id "$KG_REVIEWER_CHAT_ID" --copy
python3 ops/tools/kg_home/kg_audio_kit.py verify \
  --collector-log /tmp/tg_events.jsonl --sent-map /tmp/telegram_sent.json --reviewer-chat-id "$KG_REVIEWER_CHAT_ID"
```
