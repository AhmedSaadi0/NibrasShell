# خطة: إضافة فحوصات تلقائية عبر GitHub Actions لمشروع NibrasShell

## Context (السياق)

المستودع (Hyprland Lua + Quickshell QML + سكربتات Python/Shell + مثبّت `nibras_installer`) لا يحتوي على مجلد `.github/` إطلاقًا، أي لا توجد CI أو قوالب Issues/PR.

الفحوصات الموجودة فعليًا في الكود، ونتائج تشغيلها الحالية:

| الفحص | ما يغطيه | الحالة الحالية |
|---|---|---|
| `pytest tests -q` | مثبّت NibrasShell (21 اختبارًا) | **19 ناجح، 2 فاشلان** |
| `pytest config/quickshell/tests -q` | `test_system_action_prompt.py` (19 اختبارًا) | ناجح |
| `pytest config/quickshell/scripts/python/tests -q` | `test_m3_matugen_wrapper.py` (10 اختبارات) | ناجح |
| `node config/quickshell/tests/test_markdown.js` | `utils/Markdown.js` (14 اختبارًا) | ناجح |
| `ruff check` (بقواعد `E4,E9,F,I`) | 72 ملف Python | 36 مشكلة (35 قابلة للإصلاح التلقائي) |
| `shellcheck` | 11 سكربت Shell | 10 ملاحظات في 3 ملفات |
| `luac -p` | 8 ملفات Lua | لم يُشغّل محليًا (لا يوجد مترجم Lua مثبت)، متوقع أن ينجح |
| JSON parse + تطابق مفاتيح الترجمة | 79 ملف JSON، `locales.json` (en/ar/cs، 58 مفتاحًا) | سليم ومتطابق |
| `fish --no-execute` | `config/config.fish` و `config/quickshell/run.fish` | ناجح |
| `qmlformat` (parse فقط) | 243 ملف QML | يحتاج Qt 6 حديثًا؛ لم يُشغّل محليًا |

سبب فشل الاختبارين:
1. `tests/test_i18n.py::test_i18n_load_and_msg`: الاختبار يستبدل `i18n.PROJECT_ROOT` لكن `load_languages()` تتجاهله وتقرأ المسار من `__file__`.
2. `tests/test_installer.py::test_update_quickshell`: الاختبار ينشئ مشروعًا وهميًا بدون مجلد `.git`، بينما `update_quickshell()` يتحقق من وجود `.git` ويعود مبكرًا.

ملاحظة مهمة: تشغيل `pytest` على كل المستودع دفعة واحدة يفشل عند التجميع لأن `config/quickshell/scripts/python/ai/config.py` يحجب `nibras_installer/config.py`؛ لذلك يجب تشغيل المجموعات الثلاث منفصلة (كما هي الآن).

## Approach (المقترح)

إضافة ملف CI واحد `.github/workflows/ci.yml` يعمل على `push` و `pull_request` و `workflow_dispatch`، بصلاحية `contents: read` فقط، ويشغّل الفحوصات الموجودة أصلًا في المشروع بدل اختراع أدوات جديدة:

1. **`python`**: Python 3.13، تثبيت `pytest` فقط، ثم تشغيل مجموعات الاختبار الثلاث كل واحدة بأمر مستقل.
2. **`lint`**: `ruff check .` بعد إضافة `ruff.toml` يحدد `select = ["E4", "E9", "F", "I"]` ويستثني `archive` و `graphify-out`، مع إصلاح الـ36 مشكلة الحالية (35 تلقائيًا + إزالة `app` غير المستخدمة في `list_qt_styles.py`). لا نفعّل `ruff format --check` لأن المشروع غير منسق عليه حاليًا.
3. **`shell`**: `shellcheck` على `scripts/*.sh` و `config/quickshell/scripts/*.sh` (إصلاح الـ10 ملاحظات)، و `fish --no-execute` على ملفي fish.
4. **`lua-json`**: `luac5.4 -p hyprland.lua lua/*.lua`، والتحقق من صحة كل ملفات JSON المتتبعة بـ `python3 -m json.tool`، واختبار pytest جديد يضمن تطابق مفاتيح `locales.json` بين en/ar/cs.
5. **`qml`**: فحص syntax فقط لكل ملفات QML باستخدام `qmlformat --ignore-settings` داخل حاوية `archlinux:base` مع `qt6-declarative` (Qt 6.12)؛ `qmlformat` يفشل عند خطأ parse ولا يحتاج استيراد Quickshell. هذا لا يفحص الأنواع/الاستيرادات (qmllint يحتاج حزم Quickshell ويمكن إضافته لاحقًا).

إصلاحات لازمة ليصبح CI أخضر:
- `nibras_installer/modules/i18n.py` + `tests/test_i18n.py`: جعل مسار `locales.json` ثابتًا قابلًا للاستبدال (مثل `LOCALES_PATH`) بدل `PROJECT_ROOT` غير الفعّال، وإزالة `print(PROJECT_ROOT)`.
- `tests/test_installer.py`: إنشاء `(project_root / ".git").mkdir()` داخل اختبار `test_update_quickshell` فقط.
- إصلاح ملاحظات shellcheck (quoting، `declare` منفصل عن الإسناد، فحص exit code مباشرة، دمج redirections) بدون تغيير السلوك.

إضافات GitHub "وغيرها" (اختيارية لكن مُقترحة لمشروع مفتوح المصدر):
- `.github/dependabot.yml`: تحديث أسبوعي لـ GitHub Actions وpip (`config/quickshell/scripts/python/requirements-3.13.txt`).
- قوالب Issues (`bug_report.yml`, `feature_request.yml`, `config.yml` مع روابط الوثائق والديسكورد) و`PULL_REQUEST_TEMPLATE.md` بقائمة فحوصات مختصرة.
- إعدادات يدوية على GitHub: حماية `main` باشتراط نجاح CI، وتفعيل Secret Scanning (مجاني للمستودعات العامة) — لا يمكن وضعها في الملفات.

**الخيار الأصغر (lite):** الاكتفاء بملف `ci.yml` + `ruff.toml` + إصلاح الاختبارين والمشاكل الحالية، وتأجيل job الـQML (حاوية Arch) والقوالب وDependabot.

## Files to modify (الملفات)

إنشاء:
- `.github/workflows/ci.yml`
- `ruff.toml`
- `.github/dependabot.yml` (اختياري)
- `.github/ISSUE_TEMPLATE/bug_report.yml`, `feature_request.yml`, `config.yml` (اختياري)
- `.github/PULL_REQUEST_TEMPLATE.md` (اختياري)

تعديل:
- `nibras_installer/modules/i18n.py`
- `tests/test_i18n.py`
- `tests/test_installer.py`
- `scripts/battery.sh`, `scripts/convert_to_png.sh`, `scripts/save-debug.sh`
- ملفات Python المتأثرة بـ`ruff --fix` (imports غير مرتبة/غير مستخدمة، f-strings، متغيرات غير مستخدمة) في `config/quickshell/scripts/python/` و`nibras_installer/modules/dependencies.py` وملفات الاختبارات.

## Reuse (إعادة الاستخدام)

- مجموعات الاختبار الحالية كما هي: `tests/`, `config/quickshell/tests/`, `config/quickshell/scripts/python/tests/` و`test_markdown.js` — بدون إضافة إطار اختبار جديد.
- `config/quickshell/run.fish`؛ نفس أمر التشغيل الموجود في `run.fish` غير مطلوب، فقط فحص syntax.
- `nibras_installer/data/locales.json` كمصدر اختبار التطابق.
- إمكانات GitHub الأصلية (Actions, Dependabot, Issue forms, Rulesets) بدل إضافة pre-commit أو سكربتات محلية جديدة.

## Steps

- [x] إصلاح `i18n.py` واختباريه، وإضافة اختبار تطابق مفاتيح `locales.json` بين اللغات الثلاث.
- [x] إصلاح `test_update_quickshell` بإنشاء `.git` في المشروع الوهمي.
- [x] إضافة `ruff.toml` وتشغيل `ruff check --fix` ثم إصلاح المتبقي يدويًا حتى يصبح `ruff check .` نظيفًا.
- [x] إصلاح ملاحظات shellcheck العشر في `battery.sh`, `convert_to_png.sh`, `save-debug.sh`.
- [x] إنشاء `.github/workflows/ci.yml` بالوظائف `python`, `lint`, `shell`, `lua-json`, `qml`.
- [x] إضافة `dependabot.yml` وقوالب Issues/PR (إن وافق المستخدم).
- [ ] (يدوي على GitHub بعد الدمج) تفعيل حماية `main` باشتراط CI، وSecret Scanning.

## Verification

محليًا (يجب أن تنجح جميعها):

```bash
pytest tests -q
pytest config/quickshell/tests -q
pytest config/quickshell/scripts/python/tests -q
node config/quickshell/tests/test_markdown.js
ruff check .
shellcheck scripts/*.sh config/quickshell/scripts/*.sh
fish --no-execute config/config.fish config/quickshell/run.fish
luac5.4 -p hyprland.lua lua/*.lua
git ls-files -z '*.json' | xargs -0 -n1 sh -c 'python3 -m json.tool "$1" > /dev/null' _
for f in $(git ls-files '*.qml'); do qmlformat --ignore-settings "$f" > /dev/null || exit 1; done
```

- بعد الدفع: التأكد من نجاح جميع jobs في تبويب Actions على GitHub.
- اختبار سريع بفتح PR تجريبي أو تعديل ملف QML/Shell عمدًا والتأكد من أن CI يفشل كما هو متوقع.

## Known limits (حدود معروفة)

- فحص QML بـ`qmlformat` يكتشف أخطاء syntax فقط، وليس أنواع الخصائص أو الاستيرادات؛ `qmllint` الكامل يحتاج تثبيت Quickshell وحدوده الثقيلة وقد يكون بطيئًا/كثير التحذيرات.
- اختبارات Python لا تختبر تشغيل Quickshell فعليًا (تحتاج Wayland/Hyprland)، ولا تُثبّت متطلبات `requirements-3.13.txt` الثقيلة.
- `ruff` بقواعد `E4,E9,F,I` فقط؛ توسيع القواعد لاحقًا سيتطلب إصلاح 186 ملاحظة (62 `BLE001` وغيرها).
