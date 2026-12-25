// Terms & Conditions and Privacy Policy. Version 2 (24 Dec 2026): DRAFT for the owner and a lawyer to review
// before launch. Written from how Dars works in the code today (recording mig 055, AI report ai-lesson-draft,
// AI assistant mig 056, participation meter batch 10, workspace batch 9/11, refunds, deletion round E).
// Version 1 (Nov 2026) is what users accepted so far. When version 2 is approved, remove legalDraft below and raise
// "terms_version" to 2 in the admin Settings: every user is then asked to accept again (Round E4, already built).
import type { Lang } from './i18n';

export type LegalDoc = { t: string; intro: string; s: { h: string; p: string[] }[] };
export type LegalKey = 'terms' | 'privacy';

export const legalVersion = 2;
export const legalUpdated = { ar: 'ديسمبر 2026', en: 'December 2026' };
/** True while the text waits for the owner's and a lawyer's review: the pages show a DRAFT banner. */
export const legalDraft = true;

export const legal: Record<Lang, Record<LegalKey, LegalDoc>> = {
  ar: {
    terms: {
      t: 'الشروط والأحكام',
      intro: 'تنظم هذه الشروط استخدامك لتطبيق وموقع "درس" (المنصة) التي تربط الطلاب وأولياء الأمور بمدرسين خصوصيين. بإنشاء حساب أو استخدام المنصة فأنت توافق عليها وعلى سياسة الخصوصية.',
      s: [
        { h: '1. الحسابات والحد الأدنى للعمر', p: [
          'يجب أن تكون المعلومات التي تقدمها صحيحة، ومنها سنة الميلاد التي نسألك عنها عند التسجيل. أنت مسؤول عن حسابك وعن كل ما يتم من خلاله.',
          'الحد الأدنى لإنشاء حساب طالب هو 13 سنة. يرفض النظام إنشاء حساب لمن هو أصغر من ذلك.',
          'الطلاب دون 13 سنة يستخدمون المنصة فقط من خلال حساب ولي أمر يضيفهم كأطفال ويحجز لهم.',
          'الطلاب من 13 إلى 17 سنة يحتاجون موافقة ولي الأمر (برمز ربط) قبل الحجز أو المراسلة أو طلب المساعدة الفورية، ويستطيع ولي الأمر المرتبط رؤية دروسهم ومحادثاتهم وواجباتهم.',
          'حسابات المدرسين وأولياء الأمور للبالغين فقط (18 سنة فأكثر).',
          'تُحسب هذه الأعمار من سنة الميلاد فقط (السنة الحالية ناقص سنة الميلاد)، لا من تاريخ الميلاد الكامل.',
        ] },
        { h: '2. المدرسون', p: [
          'يُطلب من المدرس رفع وثيقة هوية وشهادة، ويظهر ملفه للطلاب وعليه علامة "موثّق" بعد مراجعة فريق درس وموافقته فقط.',
          'بعد الاعتماد، تظهر تعديلات الاسم والنبذة والسعر والفيديو بعد مراجعتها.',
          'يلتزم المدرس بقواعد سلوك المدرس التي وافق عليها عند التسجيل، وبمواعيده وسياسة الإلغاء التي حددها.',
          'المدرس يقدّم دروسه بشكل مستقل، ودرس منصة وسيطة للحجز والدفع والتواصل، وليست صاحبة عمل للمدرس ولا طرفاً في محتوى الدرس. المدرس مسؤول عن كل ما يرسله لطلابه، ومنه ما يكتبه بمساعدة الذكاء الاصطناعي.',
        ] },
        { h: '3. الحجز والدفع والعمولة', p: [
          'تتم جميع الحجوزات والمدفوعات داخل المنصة فقط. يُمنع الاتفاق على دروس أو دفعات خارج درس.',
          'يُحسب سعر الدرس من سعر المدرس ومدة الدرس، ويظهر قبل التأكيد.',
          'يُدفع الحجز من رصيدك في درس أولاً، والباقي بتحويل إلى أحد حسابات درس المعروضة في التطبيق (محافظ الهاتف أو البنوك أو شركات الحوالات) مع صورة الإيصال. يراجع فريق درس الإيصال، ولا يتأكد الحجز إلا بعد قبوله. الدفع بالبطاقة غير متاح حالياً.',
          'تحتفظ درس بعمولة من أجر كل درس مقابل خدماتها. يُحجز أجر المدرس عن كل درس مدة قصيرة (48 ساعة حالياً) وطوال أي خلاف حوله، ثم يستطيع المدرس طلب تحويله، ويراجع فريق درس كل طلب تحويل.',
          'الدروس الحضورية للطلاب دون 18 سنة يحجزها ولي الأمر فقط.',
        ] },
        { h: '4. الإلغاء والاسترداد', p: [
          'كل مبلغ مسترد يعود إلى رصيدك في درس، وتستطيع استخدامه في دروس قادمة.',
          'إلغاء المدرس للدرس، أو عدم رده على طلب الحجز في الوقت المحدد: يعود المبلغ كاملاً.',
          'إلغاؤك قبل مهلة الإلغاء التي حددها المدرس، أو خلال الدقائق الأولى بعد الحجز (10 دقائق حالياً): يعود المبلغ كاملاً. الإلغاء المتأخر داخل مهلة المدرس لا يُسترد ويُدفع للمدرس أجره. يعرض التطبيق قبل الإلغاء ما سيعود إليك.',
          'الدرس الأول مع مدرس جديد: إن لم يكن مناسباً لك تستطيع طلب استرداد المبلغ كاملاً خلال 24 ساعة بعده، مرة واحدة مع كل مدرس.',
          'عدم حضور المدرس: أبلغ عنه من التطبيق، ويعود المبلغ كاملاً بعد أن يتحقق فريق درس من أوقات دخول غرفة الدرس.',
          'إذا سجّل المدرس غيابك ولم تكن غائباً، تستطيع الاعتراض خلال 48 ساعة، ويقرر فريق درس بعد التحقق من أوقات الدخول.',
          'الدروس الجماعية: إذا لم يكتمل الحد الأدنى من الطلاب أو ألغى المدرس الدرس، يعود لكل طالب مبلغه كاملاً.',
        ] },
        { h: '5. التواصل والأمان ومراقبة المحادثات', p: [
          'يُمنع تبادل أرقام الهواتف أو البريد الإلكتروني أو حسابات التواصل الاجتماعي أو روابط التواصل الخارجي داخل المنصة.',
          'تُفحص الرسائل وأسئلة المساعدة الفورية وملفات المدرسين والتقييمات وروابط الدروس آلياً بحثاً عن معلومات التواصل. ما يحتويها يُخفى عن الطرف الآخر ويُرسل تنبيه إلى فريق درس الذي قد يقرأ الرسالة ليقرر.',
          'يمكنك الإبلاغ عن محادثة أو حظر أي شخص؛ الحظر يمنع الرسائل والمكالمات بين الطرفين.',
        ] },
        { h: '6. غرفة الدرس والتسجيل', p: [
          'المكالمات الصوتية والمرئية لا تُسجَّل إلا إذا طُلب تسجيل الدرس ووافق عليه الطرفان في كل مرة. يُسجَّل عندها صوت الدرس واللوح فقط، ولا تُسجَّل الصورة (الكاميرا).',
          'للطالب من 13 إلى 17 سنة يلزم أيضاً إذن مسبق من ولي أمره المرتبط. درس الطفل الذي يحجزه ولي الأمر من حسابه يوافق عليه ولي الأمر.',
          'يستطيع مشاهدة التسجيل داخل التطبيق فقط: طالب الدرس وولي أمره المرتبط ومدرس الدرس. يُحذف التسجيل بعد 30 يوماً، ويستطيع أي منهم حذفه قبل ذلك. ميزة التسجيل لا تشمل الدروس الجماعية.',
          'مقياس المشاركة: أثناء الدرس يقيس تطبيق المدرس مدة كلام كل طرف (من مستوى الصوت فقط، دون حفظ الصوت) وما يُكتب على اللوح وفي الملاحظات. يراه المدرس فقط ليحسّن الدرس ويكتب تقريره.',
          'تُحفظ أوقات دخول الدرس وخروجه لحل الخلافات.',
        ] },
        { h: '7. مساحة الطالب والواجبات', p: [
          'تُحفظ ملاحظات كل درس ولوحه وملفاته والواجبات وإجاباتها وملاحظات المدرس عليها وبطاقات المراجعة في مساحة الطالب، ليعود إليها الطالب وولي أمره المرتبط في أي وقت. يرى المدرس ما يخص دروسه هو.',
        ] },
        { h: '8. ميزات الذكاء الاصطناعي', p: [
          'تقرير الدرس بالذكاء الاصطناعي: يستطيع المدرس طلب مسودة لملخص الدرس، يكتبها مزود ذكاء اصطناعي خارجي، ثم يراجعها المدرس ويعدّلها قبل إرسالها. هذه الميزة متوقفة عند الإطلاق.',
          'مساعد الذكاء الاصطناعي للمدرسين: يكتب مسودات خطط دروس وألعاب وواجبات وشروح. لا يصل أي منها إلى الطالب إلا بعد أن يراجعه المدرس ويحفظه ويرسله بنفسه. الطلاب وأولياء الأمور لا يستخدمونه. يعمل فقط عندما يفعّله فريق درس.',
          'قد يخطئ الذكاء الاصطناعي؛ المدرس مسؤول عن مراجعة كل مسودة قبل استخدامها.',
        ] },
        { h: '9. الممنوعات', p: [
          'الإساءة أو التحرش أو التمييز، أو أي محتوى غير لائق، خاصة مع القاصرين.',
          'طلب صور أو معلومات شخصية من الطلاب، أو محاولة التواصل معهم خارج المنصة.',
          'تسجيل الدروس أو تصويرها بوسائل خارج التطبيق دون موافقة الطرف الآخر.',
          'انتحال الشخصية أو تقديم وثائق أو مؤهلات غير صحيحة.',
          'التلاعب بالحجوزات أو المدفوعات أو التقييمات.',
        ] },
        { h: '10. إيقاف الحساب وحذفه', p: [
          'يحق لدرس إيقاف أي حساب يخالف هذه الشروط، مع إبلاغ صاحبه بالسبب حين يكون ذلك ممكناً.',
          'يمكنك حذف حسابك من التطبيق (حسابي ← حذف حسابي). يُحذف بعد 14 يوماً ويمكنك التراجع قبلها بتسجيل الدخول. تبقى سجلات الدروس والمدفوعات بدون بياناتك الشخصية لأغراض المحاسبة، كما توضح سياسة الخصوصية.',
        ] },
        { h: '11. المسؤولية والتعديلات', p: [
          'تبذل درس جهدها لتشغيل المنصة بشكل مستمر وآمن، لكنها لا تضمن خلوها من الأعطال. في حدود ما يسمح به القانون، لا تتجاوز مسؤولية درس تجاه أي مستخدم المبلغ الذي دفعه مقابل الدرس أو الخدمة المعنية، ولا تُسأل عن الأضرار غير المباشرة.',
          'لهذه الشروط رقم نسخة. عند تغييرها نرفع رقم النسخة ويطلب منك التطبيق الموافقة على النسخة الجديدة قبل المتابعة.',
          'القانون المطبق: قوانين الجمهورية العربية السورية، والمحاكم المختصة هي محاكم دمشق.',
          'للتواصل مع ماي توتر درس (My Tutor Dars)، دمشق، سوريا: 3dmotionartist@gmail.com أو ‎+963 958 362 877.',
        ] },
      ],
    },
    privacy: {
      t: 'سياسة الخصوصية',
      intro: 'توضح هذه السياسة البيانات التي تجمعها درس وكيف تستخدمها وتحميها. الجهة المسؤولة عن البيانات: ماي توتر درس (My Tutor Dars)، دمشق، سوريا — 3dmotionartist@gmail.com.',
      s: [
        { h: '1. البيانات التي نجمعها', p: [
          'الحساب: الاسم، رقم الهاتف أو البريد الإلكتروني، نوع الحساب، سنة الميلاد، المرحلة الدراسية والمنهج، المدينة، الصورة الشخصية إن أضفتها.',
          'المدرسون: النبذة والمواد والأسعار وفيديو التعريف (علنية)، ووثيقة الهوية والشهادة والسيرة الذاتية (خاصة: لا يراها إلا المدرس وفريق درس).',
          'الدروس والمدفوعات: الحجوزات، رصيد المحفظة، صور إيصالات التحويل، طلبات تحويل الأرباح.',
          'المحادثات: الرسائل والرسائل الصوتية والصور والملفات وأسئلة المساعدة الفورية.',
          'غرفة الدرس: ملاحظات الدرس واللوح والملفات، الواجبات وإجاباتها، بطاقات المراجعة، أرقام مقياس المشاركة، وتسجيلات الدروس التي وافق عليها الطرفان (الصوت واللوح).',
          'بيانات تقنية: رمز الإشعارات للجهاز، لغة التطبيق، أوقات دخول وخروج الدروس، وعنوان الإنترنت عند طلب خادم المكالمات (للحد من إساءة الاستخدام).',
        ] },
        { h: '2. كيف نستخدمها', p: [
          'تقديم الخدمة: البحث عن مدرس، الحجز، الدفع، المحادثة، المكالمات، الإشعارات والتذكير بالدروس، ومساحة الطالب.',
          'الأمان: فحص آلي للنصوص بحثاً عن معلومات التواصل، ومراجعة الحالات المشتبه بها من فريق درس، والتحقق من وثائق المدرسين.',
          'التحقق من الإيصالات وحل الخلافات (مثل عدم الحضور) والدعم.',
          'لا نستخدم بياناتك للإعلانات ولا نبيعها لأي طرف.',
        ] },
        { h: '3. مراقبة المحادثات وفلتر التواصل', p: [
          'يفحص النظام آلياً نصوص الرسائل وأسئلة المساعدة الفورية وملفات المدرسين والتقييمات وروابط الدروس بحثاً عن أرقام الهواتف والبريد الإلكتروني وروابط التواصل. ما يحتويها يُخفى عن الطرف الآخر.',
          'كل حالة يكتشفها الفلتر تصل كتنبيه إلى فريق درس، الذي قد يقرأ الرسالة المعنية ليقرر. يقرأ الفريق أيضاً المحادثات المُبلّغ عنها.',
          'ولي الأمر المرتبط بطالب من 13 إلى 17 سنة يستطيع قراءة محادثاته دون الكتابة فيها.',
        ] },
        { h: '4. تسجيل الدروس', p: [
          'لا يُسجَّل أي درس إلا بموافقة المدرس والطالب على هذا الدرس بالذات، ولطالب من 13 إلى 17 سنة بإذن ولي أمره المرتبط أيضاً.',
          'يُحفظ صوت الدرس واللوح فقط، في تخزين غير علني، ولا يشاهده إلا طالب الدرس وولي أمره المرتبط ومدرسه، داخل التطبيق.',
          'يُحذف التسجيل نهائياً بعد 30 يوماً، ويستطيع أي منهم حذفه قبل ذلك. قد يحذف فريق درس تسجيلاً مخالفاً.',
        ] },
        { h: '5. مقياس المشاركة', p: [
          'أثناء الدرس يقيس تطبيق المدرس مستوى صوت كل طرف كل ثانية ليحسب مدة الكلام، ويعدّ ما يُكتب على اللوح وفي الملاحظات. لا يُحفظ الصوت نفسه، بل الأرقام فقط.',
          'يرى الأرقام مدرس الدرس فقط، وتُستخدم في تقرير الدرس.',
        ] },
        { h: '6. الذكاء الاصطناعي', p: [
          'تقرير الدرس (متوقف عند الإطلاق): عند طلب المدرس، يُرسل إلى مزود الذكاء الاصطناعي (Google Gemini حالياً) محتوى الدرس فقط: المادة والمرحلة والمدة وأرقام المشاركة والملاحظات والخطة ونقاط المدرس، بعد حذف الأسماء وأرقام الهواتف والبريد والروابط.',
          'مساعد المدرسين: يُرسل طلب المدرس إلى مزود ذكاء اصطناعي (Google Gemini أو DeepSeek) بعد حذف الأسماء وأرقام الهواتف والبريد والروابط. لا تُرسل أي بيانات عن الطلاب.',
          'قد يستخدم المزود ما يصله لتحسين نماذجه، خاصة في خططه المجانية، لذلك نرسل أقل ما يلزم فقط. لا يتخذ الذكاء الاصطناعي أي قرار عنك؛ المدرس يراجع كل مسودة.',
        ] },
        { h: '7. الأطفال وأولياء الأمور', p: [
          'لا يستطيع من هو دون 13 سنة إنشاء حساب؛ يضيفه ولي الأمر كملف داخل حسابه، وولي الأمر هو من يحجز ويوافق.',
          'الطلاب من 13 إلى 17 سنة يحتاجون موافقة ولي الأمر، ويستطيع ولي الأمر المرتبط رؤية دروسهم ومحادثاتهم وواجباتهم ومساحتهم وتسجيلاتهم.',
        ] },
        { h: '8. مع من نشارك البيانات', p: [
          'الطرف الآخر في الدرس أو المحادثة يرى ما يلزم فقط (الاسم والصورة والرسائل الموجهة إليه ومحتوى الدرس المشترك).',
          'مزودو خدمات يعملون لصالحنا: الاستضافة وقاعدة البيانات والتخزين (Supabase)، الإشعارات (Firebase من Google)، خوادم ربط المكالمات (Cloudflare / Metered)، الذكاء الاصطناعي (Google Gemini / DeepSeek، فقط عند تفعيل الميزة)، استضافة الموقع (GitHub)، وخدمات الدفع والتحويل التي تختار التحويل عبرها. يتلقى كل منهم فقط ما يلزم لتنفيذ خدمته.',
          'الجهات الرسمية عندما يفرض القانون ذلك.',
        ] },
        { h: '9. مدة الاحتفاظ', p: [
          'نحتفظ ببيانات الحساب ومساحة الطالب والواجبات طالما الحساب قائم.',
          'تسجيلات الدروس: 30 يوماً كحد أقصى.',
          'عند حذف الحساب تُزال خلال 14 يوماً البيانات الشخصية (الاسم والهاتف والبريد والصورة والمدينة وسنة الميلاد) ونصوص رسائلك وملفاتها ووثائق المدرس. تبقى سجلات الدروس والمدفوعات بدون اسمك لأغراض المحاسبة، وتُحفظ السجلات المالية المدة التي يفرضها القانون. محتوى الدروس المشترك (الملاحظات واللوح والواجبات وإجاباتها) يبقى مرتبطاً بالدرس لدى الطرف الآخر بدون اسمك.',
        ] },
        { h: '10. حقوقك', p: [
          'يمكنك الاطلاع على بياناتك وتعديلها من التطبيق، وحذف تسجيلات دروسك، وحذف حسابك من: حسابي ← حذف حسابي.',
          'يمكنك سحب موافقتك على تسجيل الدروس في أي وقت، وسحب موافقتك على هذه السياسة بحذف حسابك. لأي طلب آخر تواصل معنا: 3dmotionartist@gmail.com أو ‎+963 958 362 877.',
        ] },
        { h: '11. الحماية والتعديلات', p: [
          'تُحفظ البيانات لدى مزودين موثوقين، ويصل كل مستخدم فقط لما يخصه عبر قواعد حماية في قاعدة البيانات، والوثائق الخاصة والتسجيلات في تخزين غير علني.',
          'لهذه السياسة رقم نسخة. عند تغييرها نرفع رقم النسخة ويطلب منك التطبيق الموافقة على النسخة الجديدة.',
        ] },
      ],
    },
  },
  en: {
    terms: {
      t: 'Terms & Conditions',
      intro: 'These terms govern your use of the Dars app and website (the platform), which connects students and parents with private tutors. By creating an account or using Dars you agree to them and to the Privacy Policy.',
      s: [
        { h: '1. Accounts and minimum age', p: [
          'The information you give must be true, including the year of birth we ask for at sign-up. You are responsible for your account and everything done with it.',
          'The minimum age for a student account is 13. Dars refuses to create an account for anyone younger.',
          'Students under 13 use Dars only through a parent\'s account, which adds them as children and books for them.',
          'Students aged 13–17 need a parent\'s approval (with a link code) before booking, chatting or asking for live help, and the linked parent can see their lessons, chats and homework.',
          'Tutor and parent accounts are for adults only (18+).',
          'These ages are worked out from the year of birth only (this year minus the year of birth), not from the full date of birth.',
        ] },
        { h: '2. Tutors', p: [
          'Tutors upload an ID and a certificate. A tutor\'s profile is shown to students, with the "verified" badge, only after the Dars team reviews and approves it.',
          'After approval, changes to name, about, prices and video go public after review.',
          'Tutors follow the tutor code of conduct they accepted at registration, their own schedule and their cancellation policy.',
          'Tutors teach independently; Dars is a platform for booking, payment and communication; it is not the tutor\'s employer and not a party to the lesson content. Tutors are responsible for everything they send their students, including anything written with AI help.',
        ] },
        { h: '3. Booking, payment and commission', p: [
          'All bookings and payments happen inside Dars only. Arranging lessons or payments outside Dars is not allowed.',
          'The lesson price comes from the tutor\'s price and the lesson length, and is shown before you confirm.',
          'A booking is paid from your Dars balance first, and the rest by transfer to one of the Dars accounts shown in the app (mobile wallets, banks or money-transfer companies) with a photo of the receipt. The Dars team checks the receipt, and the booking is confirmed only once it is accepted. Card payment is not available at present.',
          'Dars keeps a commission from each lesson fee for its services. A tutor\'s earning for each lesson is held for a short time (48 hours at present) and for as long as any dispute about it lasts; the tutor can then ask for a payout, and the Dars team checks every payout request.',
          'In-person lessons for students under 18 are booked by a parent only.',
        ] },
        { h: '4. Cancellations and refunds', p: [
          'Every refund goes back to your Dars balance, which you can use for future lessons.',
          'The tutor cancels, or does not answer a booking request in time: the full amount comes back.',
          'You cancel before the tutor\'s cancellation notice period, or in the first minutes after booking (10 minutes at present): the full amount comes back. A late cancellation inside the tutor\'s notice period is not refunded and the tutor is paid. The app shows what you will get back before you cancel.',
          'First lesson with a new tutor: if it was not right for you, you can ask for a full refund within 24 hours after it, once per tutor.',
          'Tutor no-show: report it in the app; the full amount comes back after the Dars team checks the lesson room\'s join times.',
          'If a tutor marks you absent and you were not, you can dispute it within 48 hours; the Dars team decides after checking the join times.',
          'Group lessons: if the minimum number of students is not reached, or the tutor cancels, every student gets the full amount back.',
        ] },
        { h: '5. Communication, safety and chat monitoring', p: [
          'Sharing phone numbers, e-mail addresses, social accounts or outside contact links on Dars is not allowed.',
          'Messages, live-help questions, tutor profiles, reviews and lesson links are checked automatically for contact details. Anything that contains them is hidden from the other person, and an alert goes to the Dars team, who may read the message to decide.',
          'You can report a chat or block anyone; blocking stops messages and calls between you.',
        ] },
        { h: '6. The lesson room and recording', p: [
          'Voice and video calls are not recorded unless recording is asked for and both sides agree, each time. Only the lesson\'s sound and the board are then recorded; the camera picture is not.',
          'A student aged 13–17 also needs the linked parent\'s permission in advance. For a child\'s lesson booked from a parent\'s account, the parent is the one who agrees.',
          'A recording can be watched only inside the app, by the lesson\'s student, the student\'s linked parent and the lesson\'s tutor. It is deleted after 30 days, and any of them can delete it sooner. Group lessons are not recorded.',
          'Participation meter: during the lesson the tutor\'s app measures how long each side talks (from the sound level only; no sound is kept) and what is written on the board and in the notes. Only the tutor sees it, to improve the lesson and write the report.',
          'Lesson join and leave times are kept to settle disputes.',
        ] },
        { h: '7. Student workspace and homework', p: [
          'Each lesson\'s notes, board and files, homework with answers and the tutor\'s feedback, and review cards are kept in the student\'s workspace, so the student and the linked parent can come back to them at any time. A tutor sees what belongs to their own lessons.',
        ] },
        { h: '8. AI features', p: [
          'AI lesson report: a tutor can ask for a draft lesson summary, written by an outside AI provider, which the tutor reviews and edits before sending. This feature is off at launch.',
          'AI assistant for tutors: drafts lesson plans, games, homework and explanations. Nothing reaches a student until the tutor reviews, saves and sends it themself. Students and parents do not use it. It works only when the Dars team turns it on.',
          'AI can make mistakes; tutors are responsible for checking every draft before using it.',
        ] },
        { h: '9. Not allowed', p: [
          'Abuse, harassment, discrimination or inappropriate content — especially with minors.',
          'Asking students for photos or personal details, or trying to contact them outside Dars.',
          'Recording or filming lessons by any means outside the app without the other person\'s consent.',
          'Impersonation, or false documents or qualifications.',
          'Manipulating bookings, payments or reviews.',
        ] },
        { h: '10. Suspension and deletion', p: [
          'Dars may suspend an account that breaks these terms, and tells the owner why when possible.',
          'You can delete your account in the app (Account → Delete my account). It is deleted after 14 days; signing in before then lets you keep it. Lesson and payment records stay, without your personal details, for accounting, as the Privacy Policy explains.',
        ] },
        { h: '11. Liability and changes', p: [
          'Dars works to keep the platform running safely, but cannot promise it is free of faults. As far as the law allows, Dars\'s liability to any user is limited to the amount that user paid for the lesson or service concerned, and Dars is not liable for indirect damage.',
          'These terms have a version number. When they change, we raise the version and the app asks you to accept the new version before you go on.',
          'Governing law: the laws of the Syrian Arab Republic; the competent courts are the courts of Damascus.',
          'Contact My Tutor Dars (ماي توتر درس), Damascus, Syria: 3dmotionartist@gmail.com or +963 958 362 877.',
        ] },
      ],
    },
    privacy: {
      t: 'Privacy Policy',
      intro: 'This policy explains what data Dars collects and how it is used and protected. Responsible for the data: My Tutor Dars (ماي توتر درس), Damascus, Syria — 3dmotionartist@gmail.com.',
      s: [
        { h: '1. Data we collect', p: [
          'Account: name, phone number or e-mail, account type, year of birth, study level and curriculum, city, profile photo if you add one.',
          'Tutors: about text, subjects, prices and intro video (public); ID, certificate and CV (private: seen only by the tutor and the Dars team).',
          'Lessons and payments: bookings, wallet balance, transfer receipt photos, payout requests.',
          'Chats: messages, voice notes, photos, files and live-help questions.',
          'Lesson room: lesson notes, board and files, homework and answers, review cards, participation-meter numbers, and lesson recordings both sides agreed to (sound and board).',
          'Technical: the device\'s notification token, app language, lesson join/leave times, and the internet address when the call relay is requested (to limit abuse).',
        ] },
        { h: '2. How we use it', p: [
          'To provide the service: finding a tutor, booking, payment, chat, calls, notifications and lesson reminders, and the student workspace.',
          'For safety: automatic checks of texts for contact details, review of suspicious cases by the Dars team, and verification of tutor documents.',
          'To check receipts, settle disputes (such as no-shows) and give support.',
          'We do not use your data for advertising and never sell it.',
        ] },
        { h: '3. Chat monitoring and the contact filter', p: [
          'The system automatically checks the text of messages, live-help questions, tutor profiles, reviews and lesson links for phone numbers, e-mail addresses and contact links. Anything that contains them is hidden from the other person.',
          'Every case the filter finds goes as an alert to the Dars team, who may read that message to decide. The team also reads chats that are reported.',
          'The linked parent of a student aged 13–17 can read the student\'s chats but not write in them.',
        ] },
        { h: '4. Lesson recording', p: [
          'No lesson is recorded unless the tutor and the student agree for that lesson, and, for a student aged 13–17, the linked parent has also given permission.',
          'Only the lesson\'s sound and the board are kept, in non-public storage, and only the lesson\'s student, the student\'s linked parent and the tutor can watch it, inside the app.',
          'A recording is deleted for good after 30 days, and any of them can delete it sooner. The Dars team may delete a recording that breaks the rules.',
        ] },
        { h: '5. Participation meter', p: [
          'During the lesson the tutor\'s app reads each side\'s sound level every second to count talking time, and counts what is written on the board and in the notes. The sound itself is not kept, only the numbers.',
          'Only the lesson\'s tutor sees the numbers, and they are used in the lesson report.',
        ] },
        { h: '6. AI', p: [
          'Lesson report (off at launch): when the tutor asks, only lesson content goes to the AI provider (Google Gemini at present): subject, level, length, participation numbers, notes, plan and the tutor\'s points, after names, phone numbers, e-mails and links are taken out.',
          'Tutor assistant: the tutor\'s request goes to an AI provider (Google Gemini or DeepSeek) after names, phone numbers, e-mails and links are taken out. No student data is sent.',
          'A provider may use what it receives to improve its models, especially on free plans, so we send only the minimum needed. AI makes no decision about you; the tutor reviews every draft.',
        ] },
        { h: '7. Children and parents', p: [
          'Nobody under 13 can create an account; a parent adds them as a profile in the parent\'s account, and the parent books and agrees for them.',
          'Students aged 13–17 need a parent\'s approval; the linked parent can see their lessons, chats, homework, workspace and recordings.',
        ] },
        { h: '8. Who we share data with', p: [
          'The other person in a lesson or chat sees only what is needed (name, photo, the messages sent to them and the shared lesson content).',
          'Service providers working for us: hosting, database and storage (Supabase), notifications (Firebase by Google), call relay servers (Cloudflare / Metered), AI (Google Gemini / DeepSeek, only when the feature is on), website hosting (GitHub), and the payment and transfer services you choose to pay through. Each receives only what it needs to provide its service.',
          'Authorities, when the law requires it.',
        ] },
        { h: '9. How long we keep it', p: [
          'Account data, the student workspace and homework are kept while the account exists.',
          'Lesson recordings: 30 days at most.',
          'When an account is deleted, within 14 days we remove the personal details (name, phone, e-mail, photo, city, year of birth), the text and files of your messages, and a tutor\'s documents. Lesson and payment records stay without your name for accounting, and financial records are kept for as long as the law requires. Shared lesson content (notes, board, homework and answers) stays with the lesson for the other person, without your name.',
        ] },
        { h: '10. Your rights', p: [
          'You can see and correct your data in the app, delete your lesson recordings, and delete your account under Account → Delete my account.',
          'You can withdraw your consent to lesson recording at any time, and withdraw your consent to this policy by deleting your account. For any other request contact us: 3dmotionartist@gmail.com or +963 958 362 877.',
        ] },
        { h: '11. Security and changes', p: [
          'Data is stored with trusted providers; each user reaches only their own data through database access rules, and private documents and recordings are kept in non-public storage.',
          'This policy has a version number. When it changes, we raise the version and the app asks you to accept the new version.',
        ] },
      ],
    },
  },
};
