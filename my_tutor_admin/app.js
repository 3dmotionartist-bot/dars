/* Dars Admin — management dashboard (no build step).
   Demo mode: works offline with demo-data.js.  Live mode: set supabaseUrl + supabaseAnonKey in config.js. */
(function () {
  "use strict";
  const CFG = window.DARS_CONFIG || {};
  const SUPABASE_CDN = "https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.45.4/dist/umd/supabase.js";
  // Batch 3 (05.1): the browser refuses the library if the CDN ever serves different bytes (same hash as the call page).
  const SUPABASE_SRI = "sha384-0w2KAL2YHP6wKOkUDzkCDGgVvfmHnj02DHeQ6XcHOgTfFsGyonKOpShMH1x6nk9o";

  // ------------------------------------------------------------------ i18n
  const I18N = {
    ar: {
      brand: "درس", console: "لوحة الإدارة", demo: "وضع تجريبي — بيانات نموذجية", live: "متصل بـ Supabase",
      seen: "تمت المشاهدة", problems: "بلاغات المشاكل", export: "تصدير للمحاسب", start_pct: "جاهزية الملف", pr_place_account: "الحساب", pr_place_lesson_room: "غرفة الدرس", pr_shot: "صورة الشاشة", pr_device: "الجهاز", pr_network: "الشبكة", pr_build: "النسخة", pr_error: "آخر خطأ", pr_seen: "تمت المشاهدة", pr_done: "تم الحل", pr_new: "جديد", td_problems: "بلاغات المشاكل", ex_month: "الشهر", ex_hint: "ملف CSV لكل قائمة، بتوقيت دمشق. المبالغ بالدولار كما تُحفظ، وبجانبها بالليرة على سعر اليوم (عمود usd_to_syp).", ex_bookings: "الحجوزات", ex_payments: "المدفوعات", ex_earnings: "أرباح المدرسين", ex_refunds: "المبالغ المستردّة", ex_download: "تنزيل CSV", ex_empty: "لا توجد صفوف في هذا الشهر", ex_done: "تم تنزيل الملف",
      today: "اليوم", td_hint: "آخر 24 ساعة، للقراءة فقط", td_pay: "مدفوعات تنتظر", td_refused: "حجوزات رفضها المدرس", td_expired: "حجوزات انتهت مهلتها", td_calls_failed: "مكالمات فشلت", td_calls_missed: "مكالمات فائتة", td_crashes: "تقارير أعطال", td_flags: "تنبيهات فلتر أرقام التواصل", td_reports: "بلاغات المستخدمين", td_live: "مساعدة فورية تنتظر", td_invites: "تنبيهات رموز الدعوة", td_open: "فتح", td_full: "اعرض كاملاً", td_now: "الآن", td_new: "جديد", td_nothing: "لا شيء خلال آخر 24 ساعة", td_failed: "فشلت", td_missed: "فائتة", td_refused_k: "رفض", td_expired_k: "انتهت المهلة", td_age: "تسجيلات رُفضت بسبب العمر", td_age_last: "آخرها", td_age_under_13: "تحت 13 سنة", td_age_adult_only: "حساب للبالغين وعمره أقل من 18", td_age_no_birth_year: "بلا سنة ميلاد",
      g_ops: "التشغيل", g_money: "المال", g_quality: "الجودة والنمو", g_setup: "الإعداد",
      overview: "نظرة عامة", tutors: "المدرسون", students: "الطلاب وأولياء الأمور", lessons: "الدروس", live: "المساعدة الفورية",
      payments: "المدفوعات", payouts: "تحويلات المدرسين", reviews: "التقييمات", reports: "البلاغات", leads: "طلبات المساعدة",
      catalog: "المواد والمراحل", config: "الإعدادات",
      search: "بحث…", all: "الكل", refresh: "تحديث", close: "إغلاق", cancel: "إلغاء", save: "حفظ", confirm: "تأكيد", signout: "خروج",
      lang: "English", theme: "المظهر", none: "لا توجد بيانات هنا",
      k_revenue: "المدفوعات المحصّلة", k_commission: "عمولة المنصة", k_delivered: "دروس مكتملة", k_students: "طلاب نشطون",
      k_tutors: "مدرسون معتمدون", k_online: "متصل الآن", k_live: "طلبات فورية اليوم", k_matched: "تمت مطابقتها", last30: "آخر 30 يوماً",
      revenue14: "المدفوعات اليومية — آخر 14 يوماً", attention: "يحتاج إجراء", top_subjects: "المواد الأكثر طلباً",
      a_tutors: "مدرسون بانتظار المراجعة", a_receipts: "إيصالات تحويل بنكي للمراجعة", a_payouts: "طلبات تحويل أرباح",
      a_reports: "بلاغات مفتوحة", a_disputes: "دروس عليها اعتراض", a_leads: "طلبات مساعدة جديدة",
      name: "الاسم", phone: "الهاتف", subjects: "المواد", price: "السعر/ساعة", rating: "التقييم", country: "الدولة", status: "الحالة", joined: "الانضمام",
      pending: "قيد المراجعة", approved: "معتمد", rejected: "مرفوض", active: "نشط", blocked: "محظور", deleted: "محذوف",
      approve: "اعتماد", reject: "رفض", block: "حظر", unblock: "إلغاء الحظر", reject_reason: "سبب الرفض (يصل للمدرس)",
      headline: "العنوان", about: "نبذة", experience: "الخبرة", years: "سنوات", hours_taught: "ساعات التدريس", package_disc: "خصم الباقات حتى",
      in_person: "حضوري", online: "أونلاين", cv: "السيرة الذاتية", video: "فيديو تعريفي", missing: "غير مرفق", documents: "الوثائق", deletions: "طلبات حذف حسابات (تُحذف تلقائياً بعد 14 يوماً)", requested: "تاريخ الطلب", delete_after: "يُحذف في", upcoming: "دروس قادمة", delete_now: "حذف الآن", delete_now_q: "تحقق من الرصيد وطلبات التحويل أولاً. الحذف نهائي.", for_child: "للطفل:", att_tutor: "المدرس", att_student: "الطالب", att_join: "دخل", att_leave: "خرج", dev_windows: "تطبيق ويندوز", "dev_web-desktop": "متصفح كمبيوتر", "dev_web-phone": "متصفح موبايل", dev_android: "تطبيق أندرويد", dev_ios: "تطبيق آيفون", dev_other: "جهاز آخر", updated_at: "آخر تحديث", doc_id: "الهوية", doc_certificate: "الشهادة", doc_cv: "السيرة الذاتية", doc_other: "وثيقة", open_file_doc: "فتح", no_docs: "لم يرفع وثائق — لا تعتمد قبل التحقق", changes: "تعديلات بانتظار المراجعة", changes_now: "الحالي", changes_new: "الجديد", approve_changes: "اعتماد التعديلات", reject_changes: "رفض التعديلات", f_full_name: "الاسم", f_headline: "العنوان", f_about: "النبذة", f_video_url: "الفيديو", f_hourly_price: "سعر الساعة", f_level_prices: "أسعار المراحل", f_first_lesson_text: "الدرس الأول", first_lesson: "ماذا يحدث في الدرس الأول؟", record_check: "التحقق من السجل", record_checked_on: "تم التحقق", record_not_checked: "لم يُتحقق بعد", record_on: "تم التحقق من السجل ✓", record_off: "إزالة شارة السجل", conduct: "قواعد السلوك", accepted: "موافق عليها", languages: "اللغات",
      role: "النوع", student: "طالب", parent: "ولي أمر", level: "المرحلة", city: "المدينة", balance: "الرصيد", adjust: "تعديل الرصيد",
      adjust_amount: "المبلغ (+ إضافة / − خصم)", adjust_note: "سبب التعديل (إلزامي)",
      number: "رقم", student_c: "الطالب", tutor: "المدرس", subject: "المادة", when: "الموعد", duration: "المدة", min: "د", amount: "المبلغ",
      pending_payment: "بانتظار الدفع", confirmed: "مؤكد", delivered: "تم", cancelled: "ملغى", disputed: "اعتراض", no_show: "لم يحضر",
      refund: "استرداد للطالب", release: "تحرير للمدرس", refund_note: "ملاحظة الاسترداد", release_note: "ملاحظة (تُغلق البلاغ)",
      method: "الطريقة", card: "بطاقة", mada: "مدى", apple_pay: "Apple Pay", bnpl: "تقسيط", bank_transfer: "تحويل بنكي", wallet: "رصيد", sham_cash: "شام كاش", syriatel_cash: "سيريتل كاش", mtn_cash: "MTN كاش",
      check_wallet: "تحقق من رقم المرجع والمبلغ داخل تطبيق المحفظة قبل التأكيد. يمكن تعديل لقطات الشاشة.", confirmed_amount: "المبلغ الذي وصل فعلاً",
      overdue_review: "ينتظر أكثر من ٧٢ ساعة — الموعد محجوز", asked_for: "طلب",
      purpose: "النوع", p_booking: "حجز", p_top_up: "شحن رصيد", reference: "المرجع", fail_reason: "سبب الرفض (يراه المستخدم)",
      s_top_up_min: "أقل مبلغ شحن", s_top_up_max: "أعلى مبلغ شحن", s_pay_sham: "حساب الاستلام — شام كاش", s_pay_syriatel: "حساب الاستلام — سيريتل كاش",
      s_pay_mtn: "حساب الاستلام — MTN كاش", s_pay_bank: "حساب الاستلام — البنك (IBAN)", s_pay_h: "اتركه فارغاً لإخفاء هذه الطريقة من التطبيق",
      s_terms_version: "نسخة الشروط والخصوصية", s_terms_version_h: "ارفعها (2، 3…) بعد تعديل النصوص على الموقع ليُطلب من الجميع الموافقة من جديد", s_phone_signin: "الدخول برقم الهاتف", s_phone_signin_h: "off = البريد فقط · sms أو whatsapp بعد إعداد مزود الرموز في Supabase", s_rate: "سعر الدولار بالليرة السورية", s_rate_h: "تُعرض الأسعار بالليرة (والدولار صغيراً بجانبها) بهذا السعر. 0 = تُعرض بالدولار", s_currency: "عملة العرض", s_currency_h: "SYP = الليرة السورية والدولار صغيراً · USD = الدولار فقط", s_hold: "حجز أرباح المدرس (ساعة)", s_hold_h: "تصبح أرباح الدرس قابلة للسحب بعد هذه المدة؛ الدروس المُبلّغ عنها تبقى محجوزة حتى قرارك", s_no_hours: "حجز مدرس بلا ساعات عمل", s_no_hours_h: "✗ = المدرس الذي لم يحدد ساعات عمله لا يمكن حجزه", s_calls: "المكالمات في المحادثة", s_calls_h: "زرّا الاتصال الصوتي والمرئي في المحادثة. «فقط أثناء الدرس» = من بداية درس مدفوع بين الشخصين حتى نهايته + دقائق السماح. «الدخول للدرس» لا يتغير", calls_lesson_only: "فقط أثناء الدرس (مستحسن)", calls_any_time: "في أي وقت", s_calls_grace: "دقائق السماح بعد الدرس", s_calls_grace_h: "تبقى المكالمات مفتوحة هذه الدقائق بعد نهاية الدرس، ثم تُغلق مع تنبيه للطرفين", changed_by: "آخر تغيير:", load_failed: "تعذّر التحميل", adjust_amount_syp: "المبلغ بالليرة السورية (+ إضافة / − خصم)", adjust_amount_usd: "المبلغ بالدولار (+ إضافة / − خصم)", adjust_check: "تأكيد تعديل الرصيد", adjust_typed: "المبلغ المكتوب", adjust_add: "إضافة للرصيد", adjust_deduct: "خصم من الرصيد", adjust_large: "مبلغ كبير — راجعته وأؤكده", adjust_too_small: "المبلغ صغير جداً", s_comp_only: "الأستاذ يدرّس من الكمبيوتر", s_comp_only_h: "مفعّل = الدرس المحجوز والدرس التجريبي يقدّمهما الأستاذ من تطبيق درس لويندوز أو من موقع درس على متصفح كمبيوتر فقط. الرسائل والحجوزات وغيرها تعمل من الهاتف. يمكن استثناء أستاذ من صفحته", phone_lessons_off: "الدروس من الكمبيوتر فقط", phone_lessons_on: "مسموح له التدريس من الهاتف", phone_lessons_h: "اضغط للتبديل: استثناء هذا الأستاذ من قاعدة التدريس من الكمبيوتر", s_ai_on: "مسودة تقرير الدرس بالذكاء الاصطناعي", s_ai_on_h: "✓ بعد إضافة مفتاح GEMINI_API_KEY في أسرار Supabase ونشر الدالة ai-lesson-draft. يحتاج المعلم والطالب كلاهما تفعيلها لنفسيهما", s_ai_cap: "حد المسودات اليومي", s_ai_cap_h: "أقصى عدد مسودات في 24 ساعة لكل درس معاً، لتبقى ضمن حدود Gemini المجانية. 0 = موقوفة", s_ai_model: "نموذج Gemini", s_ai_model_h: "مثل gemini-3.5-flash-lite. غيّره فقط إن أوقفته Google", s_email_on: "إرسال البريد الإلكتروني", s_email_on_h: "✓ بعد إضافة مفتاح RESEND_API_KEY في أسرار Supabase ونشر الدالة send-emails وربطها بجدول email_outbox. يرسل تأكيد الحجز والتذكير وملخص الأهل الأسبوعي", s_email_from: "عنوان المُرسِل", s_email_from_h: "مثل Dars <no-reply@نطاقك>. يجب أن يكون النطاق موثّقاً في Resend", s_site_url: "رابط الموقع", s_site_url_h: "يُستخدم في روابط البريد ورابط إيقاف الرسائل", s_nudge_on: "زر النكزة في المحادثة", s_nudge_on_h: "يسمح للطرفين بتنبيه بعضهما برنين قصير. مرة كل دقيقة وحتى 20 في الساعة", next: "متابعة",
      s_min_build: "أقل رقم إصدار مسموح للتطبيق", s_min_build_h: "الإصدارات الأقدم تُطلب منها التحديث (رقم البناء من GitHub). 0 = بلا إلزام", paypal: "PayPal", western_union: "ويسترن يونيون",
      paid: "مدفوع", under_review: "إيصال للمراجعة", failed: "فشل", refunded: "مسترد", receipt: "إيصال", view_receipt: "عرض الإيصال",
      confirm_payment: "تأكيد الدفع", fail_payment: "رفض الإيصال", requested: "مطلوب", mark_paid: "تم التحويل", payout_note: "ملاحظة للمدرس",
      details: "بيانات الاستلام", tutor_balance: "رصيد المدرس",
      open: "مفتوح", matched: "تمت المطابقة", expired: "انتهى", accepted: "قبِل", voice: "رسالة صوتية", photo: "صورة", request: "الطلب", time: "الوقت",
      match_rate: "نسبة المطابقة", visible: "ظاهر", hidden: "مخفي", hide: "إخفاء", show: "إظهار", stars: "النجوم", comment: "التعليق",
      reporter: "المُبلِّغ", target: "يخص", reason: "السبب", resolved: "تم الحل", dismissed: "مرفوض", resolve: "حل", dismiss: "رفض البلاغ",
      resolution: "ملاحظة الحل", t_lesson: "درس", t_conversation: "محادثة", t_user: "مستخدم", t_review: "تقييم",
      new: "جديد", contacted: "تم التواصل", converted: "تحول لعميل", closed: "مغلق", who: "من", mode: "الطريقة", notes: "ملاحظات", copy: "نسخ الرقم", copied: "تم النسخ",
      both: "كلاهما", sort: "الترتيب", color: "اللون", name_ar: "الاسم بالعربية", name_en: "الاسم بالإنجليزية", factor: "معامل السعر", visible_app: "ظاهر في التطبيق", add_subject: "إضافة مادة", subject_added: "أُضيفت المادة وتظهر في التطبيق", subject_names_needed: "اكتب اسم المادة بالعربية والإنجليزية", add_subject_h: "تظهر المادة الجديدة في آخر القائمة. لإخفاء مادة من التطبيق أزل علامة «ظاهر في التطبيق»؛ تبقى الحجوزات والملفات القديمة على مادتها.",
      s_commission: "عمولة المنصة %", s_commission_h: "تُخصم من كل درس قبل تحويل أرباح المدرس",
      s_vat: "ضريبة القيمة المضافة %", s_vat_h: "0 لإيقافها",
      s_live_seconds: "مدة البحث في الطلب الفوري (ثانية)", s_live_seconds_h: "بعدها ينتهي الطلب تلقائياً",
      s_live_max: "أقصى عدد مدرسين لكل طلب فوري", s_live_max_h: "",
      s_pending: "مهلة إيصال شحن الرصيد (ساعة)", s_pending_h: "طلب شحن الرصيد الذي لم يُرفع له إيصال يُغلق بعد هذه المدة. لا يؤثر على الحجوزات (انظر «مهلة دفع الحجز»)",
      // Feature 4 (20 Dec): invite code
      s_invite_on: "رمز الدعوة", s_invite_on_h: "خصم على الدرس الأول لمن يكتب رمز صديق، ومكافأة للصديق الداعي. يبدأ متوقفاً.",
      s_invite_pct: "خصم الدعوة %", s_invite_pct_h: "من سعر الدرس الأول للصديق؛ يدفعه درس من عمولته ولا تنقص أرباح المدرس",
      s_invite_max: "أقصى خصم دعوة (ل.س)", s_invite_max_h: "الحد الأعلى للخصم والمكافأة بالليرة. يحتاج سعر الدولار مضبوطاً، وإلا فلا خصم.",
      s_invite_cap: "مكافآت الدعوة في الشهر", s_invite_cap_h: "أقصى عدد أصدقاء مكافأين لكل داعٍ في الشهر (بتوقيت دمشق)",
      invites: "رموز الدعوة", inv_inviter: "الداعي", inv_friend: "الصديق", inv_code: "الرمز", inv_flags: "تنبيهات", inv_discount: "الخصم", inv_reward: "المكافأة",
      inv_lesson: "الدرس", inv_same_phone: "حسابات أخرى على نفس الهاتف", inv_off: "رمز الدعوة متوقف الآن (الإعدادات ← رمز الدعوة).",
      groups: "الدروس الجماعية", gr_off: "الدروس الجماعية متوقفة الآن (الإعدادات ← الدروس الجماعية).", gr_seats: "المقاعد", gr_paid: "مدفوع", gr_min: "الحد الأدنى", gr_price: "السعر لكل طالب", gr_check: "موعد التحقق",
      gr_open: "مفتوح", gr_confirmed: "قائم", gr_cancelled: "ملغى", gr_done: "انتهى", gr_cancel: "إلغاء الدرس الجماعي", gr_cancel_info: "يُلغى الدرس لكل الطلاب ويعود المبلغ كاملاً إلى رصيد كل طالب في درس.", gr_chat: "المحادثة", gr_no_msgs: "لا رسائل",
      recordings: "تسجيلات الدروس", rec_off: "تسجيل الدروس متوقف الآن (الإعدادات ← تسجيل الدروس).", rec_note: "لوح وصوت فقط، بلا فيديو. فريق درس يرى القائمة ويحذف، ولا يمكنه تشغيل التسجيل.", rec_minutes: "المدة", rec_size: "الحجم", rec_pieces: "الأجزاء", rec_expires: "يُحذف في", rec_recording: "يُسجَّل الآن", rec_ready: "جاهز", rec_deleted: "محذوف", rec_expired: "انتهت مدته", rec_delete: "حذف التسجيل", rec_delete_info: "يُحذف التسجيل فوراً ولا يمكن لأحد تشغيله بعد ذلك. تُزال ملفاته من التخزين.", rec_waiting: "ملفات تنتظر الإزالة", rec_total: "الحجم الكلي المحفوظ", rec_delete_note: "ملاحظة (اختياري)",
      aiassist: "مساعد الذكاء الاصطناعي", ai_off: "المساعد متوقف الآن (الإعدادات ← مساعد الذكاء الاصطناعي للمعلمين).", ai_note: "يكتب للمعلم مسودة خطة أو لعبة أو واجب أو شرح. لا يُحفظ نص ما كتبه المعلم ولا المسودة، فقط من استخدمه ومتى وكم كلّف. لا يستخدمه الطلاب ولا الأهل.", ai_month_cost: "تكلفة هذا الشهر", ai_budget: "ميزانية الشهر", ai_requests: "مسودات هذا الشهر", ai_failed: "فشلت", ai_today: "آخر 24 ساعة", ai_chosen: "مختار", ai_choose: "اسمح له بالمساعد", ai_unchoose: "أزل من المساعد", ai_choose_h: "اضغط للتبديل: يظهر المساعد لهذا المعلم (حتى لو كان النطاق «المختارون» فقط)", ai_add: "أضف معلماً", ai_pick: "اختر معلماً", ai_last: "آخر استخدام", ai_kinds: "الأنواع", ai_cost: "التكلفة", ai_none: "لا أحد مختار ولم يستخدمه أحد هذا الشهر.", aik_plan: "خطة", aik_quiz: "لعبة", aik_homework: "واجب", aik_explain: "شرح", s_aia_on: "مساعد الذكاء الاصطناعي للمعلمين", s_aia_on_h: "✓ بعد إضافة مفتاح المزوّد (DEEPSEEK_API_KEY أو GEMINI_API_KEY) في أسرار Supabase ونشر الدالة ai-assistant. يبدأ متوقفاً", s_aia_scope: "من يرى المساعد", s_aia_scope_h: "chosen = المعلمون المختارون فقط (صفحة مساعد الذكاء الاصطناعي أو صفحة المعلم) · all = كل معلم مقبول", s_aia_provider: "مزوّد الذكاء الاصطناعي", s_aia_provider_h: "deepseek أو gemini. يحتاج مفتاحه في أسرار Supabase. تأكد كتابياً أن المزوّد يخدم سوريا", s_aia_model: "النموذج", s_aia_model_h: "فارغ = الافتراضي (deepseek-flash أو gemini-3.5-flash-lite). غيّره فقط إن أوقفه المزوّد", s_aia_daily: "مسودات المعلم في اليوم", s_aia_daily_h: "أقصى عدد مسودات لكل معلم في 24 ساعة (المحاولات الفاشلة تُحسب)", s_aia_budget: "ميزانية الشهر (دولار)", s_aia_budget_h: "يتوقف المساعد لكل المعلمين حتى بداية الشهر القادم عند بلوغها. 0 = متوقف", s_aia_pin: "سعر المدخلات (دولار لكل مليون رمز)", s_aia_pin_h: "من صفحة أسعار المزوّد. يُستخدم لحساب التكلفة والميزانية", s_aia_pout: "سعر المخرجات (دولار لكل مليون رمز)", s_aia_pout_h: "من صفحة أسعار المزوّد. يُستخدم لحساب التكلفة والميزانية",
      premium: "الاشتراك المميز", pr_off: "الاشتراك المميز متوقف الآن (الإعدادات ← الاشتراك المميز).", pr_note: "اشتراك شهري يدفعه المعلم من رصيده في درس: شارة «مميز»، رفع بسيط بالبحث، أرقام زيارات ملفه وحجوزاته، مساحة أكبر لمواده، ومسودات أكثر من مساعد الذكاء الاصطناعي.", pr_switches: "الأزرار", pr_sw_all: "الميزة كلها", pr_sw_lift: "الرفع بالبحث", pr_sw_charges: "الخصم من المحفظة", pr_on: "شغّال", pr_off_short: "مطفي", pr_now: "مميزون الآن", pr_income: "دخل هذا الشهر", pr_refunds: "مُعاد هذا الشهر", pr_price: "السعر الشهري", pr_until: "ينتهي في", pr_grace_until: "مهلة حتى", pr_renew: "تجديد تلقائي", pr_paid: "مجموع المدفوع", pr_charges: "الخصومات", pr_st_active: "شغّال", pr_st_grace: "مهلة (رصيد ناقص)", pr_st_expired: "منتهي", pr_granted: "أيام من درس", pr_paused: "شغّال (الخصم موقوف)", pr_grant: "أعطِ أياماً", pr_grant_days: "عدد الأيام (1 إلى 366)", pr_grant_info: "تُضاف الأيام بلا خصم من رصيد المعلم. إن كان مميزاً الآن تُضاف بعد آخر يوم.", pr_pick: "اختر معلماً", pr_refund: "أرجع الرسم", pr_refund_info: "يرجع مبلغ هذا الخصم إلى رصيد المعلم في درس. كل خصم يُرجع مرة واحدة فقط. الاشتراك يبقى شغّالاً إلا إذا اخترت «أرجع وأنهِ الاشتراك».", pr_refund_end: "أرجع وأنهِ الاشتراك", pr_refunded: "أُرجع", pr_end: "أنهِ الاشتراك", pr_end_info: "ينتهي الاشتراك الآن وتذهب الشارة والمزايا. لا يرجع أي مبلغ وحده؛ استعمل «أرجع الرسم» لذلك.", pr_none: "لا أحد اشترك بعد.", s_pr_on: "الاشتراك المميز (الميزة كلها)", s_pr_on_h: "مطفي = لا اشتراكات جديدة ولا شارة ولا رفع بالبحث ولا خصم. يبدأ مطفياً", s_pr_lift: "الاشتراك المميز: الرفع بالبحث", s_pr_lift_h: "مطفي = البحث بترتيبه العادي فوراً، والشارة وباقي المزايا تبقى", s_pr_charges: "الاشتراك المميز: الخصم من المحفظة", s_pr_charges_h: "مطفي = لا يُخصم شيء ولا اشتراكات جديدة من المعلمين. الاشتراكات الحالية تبقى شغّالة حتى تعيد تشغيله", s_pr_price: "سعر الاشتراك الشهري (دولار)", s_pr_price_h: "يُخصم من رصيد المعلم كل فترة. يراه المعلم قبل الاشتراك", s_pr_period: "مدة الفترة (أيام)", s_pr_period_h: "كل كم يوماً يتجدد الاشتراك", s_pr_grace: "أيام المهلة", s_pr_grace_h: "إن نقص الرصيد عند التجديد تبقى المزايا هذه الأيام، ثم ينتهي الاشتراك", s_pr_points: "قوة الرفع بالبحث (نقاط)", s_pr_points_h: "3 = نصف نجمة تقريباً. أقصى حد 10. فقط بترتيب «الأنسب»", s_pr_minr: "أقل تقييم للرفع", s_pr_minr_h: "المعلم المميز الأقل من هذا التقييم لا يُرفع", s_pr_minc: "أقل عدد تقييمات للرفع", s_pr_minc_h: "المعلم المميز بتقييمات أقل لا يُرفع", s_pr_items: "عدد المواد والقوالب للمميز", s_pr_items_h: "باقي المعلمين 500", s_pr_ai: "مساعد الذكاء الاصطناعي للمميزين", s_pr_ai_h: "✓ = المعلم المميز يستخدم المساعد (إن كان المساعد شغّالاً) حتى لو لم يكن مختاراً", s_pr_ai_extra: "مسودات إضافية يومياً للمميز", s_pr_ai_extra_h: "تُضاف على حد المسودات اليومي", s_pr_comm: "عمولة المعلم المميز", s_pr_comm_h: "0 = بلا تغيير (الافتراضي). إن كانت أقل من عمولته العادية تُستعمل",
      s_group_on: "الدروس الجماعية", s_group_on_h: "يُطلق المعلّم درساً لعدة طلاب. يبدأ متوقفاً. ارفع «أقل نسخة مسموحة» إلى أول نسخة فيها الدروس الجماعية قبل التشغيل.", s_group_min: "أقل عدد طلاب", s_group_min_h: "إن قلّ الطلاب المدفوعون عن هذا العدد عند موعد التحقق يُلغى الدرس ويُعاد المبلغ للجميع.", s_group_max: "أكثر عدد طلاب", s_group_max_h: "أكبر عدد مقاعد يختاره المعلّم للدرس الجماعي (6 أو أقل في البداية).", s_group_cut: "موعد التحقق (ساعات قبل البداية)", s_group_cut_h: "قبل البداية بهذه الساعات يُقرر النظام: الدرس قائم أو يُلغى.",
      s_rec_on: "تسجيل الدروس", s_rec_on_h: "لوح وصوت فقط. يوافق المعلّم والطالب في كل درس، ووليّ الأمر لمن عمره 13-17. يبدأ متوقفاً. شغّله بعد نشر دالة recording-cleanup وربطها.", s_rec_keep: "أيام حفظ التسجيل", s_rec_keep_h: "بعدها لا يمكن تشغيل التسجيل وتُزال ملفاته.", s_rec_max: "أطول تسجيل (دقائق)", s_rec_max_h: "يتوقف التسجيل وحده بعد هذه المدة.",
      inv_waiting: "بانتظار الدرس الأول", inv_discounted: "خصم على درس", inv_rewarded: "تمت المكافأة", inv_no_reward: "بلا مكافأة", inv_reversed: "أُعيدت المكافأة", inv_no_discount: "بلا خصم",
      flag_inviter_phone: "هاتف الداعي نفسه", flag_second_account: "حساب ثانٍ على نفس الهاتف", flag_no_phone_id: "بلا رقم جهاز", flag_shared_phone: "هاتف مشترك",
      flag_shared_receipt: "إيصال مشترك", flag_monthly_cap: "تجاوز الحد الشهري", flag_not_paid: "غير مدفوع", flag_inviter_inactive: "حساب الداعي غير نشط", flag_cancelled_late: "أُلغي متأخراً",
      s_support: "واتساب الدعم", s_support_h: "يظهر في التطبيق والموقع",
      s_turn_urls: "خادم ترحيل المكالمات (TURN) — الروابط", s_turn_urls_h: "يجعل مكالمات الفيديو تعمل على بيانات الجوال. مثال: turn:global.relay.metered.ca:80, turns:global.relay.metered.ca:443?transport=tcp",
      s_turn_user: "TURN — اسم المستخدم", s_turn_user_h: "من حسابك المجاني في Metered أو Cloudflare",
      s_turn_pass: "TURN — كلمة المرور (credential)", s_turn_pass_h: "تُرسل للتطبيق عند المكالمة فقط. لا تظهر هنا أبداً: اضغط «استبدال» لكتابة كلمة جديدة.",
      secret_set: "محفوظة ✓", secret_not_set: "غير محفوظة", secret_replace: "استبدال", secret_new: "كلمة المرور الجديدة",
      s_guarantee: "ضمان الساعة الأولى", s_guarantee_h: "استرداد كامل عند عدم الرضا",
      s_font: "خط التطبيق", s_font_h: "يُطبَّق عند فتح التطبيق في المرة التالية.", s_curricula: "المناهج المعروضة", s_curricula_h: "المنهج غير المحدَّد يختفي من التسجيل والبحث، ويبقى عند من اختاره من قبل.",
      pw_show: "إظهار كلمة المرور", pw_hide: "إخفاء كلمة المرور", age_changes: "تغيير سنة الميلاد (من أقل من 18 إلى 18+)", age_from_to: "من → إلى", age_waits_for: "بانتظار", age_by_parent: "وليّ الأمر (لم يقرّر بعد)", age_by_admin: "فريق درس", age_refuse_q: "تبقى سنة الميلاد القديمة ويُبلَّغ المستخدم.", parent: "وليّ الأمر",
      saved: "تم الحفظ", done: "تم", error: "حدث خطأ", login_t: "دخول الإدارة", email: "البريد الإلكتروني", password: "كلمة المرور", signin: "دخول",
      not_admin: "هذا الحساب ليس حساب مدير", mfa_t: "خطوة التحقق الثانية", mfa_enroll_h: "امسح هذا الرمز بتطبيق مصادقة على هاتفك (Google Authenticator أو Microsoft Authenticator أو غيرهما)، ثم اكتب الرقم المكوّن من 6 خانات الذي يظهر فيه. ستحتاج هذا الرقم في كل دخول.", mfa_key: "أو اكتب هذا المفتاح في التطبيق:", mfa_verify_h: "اكتب الرقم المكوّن من 6 خانات من تطبيق المصادقة على هاتفك.", mfa_code: "الرمز", mfa_go: "تأكيد", mfa_bad: "الرمز غير صحيح أو انتهت مدته. تأكد من ضبط الوقت على هاتفك وحاول مجدداً.", mfa_fail: "تعذّر إعداد خطوة التحقق: ", menu: "القائمة", ago_now: "الآن", ago_m: "د", ago_h: "س", ago_d: "يوم",
      wallet_hint: "يظهر في محفظة المستخدم مع السبب", lessons_count: "دروس", open_tutor: "فتح الملف",
      set_password: "تغيير كلمة المرور", new_password: "كلمة المرور الجديدة (10 أحرف على الأقل، ويُسجَّل خروج المستخدم من كل الأجهزة)", pw_hint: "كلمات المرور محفوظة مشفّرة ولا يمكن لأحد عرضها — اكتب كلمة جديدة وأرسلها للمستخدم.", pw_saved: "تم تغيير كلمة المرور", email: "البريد الإلكتروني",
      g_safety: "الأمان والمراقبة", chats: "مراقبة المحادثات", alerts: "إنذارات الأمان", a_alerts: "إنذارات أمان جديدة",
      k_phone: "رقم هاتف", k_email: "بريد إلكتروني", k_link: "رابط تواصل خارجي", k_contact_request: "طلب رقم / تواصل خارجي", k_handle: "حساب تواصل (@)", k_possible: "رقم محتمل (لم يُخفَ)", src_tutor_profile: "ملف مدرس", src_review: "تقييم", src_lesson_link: "رابط درس", src_profile: "اسم حساب", src_teach_item: "مادة / لعبة / مكتبة", src_review_card: "بطاقة مراجعة", src_homework: "واجب", src_lesson_notes: "ملاحظات الدرس", src_lesson_board: "السبورة", src_lesson_plan: "خطة الدرس", src_lesson_file: "ملف درس", src_quiz_result: "إجابات اختبار", src_lesson: "درس (ملخص / ملاحظة / سبب إلغاء)", contact_warn: "أُخفيت بيانات تواصل في نصوص هذا الملف", contact_warn_h: "كتب المدرس رقماً أو بريداً أو حساب تواصل في نبذته أو نص الدرس الأول أو عنوانه أو اسمه. أُخفيت قبل الحفظ (•••). راجع صفحة التنبيهات قبل الموافقة.", sender: "المرسل",
      reviewed: "تمت المراجعة", mark_reviewed: "تمت المراجعة", open_chat: "فتح المحادثة", messages_n: "رسالة", flags_n: "تنبيه",
      alarm_title: "إنذار أمني", alarm_did: "شارك أو طلب بيانات تواصل", alarm_where: "في المحادثة بين", and: "و", silence: "إيقاف الصوت",
      hidden_other: "مخفية عن الطرف الآخر", sender: "المرسل", where: "المكان", detected: "ما تم رصده", message: "الرسالة",
      flagged_only: "عليها تنبيهات", last_activity: "آخر نشاط", conversation: "المحادثة", kind_voice: "🎤 رسالة صوتية", kind_image: "📷 صورة",
      kind_file: "📎 ملف / فيديو", kind_call: "📞 مكالمة / رابط جلسة", kind_system: "النظام", open_file: "فتح", alarm_enable: "تفعيل صوت الإنذار والإشعارات",
      alarm_ready: "صوت الإنذار مفعّل", alarm_hint: "يرنّ الإنذار عند رصد رقم هاتف أو طلب تواصل خارج درس في أي محادثة. أبقِ هذه الصفحة مفتوحة.",
      live_on: "مراقبة مباشرة", live_question: "سؤال مساعدة فورية", live_question_by: "في سؤال مساعدة فورية من", no_messages: "لا توجد رسائل", role_tutor: "مدرس", role_admin: "مدير", parties: "الطرفان",
      // Batch 11 (14.10): the library page
      library: "المكتبة", lib_pending: "بانتظار المراجعة", lib_approved: "في المكتبة", lib_dars: "مواد درس", lib_reported: "عليها بلاغ",
      lib_add: "إضافة مادة من درس", lib_title: "العنوان", lib_kind_quiz: "لعبة / اختبار", lib_kind_plan: "خطة درس", lib_kind_material: "مادة",
      lib_level_test: "اختبار تحديد مستوى", lib_owner: "صاحبها", lib_by_dars: "فريق درس", lib_rights: "حق المشاركة", lib_own: "صنعه بنفسه",
      lib_official: "مادة رسمية عامة", lib_where: "المادة والصف", lib_grade: "الصف", lib_file: "الملف", lib_open: "فتح", lib_reports: "بلاغات",
      lib_reject_reason: "سبب الرفض (يصل إلى المدرّس)", lib_archive: "إزالة", lib_archive_q: "تُخفى عن الجميع ولا يُحذف شيء.",
      lib_type: "النوع", mt_lesson: "شرح درس", mt_worksheet: "ورقة عمل", mt_summary: "ملخص", mt_exam_bac: "أسئلة بكالوريا سابقة",
      mt_exam_ninth: "أسئلة تاسع سابقة", mt_other: "أخرى", lib_track: "الفرع", tr_none: "—", tr_scientific: "علمي", tr_literary: "أدبي",
      lib_year: "سنة الدورة", lib_unit: "الوحدة", lib_note: "نص أو ملاحظة", lib_file_hint: "PDF أو صورة، حتى 20 ميغابايت",
      lib_need: "أضف ملفاً أو اكتب النص", lib_too_big: "الملف أكبر من 20 ميغابايت", lib_bad_file: "الملف يجب أن يكون PDF أو صورة",
      lib_rule: "قاعدة الحقوق: يشارك المدرّس ما صنعه بنفسه أو مادة رسمية عامة من وزارة التربية (مثل أسئلة الدورات السابقة) فقط، لا صفحات من كتب تجارية أو أعمال غيره. لا يظهر شيء للآخرين قبل موافقتكم، وأي شخص يستطيع الإبلاغ، وتُزال المادة عند شكوى صاحب الحق.",
      t_teach_item: "عنصر في المكتبة", lib_questions: "سؤال", lib_saved: "أُضيفت إلى المكتبة", lib_to_reports: "افتح البلاغات",
      // Build 83 (17 Dec): settings history for every setting, payment deadlines, packages, refund box, tutor cancellations
      never_changed: "لم يُغيَّر من اللوحة بعد", s_unpaid_hold: "مهلة دفع الحجز (ساعة)",
      s_unpaid_hold_h: "الحجز الذي لم يُرفع له إيصال يُلغى بعد هذه المدة ويعود وقت المدرس متاحاً (تُحسب من الحجز أو من آخر إيصال مرفوض). الإيصال قيد المراجعة لا يُلغى",
      s_top_up_min_h: "بالدولار — أقل مبلغ يُقبل في طلب شحن الرصيد", s_top_up_max_h: "بالدولار — أعلى مبلغ يُقبل في طلب شحن الرصيد",
      packages_t: "الباقات", pk_hours: "الساعات", pk_used: "مستخدمة", pk_back: "يعود للرصيد", pk_refund: "استرداد / إزالة",
      pk_refund_title: "إغلاق الباقة", pk_refund_do: "إعادة الجزء غير المستخدم إلى رصيد الطالب", pk_remove_only: "إغلاق بلا استرداد",
      pk_refund_info: "تُغلق الباقة فلا يمكن الحجز منها بعد الآن. الدروس المحجوزة منها من قبل تبقى كما هي، وإن أُلغي أحدها لاحقاً تعود حصته إلى رصيد الطالب.",
      pk_booked: "دروس محجوزة من هذه الباقة تبقى كما هي", pk_receipt_wait: "إيصال بانتظار المراجعة — أكّده أو ارفضه أولاً",
      pk_note: "ملاحظة (تظهر في محفظة الطالب)", pk_nothing: "لا يعود شيء إلى الرصيد", pk_closed: "مغلقة", used_up: "مستهلكة",
      pk_will_back: "يعود إلى رصيد الطالب في درس", lesson_n: "الدرس #", refund_back: "يعود إلى رصيد الطالب",
      refund_minutes: "دقيقة تعود إلى باقة الطالب (لا يعود مال)", refund_earning: "تُسحب أرباح المدرس من هذا الدرس", refund_nothing: "لا يوجد مبلغ مدفوع لهذا الدرس",
      tutor_cancels: "ألغاها المدرس (180 يوماً)",
    },
    en: {
      brand: "Dars", console: "Admin console", demo: "Demo mode — sample data", live: "Connected to Supabase",
      seen: "Seen", problems: "Problem reports", export: "Export for the accountant", start_pct: "Profile ready", pr_place_account: "Account", pr_place_lesson_room: "Lesson room", pr_shot: "Screenshot", pr_device: "Device", pr_network: "Network", pr_build: "Build", pr_error: "Last error", pr_seen: "Seen", pr_done: "Solved", pr_new: "New", td_problems: "Problem reports", ex_month: "Month", ex_hint: "One CSV file per list, Damascus time. Amounts in dollars as stored, and next to them in pounds at today's rate (column usd_to_syp).", ex_bookings: "Bookings", ex_payments: "Payments", ex_earnings: "Tutor earnings", ex_refunds: "Refunds", ex_download: "Download CSV", ex_empty: "No rows in this month", ex_done: "File downloaded",
      today: "Today", td_hint: "Last 24 hours, read only", td_pay: "Payments waiting", td_refused: "Bookings refused by the tutor", td_expired: "Booking requests expired", td_calls_failed: "Failed calls", td_calls_missed: "Missed calls", td_crashes: "Crash reports", td_flags: "Contact-filter flags", td_reports: "User reports", td_live: "Live help waiting", td_invites: "Invite-code flags", td_open: "Open", td_full: "Show all", td_now: "now", td_new: "new", td_nothing: "Nothing in the last 24 hours", td_failed: "failed", td_missed: "missed", td_refused_k: "refused", td_expired_k: "expired", td_age: "Sign-ups refused for age", td_age_last: "last", td_age_under_13: "under 13", td_age_adult_only: "adult account, under 18", td_age_no_birth_year: "no year of birth",
      g_ops: "Operations", g_money: "Money", g_quality: "Quality & growth", g_setup: "Setup",
      overview: "Overview", tutors: "Tutors", students: "Students & parents", lessons: "Lessons", live: "Live help",
      payments: "Payments", payouts: "Tutor payouts", reviews: "Reviews", reports: "Reports", leads: "Help requests",
      catalog: "Subjects & levels", config: "Settings",
      search: "Search…", all: "All", refresh: "Refresh", close: "Close", cancel: "Cancel", save: "Save", confirm: "Confirm", signout: "Sign out",
      lang: "العربية", theme: "Theme", none: "Nothing here yet",
      k_revenue: "Payments collected", k_commission: "Platform commission", k_delivered: "Lessons delivered", k_students: "Active students",
      k_tutors: "Approved tutors", k_online: "online now", k_live: "Live requests today", k_matched: "matched", last30: "Last 30 days",
      revenue14: "Daily payments — last 14 days", attention: "Needs action", top_subjects: "Most booked subjects",
      a_tutors: "Tutors waiting for review", a_receipts: "Bank-transfer receipts to check", a_payouts: "Payout requests",
      a_reports: "Open reports", a_disputes: "Disputed lessons", a_leads: "New help requests",
      name: "Name", phone: "Phone", subjects: "Subjects", price: "Price/hr", rating: "Rating", country: "Country", status: "Status", joined: "Joined",
      pending: "Pending", approved: "Approved", rejected: "Rejected", active: "Active", blocked: "Blocked", deleted: "Deleted",
      approve: "Approve", reject: "Reject", block: "Block", unblock: "Unblock", reject_reason: "Reason (sent to the tutor)",
      headline: "Headline", about: "About", experience: "Experience", years: "years", hours_taught: "Hours taught", package_disc: "Package discount up to",
      in_person: "In person", online: "Online", cv: "CV", video: "Intro video", missing: "Not uploaded", documents: "Documents", deletions: "Account deletion requests (deleted automatically after 14 days)", requested: "Requested", delete_after: "Deleted on", upcoming: "Upcoming lessons", delete_now: "Delete now", delete_now_q: "Check the balance and payout requests first. Deletion cannot be undone.", for_child: "for child:", att_tutor: "Tutor", att_student: "Student", att_join: "joined", att_leave: "left", dev_windows: "Windows app", "dev_web-desktop": "computer browser", "dev_web-phone": "phone browser", dev_android: "Android app", dev_ios: "iPhone app", dev_other: "other device", updated_at: "Updated", doc_id: "ID", doc_certificate: "Certificate", doc_cv: "CV", doc_other: "Document", open_file_doc: "Open", no_docs: "No documents uploaded — do not approve before checking", changes: "Changes waiting for review", changes_now: "Now", changes_new: "New", approve_changes: "Approve changes", reject_changes: "Reject changes", f_full_name: "Name", f_headline: "Headline", f_about: "About", f_video_url: "Video", f_hourly_price: "Hourly price", f_level_prices: "Level prices", f_first_lesson_text: "First lesson", first_lesson: "What happens in the first lesson?", record_check: "Record check", record_checked_on: "Checked", record_not_checked: "Not checked yet", record_on: "Record checked ✓", record_off: "Remove the record badge", conduct: "Code of conduct", accepted: "accepted", languages: "Languages",
      role: "Type", student: "Student", parent: "Parent", level: "Level", city: "City", balance: "Balance", adjust: "Adjust balance",
      adjust_amount: "Amount (+ add / − deduct)", adjust_note: "Reason (required)",
      number: "No.", student_c: "Student", tutor: "Tutor", subject: "Subject", when: "When", duration: "Length", min: "min", amount: "Amount",
      pending_payment: "Awaiting payment", confirmed: "Confirmed", delivered: "Delivered", cancelled: "Cancelled", disputed: "Disputed", no_show: "No-show",
      refund: "Refund student", release: "Release to tutor", refund_note: "Refund note", release_note: "Note (closes the report)",
      method: "Method", card: "Card", mada: "Mada", apple_pay: "Apple Pay", bnpl: "Instalments", bank_transfer: "Bank transfer", wallet: "Wallet", sham_cash: "Sham Cash", syriatel_cash: "Syriatel Cash", mtn_cash: "MTN Cash",
      check_wallet: "Check this reference and amount inside the wallet app before confirming. Screenshots can be edited.", confirmed_amount: "Amount that actually arrived",
      overdue_review: "Waiting more than 72 h — the tutor's time is held", asked_for: "asked",
      purpose: "Type", p_booking: "Booking", p_top_up: "Credit top-up", reference: "Reference", fail_reason: "Reason (the user sees it)",
      s_top_up_min: "Minimum top-up", s_top_up_max: "Maximum top-up", s_pay_sham: "Pay-to account — Sham Cash", s_pay_syriatel: "Pay-to account — Syriatel Cash",
      s_pay_mtn: "Pay-to account — MTN Cash", s_pay_bank: "Pay-to account — Bank (IBAN)", s_pay_h: "Leave empty to hide this method in the app",
      s_terms_version: "Terms & Privacy version", s_terms_version_h: "Raise it (2, 3…) after changing the texts on the website so everyone is asked to accept again", s_phone_signin: "Phone sign-in", s_phone_signin_h: "off = e-mail only · sms or whatsapp after setting up the code provider in Supabase", s_rate: "Dollar rate in Syrian pounds", s_rate_h: "Prices are shown in pounds (dollars small next to them) at this rate. 0 = shown in dollars", s_currency: "Display currency", s_currency_h: "SYP = Syrian pounds with dollars small · USD = dollars only", s_hold: "Tutor earnings hold (hours)", s_hold_h: "Lesson earnings become withdrawable after this; reported lessons stay held until you decide", s_no_hours: "Book tutors without working hours", s_no_hours_h: "✗ = a tutor who has not set working hours cannot be booked", s_calls: "Calls in chat", s_calls_h: "The voice and video buttons in a chat. \"Only during the lesson\" = from the start of a paid lesson between the two people to its end + the grace minutes. \"Join lesson\" is not affected", calls_lesson_only: "Only during the lesson (recommended)", calls_any_time: "Any time", s_calls_grace: "Grace minutes after the lesson", s_calls_grace_h: "Calls stay open this long after the lesson ends, then close with a notice to both", changed_by: "Last change:", load_failed: "Could not load", adjust_amount_syp: "Amount in Syrian pounds (+ add / − deduct)", adjust_amount_usd: "Amount in dollars (+ add / − deduct)", adjust_check: "Confirm balance change", adjust_typed: "Typed", adjust_add: "Add to balance", adjust_deduct: "Deduct from balance", adjust_large: "Large amount — I checked it", adjust_too_small: "The amount is too small", s_comp_only: "Tutors teach from the computer", s_comp_only_h: "On = booked and trial lessons are taught only from the Dars Windows app or the Dars web app in a computer browser. Messages, bookings and the rest work from the phone. A tutor can be excepted on their page", phone_lessons_off: "Lessons from the computer only", phone_lessons_on: "Allowed to teach from the phone", phone_lessons_h: "Click to switch: except this tutor from the computer-only rule", s_ai_on: "AI lesson report draft", s_ai_on_h: "✓ after adding GEMINI_API_KEY to the Supabase secrets and deploying the ai-lesson-draft function. The tutor and the student must each switch it on for themselves", s_ai_cap: "Daily draft limit", s_ai_cap_h: "Most drafts in 24 hours across all of Dars, to stay inside Gemini's free limits. 0 = paused", s_ai_model: "Gemini model", s_ai_model_h: "e.g. gemini-3.5-flash-lite. Change it only if Google retires it", s_email_on: "Send e-mails", s_email_on_h: "✓ after adding RESEND_API_KEY to the Supabase secrets, deploying send-emails and adding its webhook on email_outbox. Sends booking confirmations, reminders and the weekly parent summary", s_email_from: "Sender address", s_email_from_h: "e.g. Dars <no-reply@yourdomain>. The domain must be verified in Resend", s_site_url: "Website link", s_site_url_h: "Used in e-mail links and the stop-e-mails link", s_nudge_on: "Nudge button in chat", s_nudge_on_h: "Lets the two people alert each other with a short ring. Once a minute, up to 20 an hour", next: "Continue",
      s_min_build: "Minimum app build", s_min_build_h: "Older builds are asked to update (build number from GitHub). 0 = no requirement", paypal: "PayPal", western_union: "Western Union",
      paid: "Paid", under_review: "Receipt to check", failed: "Failed", refunded: "Refunded", receipt: "Receipt", view_receipt: "View receipt",
      confirm_payment: "Confirm payment", fail_payment: "Reject receipt", requested: "Requested", mark_paid: "Mark paid", payout_note: "Note to the tutor",
      details: "Payout details", tutor_balance: "Tutor balance",
      open: "Open", matched: "Matched", expired: "Expired", accepted: "Accepted", voice: "Voice note", photo: "Photo", request: "Request", time: "Time",
      match_rate: "Match rate", visible: "Visible", hidden: "Hidden", hide: "Hide", show: "Show", stars: "Stars", comment: "Comment",
      reporter: "Reported by", target: "About", reason: "Reason", resolved: "Resolved", dismissed: "Dismissed", resolve: "Resolve", dismiss: "Dismiss",
      resolution: "Resolution note", t_lesson: "Lesson", t_conversation: "Chat", t_user: "User", t_review: "Review",
      new: "New", contacted: "Contacted", converted: "Converted", closed: "Closed", who: "Who", mode: "Mode", notes: "Notes", copy: "Copy number", copied: "Copied",
      both: "Both", sort: "Order", color: "Colour", name_ar: "Arabic name", name_en: "English name", factor: "Price factor", visible_app: "Shown in app", add_subject: "Add subject", subject_added: "Subject added; it shows in the app", subject_names_needed: "Type the subject's Arabic and English name", add_subject_h: "A new subject goes to the end of the list. To hide a subject from the app, untick «Shown in app»; old bookings and profiles keep their subject.",
      s_commission: "Platform commission %", s_commission_h: "Deducted from each lesson before tutor earnings",
      s_vat: "VAT %", s_vat_h: "0 to turn off",
      s_live_seconds: "Live request search time (seconds)", s_live_seconds_h: "The request expires after this",
      s_live_max: "Max tutors per live request", s_live_max_h: "",
      s_pending: "Top-up receipt window (hours)", s_pending_h: "A credit top-up with no receipt is closed after this many hours. Does not affect bookings (see \"Booking payment deadline\")",
      // Feature 4 (20 Dec): invite code
      s_invite_on: "Invite code", s_invite_on_h: "A discount on the first lesson for whoever types a friend's code, and a reward for the friend who invited. Starts off.",
      s_invite_pct: "Invite discount %", s_invite_pct_h: "Off the friend's first lesson price; Dars pays it from its commission, the tutor's earning stays the same",
      s_invite_max: "Largest invite discount (SYP)", s_invite_max_h: "The most the discount and the reward can be, in pounds. Needs the dollar rate set, or there is no discount.",
      s_invite_cap: "Invite rewards a month", s_invite_cap_h: "The most rewarded friends per inviter per month (Damascus time)",
      invites: "Invite codes", inv_inviter: "Inviter", inv_friend: "Friend", inv_code: "Code", inv_flags: "Flags", inv_discount: "Discount", inv_reward: "Reward",
      inv_lesson: "Lesson", inv_same_phone: "other accounts on the same phone", inv_off: "The invite code is switched off now (Settings → Invite code).",
      groups: "Group lessons", gr_off: "Group lessons are switched off now (Settings → Group lessons).", gr_seats: "Seats", gr_paid: "paid", gr_min: "Minimum", gr_price: "Price per student", gr_check: "Check time",
      gr_open: "Open", gr_confirmed: "Going ahead", gr_cancelled: "Cancelled", gr_done: "Done", gr_cancel: "Cancel group lesson", gr_cancel_info: "The lesson is cancelled for every student and each gets the full amount back in their Dars balance.", gr_chat: "Chat", gr_no_msgs: "No messages",
      recordings: "Lesson recordings", rec_off: "Lesson recording is switched off now (Settings → Lesson recording).", rec_note: "Board and voice only, no video. The Dars team sees the list and can delete, but can't play a recording.", rec_minutes: "Length", rec_size: "Size", rec_pieces: "Pieces", rec_expires: "Deleted on", rec_recording: "Recording now", rec_ready: "Ready", rec_deleted: "Deleted", rec_expired: "Expired", rec_delete: "Delete recording", rec_delete_info: "The recording is deleted at once and nobody can play it after that. Its files are removed from storage.", rec_waiting: "files waiting to be removed", rec_total: "Total size kept", rec_delete_note: "Note (optional)",
      aiassist: "AI assistant", ai_off: "The assistant is switched off now (Settings → AI assistant for tutors).", ai_note: "Drafts a plan, game, homework or explanation for a tutor. Neither what the tutor typed nor the draft is kept, only who used it, when and the cost. Students and parents never use it.", ai_month_cost: "Cost this month", ai_budget: "Monthly budget", ai_requests: "Drafts this month", ai_failed: "Failed", ai_today: "Last 24 hours", ai_chosen: "Chosen", ai_choose: "Allow the assistant", ai_unchoose: "Remove from the assistant", ai_choose_h: "Click to switch: this tutor sees the assistant (also when the scope is chosen tutors only)", ai_add: "Add a tutor", ai_pick: "Pick a tutor", ai_last: "Last used", ai_kinds: "Kinds", ai_cost: "Cost", ai_none: "Nobody is chosen and nobody used it this month.", aik_plan: "plan", aik_quiz: "game", aik_homework: "homework", aik_explain: "explanation", s_aia_on: "AI assistant for tutors", s_aia_on_h: "✓ after adding the provider's key (DEEPSEEK_API_KEY or GEMINI_API_KEY) to the Supabase secrets and deploying the ai-assistant function. Starts off", s_aia_scope: "Who sees the assistant", s_aia_scope_h: "chosen = chosen tutors only (AI assistant page or the tutor's page) · all = every approved tutor", s_aia_provider: "AI provider", s_aia_provider_h: "deepseek or gemini. Needs its key in the Supabase secrets. Get the provider's written OK that it serves Syria", s_aia_model: "Model", s_aia_model_h: "Empty = the default (deepseek-flash or gemini-3.5-flash-lite). Change it only if the provider retires it", s_aia_daily: "Drafts per tutor per day", s_aia_daily_h: "Most drafts per tutor in 24 hours (failed tries count)", s_aia_budget: "Monthly budget (dollars)", s_aia_budget_h: "When it is reached the assistant stops for every tutor until next month. 0 = stopped", s_aia_pin: "Input price (dollars per million tokens)", s_aia_pin_h: "From the provider's price page. Used for the cost and the budget", s_aia_pout: "Output price (dollars per million tokens)", s_aia_pout_h: "From the provider's price page. Used for the cost and the budget",
      premium: "Premium plan", pr_off: "The premium plan is switched off now (Settings → Premium plan).", pr_note: "A monthly plan a tutor pays from their Dars balance: a «مميز» badge, a small lift in search, profile view and booking numbers, more room for their items, and more AI assistant drafts.", pr_switches: "Switches", pr_sw_all: "Whole plan", pr_sw_lift: "Search lift", pr_sw_charges: "Wallet charges", pr_on: "On", pr_off_short: "Off", pr_now: "Premium now", pr_income: "Income this month", pr_refunds: "Refunded this month", pr_price: "Monthly price", pr_until: "Ends", pr_grace_until: "Grace until", pr_renew: "Renews", pr_paid: "Paid in all", pr_charges: "Charges", pr_st_active: "Active", pr_st_grace: "Grace (balance short)", pr_st_expired: "Ended", pr_granted: "Days from Dars", pr_paused: "Active (charges paused)", pr_grant: "Give days", pr_grant_days: "Days (1 to 366)", pr_grant_info: "The days are added without taking anything from the tutor's balance. If the tutor is premium now they are added after the last day.", pr_pick: "Pick a tutor", pr_refund: "Refund fee", pr_refund_info: "This charge goes back to the tutor's Dars balance. Each charge can be refunded once. The plan keeps running unless you choose Refund and end plan.", pr_refund_end: "Refund and end plan", pr_refunded: "Refunded", pr_end: "End plan", pr_end_info: "The plan ends now and the badge and extras go. Nothing is refunded by this; use Refund fee for that.", pr_none: "Nobody has joined yet.", s_pr_on: "Premium plan (whole plan)", s_pr_on_h: "Off = no sign-ups, no badge, no search lift, no charges. Starts off", s_pr_lift: "Premium plan: search lift", s_pr_lift_h: "Off = search is in its usual order at once; the badge and other extras stay", s_pr_charges: "Premium plan: wallet charges", s_pr_charges_h: "Off = nothing is taken and tutors can't join. Running plans keep working until you switch it back on", s_pr_price: "Monthly price (dollars)", s_pr_price_h: "Taken from the tutor's balance each period. The tutor sees it before joining", s_pr_period: "Period (days)", s_pr_period_h: "How often the plan renews", s_pr_grace: "Grace days", s_pr_grace_h: "If the balance is short at renewal the extras stay this many days, then the plan ends", s_pr_points: "Search lift (points)", s_pr_points_h: "3 = about half a star. At most 10. Only in the best-match order", s_pr_minr: "Lowest rating for the lift", s_pr_minr_h: "A premium tutor rated below this gets no lift", s_pr_minc: "Fewest reviews for the lift", s_pr_minc_h: "A premium tutor with fewer reviews gets no lift", s_pr_items: "Items and templates for premium", s_pr_items_h: "Other tutors: 500", s_pr_ai: "AI assistant for premium tutors", s_pr_ai_h: "✓ = a premium tutor may use the assistant (when it is on) even if not chosen", s_pr_ai_extra: "Extra drafts a day for premium", s_pr_ai_extra_h: "Added to the daily draft limit", s_pr_comm: "Premium tutor commission", s_pr_comm_h: "0 = no change (the default). Used when lower than the tutor's usual commission",
      s_group_on: "Group lessons", s_group_on_h: "A tutor publishes one lesson for several students. Starts off. Raise the minimum app build to the first build with group lessons before switching on.", s_group_min: "Fewest students", s_group_min_h: "With fewer paid students at the check time, the lesson is cancelled and everyone is refunded.", s_group_max: "Most students", s_group_max_h: "The most seats a tutor can choose for a group lesson (6 or fewer to start).", s_group_cut: "Check time (hours before the start)", s_group_cut_h: "This many hours before the start, Dars decides: the lesson goes ahead or is cancelled.",
      s_rec_on: "Lesson recording", s_rec_on_h: "Board and voice only. Tutor and student agree in each lesson, and the parent for ages 13-17. Starts off. Switch on after the recording-cleanup function is deployed and connected.", s_rec_keep: "Days a recording is kept", s_rec_keep_h: "After that it can't be played and its files are removed.", s_rec_max: "Longest recording (minutes)", s_rec_max_h: "A recording stops by itself after this long.",
      inv_waiting: "Waiting for the first lesson", inv_discounted: "Discount on a lesson", inv_rewarded: "Rewarded", inv_no_reward: "No reward", inv_reversed: "Reward taken back", inv_no_discount: "No discount",
      flag_inviter_phone: "Inviter's own phone", flag_second_account: "Second account on one phone", flag_no_phone_id: "No phone id", flag_shared_phone: "Shared phone",
      flag_shared_receipt: "Shared receipt", flag_monthly_cap: "Monthly cap reached", flag_not_paid: "Not paid", flag_inviter_inactive: "Inviter not active", flag_cancelled_late: "Cancelled late",
      s_support: "Support WhatsApp", s_support_h: "Shown in the app and website",
      s_turn_urls: "Call relay (TURN) server URLs", s_turn_urls_h: "Makes video calls work on mobile data. Example: turn:global.relay.metered.ca:80, turns:global.relay.metered.ca:443?transport=tcp",
      s_turn_user: "TURN username", s_turn_user_h: "From your free Metered or Cloudflare account",
      s_turn_pass: "TURN credential", s_turn_pass_h: "Sent to the app only when a call starts. Never shown here: press Replace to type a new one.",
      secret_set: "Set ✓", secret_not_set: "Not set", secret_replace: "Replace", secret_new: "New password",
      s_guarantee: "First-hour guarantee", s_guarantee_h: "Full refund if not satisfied",
      s_font: "App font", s_font_h: "Used the next time the app is opened.", s_curricula: "Curricula offered", s_curricula_h: "An unticked curriculum disappears from sign-up and search, and stays for those who chose it before.",
      pw_show: "Show password", pw_hide: "Hide password", age_changes: "Year-of-birth changes (under 18 → 18+)", age_from_to: "From → to", age_waits_for: "Waiting for", age_by_parent: "Parent (not decided yet)", age_by_admin: "Dars team", age_refuse_q: "The old year stays and the user is told.", parent: "Parent",
      saved: "Saved", done: "Done", error: "Something went wrong", login_t: "Admin sign in", email: "Email", password: "Password", signin: "Sign in",
      not_admin: "This account is not an admin", mfa_t: "Two-step sign-in", mfa_enroll_h: "Scan this code with an authenticator app on your phone (Google Authenticator, Microsoft Authenticator or another), then type the 6-digit code it shows. You will need a code at every sign-in.", mfa_key: "Or type this key in the app:", mfa_verify_h: "Type the 6-digit code from the authenticator app on your phone.", mfa_code: "Code", mfa_go: "Confirm", mfa_bad: "That code didn't work or has run out. Check the time on your phone and try again.", mfa_fail: "Could not set up the second step: ", menu: "Menu", ago_now: "now", ago_m: "m", ago_h: "h", ago_d: "d",
      wallet_hint: "Shows in the user's wallet with the reason", lessons_count: "lessons", open_tutor: "Open profile",
      set_password: "Change password", new_password: "New password (at least 10 characters; the user is signed out everywhere)", pw_hint: "Passwords are stored encrypted and can't be viewed by anyone — type a new one and send it to the user.", pw_saved: "Password changed", email: "Email",
      g_safety: "Safety & monitoring", chats: "Chat monitor", alerts: "Security alerts", a_alerts: "New security alerts",
      k_phone: "Phone number", k_email: "Email address", k_link: "Outside contact link", k_contact_request: "Asked for contact outside Dars", k_handle: "Social handle (@)", k_possible: "Possible number (not hidden)", src_tutor_profile: "Tutor profile", src_review: "Review", src_lesson_link: "Lesson link", src_profile: "Account name", src_teach_item: "Material / game / library", src_review_card: "Review card", src_homework: "Homework", src_lesson_notes: "Lesson notes", src_lesson_board: "Board", src_lesson_plan: "Lesson plan", src_lesson_file: "Lesson file", src_quiz_result: "Quiz answers", src_lesson: "Lesson (summary / note / cancel reason)", contact_warn: "Contact details were hidden in this profile", contact_warn_h: "The tutor wrote a phone number, e-mail or social handle in their about, first lesson text, headline or name. It was hidden before saving (•••). Check the Flags page before approving.", sender: "Sender",
      reviewed: "Reviewed", mark_reviewed: "Mark reviewed", open_chat: "Open chat", messages_n: "messages", flags_n: "alerts",
      alarm_title: "Security alert", alarm_did: "shared or asked for contact details", alarm_where: "in the chat between", and: "and", silence: "Silence",
      hidden_other: "Hidden from the other person", sender: "Sender", where: "Where", detected: "Detected", message: "Message",
      flagged_only: "With alerts", last_activity: "Last activity", conversation: "Chat", kind_voice: "🎤 Voice message", kind_image: "📷 Photo",
      kind_file: "📎 File / video", kind_call: "📞 Call / session link", kind_system: "System", open_file: "Open", alarm_enable: "Turn on alarm sound & notifications",
      alarm_ready: "Alarm sound is on", alarm_hint: "The alarm rings when a phone number or a request to talk outside Dars is detected in any chat. Keep this page open.",
      live_on: "Live monitoring", live_question: "Live-help question", live_question_by: "in a live-help question by", no_messages: "No messages", role_tutor: "Tutor", role_admin: "Admin", parties: "People",
      // Batch 11 (14.10): the library page
      library: "Library", lib_pending: "Waiting for review", lib_approved: "In the library", lib_dars: "Dars items", lib_reported: "Reported",
      lib_add: "Add a Dars item", lib_title: "Title", lib_kind_quiz: "Game / test", lib_kind_plan: "Lesson plan", lib_kind_material: "Material",
      lib_level_test: "Level test", lib_owner: "Owner", lib_by_dars: "Dars team", lib_rights: "Right to share", lib_own: "Made it themselves",
      lib_official: "Official public material", lib_where: "Subject and year", lib_grade: "School year", lib_file: "File", lib_open: "Open", lib_reports: "Reports",
      lib_reject_reason: "Reason (sent to the tutor)", lib_archive: "Remove", lib_archive_q: "It is hidden from everyone; nothing is deleted.",
      lib_type: "Type", mt_lesson: "Lesson", mt_worksheet: "Worksheet", mt_summary: "Summary", mt_exam_bac: "Past baccalaureate exam",
      mt_exam_ninth: "Past ninth-grade exam", mt_other: "Other", lib_track: "Track", tr_none: "—", tr_scientific: "Scientific", tr_literary: "Literary",
      lib_year: "Exam year", lib_unit: "Unit", lib_note: "Text or note", lib_file_hint: "PDF or a picture, up to 20 MB",
      lib_need: "Add a file or write the text", lib_too_big: "The file is over 20 MB", lib_bad_file: "The file must be a PDF or a picture",
      lib_rule: "Rights rule: tutors share only what they made themselves or official public material of the Ministry of Education (such as past exam papers), never pages of commercial books or other people's work. Nothing shows to others before you approve it, anyone can report an item, and it is removed when a rights holder complains.",
      t_teach_item: "Library item", lib_questions: "questions", lib_saved: "Added to the library", lib_to_reports: "Open reports",
      // Build 83 (17 Dec): settings history for every setting, payment deadlines, packages, refund box, tutor cancellations
      never_changed: "Not changed from the dashboard yet", s_unpaid_hold: "Booking payment deadline (hours)",
      s_unpaid_hold_h: "A booking with no receipt is cancelled after this many hours and the tutor's time is free again (counted from the booking or the last rejected receipt). A receipt being checked is never cancelled",
      s_top_up_min_h: "In dollars — the smallest credit top-up accepted", s_top_up_max_h: "In dollars — the largest credit top-up accepted",
      packages_t: "Packages", pk_hours: "Hours", pk_used: "used", pk_back: "Back to balance", pk_refund: "Refund / remove",
      pk_refund_title: "Close the package", pk_refund_do: "Return the unused part to the student's balance", pk_remove_only: "Close without refund",
      pk_refund_info: "The package is closed and can no longer be booked from. Lessons already booked from it stay as they are; if one is cancelled later, its share goes back to the student's balance.",
      pk_booked: "Lessons booked from this package stay as they are", pk_receipt_wait: "A receipt is waiting for review — confirm or reject it first",
      pk_note: "Note (shows in the student's wallet)", pk_nothing: "Nothing goes back to the balance", pk_closed: "Closed", used_up: "Used up",
      pk_will_back: "Goes back to the student's Dars balance", lesson_n: "Lesson #", refund_back: "Goes back to the student's balance",
      refund_minutes: "minutes go back to the student's package (no money)", refund_earning: "The tutor's earning from this lesson is taken back", refund_nothing: "Nothing was paid for this lesson",
      tutor_cancels: "Cancelled by tutor (180 days)",
    },
  };

  // ------------------------------------------------------------------ state
  const store = {
    get(k) { try { return localStorage.getItem("dars-admin-" + k); } catch (e) { return null; } },
    set(k, v) { try { localStorage.setItem("dars-admin-" + k, v); } catch (e) { /* ignore */ } },
  };
  const PAGES = ["today", "problems", "export", "overview", "tutors", "students", "lessons", "groups", "recordings", "live", "payments", "payouts", "premium", "alerts", "chats", "reviews", "reports", "library", "leads", "invites", "aiassist", "catalog", "config"];
  const S = {
    lang: store.get("lang") || "ar", page: "today", mode: "demo", user: null, ready: false,
    data: {}, err: {}, tab: {}, q: {}, drawer: null, dialog: null, toast: null, navOpen: false, busy: false,
    openFlags: 0, alarm: null, thread: null,
  };
  const t = (k) => (I18N[S.lang][k] ?? I18N.en[k] ?? k);

  // ------------------------------------------------------------------ utils
  const esc = (v) => String(v ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
  const usd = (v) => "$" + Number(v || 0).toLocaleString("en-US", { minimumFractionDigits: 2, maximumFractionDigits: 2 });
  // Round F: amounts are kept in dollars; with a rate set, the admin also sees Syrian pounds (to check receipts).
  const sypRate = () => Number((S.data.settings || {}).usd_to_syp) || 0;
  const M = window.DarsMoney;
  const sypOf = (v) => M.usdToSyp(v, sypRate()); // Round I1b: one rounding, same as the app
  const money = (v) => sypRate() > 0
    ? `${sypOf(v).toLocaleString("en-US")} ${S.lang === "ar" ? "ل.س" : "SYP"} <span class="muted small">(${usd(v)})</span>`
    : usd(v);
  const moneyText = (v) => sypRate() > 0 ? `${sypOf(v).toLocaleString("en-US")} ${S.lang === "ar" ? "ل.س" : "SYP"} (${usd(v)})` : usd(v);
  const money0 = (v) => "$" + Math.round(Number(v || 0)).toLocaleString("en-US");
  const locale = () => (S.lang === "ar" ? "ar-SY-u-nu-latn" : "en-GB");
  const fmtDate = (d) => d ? new Intl.DateTimeFormat(locale(), { day: "numeric", month: "short" }).format(new Date(d)) : "—";
  const fmtDateTime = (d) => d ? new Intl.DateTimeFormat(locale(), { day: "numeric", month: "short", hour: "numeric", minute: "2-digit" }).format(new Date(d)) : "—";
  // Launch fixes (C.5): the device of each lesson join / leave, as the app sent it (older apps send none).
  const attDevice = (a) => (a && a.device ? ` (${t("dev_" + a.device) === "dev_" + a.device ? a.device : t("dev_" + a.device)})` : "");
  const fmtTime = (d) => d ? new Intl.DateTimeFormat(locale(), { hour: "numeric", minute: "2-digit" }).format(new Date(d)) : "—";
  const ago = (d) => {
    const m = Math.round((Date.now() - new Date(d)) / 60000);
    if (m < 1) return t("ago_now");
    if (m < 60) return m + " " + t("ago_m");
    if (m < 1440) return Math.round(m / 60) + " " + t("ago_h");
    return Math.round(m / 1440) + " " + t("ago_d");
  };
  const subjName = (id) => { const s = (S.data.subjects || []).find((x) => x.id === id); return s ? (S.lang === "ar" ? s.name_ar : s.name_en) : (id || "—"); };
  const levelName = (id) => { const s = (S.data.levels || []).find((x) => x.id === id); return s ? (S.lang === "ar" ? s.name_ar : s.name_en) : (id || "—"); };
  const COLORS = ["#2F6BFF", "#7B61FF", "#0E8F7E", "#F59E0B", "#22B573", "#E5484D", "#5B45D6", "#0EA5E9", "#EC4899"];
  const colorFor = (s) => COLORS[[...String(s || "?")].reduce((a, c) => a + c.charCodeAt(0), 0) % COLORS.length];
  const initial = (n) => String(n || "?").replace(/^(م\.|أ\.|د\.|الشيخ)\s*/, "").charAt(0);
  const person = (name, sub) => `<div class="person"><span class="avatar" style="background:${colorFor(name)}">${esc(initial(name))}</span><div><b>${esc(name)}</b>${sub ? `<small>${esc(sub)}</small>` : ""}</div></div>`;
  const TONE = {
    approved: "good", pending: "warn", rejected: "bad", active: "good", blocked: "bad", deleted: "",
    confirmed: "info", pending_payment: "warn", delivered: "good", cancelled: "", disputed: "bad", no_show: "bad",
    paid: "good", under_review: "warn", failed: "bad", refunded: "info",
    requested: "warn", open: "warn", matched: "good", expired: "",
    visible: "good", hidden: "", resolved: "good", dismissed: "",
    new: "warn", contacted: "info", converted: "good", closed: "", reviewed: "good",
  };
  const REPORT_OPEN_TONE = "bad";
  const pill = (status, label) => `<span class="pill ${status === "open" && label === "report" ? REPORT_OPEN_TONE : TONE[status] || ""}">${esc(t(status))}</span>`;
  const match = (row, q, fields) => !q || fields.some((f) => String(row[f] ?? "").toLowerCase().includes(q.toLowerCase()));
  const icon = (name) => {
    const p = {
      today: '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',
      problems: '<path d="M8 6V4h8v2M5 9h14M7 9v6a5 5 0 0010 0V9M3 13h4M17 13h4M4 19l3-2M20 19l-3-2"/>',
      export: '<path d="M12 3v12M7 10l5 5 5-5"/><path d="M4 17v3h16v-3"/>',
      overview: '<path d="M4 13h6V4H4zM14 20h6v-9h-6zM4 20h6v-4H4zM14 4v4h6V4z"/>',
      tutors: '<circle cx="12" cy="8" r="4"/><path d="M4 21c1-4 4-6 8-6s7 2 8 6"/><path d="M17 4l2 2 3-3"/>',
      students: '<circle cx="9" cy="8" r="3.5"/><path d="M2.5 20c.8-3.5 3.4-5.5 6.5-5.5s5.7 2 6.5 5.5"/><circle cx="17" cy="9" r="2.5"/><path d="M17 14c2.4 0 4 1.6 4.5 4"/>',
      lessons: '<rect x="3" y="5" width="18" height="16" rx="2"/><path d="M3 10h18M8 3v4M16 3v4"/>',
      live: '<path d="M13 2L4 14h7l-1 8 9-12h-7l1-8z"/>',
      payments: '<rect x="3" y="5" width="18" height="14" rx="2"/><path d="M3 10h18M7 15h4"/>',
      payouts: '<path d="M12 3v14M6 11l6 6 6-6"/><path d="M4 21h16"/>',
      reviews: '<path d="M12 3l2.8 5.7 6.2.9-4.5 4.4 1.1 6.2L12 17.3 6.4 20.2l1.1-6.2L3 9.6l6.2-.9z"/>',
      reports: '<path d="M5 21V4h11l-1.5 4L16 12H5"/>',
      leads: '<path d="M4 5h16v11H9l-5 4z"/><path d="M8 10h8"/>',
      groups: '<circle cx="8" cy="9" r="3"/><circle cx="16" cy="9" r="3"/><circle cx="12" cy="5" r="2.5"/><path d="M2 20c.6-3 3-5 6-5s5.4 2 6 5M10 20c.6-3 3-5 6-5s5.4 2 6 5"/>',
      recordings: '<circle cx="12" cy="12" r="8"/><circle cx="12" cy="12" r="3" fill="currentColor"/>',
      premium: '<path d="M12 3l2.6 5.6 6 .7-4.5 4.1 1.2 6L12 16.5 6.7 19.4l1.2-6L3.4 9.3l6-.7z"/>',
      aiassist: '<path d="M12 3l2 5 5 2-5 2-2 5-2-5-5-2 5-2z"/><path d="M19 15l.8 2 2 .8-2 .8-.8 2-.8-2-2-.8 2-.8z"/>',
      invites: '<rect x="3" y="8" width="18" height="13" rx="2"/><path d="M12 8v13M3 12h18M12 8c-2-4-6-4-6-1.5S9 8 12 8c3 0 6-.5 6-3S14 4 12 8z"/>',
      library: '<path d="M4 4h4v16H4zM10 4h4v16h-4z"/><path d="M16 5l3.5-1 3 15.5-3.5 1z"/>',
      catalog: '<path d="M4 5a2 2 0 012-2h13v16H6a2 2 0 00-2 2z"/><path d="M4 19a2 2 0 012-2h13"/>',
      config: '<circle cx="12" cy="12" r="3"/><path d="M12 2v3M12 19v3M2 12h3M19 12h3M4.9 4.9l2.1 2.1M17 17l2.1 2.1M4.9 19.1L7 17M17 7l2.1-2.1"/>',
      menu: '<path d="M4 7h16M4 12h16M4 17h16"/>',
      chats: '<path d="M4 5h12v8H8l-4 3z"/><path d="M8 16v1h8l4 3V9h-4"/>',
      alerts: '<path d="M12 3l9 16H3z"/><path d="M12 10v4M12 17v.5"/>',
    }[name] || "";
    return `<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${p}</svg>`;
  };

  // ------------------------------------------------------------------ data layer: demo
  function demoApi() {
    const DB = JSON.parse(JSON.stringify(window.DARS_DEMO));
    // 20 Dec (4): the Today page from the sample data
    const demoToday = () => {
      const pay = DB.payments.filter((p) => p.status === "under_review" || p.status === "pending");
      const lv = (DB.live_requests || []).filter((r) => r.status === "open");
      const fl = (DB.flags || []).filter((f) => f.status === "new");
      const rep = DB.reports.filter((r) => r.status === "open");
      return {
        counts: { payments_waiting: pay.length, bookings_refused: 0, bookings_expired: 0, calls_failed: 0, calls_missed: 0, crashes: 0,
          contact_flags: fl.length, contact_flags_new: fl.length, user_reports: rep.length, user_reports_open: rep.length, live_waiting: lv.length, invite_flags: 0 },
        payments: pay.slice(0, 5).map((p) => ({ id: p.id, created_at: p.created_at, amount: p.amount, method: p.method, status: p.status, who: p.user_name })),
        bookings: [], calls: [], crashes: [], invites: [], age_refusals: { count: 0, list: [] },
        flags: fl.slice(0, 5).map((f) => ({ id: f.id, at: f.created_at, kind: f.kind, sender: f.sender_name || "", excerpt: f.excerpt || "", status: f.status })),
        reports: rep.slice(0, 5).map((r) => ({ id: r.id, at: r.created_at, target_type: r.target_type, reason: r.reason, status: r.status, reporter: r.reporter_name || "" })),
        live: lv.slice(0, 5).map((r) => ({ id: r.id, at: r.created_at, student: r.student_name || "", subject_id: r.subject_id, body: r.body || "" })),
      };
    };
    const find = (arr, id, key = "id") => DB[arr].find((x) => x[key] === id);
    const wait = (v) => new Promise((r) => setTimeout(() => r(v), 120));
    const day = (d) => new Date(d).toISOString().slice(0, 10);
    // Batch 11: the same four lists as admin_library_items, from the demo items
    // Build 83: what closing a package would return (unused share of the price), and a lesson refund preview
    const demoPackageDue = (p) => p.status === "cancelled" || p.status === "pending_payment" ? 0
      : Math.round(p.price * Math.max(p.total_hours * 60 - p.used_minutes, 0) / (p.total_hours * 60) * 1e6) / 1e6;
    const demoLibrary = (state) => (DB.teach_items || []).filter((x) => !x.archived_at && (state === "pending" ? x.library === "pending"
      : state === "dars" ? !x.owner_id : state === "approved" ? x.library === "approved" : state === "reported" ? x.reports > 0 : x.library !== "no"));
    return {
      async reviewLibrary(id, ok, note) { const x = find("teach_items", id); x.library = ok ? "approved" : "rejected"; x.review_note = note || null; return wait(); },
      async archiveLibrary(id) { find("teach_items", id).archived_at = new Date().toISOString(); return wait(); },
      async addLibraryItem(item, file) {
        const iid = "ti-" + Date.now();
        DB.teach_items.unshift({ ...item, id: iid, owner_id: null, owner_name: "", library: "approved", reports: 0, updated_at: new Date().toISOString(),
          ...(file ? { file_path: "library/dars/" + iid + "/" + file.name, file_name: file.name } : {}) });
        return wait();
      },
      async load(name) {
        if (name === "today") return wait(demoToday());
        if (name === "problems") return wait(JSON.parse(JSON.stringify(DB.problems || [])));
        if (name === "settings") return wait({ ...DB.settings });
        if (name === "settings_changes") return wait(JSON.parse(JSON.stringify(DB.settings_changes || [])));
        if (name === "packages") return wait(JSON.parse(JSON.stringify((DB.packages || []).map((p) => ({ ...p, refund_amount: demoPackageDue(p) })))));
        if (name.startsWith("lib_")) return wait(JSON.parse(JSON.stringify(demoLibrary(name.slice(4)))));
        return wait(JSON.parse(JSON.stringify(DB[name] ?? [])));
      },
      async stats() {
        const since = Date.now() - 30 * 864e5, today = day(Date.now());
        const paid = DB.payments.filter((p) => p.status === "paid");
        const days = [...Array(14)].map((_, i) => day(Date.now() - (13 - i) * 864e5));
        const subj = {};
        DB.lessons.forEach((l) => { if (new Date(l.created_at) > since) subj[l.subject_id] = (subj[l.subject_id] || 0) + 1; });
        return wait({
          students: DB.students.filter((s) => s.status === "active").length,
          tutors_approved: DB.tutors.filter((x) => x.verification === "approved").length,
          tutors_pending: DB.tutors.filter((x) => x.verification === "pending").length,
          tutors_online: DB.tutors.filter((x) => x.available_now).length,
          lessons_delivered_period: DB.lessons.filter((l) => l.status === "delivered" && new Date(l.starts_at) > since).length,
          revenue_period: paid.filter((p) => new Date(p.paid_at) > since).reduce((a, p) => a + p.amount, 0),
          commission_period: DB.lessons.filter((l) => l.status === "delivered" && new Date(l.starts_at) > since).reduce((a, l) => a + l.commission, 0),
          receipts_to_review: DB.payments.filter((p) => p.status === "under_review").length,
          payouts_requested_count: DB.payouts.filter((p) => ["requested", "approved"].includes(p.status)).length,
          payouts_requested: DB.payouts.filter((p) => ["requested", "approved"].includes(p.status)).reduce((a, p) => a + p.amount, 0),
          live_today: DB.live_requests.filter((q) => day(q.created_at) === today).length,
          live_matched_today: DB.live_requests.filter((q) => day(q.created_at) === today && q.status === "matched").length,
          open_reports: DB.reports.filter((r) => r.status === "open").length,
          disputed_lessons: DB.lessons.filter((l) => l.status === "disputed").length,
          new_leads: DB.leads.filter((l) => l.status === "new").length,
          daily_revenue: days.map((d) => ({ day: d, amount: paid.filter((p) => day(p.paid_at) === d).reduce((a, p) => a + p.amount, 0) })),
          top_subjects: Object.entries(subj).sort((a, b) => b[1] - a[1]).slice(0, 6).map(([subject_id, lessons]) => ({ subject_id, lessons })),
        });
      },
      async verifyTutor(id, status, reason) { const x = find("tutors", id, "user_id"); x.verification = status; x.rejection_reason = status === "rejected" ? reason : null; return wait(); },
      async deleteNow(id) { DB.deletions = (DB.deletions || []).filter((d) => d.user_id !== id); return wait(); },
      async decideAge(id) { DB.agechanges = (DB.agechanges || []).filter((d) => String(d.id) !== String(id)); return wait(); },
      async reviewChanges(id, ok) { const x = find("tutors", id, "user_id"); if (ok && x.pending_changes) Object.assign(x, x.pending_changes); x.pending_changes = null; return wait(); },
      async setRecordChecked(id, on) { const x = find("tutors", id, "user_id"); x.record_checked_at = on ? x.record_checked_at || new Date().toISOString() : null; return wait(); },
      async setUserStatus(id, status) { const x = find("students", id) || find("tutors", id, "user_id"); if (x.account_status !== undefined) x.account_status = status; else x.status = status; return wait(); },
      async setPassword() { return wait(); },
      async walletAdjust(id, amount, note) { const x = find("students", id); x.balance = Math.round((x.balance + amount) * 1e6) / 1e6; return wait(note); },
      async refundLesson(id) {
        const l = find("lessons", id); l.status = "cancelled";
        DB.payments.filter((p) => p.lesson_id === id && p.status === "paid").forEach((p) => (p.status = "refunded"));
        DB.reports.filter((r) => r.target_id === id && r.status === "open").forEach((r) => { r.status = "resolved"; r.resolution_note = "Refunded"; });
        return wait();
      },
      async cancelGroup(id) { const g = find("groups", id); g.status = "cancelled"; return wait(); },
      async deleteRecording(id) { const r = find("recordings", id); r.status = "deleted"; return wait(); },
      async crashFull(id) { return wait((((S.data.today || {}).crashes) || []).find((x) => x.id === id)?.message || ""); },
      async premiumGrant(tutor, days) {
        const P = DB.premium; let r = P.tutors.find((x) => x.tutor_id === tutor);
        if (!r) { const tt = DB.tutors.find((x) => x.user_id === tutor) || {}; r = { tutor_id: tutor, full_name: tt.full_name, status: "expired", auto_renew: false, paid_total: 0, charges: [] }; P.tutors.push(r); }
        const base = r.status === "active" && r.period_end && new Date(r.period_end) > new Date() ? new Date(r.period_end) : new Date();
        Object.assign(r, { status: "active", premium: true, granted: true, period_end: new Date(base.getTime() + days * 864e5).toISOString() }); return wait();
      },
      async premiumRefund(charge, note, end) {
        for (const r of DB.premium.tutors) { const c = (r.charges || []).find((x) => String(x.id) === String(charge)); if (c) { c.refunded_at = new Date().toISOString(); if (end) Object.assign(r, { status: "expired", premium: false, auto_renew: false }); } }
        return wait(note);
      },
      async premiumEnd(tutor) { const r = DB.premium.tutors.find((x) => x.tutor_id === tutor); Object.assign(r, { status: "expired", premium: false, auto_renew: false }); return wait(); },
      async groupMessages() { return wait([]); },
      async releaseLesson(id, note) {
        find("lessons", id).status = "delivered";
        DB.reports.filter((r) => r.target_id === id && r.status === "open").forEach((r) => { r.status = "dismissed"; r.resolution_note = note; });
        return wait();
      },
      async confirmPayment(id, amount) {
        const p = find("payments", id); p.status = "paid"; p.paid_at = new Date().toISOString();
        if (amount != null && p.purpose === "top_up" && amount !== p.amount) { p.requested_amount = p.amount; p.amount = amount; }
        const l = find("lessons", p.lesson_id); if (l && l.status === "pending_payment") l.status = "confirmed";
        return wait();
      },
      async failPayment(id) { find("payments", id).status = "failed"; return wait(); },
      async processPayout(id, status, note) { const p = find("payouts", id); p.status = status; p.admin_note = note || p.admin_note; return wait(); },
      async setReviewStatus(id, status) { find("reviews", id).status = status; return wait(); },
      async resolveReport(id, status, note) { const r = find("reports", id); r.status = status; r.resolution_note = note; return wait(); },
      async updateLead(id, status) { find("leads", id).status = status; return wait(); },
      async saveSubject(row) { Object.assign(find("subjects", row.id), row); return wait(); },
      async addSubject(nameAr, nameEn) {
        const base = nameEn.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "").slice(0, 30) || "subject";
        let id = base, n = 1; while (DB.subjects.some((x) => x.id === id)) id = base + "-" + (++n);
        DB.subjects.push({ id, name_ar: nameAr, name_en: nameEn, icon: "menu_book", color: "#5B45D6", sort: Math.max(0, ...DB.subjects.map((x) => x.sort || 0)) + 1, active: true });
        return wait();
      },
      async saveSettings(obj) {
        Object.assign(DB.settings, obj);
        const at = new Date().toISOString();
        DB.settings_changes = [...Object.entries(obj).map(([key, value]) => ({ key, changed_at: at, changed_by: "مدير تجريبي", value: key === "turn_credential" ? null : value })),
          ...(DB.settings_changes || []).filter((c) => !(c.key in obj))];
        return wait();
      },
      async refundPackage(id, note, refund) {
        const p = find("packages", id); const amt = refund ? demoPackageDue(p) : 0;
        p.status = "cancelled"; p.closed_at = new Date().toISOString(); p.closed_refund = refund;
        const st = find("students", p.student_id); if (st && amt) st.balance = Math.round((st.balance + amt) * 1e6) / 1e6;
        return wait(amt);
      },
      async refundPreview(id) {
        const l = find("lessons", id); if (!l) return wait(null);
        const paid = DB.payments.filter((p) => p.lesson_id === id && p.status === "paid").reduce((a, p) => a + p.amount, 0);
        return wait({ number: l.number, status: l.status, amount: l.package_id ? 0 : paid, package_minutes: l.package_id ? l.duration_min : 0, tutor_earning: l.status === "delivered" ? l.price - l.commission : 0 });
      },
      async thread(id) { return wait({ messages: JSON.parse(JSON.stringify((DB.messages || {})[id] || [])) }); },
      async setFlag(id, status) { const f = (DB.flags || []).find((x) => String(x.id) === String(id)); if (f) f.status = status; return wait(); },
      async flagCount() { return (DB.flags || []).filter((f) => f.status === "new").length; },
      async flagRow(id) { return (DB.flags || []).find((x) => String(x.id) === String(id)); },
      // 20 Dec (10, 11)
      async setProblemStatus(id, status) { const r = (DB.problems || []).find((x) => String(x.id) === String(id)); if (r) r.status = status; return wait(); },
      async problemShot() { return null; },
      async exportMonth(kind, month) {
        const m = String(month).slice(0, 7);
        const inMonth = (d) => String(d || "").slice(0, 7) === m;
        const rows = kind === "bookings" ? DB.lessons.filter((l) => inMonth(l.starts_at)).map((l) => ({ lesson: l.number, starts_at: l.starts_at, status: l.status, student: l.student_name, tutor: l.tutor_name, price_usd: l.price, commission_usd: l.commission, tutor_share_usd: l.price - l.commission }))
          : kind === "payments" ? DB.payments.filter((p) => inMonth(p.created_at)).map((p) => ({ payment: p.id, created_at: p.created_at, person: p.user_name, method: p.method, status: p.status, amount_usd: p.amount }))
          : [];
        return wait({ kind, month: m, usd_to_syp: DB.settings.usd_to_syp || null, rows });
      },
    };
  }

  // ------------------------------------------------------------------ data layer: Supabase
  function liveApi(sb) {
    const must = ({ data, error }) => { if (error) throw new Error(error.message); return data; };
    const rpc = async (fn, args) => must(await sb.rpc(fn, args));
    const lists = {
      tutors: () => sb.from("admin_tutors").select("*").order("joined_at", { ascending: false }).limit(1000),
      lessons: () => sb.from("admin_lessons").select("*").order("starts_at", { ascending: false }).limit(500),
      payments: () => sb.from("admin_payments").select("*").order("created_at", { ascending: false }).limit(500),
      payouts: () => sb.from("admin_payouts").select("*").order("created_at", { ascending: false }).limit(300),
      live_requests: () => sb.from("admin_live_requests").select("*").order("created_at", { ascending: false }).limit(300),
      reviews: () => sb.from("admin_reviews").select("*").order("created_at", { ascending: false }).limit(500),
      leads: () => sb.from("leads").select("*").order("created_at", { ascending: false }).limit(500),
      subjects: () => sb.from("subjects").select("*").order("sort"),
      levels: () => sb.from("study_levels").select("*").order("sort"),
      conversations: () => sb.from("admin_conversations").select("*").order("last_message_at", { ascending: false }).limit(500),
      flags: () => sb.from("admin_message_flags").select("*").order("created_at", { ascending: false }).limit(500),
      deletions: () => sb.from("admin_account_deletions").select("*").eq("status", "waiting").order("delete_after"),
      curricula: () => sb.from("curricula").select("*").order("sort"),
      agechanges: () => sb.from("admin_age_changes").select("*").eq("status", "waiting").order("created_at"),
      packages: () => sb.rpc("admin_packages", {}), // Build 83 (3a)
      invites: () => sb.rpc("admin_invite_redemptions", {}), // Feature 4 (20 Dec)
      groups: () => sb.rpc("admin_group_lessons", {}), // Feature 6 (21 Dec)
      recordings: () => sb.rpc("admin_lesson_recordings", {}), // Feature 7 (21 Dec)
      aiassist: () => sb.rpc("admin_ai_assistant_usage", {}), // Feature 8 (22 Dec)
      premium: () => sb.rpc("admin_premium_list", {}), // Feature 9 (22 Dec)
    };
    return {
      async load(name) {
        if (name === "tutors") {
          // Build 83: lessons the tutor cancelled in the last 180 days (tutor_stats.tutor_cancels; the list loads without it)
          const rows = must(await lists.tutors());
          try {
            const st = must(await sb.from("tutor_stats").select("*"));
            const by = Object.fromEntries(st.map((x) => [x.tutor_id, x]));
            const out = rows.map((r) => ({ ...r, tutor_cancels: by[r.user_id] ? by[r.user_id].tutor_cancels ?? null : null }));
            // 20 Dec (8): each tutor's start checklist % (before that database step the column stays empty)
            try {
              const cl = await rpc("admin_tutor_checklists");
              const pc = Object.fromEntries((cl || []).map((x) => [x.tutor_id, x]));
              return out.map((r) => ({ ...r, start: pc[r.user_id] || null }));
            } catch (_) { return out; }
          } catch (_) { return rows; }
        }
        if (lists[name]) return must(await lists[name]());
        if (name === "students") {
          // Batch 3-fix2: admin accounts are listed too (marked "Admin"), so their balance can be corrected here.
          const people = must(await sb.from("profiles").select("*").in("role", ["student", "parent", "admin"]).order("created_at", { ascending: false }).limit(1000));
          const bal = must(await sb.from("wallet_balances").select("*"));
          const by = Object.fromEntries(bal.map((b) => [b.user_id, Number(b.balance)]));
          return people.map((p) => ({ ...p, balance: by[p.id] || 0 }));
        }
        if (name === "reports") {
          const rows = must(await sb.from("reports").select("*, reporter:profiles!reporter_id(full_name)").order("created_at", { ascending: false }).limit(300));
          return rows.map((r) => ({ ...r, reporter_name: r.reporter?.full_name, target_label: r.target_type === "lesson" ? "#" + r.target_id.slice(0, 8) : r.target_id.slice(0, 8) }));
        }
        if (name.startsWith("lib_")) return rpc("admin_library_items", { p_state: name.slice(4) });
        if (name.startsWith("hist_")) {
          try { return await rpc("admin_setting_history", { p_key: name.slice(5), p_limit: 1 }); } catch (_) { return []; }
        }
        if (name === "settings_changes") {
          // Build 83 (10.2): the last change of every setting in one call; before that database step, one call per setting
          try { return await rpc("admin_settings_last_changes"); } catch (_) {
            const got = await Promise.all(SETTINGS.map(([key]) => rpc("admin_setting_history", { p_key: key, p_limit: 1 })
              .then((r) => (r[0] ? { key, ...r[0], value: key === "turn_credential" ? null : r[0].value } : null)).catch(() => null)));
            return got.filter(Boolean);
          }
        }
        if (name === "calls_history") {
          try { return await rpc("admin_setting_history", { p_key: "chat_calls_anytime", p_limit: 1 }); } catch (_) { return []; } // before the Round I1b database step
        }
        if (name === "today") { // 20 Dec (4): read only
          const [d, ages] = await Promise.all([rpc("admin_today", { p_hours: 24 }),
            rpc("admin_today_age_refusals", { p_hours: 24 }).catch(() => null)]); // 24 Dec: null before migration 059
          return ages ? { ...d, age_refusals: ages } : d;
        }
        if (name === "problems") return rpc("admin_problem_reports", { p_limit: 300 }); // 20 Dec (10)
        if (name === "settings") {
          const rows = must(await sb.from("app_settings").select("*"));
          return Object.fromEntries(rows.map((r) => [r.key, r.value]));
        }
        throw new Error("Unknown list " + name);
      },
      stats: () => rpc("admin_dashboard_stats", { p_days: 30 }),
      deleteNow: (id) => rpc("admin_delete_account_now", { p_user: id }),
      decideAge: (id, ok) => rpc("decide_age_change", { p_id: Number(id), p_approve: ok }),
      verifyTutor: (id, status, reason) => rpc("admin_set_tutor_verification", { p_tutor: id, p_status: status, p_reason: reason || null }),
      reviewChanges: (id, ok, reason) => rpc("admin_review_tutor_changes", { p_tutor: id, p_approve: ok, p_reason: reason || null }),
      setRecordChecked: (id, on) => rpc("admin_set_record_checked", { p_tutor: id, p_checked: on }),
      setUserStatus: (id, status) => rpc("admin_set_user_status", { p_user: id, p_status: status }),
      walletAdjust: (id, amount, note) => rpc("admin_wallet_adjust", { p_user: id, p_amount: amount, p_note: note }),
      setPassword: (id, password) => rpc("admin_set_user_password", { p_user: id, p_password: password }),
      refundLesson: (id, note) => rpc("admin_refund_lesson", { p_lesson: id, p_note: note || null }),
      cancelGroup: (id, note) => rpc("admin_cancel_group_lesson", { p_group: id, p_note: note || null }), // Feature 6 (21 Dec)
      deleteRecording: (id, note) => rpc("admin_delete_lesson_recording", { p_recording: id, p_note: note || null }), // Feature 7 (21 Dec)
      // Test round 1 (23 Dec): Today shows the first 200 characters of a report; this reads the whole line (admins only, by RLS)
      crashFull: async (id) => must(await sb.from("app_errors").select("message").eq("id", id).single()).message || "",
      premiumGrant: (tutor, days) => rpc("admin_premium_grant", { p_tutor: tutor, p_days: days }), // Feature 9 (22 Dec)
      premiumRefund: (charge, note, end) => rpc("admin_premium_refund", { p_charge: Number(charge), p_note: note || null, p_end_plan: !!end }),
      premiumEnd: (tutor) => rpc("admin_premium_end", { p_tutor: tutor }),
      groupMessages: (id) => rpc("admin_group_messages", { p_group: id }),
      // Build 83: the lesson number and the amount that goes back, for the refund box (null before the database step)
      refundPreview: (id) => rpc("admin_lesson_refund_preview", { p_lesson: id }).catch(() => null),
      refundPackage: (id, note, refund) => rpc("admin_refund_package", { p_package: id, p_note: note || null, p_refund: refund }),
      releaseLesson: (id, note) => rpc("admin_release_lesson", { p_lesson: id, p_note: note || null }),
      confirmPayment: (id, amount) => rpc("confirm_payment", { p_payment: id, p_provider: "manual", p_ref: null, ...(amount != null ? { p_amount: amount } : {}) }),
      failPayment: (id, reason) => rpc("fail_payment", { p_payment: id, p_ref: null, p_reason: reason || null }),
      processPayout: (id, status, note) => rpc("admin_process_payout", { p_payout: id, p_status: status, p_note: note || null }),
      setReviewStatus: (id, status) => rpc("admin_set_review_status", { p_review: id, p_status: status }),
      resolveReport: (id, status, note) => rpc("admin_resolve_report", { p_report: id, p_status: status, p_note: note || null }),
      updateLead: (id, status) => rpc("admin_update_lead", { p_lead: id, p_status: status }),
      // Batch 11 (14.10): the library
      reviewLibrary: (id, ok, note) => rpc("admin_review_teach_item", { p_id: id, p_ok: ok, p_note: note || null }),
      archiveLibrary: (id) => rpc("archive_teach_item", { p_id: id }),
      async addLibraryItem(item, file) {
        if (file) {
          // private bucket "library", folder "dars/<new id>/" (only admins may write under "dars")
          const path = "dars/" + crypto.randomUUID() + "/" + safeFileName(file.name);
          must(await sb.storage.from("library").upload(path, file, { contentType: file.type, upsert: false }));
          item = { ...item, file_path: "library/" + path, file_name: file.name };
        }
        return rpc("admin_save_library_item", { p_item: item });
      },
      async saveSubject(row) { const { id, ...rest } = row; must(await sb.from("subjects").update(rest).eq("id", id)); },
      // 20 Dec: a new subject (the server makes its id, colour and place at the end of the list)
      async addSubject(nameAr, nameEn) { return rpc("admin_add_subject", { p_name_ar: nameAr, p_name_en: nameEn }); },
      async saveSettings(obj) { for (const [k, v] of Object.entries(obj)) await rpc("admin_set_setting", { p_key: k, p_value: v }); },
      // 20 Dec (10, 11)
      setProblemStatus: (id, status) => rpc("admin_set_problem_status", { p_id: Number(id), p_status: status }),
      async problemShot(path) { const r = await sb.storage.from("problem-shots").createSignedUrl(path, 300); return r.data?.signedUrl; },
      exportMonth: (kind, month) => rpc("admin_export_month", { p_kind: kind, p_month: month }),
      async thread(id) {
        const messages = must(await sb.from("messages").select("*").eq("conversation_id", id).order("created_at").order("id").limit(3000));
        return { messages };
      },
      async setFlag(id, status) {
        must(await sb.from("message_flags").update({ status, reviewed_by: S.user?.id || null, reviewed_at: new Date().toISOString() }).eq("id", id));
      },
      async flagCount() {
        const r = await sb.from("message_flags").select("id", { count: "exact", head: true }).eq("status", "new");
        return r.count || 0;
      },
      async flagRow(id) { return must(await sb.from("admin_message_flags").select("*").eq("id", id).maybeSingle()); },
      async receiptUrl(path) { const [bucket, ...rest] = path.split("/"); const r = await sb.storage.from(bucket).createSignedUrl(rest.join("/"), 300); return r.data?.signedUrl; },
    };
  }

  let api = null, sb = null;

  // ------------------------------------------------------------------ loading
  const NEEDS = {
    today: ["today", "subjects"], problems: ["problems"], export: [], overview: ["stats", "subjects"], tutors: ["tutors", "subjects", "settings"], students: ["students", "levels", "deletions", "agechanges", "settings", "packages"], lessons: ["lessons", "subjects", "settings"],
    live: ["live_requests", "subjects"], payments: ["payments", "settings"], payouts: ["payouts", "settings"], reviews: ["reviews"], reports: ["reports"],
    library: ["lib_pending", "lib_approved", "lib_dars", "lib_reported", "subjects"],
    leads: ["leads", "subjects", "levels"], invites: ["invites", "settings"], groups: ["groups", "settings", "subjects", "levels"], recordings: ["recordings", "settings"], aiassist: ["aiassist", "settings", "tutors"], premium: ["premium", "settings", "tutors"], catalog: ["subjects", "levels"], config: ["settings", "settings_changes", "curricula"],
    chats: ["conversations", "flags"], alerts: ["flags"],
  };
  // Batch 3-fix (E.7): requests other people send while the dashboard is open (year-of-birth changes, account
  // deletions) are loaded again every time their page is opened, and when the dashboard tab comes back to the front.
  // Test round 1 (Z.11, 23 Dec): a recording that started or ended while the dashboard was open needed Refresh:
  // the recordings list loads again each time its page opens too.
  // 24 Dec (premium test, note 6): the Premium plan list loads again each time its page is opened
  const FRESH = ["agechanges", "deletions", "recordings", "today", "premium"]; // build 107 (7): Today loads anew each time it opens
  async function loadPage(force, fresh, quiet) {
    const need = NEEDS[S.page] || [];
    const missing = need.filter((n) => force || S.data[n] === undefined || (fresh && FRESH.includes(n)));
    if (!missing.length) return render();
    if (!quiet) { S.busy = true; render(); }
    try {
      // Round I1b (1.5): each list loads on its own, so one failing list no longer empties the whole page;
      // the panel that needed it shows the reason.
      const got = await Promise.allSettled(missing.map((n) => (n === "stats" ? api.stats() : api.load(n))));
      missing.forEach((n, i) => {
        if (got[i].status === "fulfilled") { S.data[n] = got[i].value; delete S.err[n]; }
        else { S.err[n] = (got[i].reason && got[i].reason.message) || t("error"); console.error("[dars-admin] " + n + ":", got[i].reason); }
      });
      // 20 Dec (test 10.2): the menu counts are refreshed in the background; the old numbers stay on screen
      // until the new ones arrive (after a save they used to vanish for a moment).
      if ((S.data.stats === undefined || S.statsStale) && S.page !== "overview") { S.statsStale = false; api.stats().then((s) => { S.data.stats = s; render(); }).catch(() => {}); }
      S.loadedAt = new Date(); // Launch fixes: "Updated hh:mm" in the top bar
    } catch (e) { toast(e.message || t("error"), true); }
    S.busy = false; render();
  }
  // 20 Dec (test 10.2): after a save, the lists this page shows are reloaded in place (still on screen meanwhile),
  // other lists load again when their page opens, and the menu counts (stats) are refreshed in the background, so
  // the reports / help-request badges no longer vanish for a moment.
  function dropAfterAct(reloadNames) {
    const shown = NEEDS[S.page] || [];
    reloadNames.filter((n) => !shown.includes(n)).forEach((n) => delete S.data[n]);
    S.statsStale = true;
  }
  async function act(fn, reloadNames, msg) {
    try {
      await fn();
      dropAfterAct(reloadNames);
      if (!S.drawer || S.drawer.type !== "chat") S.drawer = null;
      S.dialog = null;
      toast(msg || t("done"));
      await loadPage(true);
    } catch (e) { toast(e.message || t("error"), true); }
  }
  let toastTimer;
  function toast(text, bad) { S.toast = { text, bad }; render(); clearTimeout(toastTimer); toastTimer = setTimeout(() => { S.toast = null; render(); }, 3200); }

  // ------------------------------------------------------------------ pages
  const tabsBar = (key, options, counts) =>
    `<div class="tabs" role="tablist">${options.map((o) => `<button class="tab ${(S.tab[key] ?? options[0]) === o ? "on" : ""}" role="tab" data-act="tab" data-key="${key}" data-val="${o}">${esc(t(o))}${counts ? `<span class="n num">${counts[o] ?? 0}</span>` : ""}</button>`).join("")}</div>`;
  const searchBox = (key) => `<input class="input search" type="search" id="q-${key}" placeholder="${esc(t("search"))}" value="${esc(S.q[key] || "")}" data-input="q" data-key="${key}" aria-label="${esc(t("search"))}">`;
  const countBy = (rows, field, keys) => { const c = { all: rows.length }; keys.forEach((k) => (c[k] = rows.filter((r) => r[field] === k).length)); return c; };
  const table = (head, rows) => rows.length
    ? `<div class="table-wrap"><table><thead><tr>${head.map((h) => `<th class="${h.cls || ""}">${esc(h.label)}</th>`).join("")}</tr></thead><tbody>${rows.join("")}</tbody></table></div>`
    : `<div class="empty">${esc(t("none"))}</div>`;

  // 20 Dec (8): the steps a tutor has not done yet, for the % pill's tooltip.
  const START_STEPS = [["photo", "صورة", "Photo"], ["bio", "نبذة", "Bio"], ["subjects", "المواد والأسعار", "Subjects and prices"], ["documents", "الوثائق", "Documents"], ["hours", "ساعات العمل", "Working hours"], ["room", "جرّب الغرفة", "Try the room"]];
  const startMissing = (c) => START_STEPS.filter(([k]) => !c[k]).map(([, ar, en]) => (S.lang === "ar" ? ar : en)).join(S.lang === "ar" ? "، " : ", ");

  // 20 Dec (10): "Report a problem" from the app. The screenshot opens with a 5-minute private link.
  function pageProblems() {
    const rows = S.data.problems || [];
    const tab = S.tab.problems ?? "new";
    const list = rows.filter((r) => tab === "all" || r.status === tab);
    return `<section class="panel"><div class="panel-head">${tabsBar("problems", ["new", "seen", "done", "all"], countBy(rows, "status", ["new", "seen", "done"]))}</div>
      ${table([{ label: t("time") }, { label: t("name") }, { label: t("td_problems") }, { label: t("pr_device"), cls: "hide-sm" }, { label: "" }],
        list.map((r) => `<tr>
          <td class="small">${fmtDateTime(r.created_at)}<div class="muted">${esc(t("pr_place_" + r.place))}${r.lesson_number ? ` · #${esc(r.lesson_number)}` : ""}</div></td>
          <td>${esc(r.user_name || "—")}<div class="muted small">${esc(t(r.user_role || ""))}</div></td>
          <td style="max-width:420px;white-space:normal"><b style="font-weight:600">${esc(r.body)}</b>${r.last_error ? `<div class="muted small" style="margin-top:4px">${t("pr_error")}: ${esc(r.last_error)}</div>` : ""}</td>
          <td class="hide-sm small">${esc(r.device || "—")}<div class="muted">${t("pr_network")}: ${esc(r.network || "—")} · ${t("pr_build")} ${esc(r.build ?? "—")} · ${esc(r.platform || "")}</div></td>
          <td class="actions">${r.shot_path ? `<button class="btn" data-act="problem-shot" data-path="${esc(r.shot_path)}">${t("pr_shot")}</button>` : ""}
            ${r.status !== "seen" && r.status !== "done" ? `<button class="btn" data-act="problem-status" data-id="${esc(r.id)}" data-status="seen">${t("pr_seen")}</button>` : ""}
            ${r.status !== "done" ? `<button class="btn good" data-act="problem-status" data-id="${esc(r.id)}" data-status="done">${t("pr_done")}</button>` : ""}</td>
        </tr>`))}</section>`;
  }

  // 20 Dec (11): CSV files of one month for the accountant (admins only, checked on the server too).
  function pageExport() {
    const now = new Date();
    const def = now.getFullYear() + "-" + String(now.getMonth() + 1).padStart(2, "0");
    const month = S.exportMonth || def;
    const kinds = ["bookings", "payments", "earnings", "refunds"];
    return `<section class="panel"><div class="panel-head"><h2>${t("export")}</h2></div>
      <div class="panel-body">
        <label class="field" style="max-width:240px"><span>${t("ex_month")}</span><input class="input" type="month" id="export-month" value="${esc(month)}" max="${esc(def)}"></label>
        <p class="muted small">${t("ex_hint")}</p>
        <div class="row" style="flex-wrap:wrap;gap:10px">${kinds.map((k) => `<button class="btn primary" data-act="export" data-kind="${k}">${icon("export")} ${t("ex_" + k)} · ${t("ex_download")}</button>`).join("")}</div>
      </div></section>`;
  }
  async function downloadExport(kind) {
    const el = document.getElementById("export-month");
    const month = (el && el.value) || S.exportMonth;
    if (!month) return;
    S.exportMonth = month;
    try {
      const r = await api.exportMonth(kind, month + "-01");
      const rows = (r && r.rows) || [];
      if (!rows.length) { toast(t("ex_empty")); return; }
      const csv = window.DarsCsv.toCsv(rows, Number(r.usd_to_syp) || 0);
      const url = URL.createObjectURL(new Blob([csv], { type: "text/csv;charset=utf-8" }));
      const a = document.createElement("a");
      a.href = url; a.download = window.DarsCsv.fileName(kind, month); document.body.appendChild(a); a.click(); a.remove();
      setTimeout(() => URL.revokeObjectURL(url), 2000);
      toast(t("ex_done"));
    } catch (e) { toast(e.message || t("error"), true); }
  }

  // 20 Dec (4): the first page after sign-in. Numbers of the last 24 hours and short lists, each with a link to the
  // page where it is handled. Read only: nothing here changes anything.
  function pageToday() {
    const d = S.data.today;
    if (!d) return "";
    const c = d.counts || {};
    const tile = (n, label, page, tab, extra) => `<button class="kpi td-tile" data-act="goto" data-page="${page}"${tab ? ` data-tab="${tab}"` : ""}><span>${esc(t(label))}</span><strong class="${Number(n) > 0 ? "hot" : ""}">${Number(n) || 0}</strong><small>${extra || "&nbsp;"}</small></button>`;
    const box = (title, rows, page, tab, line) => `<section class="panel"><div class="panel-head"><h2>${esc(t(title))}</h2><span style="flex:1"></span>${page ? `<button class="btn" data-act="goto" data-page="${page}"${tab ? ` data-tab="${tab}"` : ""}>${t("td_open")}</button>` : ""}</div>
      <div class="panel-body">${(rows || []).length ? `<ul class="td-list">${rows.map((r) => `<li>${line(r)}</li>`).join("")}</ul>` : `<div class="empty">${t("td_nothing")}</div>`}</div></section>`;
    const when = (x) => `<span class="muted small num">${fmtDateTime(x)}</span>`;
    const lessonLink = (r) => `<button class="link" data-act="goto" data-page="lessons" data-tab="cancelled" data-q="${esc(r.number)}">#${esc(r.number)}</button>`;
    return `<p class="muted small">${t("td_hint")}</p>
      <div class="kpis td-kpis">
        ${tile(c.payments_waiting, "td_pay", "payments", "under_review", t("td_now"))}
        ${tile(c.bookings_refused, "td_refused", "lessons", "cancelled")}
        ${tile(c.bookings_expired, "td_expired", "lessons", "cancelled")}
        ${tile(c.calls_failed, "td_calls_failed", "today", "", `${Number(c.calls_missed) || 0} ${t("td_missed")}`)}
        ${tile(c.crashes, "td_crashes", "today")}
        ${tile(c.contact_flags, "td_flags", "alerts", "new", `${Number(c.contact_flags_new) || 0} ${t("td_new")}`)}
        ${tile(c.user_reports, "td_reports", "reports", "open", `${Number(c.user_reports_open) || 0} ${t("open")}`)}
        ${tile(c.live_waiting, "td_live", "live", "open", t("td_now"))}
        ${tile(c.invite_flags, "td_invites", "invites")}
        ${d.problems ? tile(d.problems.count, "td_problems", "problems", "new", `${Number(d.problems.new) || 0} ${t("td_new")}`) : ""}
        ${d.age_refusals ? tile(d.age_refusals.count, "td_age", "today", "", (d.age_refusals.list || [])[0] ? `${t("td_age_last")} ${fmtDateTime(d.age_refusals.list[0].at)}` : "") : ""}
      </div>
      <div class="grid-2">
        ${box("td_pay", d.payments, "payments", "under_review", (r) => `${esc(r.who || "—")} · <b class="num">${money(r.amount)}</b> · ${pill(r.status)} ${when(r.created_at)}`)}
        ${box("td_refused", d.bookings, "lessons", "cancelled", (r) => `${lessonLink(r)} ${esc(r.student || "")} ← ${esc(r.tutor || "")} · ${t(r.kind === "refused" ? "td_refused_k" : "td_expired_k")}${r.reason ? ` · <span class="muted">${esc(r.reason)}</span>` : ""} ${when(r.at)}`)}
        ${box("td_calls_failed", d.calls, "", "", (r) => `${esc(r.who || "—")} · ${t(r.kind === "failed" ? "td_failed" : "td_missed")}${r.detail ? ` · <span class="muted small">${esc(r.detail)}</span>` : ""}${r.build ? ` <span class="muted small">(${esc(r.platform || "")} ${esc(r.build)})</span>` : ""} ${when(r.at)}`)}
        ${box("td_crashes", d.crashes, "", "", (r) => `<span class="small td-msg">${esc(r.message)}</span>${!r.full && String(r.message || "").length >= 200 ? ` <button class="link small" data-act="crash-full" data-id="${esc(r.id)}">${t("td_full")}</button>` : ""} <span class="muted small">${esc(r.who || "")} ${esc(r.platform || "")} ${esc(r.build || "")}</span> ${when(r.at)}`)}
        ${box("td_flags", d.flags, "alerts", "new", (r) => `${esc(r.sender || "—")} · ${esc(r.kind)} · <span class="muted">${esc(r.excerpt)}</span> ${pill(r.status)} ${when(r.at)}`)}
        ${box("td_reports", d.reports, "reports", "open", (r) => `${esc(r.reporter || "—")} · ${esc(r.target_type)} · ${esc(r.reason)} ${pill(r.status)} ${when(r.at)}`)}
        ${box("td_live", d.live, "live", "open", (r) => `${esc(r.student || "—")} · ${esc(subjName(r.subject_id))} · <span class="muted">${esc(r.body)}</span> ${when(r.at)}`)}
        ${d.problems ? box("td_problems", d.problems.list, "problems", "new", (r) => `${esc(r.who || "—")} · ${esc(r.body)} <span class="muted small">${esc(t("pr_place_" + r.place))} ${esc(r.platform || "")} ${esc(r.build || "")}</span> ${pill(r.status)} ${when(r.at)}`) : ""}
        ${d.age_refusals ? box("td_age", d.age_refusals.list, "", "", (r) => `${esc(roleName(r.role))} · ${esc(t("td_age_" + r.reason))} ${when(r.at)}`) : ""}
        ${box("td_invites", d.invites, "invites", "", (r) => `${esc(r.inviter || "—")} → ${esc(r.friend || "—")} · <span class="pill warn">${esc((r.flags || []).join(", ") || t("inv_flags"))}</span> ${when(r.at)}`)}
      </div>`;
  }

  function pageOverview() {
    const s = S.data.stats;
    if (!s) return "";
    const days = s.daily_revenue || [];
    const max = Math.max(1, ...days.map((d) => Number(d.amount)));
    const W = 560, Hh = 180, pad = 40, bw = (W - pad) / Math.max(days.length, 1);
    const ticks = [0, 0.5, 1].map((f) => Math.round(max * f));
    const short = (d) => { const x = new Date(d); return x.getUTCDate() + "/" + (x.getUTCMonth() + 1); };
    const chart = `<svg viewBox="0 0 ${W} ${Hh + 24}" direction="ltr" role="img" aria-label="${esc(t("revenue14"))}">
      ${ticks.map((v) => { const y = Hh - (v / max) * (Hh - 10); return `<line class="grid" x1="${pad}" x2="${W}" y1="${y}" y2="${y}"/><text x="${pad - 6}" y="${y + 4}" text-anchor="end">$${v}</text>`; }).join("")}
      ${days.map((d, i) => { const h = (Number(d.amount) / max) * (Hh - 10); const x = pad + i * bw + 3; return `<rect class="bar ${i === days.length - 1 ? "today" : ""}" x="${x}" y="${Hh - h}" width="${bw - 6}" height="${Math.max(h, 1)}" rx="3"><title>${esc(d.day)}: ${moneyText(d.amount)}</title></rect>${i % 2 === 1 ? `<text x="${x + (bw - 6) / 2}" y="${Hh + 16}" text-anchor="middle">${esc(short(d.day))}</text>` : ""}`; }).join("")}
    </svg>`;
    const att = [
      ["tutors", "a_tutors", s.tutors_pending, "pending"], ["payments", "a_receipts", s.receipts_to_review, "under_review"],
      ["payouts", "a_payouts", s.payouts_requested_count, "requested"], ["reports", "a_reports", s.open_reports, "open"],
      ["lessons", "a_disputes", s.disputed_lessons, "disputed"], ["leads", "a_leads", s.new_leads, "new"],
      ["alerts", "a_alerts", S.openFlags || 0, "new"],
    ];
    const top = s.top_subjects || [];
    const topMax = Math.max(1, ...top.map((x) => x.lessons));
    const rate = s.live_today ? Math.round((s.live_matched_today / s.live_today) * 100) : 0;
    return `
      <div class="kpis">
        <div class="kpi money"><span>${t("k_revenue")}</span><strong>${money0(s.revenue_period)}</strong><small>${t("last30")}</small></div>
        <div class="kpi money"><span>${t("k_commission")}</span><strong>${money0(s.commission_period)}</strong><small>${t("last30")}</small></div>
        <div class="kpi"><span>${t("k_delivered")}</span><strong>${s.lessons_delivered_period}</strong><small>${t("last30")}</small></div>
        <div class="kpi"><span>${t("k_students")}</span><strong>${s.students}</strong><small>&nbsp;</small></div>
        <div class="kpi"><span>${t("k_tutors")}</span><strong>${s.tutors_approved}</strong><small>${s.tutors_online} ${t("k_online")}</small></div>
        <div class="kpi"><span>${t("k_live")}</span><strong>${s.live_today}</strong><small>${rate}% ${t("k_matched")}</small></div>
      </div>
      <div class="grid-2">
        <section class="panel"><div class="panel-head"><h2>${t("revenue14")}</h2></div><div class="panel-body chart">${chart}</div></section>
        <section class="panel"><div class="panel-head"><h2>${t("attention")}</h2></div>
          <div class="attention">${att.map(([page, label, n, tab]) => `<button data-act="goto" data-page="${page}" data-tab="${tab}"><span class="n ${n > 0 ? "hot" : ""}">${n}</span><span class="label">${t(label)}</span>${page === "payouts" && n ? `<span class="muted num">${money0(s.payouts_requested)}</span>` : ""}</button>`).join("")}</div>
        </section>
      </div>
      <section class="panel"><div class="panel-head"><h2>${t("top_subjects")}</h2><span class="muted small">${t("last30")}</span></div>
        <div class="panel-body bars-h">${top.map((x) => `<div class="item"><span>${esc(subjName(x.subject_id))}</span><div class="track"><div class="fill" style="width:${(x.lessons / topMax) * 100}%"></div></div><b class="num">${x.lessons}</b></div>`).join("") || `<div class="empty">${t("none")}</div>`}</div>
      </section>`;
  }

  function pageTutors() {
    const rows = S.data.tutors || [];
    const tab = S.tab.tutors ?? "pending", q = S.q.tutors || "";
    const list = rows.filter((r) => (tab === "all" || r.verification === tab || (tab === "changes" && r.pending_changes)) && match(r, q, ["full_name", "phone", "country", "headline"]));
    const counts = { ...countBy(rows, "verification", ["pending", "approved", "rejected"]), changes: rows.filter((r) => r.pending_changes).length };
    return `<section class="panel"><div class="panel-head">${tabsBar("tutors", ["pending", "changes", "approved", "rejected", "all"], counts)}<span style="flex:1"></span>${searchBox("tutors")}</div>
      ${table([{ label: t("name") }, { label: t("subjects"), cls: "hide-sm" }, { label: t("price") }, { label: t("rating"), cls: "hide-sm" }, { label: t("start_pct") }, { label: t("joined"), cls: "hide-sm" }, { label: t("status") }, { label: "" }],
        list.map((r) => `<tr class="clickable" data-act="tutor" data-id="${esc(r.user_id)}">
          <td>${person(r.full_name || "—", r.phone || r.email)}</td>
          <td class="hide-sm">${(r.subject_ids || []).map((s) => `<span class="tag">${esc(subjName(s))}</span>`).join("")}</td>
          <td class="num">${money(r.hourly_price)}</td>
          <td class="hide-sm num">${r.rating_count ? `★ ${Number(r.rating_avg).toFixed(1)} <span class="muted">(${r.rating_count})</span>` : "—"}${Number(r.tutor_cancels) > 0 ? `<div class="small muted" title="${esc(t("tutor_cancels"))}">${esc(t("tutor_cancels"))}: ${esc(r.tutor_cancels)}</div>` : ""}</td>
          <td class="num">${r.start ? `<span class="pill ${r.start.pct >= 100 ? "good" : r.start.pct >= 50 ? "warn" : "bad"}" title="${esc(startMissing(r.start))}">${esc(r.start.pct)}%</span>` : "—"}</td>
          <td class="hide-sm">${fmtDate(r.joined_at)}</td>
          <td>${pill(r.verification)}${r.pending_changes ? ` <span class="pill">${t("changes")}</span>` : ""}${r.account_status === "blocked" ? " " + pill("blocked") : ""}${Number(r.contact_flags) > 0 ? ` <span class="pill bad" title="${esc(t("contact_warn_h"))}">⚠ ${esc(t("contact_warn"))} (${esc(r.contact_flags)})</span>` : ""}</td>
          <td class="actions">${r.verification === "pending" ? `<button class="btn good" data-act="approve" data-id="${esc(r.user_id)}">${t("approve")}</button><button class="btn bad" data-act="reject" data-id="${esc(r.user_id)}">${t("reject")}</button>` : ""}</td>
        </tr>`))}</section>`;
  }

  function tutorDrawer(id) {
    const r = (S.data.tutors || []).find((x) => x.user_id === id);
    if (!r) return "";
    const langs = (r.languages || []).map((l) => (l.code || "").toUpperCase() + (l.level ? " · " + l.level : "")).join(S.lang === "ar" ? "، " : ", ");
    return `<div class="drawer-head">${person(r.full_name || "—", r.phone || r.email)}<span style="flex:1"></span>${pill(r.verification)}</div>
      <div class="drawer-body">
        ${Number(r.contact_flags) > 0 ? `<div class="pill bad" style="display:block;white-space:normal;padding:10px 12px;margin-bottom:12px;line-height:1.5"><b>⚠ ${esc(t("contact_warn"))} (${esc(r.contact_flags)})</b><br>${esc(t("contact_warn_h"))}</div>` : ""}
        <dl class="kv">
          <dt>${t("headline")}</dt><dd>${esc(r.headline || "—")}</dd>
          <dt>${t("about")}</dt><dd style="font-weight:500">${esc(r.about || "—")}</dd>
          <dt>${t("subjects")}</dt><dd>${(r.subject_ids || []).map((s) => `<span class="tag">${esc(subjName(s))}</span>`).join("") || "—"}</dd>
          <dt>${t("price")}</dt><dd class="num">${money(r.hourly_price)} · ${t("package_disc")} ${r.max_package_discount}%</dd>
          <dt>${t("experience")}</dt><dd>${r.years_experience} ${t("years")}</dd>
          <dt>${t("mode")}</dt><dd>${t("online")}${r.teaches_in_person ? " · " + t("in_person") : ""}</dd>
          <dt>${t("languages")}</dt><dd>${esc(langs || "—")}</dd>
          <dt>${t("email")}</dt><dd style="direction:ltr;unicode-bidi:plaintext">${esc(r.email || "—")}</dd>
          <dt>${t("country")}</dt><dd>${esc([r.city, r.country].filter(Boolean).join("، ") || "—")}</dd>
          <dt>${t("rating")}</dt><dd class="num">${r.rating_count ? `★ ${Number(r.rating_avg).toFixed(1)} (${r.rating_count})` : "—"}</dd>
          <dt>${t("hours_taught")}</dt><dd class="num">${Math.round((r.minutes_taught || 0) / 60)}</dd>
          ${r.tutor_cancels != null ? `<dt>${t("tutor_cancels")}</dt><dd class="num">${Number(r.tutor_cancels) > 0 ? `<span class="pill ${Number(r.tutor_cancels) >= 3 ? "bad" : "warn"}">${esc(r.tutor_cancels)}</span>` : "0"}</dd>` : ""}
          <dt>${t("documents")}</dt><dd>${(r.documents || []).length ? (r.documents || []).map((d) => `<button class="btn small" data-act="receipt" data-path="${esc(d.file_path)}">${esc(t("doc_" + d.kind))} · ${t("open_file_doc")}</button>`).join(" ") : `<span class="pill bad">${t("no_docs")}</span>`}</dd>
          <dt>${t("conduct")}</dt><dd>${r.conduct_accepted_at ? `✓ ${t("accepted")} · ${fmtDate(r.conduct_accepted_at)}` : `<span class="muted">${t("missing")}</span>`}</dd>
          <dt>${t("video")}</dt><dd>${r.video_url ? "✓" : `<span class="muted">${t("missing")}</span>`}</dd>
          <dt>${t("first_lesson")}</dt><dd style="font-weight:500">${esc(r.first_lesson_text || "—")}</dd>
          <dt>${t("record_check")}</dt><dd>${r.record_checked_at ? `<span class="pill good">${t("record_checked_on")} · ${fmtDate(r.record_checked_at)}</span>` : `<span class="muted">${t("record_not_checked")}</span>`}
            <button class="btn small${r.record_checked_at ? "" : " good"}" data-act="record-check" data-id="${esc(r.user_id)}" data-on="${r.record_checked_at ? "0" : "1"}">${t(r.record_checked_at ? "record_off" : "record_on")}</button></dd>
          ${r.rejection_reason ? `<dt>${t("reason")}</dt><dd>${esc(r.rejection_reason)}</dd>` : ""}
          <dt>${t("joined")}</dt><dd>${fmtDate(r.joined_at)}</dd>
        </dl>
        ${r.pending_changes ? `<h4 style="margin:14px 0 6px">${t("changes")} · ${fmtDate(r.pending_since)}</h4>
          <table class="mini"><thead><tr><th></th><th>${t("changes_now")}</th><th>${t("changes_new")}</th></tr></thead><tbody>
          ${Object.entries(r.pending_changes).map(([k, v]) => `<tr><td>${esc(t("f_" + k))}</td><td>${esc(k === "full_name" ? r.full_name : k === "level_prices" ? "" : r[k] == null ? "—" : String(r[k]))}</td><td style="font-weight:700">${esc(typeof v === "object" && v !== null ? Object.entries(v).map(([l, p]) => l + ": " + p).join(" · ") : v == null ? "—" : String(v))}</td></tr>`).join("")}
          </tbody></table>
          <div style="margin-top:8px"><button class="btn good" data-act="changes-ok" data-id="${esc(r.user_id)}">${t("approve_changes")}</button> <button class="btn bad" data-act="changes-no" data-id="${esc(r.user_id)}">${t("reject_changes")}</button></div>` : ""}
      </div>
      <div class="drawer-foot">
        ${r.verification !== "approved" ? `<button class="btn primary" data-act="approve" data-id="${esc(r.user_id)}">${t("approve")}</button>` : ""}
        ${r.verification !== "rejected" ? `<button class="btn bad" data-act="reject" data-id="${esc(r.user_id)}">${t("reject")}</button>` : ""}
        <button class="btn" data-act="block" data-id="${esc(r.user_id)}" data-status="${r.account_status === "blocked" ? "active" : "blocked"}">${t(r.account_status === "blocked" ? "unblock" : "block")}</button>
        <button class="btn" data-act="password" data-id="${esc(r.user_id)}">${t("set_password")}</button>
        ${phoneLessonsButton(r.user_id)}
        ${aiTutorButton(r.user_id)}
        <span style="flex:1"></span><button class="btn" data-act="close">${t("close")}</button>
      </div>`;
  }

  // Round I1b (1.5): the reason a list could not be loaded, shown in its own panel.
  const loadErr = (n) => S.err[n] ? `<div class="empty" role="alert" style="color:var(--bad,#e5484d)">⚠ ${esc(t("load_failed"))} (${esc(t(n))}): ${esc(S.err[n])}</div>` : "";
  // Lists of the page that failed and that the page does not show in a panel of its own.
  const OWN_ERR = { students: ["students", "deletions", "agechanges", "packages"] };
  const pageErrors = () => (NEEDS[S.page] || []).filter((n) => S.err[n] && !(OWN_ERR[S.page] || []).includes(n))
    .map((n) => `<section class="panel">${loadErr(n)}</section>`).join("");

  function pageStudents() {
    const rows = S.data.students || [];
    const tab = S.tab.students ?? "all", q = S.q.students || "";
    const list = rows.filter((r) => (tab === "all" || r.status === tab) && match(r, q, ["full_name", "phone", "city"]));
    const dels = S.data.deletions || [];
    const delPanel = S.err.deletions ? `<section class="panel"><div class="panel-head"><h3 style="margin:0">${t("deletions")}</h3></div>${loadErr("deletions")}</section>` : dels.length ? `<section class="panel"><div class="panel-head"><h3 style="margin:0">${t("deletions")}</h3></div>
      ${table([{ label: t("name") }, { label: t("role") }, { label: t("requested") }, { label: t("delete_after") }, { label: t("balance") }, { label: t("upcoming"), cls: "hide-sm" }, { label: "" }],
        dels.map((r) => `<tr><td>${person(r.full_name || "—", r.phone || r.email)}</td><td>${t(r.role)}</td><td>${fmtDate(r.requested_at)}</td><td>${fmtDate(r.delete_after)}</td>
          <td class="num">${money(r.balance)}${Number(r.open_payouts) ? ` · ${r.open_payouts} ${t("payouts")}` : ""}</td><td class="hide-sm num">${r.upcoming_lessons || 0}</td>
          <td class="actions"><button class="btn bad" data-act="delete-now" data-id="${esc(r.user_id)}">${t("delete_now")}</button></td></tr>`))}</section>` : "";
    // Batch 3 (3.3): year-of-birth changes from under 18 to 18+ that wait for Dars (no linked parent),
    // and the ones a parent has not decided yet (an admin may decide those too).
    const ages = S.data.agechanges || [];
    const agePanel = S.err.agechanges ? `<section class="panel"><div class="panel-head"><h3 style="margin:0">${t("age_changes")}</h3></div>${loadErr("agechanges")}</section>` : ages.length ? `<section class="panel" id="age-changes"><div class="panel-head"><h3 style="margin:0">${t("age_changes")}</h3></div>
      ${table([{ label: t("name") }, { label: t("age_from_to") }, { label: t("age_waits_for") }, { label: t("requested") }, { label: "" }],
        ages.map((r) => `<tr><td>${person(r.full_name || "—", r.parent_name ? `${t("parent")}: ${r.parent_name}` : "")}</td><td class="num">${esc(r.old_year)} → ${esc(r.new_year)}</td>
          <td>${t(r.approver === "parent" ? "age_by_parent" : "age_by_admin")}</td><td>${fmtDate(r.created_at)}</td>
          <td class="actions"><button class="btn good" data-act="age-ok" data-id="${esc(r.id)}">${t("approve")}</button><button class="btn bad" data-act="age-no" data-id="${esc(r.id)}">${t("reject")}</button></td></tr>`))}</section>` : "";
    return `${agePanel}${delPanel}${packagesPanel()}<section class="panel"><div class="panel-head">${tabsBar("students", ["all", "active", "blocked"], countBy(rows, "status", ["active", "blocked"]))}<span style="flex:1"></span>${searchBox("students")}</div>
      ${S.err.students ? loadErr("students") : table([{ label: t("name") }, { label: t("role") }, { label: t("level"), cls: "hide-sm" }, { label: t("city"), cls: "hide-sm" }, { label: t("balance") }, { label: t("joined"), cls: "hide-sm" }, { label: t("status") }, { label: "" }],
        list.map((r) => `<tr>
          <td>${person(r.full_name || "—", r.phone || r.email)}</td><td>${r.role === "admin" ? `<span class="pill">${t("role_admin")}</span>` : t(r.role)}</td><td class="hide-sm">${esc(levelName(r.level_id))}</td>
          <td class="hide-sm">${esc(r.city || "—")}</td><td class="num">${money(r.balance)}</td><td class="hide-sm">${fmtDate(r.created_at)}</td>
          <td>${pill(r.status)}</td>
          <td class="actions">${r.role === "admin" ? "" : `<button class="btn" data-act="password" data-id="${esc(r.id)}">${t("set_password")}</button>`}<button class="btn" data-act="adjust" data-id="${esc(r.id)}">${t("adjust")}</button>${r.role === "admin" ? "" : `<button class="btn ${r.status === "blocked" ? "good" : "bad"}" data-act="block" data-id="${esc(r.id)}" data-status="${r.status === "blocked" ? "active" : "blocked"}">${t(r.status === "blocked" ? "unblock" : "block")}</button>`}</td>
        </tr>`))}</section>`;
  }

  // Build 83 (3a): packages, with Refund / remove (the unused part goes back to the student's Dars balance).
  const PK_KEYS = ["active", "pending_payment", "used_up", "cancelled"];
  function packagesPanel() {
    const head = `<div class="panel-head"><h3 style="margin:0">${t("packages_t")}</h3>`;
    if (S.err.packages) return `<section class="panel">${head}</div>${loadErr("packages")}</section>`;
    const rows = S.data.packages || [];
    if (!rows.length) return "";
    const tab = S.tab.packages ?? "active", q = S.q.packages || "";
    const list = rows.filter((r) => (tab === "all" || r.status === tab) && match(r, q, ["student_name", "tutor_name", "student_phone"]));
    const hrs = (m) => Math.round((Number(m) || 0) / 6) / 10;
    return `<section class="panel" id="packages">${head}<span style="flex:1"></span>${tabsBar("packages", [...PK_KEYS, "all"], countBy(rows, "status", PK_KEYS))}${searchBox("packages")}</div>
      ${table([{ label: t("student_c") }, { label: t("tutor") }, { label: t("pk_hours") }, { label: t("price") }, { label: t("pk_back"), cls: "hide-sm" }, { label: t("status") }, { label: "" }],
        list.map((r) => `<tr>
          <td>${person(r.student_name || "—", r.student_phone || "")}</td><td>${esc(r.tutor_name || "—")}</td>
          <td class="num">${hrs(r.used_minutes)} / ${esc(r.total_hours)} <span class="muted small">${t("pk_used")}</span>${Number(r.booked_lessons) ? `<div class="small muted">${esc(r.booked_lessons)} ${t("upcoming")}</div>` : ""}</td>
          <td class="num">${money(r.price)}</td><td class="hide-sm num">${r.status === "cancelled" ? "—" : money(r.refund_amount)}</td>
          <td>${r.status === "cancelled" ? `<span class="pill">${t(r.closed_at ? "pk_closed" : "cancelled")}</span>` : pill(r.status)}${r.receipt_waiting ? `<div class="pill warn" style="margin-top:4px">${t("under_review")}</div>` : ""}</td>
          <td class="actions">${r.status !== "cancelled" ? `<button class="btn bad" data-act="pk-refund" data-id="${esc(r.id)}">${t("pk_refund")}</button>` : ""}</td>
        </tr>`))}</section>`;
  }

  function pageLessons() {
    const rows = S.data.lessons || [];
    const keys = ["pending_payment", "confirmed", "delivered", "disputed", "cancelled"];
    const tab = S.tab.lessons ?? "all", q = S.q.lessons || "";
    const list = rows.filter((r) => (tab === "all" || r.status === tab) && match(r, q, ["student_name", "tutor_name", "number"]));
    return `<section class="panel"><div class="panel-head">${tabsBar("lessons", ["all", ...keys], countBy(rows, "status", keys))}<span style="flex:1"></span>${searchBox("lessons")}</div>
      ${table([{ label: t("number") }, { label: t("student_c") }, { label: t("tutor"), cls: "hide-sm" }, { label: t("subject"), cls: "hide-sm" }, { label: t("when") }, { label: t("duration"), cls: "hide-sm" }, { label: t("amount") }, { label: t("status") }, { label: "" }],
        list.slice(0, 300).map((r) => `<tr>
          <td class="num">#${esc(r.number)}</td><td>${esc(r.student_name)}${r.child_name ? `<div class="small muted">${t("for_child")} ${esc(r.child_name)}</div>` : ""}</td><td class="hide-sm">${esc(r.tutor_name)}</td>
          <td class="hide-sm">${esc(subjName(r.subject_id))}${r.mode === "in_person" ? ` <span class="tag">${t("in_person")}</span>` : ""}</td>
          <td>${fmtDateTime(r.starts_at)}${(r.attendance || []).length ? `<div class="small muted" title="${esc((r.attendance || []).map((a) => t("att_" + a.who) + " " + t("att_" + a.event) + " " + fmtDateTime(a.at) + attDevice(a)).join("\n"))}">${(r.attendance || []).map((a) => `${t("att_" + a.who)} ${t("att_" + a.event)} ${fmtTime(a.at)}${esc(attDevice(a))}`).join(" · ")}</div>` : ""}</td><td class="hide-sm num">${r.duration_min} ${t("min")}</td>
          <td class="num">${money(r.price)}</td><td>${pill(r.status)}</td>
          <td class="actions">${["confirmed", "delivered", "disputed", "pending_payment"].includes(r.status) ? `<button class="btn bad" data-act="refund" data-id="${esc(r.id)}">${t("refund")}</button>` : ""}${r.status === "disputed" ? `<button class="btn good" data-act="release" data-id="${esc(r.id)}">${t("release")}</button>` : ""}</td>
        </tr>`))}</section>`;
  }

  function pageLive() {
    const rows = S.data.live_requests || [];
    const keys = ["open", "matched", "expired", "cancelled"];
    const tab = S.tab.live ?? "all";
    const list = rows.filter((r) => tab === "all" || r.status === tab);
    const matched = rows.filter((r) => r.status === "matched").length;
    const closed = rows.filter((r) => r.status !== "open").length;
    return `<div class="kpis">
        <div class="kpi"><span>${t("k_live")}</span><strong>${rows.length}</strong><small>&nbsp;</small></div>
        <div class="kpi"><span>${t("match_rate")}</span><strong>${closed ? Math.round((matched / closed) * 100) : 0}%</strong><small>${matched} / ${closed}</small></div>
        <div class="kpi"><span>${t("k_tutors")}</span><strong>${S.data.stats ? S.data.stats.tutors_online : "—"}</strong><small>${t("k_online")}</small></div>
      </div>
      <section class="panel"><div class="panel-head">${tabsBar("live", ["all", ...keys], countBy(rows, "status", keys))}</div>
      ${table([{ label: t("time") }, { label: t("student_c") }, { label: t("subject") }, { label: t("request") }, { label: t("accepted") }, { label: t("status") }],
        list.map((r) => `<tr>
          <td>${ago(r.created_at)}</td><td>${esc(r.student_name)}</td><td>${esc(subjName(r.subject_id))}</td>
          <td style="max-width:360px">${r.body ? esc(r.body) : ""}${r.voice_sec ? `<span class="tag">🎤 ${t("voice")} 0:${String(r.voice_sec).padStart(2, "0")}</span>` : ""}${r.photo_url ? `<span class="tag">${t("photo")}</span>` : ""}</td>
          <td class="num">${r.accepted_count}</td><td>${pill(r.status)}</td>
        </tr>`))}</section>`;
  }

  function pagePayments() {
    const rows = S.data.payments || [];
    const keys = ["under_review", "pending", "paid", "failed", "refunded"];
    const tab = S.tab.payments ?? "under_review", q = S.q.payments || "";
    const alertH = Number((S.data.settings || {}).review_alert_hours) || 72;
    const overdue = (r) => r.status === "under_review" && r.purpose !== "top_up" && Date.now() - new Date(r.receipt_at || r.created_at).getTime() > alertH * 3600e3;
    const list = rows.filter((r) => (tab === "all" || r.status === tab) && match(r, q, ["user_name", "provider_ref", "lesson_number", "reference"]))
      .sort((a, b) => overdue(b) - overdue(a));
    return `<section class="panel"><div class="panel-head">${tabsBar("payments", [...keys, "all"], countBy(rows, "status", keys))}<span style="flex:1"></span>${searchBox("payments")}</div>
      ${table([{ label: t("time") }, { label: t("name") }, { label: t("purpose") }, { label: t("method") }, { label: t("amount") }, { label: t("status") }, { label: "" }],
        list.slice(0, 300).map((r) => `<tr class="${r.status === "under_review" ? "row-alert" : ""}"${overdue(r) ? ' style="outline:2px solid var(--bad);outline-offset:-2px"' : ""}>
          <td>${fmtDateTime(r.created_at)}</td><td>${person(r.user_name, r.user_phone || "")}</td>
          <td><span class="pill">${t(r.purpose === "top_up" ? "p_top_up" : "p_booking")}</span>${r.lesson_number ? ` <span class="muted">#${esc(r.lesson_number)}</span>` : ""}${r.reference ? `<div class="mono small" style="direction:ltr;unicode-bidi:plaintext">${esc(r.reference)}</div>` : ""}</td>
          <td>${t(r.method)}</td><td class="num"><b>${money(r.amount)}</b>${r.requested_amount ? `<div class="small muted">${t("asked_for")} ${money(r.requested_amount)}</div>` : ""}</td>
          <td>${pill(r.status)}${overdue(r) ? `<div class="pill bad" style="margin-top:4px">${t("overdue_review")}</div>` : ""}${r.fail_reason ? `<div class="small muted">${esc(r.fail_reason)}</div>` : ""}</td>
          <td class="actions">${r.receipt_url ? `<button class="btn" data-act="receipt" data-path="${esc(r.receipt_url)}">${t("view_receipt")}</button>` : ""}${["under_review", "pending"].includes(r.status) ? `<button class="btn good" data-act="pay-ok" data-id="${esc(r.id)}">${t("confirm_payment")}</button><button class="btn bad" data-act="pay-fail" data-id="${esc(r.id)}">${t("fail_payment")}</button>` : ""}</td>
        </tr>`))}</section>`;
  }

  function pagePayouts() {
    const rows = S.data.payouts || [];
    const keys = ["requested", "approved", "paid", "rejected"];
    const tab = S.tab.payouts ?? "requested";
    const list = rows.filter((r) => tab === "all" || r.status === tab);
    const fmtDetails = (d) => Object.entries(d || {}).map(([k, v]) => `${k}: ${v}`).join(" · ");
    return `<section class="panel"><div class="panel-head">${tabsBar("payouts", [...keys, "all"], countBy(rows, "status", keys))}</div>
      ${table([{ label: t("time") }, { label: t("tutor") }, { label: t("amount") }, { label: t("method") }, { label: t("details"), cls: "hide-sm" }, { label: t("tutor_balance"), cls: "hide-sm" }, { label: t("status") }, { label: "" }],
        list.map((r) => `<tr>
          <td>${fmtDate(r.created_at)}</td><td>${person(r.tutor_name, r.tutor_phone)}</td><td class="num"><b>${money(r.amount)}</b></td>
          <td>${t(r.method)}</td><td class="hide-sm small" style="direction:ltr;unicode-bidi:plaintext">${esc(fmtDetails(r.details))}</td>
          <td class="hide-sm num">${money(r.tutor_balance)}</td><td>${pill(r.status)}${r.admin_note ? `<div class="small muted">${esc(r.admin_note)}</div>` : ""}</td>
          <td class="actions">${r.status === "requested" ? `<button class="btn" data-act="payout" data-id="${esc(r.id)}" data-status="approved">${t("approve")}</button>` : ""}${["requested", "approved"].includes(r.status) ? `<button class="btn good" data-act="payout" data-id="${esc(r.id)}" data-status="paid">${t("mark_paid")}</button><button class="btn bad" data-act="payout" data-id="${esc(r.id)}" data-status="rejected">${t("reject")}</button>` : ""}</td>
        </tr>`))}</section>`;
  }

  function pageReviews() {
    const rows = S.data.reviews || [];
    const tab = S.tab.reviews ?? "all", q = S.q.reviews || "";
    const list = rows.filter((r) => (tab === "all" || r.status === tab) && match(r, q, ["student_name", "tutor_name", "comment"]));
    return `<section class="panel"><div class="panel-head">${tabsBar("reviews", ["all", "visible", "hidden"], countBy(rows, "status", ["visible", "hidden"]))}<span style="flex:1"></span>${searchBox("reviews")}</div>
      ${table([{ label: t("time") }, { label: t("tutor") }, { label: t("student_c"), cls: "hide-sm" }, { label: t("stars") }, { label: t("comment") }, { label: t("status") }, { label: "" }],
        list.map((r) => `<tr>
          <td>${fmtDate(r.created_at)}</td><td>${esc(r.tutor_name)}</td><td class="hide-sm">${esc(r.student_name)}</td>
          <td class="num" style="color:var(--accent);white-space:nowrap">${"★".repeat(r.stars)}<span class="muted">${"★".repeat(5 - r.stars)}</span></td>
          <td style="max-width:340px">${esc(r.comment || "—")}</td><td>${pill(r.status)}</td>
          <td class="actions"><button class="btn" data-act="review" data-id="${esc(r.id)}" data-status="${r.status === "visible" ? "hidden" : "visible"}">${t(r.status === "visible" ? "hide" : "show")}</button></td>
        </tr>`))}</section>`;
  }

  // Build 83 (3d): the fixed reasons the app sends (and the server's resolution notes) in Arabic when the
  // dashboard is in Arabic. What people type themselves is shown as they wrote it.
  const REASON_AR = {
    "Tutor did not show up": "المدرس لم يحضر",
    "Student not satisfied with the lesson (first-hour guarantee)": "الطالب غير راضٍ عن الدرس (ضمان الساعة الأولى)",
    "Marked as no-show, but the student says they attended": "سُجِّل غائباً، لكن الطالب يقول إنه حضر",
    "Not satisfied with the first hour": "غير راضٍ عن الساعة الأولى",
    "Refunded": "تم الاسترداد", "Lesson released to tutor": "حُرِّر الدرس للمدرس", "Review hidden": "أُخفي التقييم",
  };
  const reasonText = (v) => {
    const s = String(v ?? "");
    if (S.lang !== "ar") return s;
    const k = s.trim();
    if (REASON_AR[k]) return REASON_AR[k];
    const m = k.match(/^Wallet refund request: (.+)$/);
    return m ? "طلب استرداد الرصيد: " + m[1] : s;
  };
  // Build 83 (3c): a chat report names the two people when the chat list is loaded
  const reportTarget = (r) => {
    if (r.target_type !== "conversation") return r.target_label || "";
    const c = (S.data.conversations || []).find((x) => x.id === r.target_id);
    return c ? `${c.student_name || "—"} ↔ ${c.tutor_name || "—"}` : r.target_label || "";
  };
  function pageReports() {
    const rows = S.data.reports || [];
    const tab = S.tab.reports ?? "open";
    const list = rows.filter((r) => tab === "all" || r.status === tab);
    return `<section class="panel"><div class="panel-head">${tabsBar("reports", ["open", "resolved", "dismissed", "all"], countBy(rows, "status", ["open", "resolved", "dismissed"]))}</div>
      ${table([{ label: t("time") }, { label: t("reporter") }, { label: t("target") }, { label: t("reason") }, { label: t("status") }, { label: "" }],
        list.map((r) => `<tr>
          <td>${ago(r.created_at)}</td><td>${esc(r.reporter_name || "—")}</td>
          <td><span class="tag">${t("t_" + r.target_type)}</span> ${esc(reportTarget(r))}</td>
          <td style="max-width:340px" dir="auto">${esc(reasonText(r.reason))}${r.resolution_note ? `<div class="small muted">${esc(reasonText(r.resolution_note))}</div>` : ""}</td>
          <td>${pill(r.status, "report")}</td>
          <td class="actions">${r.target_type === "conversation" && r.target_id ? `<button class="btn" data-act="report-chat" data-id="${esc(r.target_id)}">${t("open_chat")}</button>` : ""}${r.status === "open" ? (r.target_type === "lesson"
            ? `<button class="btn bad" data-act="refund" data-id="${esc(r.target_id)}">${t("refund")}</button><button class="btn good" data-act="release" data-id="${esc(r.target_id)}">${t("release")}</button>`
            : `<button class="btn good" data-act="report" data-id="${esc(r.id)}" data-status="resolved">${t("resolve")}</button><button class="btn" data-act="report" data-id="${esc(r.id)}" data-status="dismissed">${t("dismiss")}</button>`) : ""}</td>
        </tr>`))}</section>`;
  }

  // Batch 11 (14.10): the materials library. Tutors' shared items wait here for the Dars team; the Dars team
  // adds its own items (approved at once). Removing hides an item from everyone; nothing is deleted.
  const LIB_LISTS = ["lib_pending", "lib_approved", "lib_dars", "lib_reported"];
  const MATERIAL_TYPES = ["lesson", "worksheet", "summary", "exam_bac", "exam_ninth", "other"];
  const LIB_MIMES = ["application/pdf", "image/jpeg", "image/png", "image/webp"];
  const LIB_MAX_BYTES = 20 * 1024 * 1024;
  const safeFileName = (n) => String(n || "file").replace(/[^A-Za-z0-9._-]+/g, "_").replace(/^\.+/, "").slice(-80) || "file";
  function pageLibrary() {
    const tab = S.tab.library ?? "lib_pending";
    const counts = Object.fromEntries(LIB_LISTS.map((n) => [n, (S.data[n] || []).length]));
    const q = S.q.library || "";
    const list = (S.data[tab] || []).filter((r) => match(r, q, ["title", "owner_name", "unit"]));
    const kindText = (r) => r.kind === "material" ? (r.material_type ? t("mt_" + r.material_type) : t("lib_kind_material"))
      : r.kind === "quiz" ? (r.level_test ? t("lib_level_test") : t("lib_kind_quiz")) : t("lib_kind_plan");
    const qCount = (r) => r.kind === "quiz" ? ` · ${(r.body?.questions || []).length} ${t("lib_questions")}` : "";
    const where = (r) => [subjName(r.subject_id), r.grade ? t("lib_grade") + " " + r.grade : "", r.track ? t("tr_" + r.track) : "", r.exam_year || "", r.unit || ""].filter(Boolean).join(" · ");
    return `<section class="panel"><div class="panel-head">${tabsBar("library", LIB_LISTS, counts)}<span style="flex:1"></span>${searchBox("library")}
        <button class="btn primary" data-act="lib-add">${t("lib_add")}</button></div>
      <p class="small muted" style="margin:0 16px 12px">${esc(t("lib_rule"))}</p>
      ${table([{ label: t("time") }, { label: t("lib_title") }, { label: t("lib_where"), cls: "hide-sm" }, { label: t("lib_owner") }, { label: t("lib_rights"), cls: "hide-sm" }, { label: t("status") }, { label: "" }],
        list.map((r) => `<tr>
          <td>${ago(r.updated_at)}</td>
          <td style="max-width:320px"><b>${esc(r.title)}</b><div class="small muted">${esc(kindText(r))}${esc(qCount(r))}</div>
            ${r.file_path ? `<button class="btn small" style="margin-top:4px" data-act="receipt" data-path="${esc(r.file_path)}">${t("lib_open")} ${esc(r.file_name || t("lib_file"))}</button>` : ""}
            ${r.body?.note ? `<div class="small" style="margin-top:4px;white-space:pre-wrap">${esc(String(r.body.note).slice(0, 300))}</div>` : ""}</td>
          <td class="hide-sm">${esc(where(r) || "—")}</td>
          <td>${r.owner_id ? esc(r.owner_name || "—") : `<span class="tag">${t("lib_by_dars")}</span>`}</td>
          <td class="hide-sm">${r.rights ? t("lib_" + r.rights) : "—"}</td>
          <td>${pill(r.library)}${r.reports ? ` <span class="pill bad">${r.reports} ${t("lib_reports")}</span>` : ""}${r.review_note ? `<div class="small muted">${esc(r.review_note)}</div>` : ""}</td>
          <td class="actions">${r.library === "pending"
            ? `<button class="btn good" data-act="lib-ok" data-id="${esc(r.id)}">${t("approve")}</button><button class="btn bad" data-act="lib-no" data-id="${esc(r.id)}">${t("reject")}</button>` : ""}
            ${r.reports ? `<button class="btn" data-act="nav" data-page="reports">${t("lib_to_reports")}</button>` : ""}
            <button class="btn" data-act="lib-archive" data-id="${esc(r.id)}">${t("lib_archive")}</button></td>
        </tr>`))}</section>`;
  }
  function libraryFormHtml() {
    const subs = (S.data.subjects || []).filter((x) => x.active !== false);
    // what was typed is kept if the dialog draws again (a check failed); a chosen file has to be picked again
    const v = (S.dialog && S.dialog.vals) || {};
    const opt = (val, label, key) => `<option value="${esc(val)}"${String(v[key] ?? "") === String(val) ? " selected" : ""}>${esc(label)}</option>`;
    return `<div class="scrim" data-act="dialog-cancel"></div><form class="dialog" id="library-form" role="dialog" aria-modal="true">
      <h3>${t("lib_add")}</h3>
      <label class="field"><span>${t("lib_title")}</span><input class="input" id="lib-title" maxlength="120" required value="${esc(v.title || "")}"></label>
      <div class="row" style="gap:8px;flex-wrap:wrap">
        <label class="field" style="flex:1"><span>${t("lib_type")}</span><select class="input" id="lib-type">${MATERIAL_TYPES.map((m) => opt(m, t("mt_" + m), "type")).join("")}</select></label>
        <label class="field" style="flex:1"><span>${t("subject")}</span><select class="input" id="lib-subject" required>${subs.map((x) => opt(x.id, S.lang === "ar" ? x.name_ar : x.name_en, "subject")).join("")}</select></label>
      </div>
      <div class="row" style="gap:8px;flex-wrap:wrap">
        <label class="field" style="flex:1"><span>${t("lib_grade")}</span><select class="input" id="lib-grade">${opt("", "—", "grade")}${[...Array(12)].map((_, i) => opt(i + 1, i + 1, "grade")).join("")}</select></label>
        <label class="field" style="flex:1"><span>${t("lib_track")}</span><select class="input" id="lib-track">${opt("", "—", "track")}${opt("scientific", t("tr_scientific"), "track")}${opt("literary", t("tr_literary"), "track")}</select></label>
        <label class="field" style="flex:1"><span>${t("lib_year")}</span><input class="input" id="lib-year" type="number" min="1990" max="2100" value="${esc(v.year || "")}"></label>
      </div>
      <label class="field"><span>${t("lib_unit")}</span><input class="input" id="lib-unit" maxlength="80" value="${esc(v.unit || "")}"></label>
      <label class="field"><span>${t("lib_file")}</span><input class="input" id="lib-file" type="file" accept="${LIB_MIMES.join(",")}"><small class="muted">${t("lib_file_hint")}</small></label>
      <label class="field"><span>${t("lib_note")}</span><textarea class="input" id="lib-note" rows="3" maxlength="4000">${esc(v.note || "")}</textarea></label>
      <div class="row" style="justify-content:flex-end"><button class="btn" type="button" data-act="dialog-cancel">${t("cancel")}</button><button class="btn primary" type="submit">${t("save")}</button></div>
    </form>`;
  }

  function pageLeads() {
    const rows = S.data.leads || [];
    const keys = ["new", "contacted", "converted", "closed"];
    const tab = S.tab.leads ?? "new";
    const list = rows.filter((r) => tab === "all" || r.status === tab);
    return `<section class="panel"><div class="panel-head">${tabsBar("leads", [...keys, "all"], countBy(rows, "status", keys))}</div>
      ${table([{ label: t("time") }, { label: t("name") }, { label: t("who"), cls: "hide-sm" }, { label: t("subject") }, { label: t("level"), cls: "hide-sm" }, { label: t("mode"), cls: "hide-sm" }, { label: t("notes"), cls: "hide-sm" }, { label: t("status") }],
        list.map((r) => `<tr>
          <td>${ago(r.created_at)}</td>
          <td>${person(r.full_name, r.whatsapp)}<button class="btn small" style="margin-top:4px" data-act="copy" data-text="${esc(r.whatsapp)}">${t("copy")}</button></td>
          <td class="hide-sm">${t(r.who || "student")}</td><td>${esc(subjName(r.subject_id))}</td><td class="hide-sm">${esc(levelName(r.level_id))}</td>
          <td class="hide-sm">${t(r.mode || "online")}</td><td class="hide-sm" style="max-width:260px">${esc(r.notes || r.reason || "—")}</td>
          <td><select class="input" id="lead-${esc(r.id)}" data-change="lead" data-id="${esc(r.id)}" aria-label="${esc(t("status"))}">${keys.map((k) => `<option value="${k}" ${r.status === k ? "selected" : ""}>${t(k)}</option>`).join("")}</select></td>
        </tr>`))}</section>`;
  }

  // Feature 4 (20 Dec): every invite code used — what happened (discount, reward) and the abuse flags.
  const INV_TONE = { waiting: "", discounted: "info", rewarded: "good", no_reward: "warn", reversed: "", no_discount: "bad" };
  function pageInvites() {
    const rows = S.data.invites || [];
    const keys = ["waiting", "discounted", "rewarded", "no_reward", "no_discount", "reversed"];
    const tab = S.tab.invites ?? "all", q = S.q.invites || "";
    const list = rows.filter((r) => (tab === "all" || r.status === tab) && match(r, q, ["inviter_name", "friend_name", "inviter_phone", "friend_phone", "code"]));
    const on = (S.data.settings || {}).invite_enabled;
    const tabs = `<div class="tabs" role="tablist">${["all", ...keys].map((k) => `<button class="tab ${tab === k ? "on" : ""}" role="tab" data-act="tab" data-key="invites" data-val="${k}">${esc(k === "all" ? t("all") : t("inv_" + k))}<span class="n num">${k === "all" ? rows.length : rows.filter((r) => r.status === k).length}</span></button>`).join("")}</div>`;
    return `${on === true || on === "true" ? "" : `<div class="panel"><div class="panel-body muted">${esc(t("inv_off"))}</div></div>`}
      <section class="panel"><div class="panel-head">${tabs}<span style="flex:1"></span>${searchBox("invites")}</div>
      ${S.err.invites ? loadErr("invites") : table([{ label: t("time") }, { label: t("inv_inviter") }, { label: t("inv_friend") }, { label: t("inv_code"), cls: "hide-sm" }, { label: t("status") }, { label: t("inv_flags") }, { label: t("inv_discount"), cls: "hide-sm" }, { label: t("inv_reward") }, { label: t("inv_lesson"), cls: "hide-sm" }],
        list.map((r) => `<tr>
          <td>${fmtDate(r.created_at)}</td>
          <td>${person(r.inviter_name || "—", r.inviter_phone || "")}</td>
          <td>${person(r.friend_name || "—", r.friend_phone || "")}${Number(r.same_phone_accounts) > 0 ? `<small class="muted">${Number(r.same_phone_accounts)} ${esc(t("inv_same_phone"))}</small>` : ""}</td>
          <td class="hide-sm num">${esc(r.code)}</td>
          <td><span class="pill ${INV_TONE[r.status] || ""}">${esc(t("inv_" + r.status))}</span></td>
          <td>${(r.flags || []).map((f) => `<span class="pill bad">${esc(t("flag_" + f))}</span>`).join(" ") || "—"}</td>
          <td class="hide-sm num">${r.discount != null ? money(r.discount) : "—"}</td>
          <td class="num">${r.reward != null ? money(r.reward) : "—"}</td>
          <td class="hide-sm num">${r.lesson_number ? "#" + esc(r.lesson_number) : "—"}</td>
        </tr>`))}</section>`;
  }

  // Feature 6 (21 Dec): group lessons — seats taken and paid, the check time, cancel (everyone refunded), the chat.
  const GR_TONE = { open: "info", confirmed: "good", cancelled: "", done: "" };
  function pageGroups() {
    const rows = S.data.groups || [];
    const keys = ["open", "confirmed", "done", "cancelled"];
    const tab = S.tab.groups ?? "all", q = S.q.groups || "";
    const list = rows.filter((r) => (tab === "all" || r.status === tab) && match(r, q, ["tutor_name", "title", "number"]));
    const on = (S.data.settings || {}).group_lessons_enabled;
    const tabs = `<div class="tabs" role="tablist">${["all", ...keys].map((k) => `<button class="tab ${tab === k ? "on" : ""}" role="tab" data-act="tab" data-key="groups" data-val="${k}">${esc(k === "all" ? t("all") : t("gr_" + k))}<span class="n num">${k === "all" ? rows.length : rows.filter((r) => r.status === k).length}</span></button>`).join("")}</div>`;
    return `${on === true || on === "true" ? "" : `<div class="panel"><div class="panel-body muted">${esc(t("gr_off"))}</div></div>`}
      <section class="panel"><div class="panel-head">${tabs}<span style="flex:1"></span>${searchBox("groups")}</div>
      ${S.err.groups ? loadErr("groups") : table([{ label: "#" }, { label: t("time") }, { label: t("tutor") }, { label: t("subject"), cls: "hide-sm" }, { label: t("gr_seats") }, { label: t("gr_min"), cls: "hide-sm" }, { label: t("gr_price"), cls: "hide-sm" }, { label: t("gr_check"), cls: "hide-sm" }, { label: t("status") }, { label: "" }],
        list.map((r) => `<tr>
          <td class="num">${esc(r.number)}</td>
          <td>${fmtDateTime(r.starts_at)}<small class="muted">${esc(r.duration_min)} min</small></td>
          <td>${esc(r.tutor_name || "—")}${r.title ? `<small class="muted" dir="auto">${esc(r.title)}</small>` : ""}</td>
          <td class="hide-sm">${esc(subjName(r.subject_id))}${r.level_id ? `<small class="muted">${esc(levelName(r.level_id))}</small>` : ""}</td>
          <td class="num">${esc(r.seats_taken)} / ${esc(r.capacity)}<small class="muted">${esc(r.seats_paid)} ${esc(t("gr_paid"))}</small></td>
          <td class="hide-sm num">${esc(r.min_students)}</td>
          <td class="hide-sm num">${money(r.price)}</td>
          <td class="hide-sm">${fmtDateTime(r.cutoff_at)}</td>
          <td><span class="pill ${GR_TONE[r.status] || ""}">${esc(t("gr_" + r.status))}</span>${r.cancel_reason ? `<small class="muted" dir="auto">${esc(r.cancel_reason)}</small>` : ""}</td>
          <td class="actions">${Number(r.messages) > 0 ? `<button class="btn" data-act="group-chat" data-id="${esc(r.id)}">${t("gr_chat")} (${esc(r.messages)})</button>` : ""}${r.status === "open" || r.status === "confirmed" ? `<button class="btn bad" data-act="group-cancel" data-id="${esc(r.id)}">${t("gr_cancel")}</button>` : ""}</td>
        </tr>`))}</section>`;
  }

  // Feature 7 (21 Dec): lesson recordings — the list and delete. The Dars team can't play a recording.
  const REC_TONE = { recording: "bad", ready: "good", deleted: "", expired: "" };
  function pageRecordings() {
    const rows = S.data.recordings || [];
    const keys = ["recording", "ready", "deleted", "expired"];
    const tab = S.tab.recordings ?? "all", q = S.q.recordings || "";
    const list = rows.filter((r) => (tab === "all" || r.status === tab) && match(r, q, ["tutor_name", "student_name", "lesson_number"]));
    const on = (S.data.settings || {}).recording_enabled;
    const mb = (b) => (Number(b || 0) / 1048576).toFixed(1) + " MB";
    const kept = rows.filter((r) => r.status === "ready" || r.status === "recording").reduce((a, r) => a + Number(r.bytes || 0), 0);
    const waiting = rows.reduce((a, r) => a + Number(r.waiting_files || 0), 0);
    const tabs = `<div class="tabs" role="tablist">${["all", ...keys].map((k) => `<button class="tab ${tab === k ? "on" : ""}" role="tab" data-act="tab" data-key="recordings" data-val="${k}">${esc(k === "all" ? t("all") : t("rec_" + k))}<span class="n num">${k === "all" ? rows.length : rows.filter((r) => r.status === k).length}</span></button>`).join("")}</div>`;
    return `${on === true || on === "true" ? "" : `<div class="panel"><div class="panel-body muted">${esc(t("rec_off"))}</div></div>`}
      <div class="panel"><div class="panel-body small muted">${esc(t("rec_note"))} ${esc(t("rec_total"))}: <b class="num">${mb(kept)}</b>${waiting ? ` · <b class="num">${waiting}</b> ${esc(t("rec_waiting"))}` : ""}</div></div>
      <section class="panel"><div class="panel-head">${tabs}<span style="flex:1"></span>${searchBox("recordings")}</div>
      ${S.err.recordings ? loadErr("recordings") : table([{ label: "#" }, { label: t("time") }, { label: t("tutor") }, { label: t("student"), cls: "hide-sm" }, { label: t("rec_minutes") }, { label: t("rec_size"), cls: "hide-sm" }, { label: t("rec_pieces"), cls: "hide-sm" }, { label: t("rec_expires"), cls: "hide-sm" }, { label: t("status") }, { label: "" }],
        list.map((r) => `<tr>
          <td class="num">${r.lesson_number ? "#" + esc(r.lesson_number) : "—"}</td>
          <td>${fmtDateTime(r.started_at)}</td>
          <td>${esc(r.tutor_name || "—")}</td>
          <td class="hide-sm">${esc(r.student_name || "—")}</td>
          <td class="num">${Math.round(Number(r.duration_s || 0) / 60)} min</td>
          <td class="hide-sm num">${mb(r.bytes)}</td>
          <td class="hide-sm num">${esc(r.pieces)}</td>
          <td class="hide-sm">${r.expires_at && (r.status === "ready" || r.status === "recording") ? fmtDateTime(r.expires_at) : "—"}</td>
          <td><span class="pill ${REC_TONE[r.status] || ""}">${esc(t("rec_" + r.status))}</span></td>
          <td class="actions">${r.status === "ready" || r.status === "recording" ? `<button class="btn bad" data-act="recording-delete" data-id="${esc(r.id)}">${t("rec_delete")}</button>` : ""}</td>
        </tr>`))}</section>`;
  }

  function pageCatalog() {
    const subs = S.data.subjects || [], lv = S.data.levels || [];
    return `<section class="panel"><div class="panel-head"><h2>${t("subjects")}</h2></div>
      ${table([{ label: t("sort") }, { label: t("name_ar") }, { label: t("name_en") }, { label: t("color"), cls: "hide-sm" }, { label: t("visible_app") }, { label: "" }],
        subs.map((s) => `<tr>
          <td class="num">${s.sort}</td>
          <td><input class="input" id="sar-${esc(s.id)}" value="${esc(s.name_ar)}" aria-label="${esc(t("name_ar"))}"></td>
          <td><input class="input" id="sen-${esc(s.id)}" value="${esc(s.name_en)}" aria-label="${esc(t("name_en"))}"></td>
          <td class="hide-sm"><span class="swatch" style="background:${esc(s.color || "#999")}"></span><span class="small muted">${esc(s.color || "")}</span></td>
          <td><input type="checkbox" id="sact-${esc(s.id)}" ${s.active ? "checked" : ""} aria-label="${esc(t("visible_app"))}"></td>
          <td class="actions"><button class="btn" data-act="save-subject" data-id="${esc(s.id)}">${t("save")}</button></td>
        </tr>`))}
      <div class="row" style="gap:8px;flex-wrap:wrap;align-items:center;margin:12px 16px">
        <input class="input" id="new-sar" dir="rtl" maxlength="40" placeholder="${esc(t("name_ar"))}" aria-label="${esc(t("name_ar"))}">
        <input class="input" id="new-sen" dir="ltr" maxlength="40" placeholder="${esc(t("name_en"))}" aria-label="${esc(t("name_en"))}">
        <button class="btn primary" data-act="add-subject">${t("add_subject")}</button></div>
      <p class="small muted" style="margin:0 16px 12px">${esc(t("add_subject_h"))}</p></section>
      <section class="panel"><div class="panel-head"><h2>${t("level")}</h2></div>
      ${table([{ label: t("sort") }, { label: t("name_ar") }, { label: t("name_en") }, { label: t("factor") }],
        lv.map((l) => `<tr><td class="num">${l.sort}</td><td>${esc(l.name_ar)}</td><td>${esc(l.name_en)}</td><td class="num">× ${Number(l.price_factor).toFixed(2)}</td></tr>`))}</section>`;
  }

  const SETTINGS = [
    ["commission_rate", "s_commission", "pct"], ["vat_rate", "s_vat", "pct"], ["live_request_seconds", "s_live_seconds", "int"],
    ["live_max_tutors", "s_live_max", "int"],
    // Build 83 (3.5): bookings are released after unpaid_hold_hours; pending_payment_hours only closes top-ups with no receipt
    ["unpaid_hold_hours", "s_unpaid_hold", "int", "s_unpaid_hold_h"], ["pending_payment_hours", "s_pending", "int"],
    // Feature 4 (20 Dec): the invite code (replaces the unused referral commission)
    ["invite_enabled", "s_invite_on", "bool", "s_invite_on_h"], ["invite_discount_pct", "s_invite_pct", "pct", "s_invite_pct_h"],
    ["invite_max_syp", "s_invite_max", "num", "s_invite_max_h"], ["invite_monthly_cap", "s_invite_cap", "int", "s_invite_cap_h"],
    // Feature 6 (21 Dec): group lessons (off until the minimum app build has them)
    ["group_lessons_enabled", "s_group_on", "bool", "s_group_on_h"], ["group_min_students", "s_group_min", "int", "s_group_min_h"],
    ["group_max_students", "s_group_max", "int", "s_group_max_h"], ["group_cutoff_hours", "s_group_cut", "int", "s_group_cut_h"],
    // Feature 7 (21 Dec): lesson recording, board and voice (off until the cleanup function is deployed)
    ["recording_enabled", "s_rec_on", "bool", "s_rec_on_h"], ["recording_keep_days", "s_rec_keep", "int", "s_rec_keep_h"], ["recording_max_minutes", "s_rec_max", "int", "s_rec_max_h"],
    ["support_whatsapp", "s_support", "text"], ["first_hour_guarantee", "s_guarantee", "bool"],
    ["turn_urls", "s_turn_urls", "text"], ["turn_username", "s_turn_user", "text"], ["turn_credential", "s_turn_pass", "secret"],
    ["top_up_min", "s_top_up_min", "num"], ["top_up_max", "s_top_up_max", "num"],
    ["pay_to_sham_cash", "s_pay_sham", "text", "s_pay_h"], ["pay_to_syriatel_cash", "s_pay_syriatel", "text", "s_pay_h"],
    ["pay_to_mtn_cash", "s_pay_mtn", "text", "s_pay_h"], ["pay_to_bank", "s_pay_bank", "text", "s_pay_h"],
    ["usd_to_syp", "s_rate", "num", "s_rate_h"], ["display_currency", "s_currency", "text", "s_currency_h"],
    ["earnings_hold_hours", "s_hold", "int", "s_hold_h"], ["bookable_without_hours", "s_no_hours", "bool", "s_no_hours_h"], ["tutor_lessons_computer_only", "s_comp_only", "bool", "s_comp_only_h"],
    ["chat_calls_anytime", "s_calls", "calls", "s_calls_h"], ["chat_call_grace_minutes", "s_calls_grace", "int", "s_calls_grace_h"],
    ["min_app_build", "s_min_build", "int"],
    // Batch 3: the app font and the curricula offered (each with "last change: name · time")
    ["app_font", "s_font", "font", "s_font_h"], ["hidden_curricula", "s_curricula", "curricula", "s_curricula_h"],
    ["terms_version", "s_terms_version", "int"], ["phone_signin", "s_phone_signin", "text"],
    // AI lesson report draft (Gemini free tier): off until the key is in Supabase secrets and the function is deployed
    ["ai_report_enabled", "s_ai_on", "bool", "s_ai_on_h"], ["ai_report_daily_cap", "s_ai_cap", "int", "s_ai_cap_h"], ["ai_report_model", "s_ai_model", "text", "s_ai_model_h"],
    // Feature 8 (22 Dec): the AI assistant for tutors (off until a provider's key is set and ai-assistant is deployed)
    ["ai_assistant_enabled", "s_aia_on", "bool", "s_aia_on_h"], ["ai_assistant_scope", "s_aia_scope", "text", "s_aia_scope_h"],
    ["ai_assistant_provider", "s_aia_provider", "text", "s_aia_provider_h"], ["ai_assistant_model", "s_aia_model", "text", "s_aia_model_h"],
    ["ai_assistant_daily_per_tutor", "s_aia_daily", "int", "s_aia_daily_h"], ["ai_assistant_monthly_budget_usd", "s_aia_budget", "num", "s_aia_budget_h"],
    ["ai_assistant_price_in", "s_aia_pin", "num", "s_aia_pin_h"], ["ai_assistant_price_out", "s_aia_pout", "num", "s_aia_pout_h"],
    // Feature 9 (22 Dec): the premium tutor plan — three separate switches, all off to start, then its numbers
    ["premium_enabled", "s_pr_on", "bool", "s_pr_on_h"], ["premium_search_lift_enabled", "s_pr_lift", "bool", "s_pr_lift_h"], ["premium_wallet_charges_enabled", "s_pr_charges", "bool", "s_pr_charges_h"],
    ["premium_price_usd", "s_pr_price", "num", "s_pr_price_h"], ["premium_period_days", "s_pr_period", "int", "s_pr_period_h"], ["premium_grace_days", "s_pr_grace", "int", "s_pr_grace_h"],
    ["premium_lift_points", "s_pr_points", "num", "s_pr_points_h"], ["premium_lift_min_rating", "s_pr_minr", "num", "s_pr_minr_h"], ["premium_lift_min_reviews", "s_pr_minc", "int", "s_pr_minc_h"],
    ["premium_item_limit", "s_pr_items", "int", "s_pr_items_h"], ["premium_ai_access", "s_pr_ai", "bool", "s_pr_ai_h"], ["premium_ai_extra_daily", "s_pr_ai_extra", "int", "s_pr_ai_extra_h"],
    ["premium_commission_rate", "s_pr_comm", "pct", "s_pr_comm_h"],
    // Batch 4: e-mails (off until the Resend key is set), website link, chat nudge
    ["email_enabled", "s_email_on", "bool", "s_email_on_h"], ["email_from", "s_email_from", "text", "s_email_from_h"], ["site_url", "s_site_url", "text", "s_site_url_h"], ["nudge_enabled", "s_nudge_on", "bool", "s_nudge_on_h"],
  ];
  // Round I1b (1.2) / Build 83 (10.2): "Calls in chat" shows its last value in words.
  const callsText = (v) => t(v === true || v === "true" ? "calls_any_time" : "calls_lesson_only");
  // Batch 2 (11.0): tutors teach lessons from the computer; this tutor may be allowed to teach from the phone.
  // Feature 8 (22 Dec): the tutors chosen for the AI assistant (setting ai_assistant_tutors).
  const aiTutors = () => { const v = (S.data.settings || {}).ai_assistant_tutors; return Array.isArray(v) ? v.map(String) : []; };
  function aiTutorButton(id) {
    const on = aiTutors().includes(String(id));
    return `<button class="btn${on ? " good" : ""}" data-act="ai-tutor" data-id="${esc(id)}" title="${esc(t("ai_choose_h"))}">${t(on ? "ai_unchoose" : "ai_choose")}</button>`;
  }
  const phoneExceptions = () => { const v = (S.data.settings || {}).tutor_phone_lesson_exceptions; return Array.isArray(v) ? v.map(String) : []; };
  function phoneLessonsButton(id) {
    const on = phoneExceptions().includes(String(id));
    return `<button class="btn${on ? " good" : ""}" data-act="phone-lessons" data-id="${esc(id)}" title="${esc(t("phone_lessons_h"))}">${t(on ? "phone_lessons_on" : "phone_lessons_off")}</button>`;
  }
  // Batch 3 / Build 83 (10.2): who changed a setting last, and when — for every setting on the page (one call:
  // admin_settings_last_changes). A secret's value is never shown.
  function shownValue(kind, v) {
    if (v == null || kind === "secret" || kind === "curricula") return "";
    if (kind === "bool") return v === true || v === "true" ? "✓" : "✗";
    if (kind === "calls") return callsText(v);
    if (kind === "font") return fontName(v);
    if (kind === "pct") return Math.round(Number(v) * 1000) / 10 + "%";
    const s = typeof v === "object" ? JSON.stringify(v) : String(v);
    return s.length > 60 ? s.slice(0, 60) + "…" : s;
  }
  function lastChange(key, kind) {
    if (S.data.settings_changes === undefined) return "";
    const h = (S.data.settings_changes || []).find((c) => c.key === key);
    if (!h) return `<small class="muted last-change">${t("changed_by")} ${t("never_changed")}</small>`;
    const shown = shownValue(kind, h.value);
    return `<small class="muted last-change">${t("changed_by")} ${esc(h.changed_by)} · ${fmtDateTime(h.changed_at)}${shown ? " → " + `<span dir="auto">${esc(shown)}</span>` : ""}</small>`;
  }
  // Build 83 (10.2): a help line only when the dictionary has one (raw names such as s_top_up_min_h never show).
  const helpText = (key) => (key in I18N[S.lang] ? I18N[S.lang][key] : I18N.en[key]) || "";
  const FONTS = [["tajawal", "Tajawal"], ["plex", "IBM Plex Sans Arabic"]];
  const fontName = (v) => (FONTS.find((f) => f[0] === String(v ?? "").replace(/"/g, "")) || FONTS[0])[1];
  const hiddenCurricula = () => { const v = (S.data.settings || {}).hidden_curricula; return Array.isArray(v) ? v.map(String) : []; };
  function curriculaBoxes(key) {
    const hidden = hiddenCurricula();
    const list = S.data.curricula || [];
    if (!list.length) return `<div id="set-${key}" class="muted small">${S.err.curricula ? esc(S.err.curricula) : "—"}</div>`;
    return `<div id="set-${key}" class="checks" style="display:flex;flex-wrap:wrap;gap:6px 16px">${list.map((c) =>
      `<label style="display:flex;gap:6px;align-items:center"><input type="checkbox" data-cur="${esc(c.id)}" ${hidden.includes(String(c.id)) ? "" : "checked"}>${esc(S.lang === "ar" ? c.name_ar : c.name_en)}</label>`).join("")}</div>`;
  }
  function pageConfig() {
    const s = S.data.settings || {};
    return `<form class="panel" id="settings-form"><div class="panel-head"><h2>${t("config")}</h2></div><div class="panel-body form-grid">
      ${SETTINGS.map(([key, label, kind, help]) => {
        const v = s[key];
        const on = v === true || v === "true";
        // Session 1 (12): a secret (TURN password) is never written on the page: only "set / not set" and Replace.
        const input = kind === "secret"
          ? `<div style="display:flex;gap:8px;align-items:center"><span class="pill ${v ? "good" : ""}" id="secret-state-${key}">${t(v ? "secret_set" : "secret_not_set")}</span>`
            + `<input class="input" id="set-${key}" name="${key}" type="password" autocomplete="new-password" dir="ltr" value="" placeholder="${esc(t("secret_new"))}" hidden data-secret="1">`
            + `<button class="btn" type="button" data-act="secret-replace" data-key="${esc(key)}">${t("secret_replace")}</button></div>`
          : kind === "font"
          ? `<select class="input" id="set-${key}" name="${key}">${FONTS.map(([id, name]) => `<option value="${id}" ${fontName(v) === name ? "selected" : ""}>${name}</option>`).join("")}</select>`
          : kind === "curricula"
          ? `${curriculaBoxes(key)}`
          : kind === "calls"
          ? `<select class="input" id="set-${key}" name="${key}"><option value="false" ${on ? "" : "selected"}>${t("calls_lesson_only")}</option><option value="true" ${on ? "selected" : ""}>${t("calls_any_time")}</option></select>`
          : kind === "bool"
          ? `<select class="input" id="set-${key}" name="${key}"><option value="true" ${v === true || v === "true" ? "selected" : ""}>✓</option><option value="false" ${v === false || v === "false" ? "selected" : ""}>✗</option></select>`
          : `<input class="input" id="set-${key}" name="${key}" ${kind === "text" ? 'dir="ltr"' : 'type="number" step="any" min="0"'} value="${esc(kind === "pct" ? Math.round(Number(v) * 1000) / 10 : v ?? "")}">`;
        const h = helpText(help || label + "_h");
        return `<div class="field"><label for="set-${key}">${t(label)}</label>${input}${h ? `<small>${esc(h)}</small>` : ""}${lastChange(key, kind)}</div>`;
      }).join("")}
      </div><div class="panel-head" style="border-top:1px solid var(--line);border-bottom:0"><span style="flex:1"></span><button class="btn primary" type="submit">${t("save")}</button></div></form>`;
  }


  // Feature 8 (22 Dec): the AI assistant — this month's use and cost, and the chosen tutors. No text is kept.
  function pageAiAssist() {
    const u = S.data.aiassist && !Array.isArray(S.data.aiassist) ? S.data.aiassist : {};
    const on = (S.data.settings || {}).ai_assistant_enabled;
    const rows = Array.isArray(u.tutors) ? u.tutors : [];
    const usd = (v) => "$" + (Math.round(Number(v || 0) * 100) / 100).toFixed(2);
    const chosen = aiTutors();
    const others = (S.data.tutors || []).filter((r) => !chosen.includes(String(r.user_id)));
    const kinds = (k) => Object.entries(k || {}).map(([a, n]) => `${esc(t("aik_" + a))} ${esc(n)}`).join(" · ");
    return `${on === true || on === "true" ? "" : `<div class="panel"><div class="panel-body muted">${esc(t("ai_off"))}</div></div>`}
      <div class="panel"><div class="panel-body small muted">${esc(t("ai_note"))}</div></div>
      ${S.err.aiassist ? loadErr("aiassist") : `<div class="panel"><div class="panel-body" style="display:flex;gap:24px;flex-wrap:wrap">
        <div><small class="muted">${t("ai_month_cost")}</small><div class="num" style="font-size:1.4em;font-weight:700">${usd(u.month_cost)} / ${usd(u.budget)}</div></div>
        <div><small class="muted">${t("ai_requests")}</small><div class="num" style="font-size:1.4em;font-weight:700">${esc(u.month_requests ?? 0)}</div><small class="muted">${t("ai_failed")}: ${esc(u.month_failed ?? 0)}</small></div>
        <div><small class="muted">${t("ai_today")}</small><div class="num" style="font-size:1.4em;font-weight:700">${esc(u.today_requests ?? 0)}</div></div>
      </div></div>
      <section class="panel"><div class="panel-head"><h2>${t("aiassist")}</h2><span style="flex:1"></span>
        <select class="input" id="ai-pick" aria-label="${esc(t("ai_pick"))}"><option value="">${esc(t("ai_pick"))}</option>${others.map((r) => `<option value="${esc(r.user_id)}">${esc(r.full_name || "—")}</option>`).join("")}</select>
        <button class="btn primary" data-act="ai-add">${t("ai_add")}</button></div>
      ${rows.length ? table([{ label: t("tutor") }, { label: t("ai_chosen") }, { label: t("ai_requests") }, { label: t("ai_kinds"), cls: "hide-sm" }, { label: t("ai_cost") }, { label: t("ai_last"), cls: "hide-sm" }, { label: "" }],
        rows.map((r) => `<tr>
          <td>${esc(r.full_name || "—")}</td>
          <td>${r.chosen ? `<span class="pill good">✓</span>` : "—"}</td>
          <td class="num">${esc(r.requests)}${Number(r.failed) ? `<small class="muted">${t("ai_failed")}: ${esc(r.failed)}</small>` : ""}</td>
          <td class="hide-sm small">${kinds(r.kinds)}</td>
          <td class="num">${usd(r.cost)}</td>
          <td class="hide-sm">${r.last_at ? fmtDateTime(r.last_at) : "—"}</td>
          <td class="actions">${aiTutorButton(r.tutor_id)}</td>
        </tr>`)) : `<div class="empty">${esc(t("ai_none"))}</div>`}</section>`}`;
  }

  // Feature 9 (22 Dec): the premium tutor plan — the switches, who is premium, charges, give days, refund, end.
  const PR_TONE = { active: "good", grace: "warn", expired: "" };
  function pagePremium() {
    const u = S.data.premium && !Array.isArray(S.data.premium) ? S.data.premium : {};
    const st = (S.data.settings || {});
    const isOn = (v) => v === true || v === "true";
    const sw = (k, label) => `<span class="pill ${isOn(st[k]) ? "good" : ""}">${esc(label)}: ${esc(t(isOn(st[k]) ? "pr_on" : "pr_off_short"))}</span>`;
    const rows = Array.isArray(u.tutors) ? u.tutors : [];
    const listed = rows.map((r) => String(r.tutor_id));
    const others = (S.data.tutors || []).filter((r) => !listed.includes(String(r.user_id)));
    const status = (r) => r.status === "active" && r.premium && r.period_end && new Date(r.period_end) < new Date() ? t("pr_paused") : t("pr_st_" + r.status);
    const charges = (r) => (Array.isArray(r.charges) ? r.charges : []).map((c) => `<div class="small">${fmtDateTime(c.at)} · <b class="num">${money(c.amount)}</b> ${c.refunded_at
      ? `<span class="pill">${esc(t("pr_refunded"))}</span>` : `<button class="btn" data-act="premium-refund" data-id="${esc(c.id)}" data-tutor="${esc(r.tutor_id)}">${t("pr_refund")}</button>`}</div>`).join("") || "—";
    return `${isOn(st.premium_enabled) ? "" : `<div class="panel"><div class="panel-body muted">${esc(t("pr_off"))}</div></div>`}
      <div class="panel"><div class="panel-body small muted">${esc(t("pr_note"))}</div></div>
      <div class="panel"><div class="panel-body" style="display:flex;gap:8px;flex-wrap:wrap;align-items:center"><b>${t("pr_switches")}</b>
        ${sw("premium_enabled", t("pr_sw_all"))}${sw("premium_search_lift_enabled", t("pr_sw_lift"))}${sw("premium_wallet_charges_enabled", t("pr_sw_charges"))}</div></div>
      ${S.err.premium ? loadErr("premium") : `<div class="panel"><div class="panel-body" style="display:flex;gap:24px;flex-wrap:wrap">
        <div><small class="muted">${t("pr_now")}</small><div class="num" style="font-size:1.4em;font-weight:700">${esc(u.premium_now ?? 0)}</div></div>
        <div><small class="muted">${t("pr_income")}</small><div class="num" style="font-size:1.4em;font-weight:700">${money(u.month_income)}</div><small class="muted">${t("pr_refunds")}: ${money(u.month_refunds)}</small></div>
        <div><small class="muted">${t("pr_price")}</small><div class="num" style="font-size:1.4em;font-weight:700">${money(u.price_usd)}</div></div>
      </div></div>
      <section class="panel"><div class="panel-head"><h2>${t("premium")}</h2><span style="flex:1"></span>
        <select class="input" id="pr-pick" aria-label="${esc(t("pr_pick"))}"><option value="">${esc(t("pr_pick"))}</option>${others.map((r) => `<option value="${esc(r.user_id)}">${esc(r.full_name || "—")}</option>`).join("")}</select>
        <button class="btn primary" data-act="premium-grant">${t("pr_grant")}</button></div>
      ${rows.length ? table([{ label: t("tutor") }, { label: t("status") }, { label: t("pr_until") }, { label: t("pr_renew"), cls: "hide-sm" }, { label: t("pr_paid"), cls: "hide-sm" }, { label: t("pr_charges") }, { label: "" }],
        rows.map((r) => `<tr>
          <td>${esc(r.full_name || "—")}${r.granted ? ` <span class="pill">${esc(t("pr_granted"))}</span>` : ""}</td>
          <td><span class="pill ${PR_TONE[r.status] || ""}">${esc(status(r))}</span></td>
          <td>${r.status === "grace" && r.grace_until ? `${esc(t("pr_grace_until"))} ${fmtDateTime(r.grace_until)}` : r.period_end ? fmtDateTime(r.period_end) : "—"}</td>
          <td class="hide-sm">${r.auto_renew ? "✓" : "—"}</td>
          <td class="hide-sm num">${money(r.paid_total)}</td>
          <td>${charges(r)}</td>
          <td class="actions"><button class="btn" data-act="premium-grant" data-id="${esc(r.tutor_id)}">${t("pr_grant")}</button>${r.status !== "expired" ? `<button class="btn bad" data-act="premium-end" data-id="${esc(r.tutor_id)}">${t("pr_end")}</button>` : ""}</td>
        </tr>`)) : `<div class="empty">${esc(t("pr_none"))}</div>`}</section>`}`;
  }

  // ------------------------------------------------------------------ safety: chat monitor + security alerts
  const roleName = (r) => t(r === "tutor" ? "role_tutor" : r === "admin" ? "role_admin" : r === "parent" ? "parent" : "student");
  const kindLabel = (k) => t("k_" + k);
  const msgPreview = (kind, body) => kind === "voice" ? t("kind_voice") : kind === "image" ? t("kind_image") : kind === "file" ? t("kind_file") : kind === "call" ? t("kind_call") : (body || "");

  function pageAlerts() {
    const rows = S.data.flags || [];
    const tab = S.tab.alerts ?? "new", q = S.q.alerts || "";
    const list = rows.filter((r) => (tab === "all" || r.status === tab) && match(r, q, ["sender_name", "student_name", "tutor_name", "matched", "excerpt"]));
    const sound = window.__darsAlarmReady
      ? `<span class="pill good">${t("alarm_ready")}</span>`
      : `<button class="btn primary" data-act="alarm-enable">${t("alarm_enable")}</button>`;
    return `<section class="panel"><div class="panel-body" style="display:flex;gap:12px;align-items:center;flex-wrap:wrap">
        <span class="live-dot"></span><b>${t("live_on")}</b><span class="muted small" style="flex:1;min-width:220px">${t("alarm_hint")}</span>${sound}
      </div></section>
      <section class="panel"><div class="panel-head">${tabsBar("alerts", ["new", "reviewed", "dismissed", "all"], countBy(rows, "status", ["new", "reviewed", "dismissed"]))}<span style="flex:1"></span>${searchBox("alerts")}</div>
      ${table([{ label: t("time") }, { label: t("sender") }, { label: t("detected") }, { label: t("where"), cls: "hide-sm" }, { label: t("status") }, { label: "" }],
        list.map((r) => `<tr class="${r.status === "new" ? "row-alert" : ""}">
          <td>${fmtDateTime(r.created_at)}<div class="small muted">${ago(r.created_at)}</div></td>
          <td>${person(r.sender_name || "—", roleName(r.sender_role) + (r.sender_phone ? " · " + r.sender_phone : ""))}</td>
          <td style="max-width:320px"><span class="pill bad">${esc(kindLabel(r.kind))}</span><div class="mono small" style="margin-top:4px;direction:ltr;unicode-bidi:plaintext">${esc(r.matched)}</div><div class="small muted">${esc(r.excerpt)}</div></td>
          <td class="hide-sm">${r.conversation_id ? `${esc(r.student_name || "—")} <span class="muted">(${esc(roleName(r.student_role))})</span><br>${esc(r.tutor_name || "—")} <span class="muted">(${t("role_tutor")})</span>` : r.live_request_id ? `<span class="pill">${t("live_question")}</span><br>${esc(r.student_name || "—")}` : `<span class="pill">${t("src_" + r.source)}</span><br>${t("sender")}: ${esc(r.sender_name || "—")}`}</td>
          <td>${pill(r.status)}</td>
          <td class="actions">${r.conversation_id ? `<button class="btn" data-act="chat" data-id="${esc(r.conversation_id)}" data-msg="${esc(r.message_id)}">${t("open_chat")}</button>` : ""}${r.status === "new" ? `<button class="btn good" data-act="flag" data-id="${esc(r.id)}" data-status="reviewed">${t("mark_reviewed")}</button><button class="btn" data-act="flag" data-id="${esc(r.id)}" data-status="dismissed">${t("dismiss")}</button>` : ""}</td>
        </tr>`))}</section>`;
  }

  function pageChats() {
    const rows = S.data.conversations || [];
    const tab = S.tab.chats ?? "all", q = S.q.chats || "";
    const list = rows.filter((r) => (tab === "all" || Number(r.flag_count) > 0) && match(r, q, ["student_name", "tutor_name", "student_phone", "tutor_phone", "last_body"]));
    const counts = { all: rows.length, flagged_only: rows.filter((r) => Number(r.flag_count) > 0).length };
    return `<section class="panel"><div class="panel-head">${tabsBar("chats", ["all", "flagged_only"], counts)}<span style="flex:1"></span>${searchBox("chats")}</div>
      ${table([{ label: t("parties") }, { label: t("message"), cls: "hide-sm" }, { label: t("messages_n") }, { label: t("alerts") }, { label: t("last_activity") }],
        list.map((r) => `<tr class="clickable ${Number(r.open_flags) > 0 ? "row-alert" : ""}" tabindex="0" data-act="chat" data-id="${esc(r.id)}">
          <td>${person(r.student_name || "—", roleName(r.student_role) + (r.student_phone ? " · " + r.student_phone : ""))}${person(r.tutor_name || "—", t("role_tutor") + (r.tutor_phone ? " · " + r.tutor_phone : ""))}</td>
          <td class="hide-sm" style="max-width:340px"><span class="small">${esc(msgPreview(r.last_kind, r.last_body)).slice(0, 140)}</span></td>
          <td class="num">${r.message_count}</td>
          <td>${Number(r.open_flags) > 0 ? `<span class="pill bad num">${r.open_flags} ${t("new")}</span>` : Number(r.flag_count) > 0 ? `<span class="pill num">${r.flag_count}</span>` : "—"}</td>
          <td>${ago(r.last_message_at)}</td>
        </tr>`))}</section>`;
  }

  function chatDrawer() {
    const th = S.thread;
    if (!th) return "";
    const c = (S.data.conversations || []).find((x) => x.id === th.id) || th.meta || {};
    const flags = (S.data.flags || []).filter((f) => f.conversation_id === th.id);
    const byMsg = {};
    flags.forEach((f) => { (byMsg[f.message_id] = byMsg[f.message_id] || []).push(f); });
    const name = (uid) => uid === c.student_id ? (c.student_name || t("student_c")) : uid === c.tutor_id ? (c.tutor_name || t("tutor")) : t("kind_system");
    const msgs = th.messages || [];
    const body = th.loading ? `<div class="empty">…</div>` : msgs.length ? msgs.map((m) => {
      const mine = m.sender_id === c.tutor_id;
      const fl = byMsg[m.id] || [];
      const media = m.file_url ? `<button class="btn small" data-act="receipt" data-path="${esc(m.file_url)}">${t("open_file")}</button>` : "";
      return `<div class="msg ${mine ? "right" : ""} ${fl.length ? "flagged" : ""}" id="msg-${esc(m.id)}">
        <div class="msg-who">${esc(name(m.sender_id))} · <span class="muted">${fmtDateTime(m.created_at)}</span></div>
        <div class="msg-body">${esc(msgPreview(m.kind, m.body))}${m.kind !== "text" && m.body && m.kind !== "voice" ? `<div class="small muted" style="direction:ltr;unicode-bidi:plaintext">${esc(m.body)}</div>` : ""} ${media}</div>
        ${fl.map((f) => `<div class="msg-flag">⚠ ${esc(kindLabel(f.kind))}${m.blocked ? " · " + t("hidden_other") : ""}${f.status === "new" ? ` <button class="btn small good" data-act="flag" data-id="${esc(f.id)}" data-status="reviewed">${t("mark_reviewed")}</button>` : " · " + esc(t(f.status))}</div>`).join("")}
      </div>`;
    }).join("") : `<div class="empty">${t("no_messages")}</div>`;
    return `<div class="drawer-head"><div style="display:grid;gap:6px">${person(c.student_name || "—", roleName(c.student_role) + (c.student_phone ? " · " + c.student_phone : ""))}${person(c.tutor_name || "—", t("role_tutor") + (c.tutor_phone ? " · " + c.tutor_phone : ""))}</div><span style="flex:1"></span><span class="live-dot" title="${esc(t("live_on"))}"></span></div>
      <div class="drawer-body thread" id="thread-body">${body}</div>
      <div class="drawer-foot"><span class="muted small">${msgs.length} ${t("messages_n")} · ${flags.length} ${t("flags_n")}</span><span style="flex:1"></span><button class="btn" data-act="close">${t("close")}</button></div>`;
  }

  async function openChat(id, msgId) {
    S.drawer = { type: "chat", id };
    S.thread = { id, loading: true, messages: [], focus: msgId };
    render();
    try {
      if (!S.data.flags) S.data.flags = await api.load("flags");
      if (!S.data.conversations) { try { S.data.conversations = await api.load("conversations"); } catch (e2) { /* names only */ } }
      const r = await api.thread(id);
      if (!S.thread || S.thread.id !== id) return;
      S.thread = { id, messages: r.messages, focus: msgId };
      render();
      setTimeout(() => {
        const el = msgId ? document.getElementById("msg-" + msgId) : null;
        const box = document.getElementById("thread-body");
        if (el) el.scrollIntoView({ block: "center" }); else if (box) box.scrollTop = box.scrollHeight;
      }, 30);
    } catch (e) { toast(e.message || t("error"), true); }
  }

  // ---- live alarm: rings when a phone number / contact request is detected in any chat
  let audioCtx = null, sirenTimer = null;
  function unlockAudio() {
    try {
      if (!audioCtx) audioCtx = new (window.AudioContext || window.webkitAudioContext)();
      if (audioCtx.state === "suspended") audioCtx.resume();
      window.__darsAlarmReady = audioCtx.state !== "closed";
    } catch (e) { /* no audio */ }
  }
  function beep(freq, at, dur) {
    const o = audioCtx.createOscillator(), g = audioCtx.createGain();
    o.type = "square"; o.frequency.value = freq;
    g.gain.setValueAtTime(0.0001, at); g.gain.exponentialRampToValueAtTime(0.25, at + 0.02); g.gain.exponentialRampToValueAtTime(0.0001, at + dur);
    o.connect(g).connect(audioCtx.destination); o.start(at); o.stop(at + dur + 0.02);
  }
  function startSiren() {
    stopSiren();
    if (!audioCtx) return;
    let n = 0;
    const ring = () => {
      if (!audioCtx || n++ > 18) return stopSiren();
      const now = audioCtx.currentTime;
      beep(960, now, 0.35); beep(720, now + 0.4, 0.35);
    };
    ring();
    sirenTimer = setInterval(ring, 900);
  }
  function stopSiren() { if (sirenTimer) clearInterval(sirenTimer); sirenTimer = null; }
  let titleTimer = null;
  function flashTitle(on) {
    clearInterval(titleTimer); titleTimer = null;
    if (!on) return render();
    let k = 0;
    titleTimer = setInterval(() => { document.title = (k++ % 2 ? "🚨 " : "⚠️ ") + t("alarm_title"); }, 900);
  }

  async function onFlag(row) {
    let full = row;
    try { full = (await api.flagRow(row.id)) || row; } catch (e) { /* keep the raw row */ }
    S.openFlags = (S.openFlags || 0) + 1;
    S.data.flags = [full, ...(S.data.flags || []).filter((f) => f.id !== full.id)];
    delete S.data.conversations;
    S.alarm = full;
    startSiren(); flashTitle(true);
    try {
      if (document.hidden && "Notification" in window && Notification.permission === "granted") {
        const n = new Notification("🚨 " + t("alarm_title"), { body: `${full.sender_name || ""}: ${kindLabel(full.kind)} — ${full.matched || ""}`, requireInteraction: true });
        n.onclick = () => { window.focus(); if (full.conversation_id) openChat(full.conversation_id, full.message_id); else go("alerts"); };
      }
    } catch (e) { /* ignore */ }
    if (full.conversation_id && S.thread && S.thread.id === full.conversation_id) openChat(full.conversation_id, full.message_id); else render();
  }

  function alarmHtml() {
    const a = S.alarm;
    if (!a) return "";
    return `<div class="alarm" role="alertdialog" aria-live="assertive">
      <div class="alarm-icon">🚨</div>
      <div class="alarm-text">
        <b>${t("alarm_title")} — ${esc(kindLabel(a.kind))}</b>
        <div><b>${esc(a.sender_name || "—")}</b> <span class="muted">(${esc(roleName(a.sender_role))}${a.sender_phone ? " · " + esc(a.sender_phone) : ""})</span> ${t("alarm_did")}</div>
        <div>${a.conversation_id ? `${t("alarm_where")} <b>${esc(a.student_name || "—")}</b> ${t("and")} <b>${esc(a.tutor_name || "—")}</b>` : a.live_request_id ? `${t("live_question_by")} <b>${esc(a.student_name || "—")}</b>` : `${t("src_" + a.source)} · <b>${esc(a.sender_name || "—")}</b>`} · ${fmtDateTime(a.created_at)}</div>
        <div class="mono small" style="direction:ltr;unicode-bidi:plaintext">${esc(a.matched || "")}</div>
        <div class="small">“${esc(a.excerpt || "")}”</div>
      </div>
      <div class="alarm-actions">
        ${a.conversation_id ? `<button class="btn primary" data-act="alarm-open">${t("open_chat")}</button>` : ""}
        <button class="btn good" data-act="alarm-reviewed">${t("mark_reviewed")}</button>
        <button class="btn" data-act="alarm-silence">${t("silence")}</button>
      </div>
    </div>`;
  }

  let monitor = null;
  async function startMonitor() {
    if (S.mode !== "live" || monitor) return;
    try { S.openFlags = await api.flagCount(); } catch (e) { /* ignore */ }
    // Tester 18 Dec: a private channel (Realtime's public access is switched off); realtime_can_join lets admins in.
    monitor = sb.channel("admin-monitor", { config: { private: true } })
      .on("postgres_changes", { event: "INSERT", schema: "public", table: "message_flags" }, (p) => onFlag(p.new))
      .on("postgres_changes", { event: "INSERT", schema: "public", table: "messages" }, (p) => {
        const m = p.new;
        if (S.thread && S.thread.id === m.conversation_id && !S.thread.loading && !S.thread.messages.some((x) => x.id === m.id)) {
          S.thread.messages.push(m);
          render();
          const box = document.getElementById("thread-body"); if (box) box.scrollTop = box.scrollHeight;
        }
        if (S.page === "chats") { delete S.data.conversations; loadPage(false); } else delete S.data.conversations;
      })
      .subscribe();
    render();
  }

  const RENDER = { today: pageToday, problems: pageProblems, export: pageExport, alerts: pageAlerts, chats: pageChats, overview: pageOverview, tutors: pageTutors, students: pageStudents, lessons: pageLessons, live: pageLive, payments: pagePayments, payouts: pagePayouts, reviews: pageReviews, reports: pageReports, library: pageLibrary, leads: pageLeads, invites: pageInvites, groups: pageGroups, recordings: pageRecordings, aiassist: pageAiAssist, premium: pagePremium, catalog: pageCatalog, config: pageConfig };

  // ------------------------------------------------------------------ shell
  function navCounts() {
    const s = S.data.stats || {};
    return { tutors: s.tutors_pending, payments: s.receipts_to_review, payouts: s.payouts_requested_count, reports: s.open_reports, library: (S.data.lib_pending || []).length, leads: s.new_leads, alerts: S.openFlags };
  }
  function shell() {
    const c = navCounts();
    const item = (p) => `<button class="nav-item ${S.page === p ? "on" : ""}" data-act="nav" data-page="${p}">${icon(p)}<span>${t(p)}</span>${c[p] ? `<span class="count num">${c[p]}</span>` : ""}</button>`;
    const groups = [["g_ops", ["today", "overview", "tutors", "students", "lessons", "groups", "recordings", "live", "problems"]], ["g_money", ["payments", "payouts", "premium", "export"]], ["g_safety", ["alerts", "chats"]], ["g_quality", ["reviews", "reports", "library", "leads", "invites", "aiassist"]], ["g_setup", ["catalog", "config"]]];
    const body = S.busy && !hasData() ? `<div class="empty">…</div>` : pageErrors() + RENDER[S.page]();
    return `<div class="shell">
      <aside class="side ${S.navOpen ? "open" : ""}" aria-label="${esc(t("menu"))}">
        <div class="brand"><span class="brand-mark">د<i></i></span><div><b>${t("brand")}</b><small>${t("console")}</small></div></div>
        ${groups.map(([g, ps]) => `<div class="nav-label">${t(g)}</div>${ps.map(item).join("")}`).join("")}
        <div class="side-foot">
          <div>${esc(S.user?.name || "")}</div>
          <div class="row"><button data-act="lang">${t("lang")}</button>${S.mode === "live" ? `<button data-act="signout">${t("signout")}</button>` : ""}</div>
        </div>
      </aside>
      ${S.navOpen ? `<div class="scrim" data-act="nav-close"></div>` : ""}
      <div class="main">
        <header class="topbar">
          <button class="btn menu-btn" data-act="nav-open" aria-label="${esc(t("menu"))}">${icon("menu")}</button>
          <h1>${t(S.page)}</h1><span class="spacer"></span>
          ${S.mode === "demo" ? `<span class="demo-badge">${t("demo")}</span>` : `<span class="small muted hide-sm">${t("live")}</span>`}
          ${S.loadedAt ? `<span class="small muted" id="updated-at">${t("updated_at")} ${fmtTime(S.loadedAt)}</span>` : ""}
          <button class="btn" data-act="refresh">${t("refresh")}</button>
        </header>
        <main class="content">${body}</main>
      </div>
    </div>
    ${S.drawer ? `<div class="scrim" data-act="close"></div><aside class="drawer ${S.drawer.type === "chat" ? "wide" : ""}" role="dialog" aria-modal="true">${S.drawer.type === "chat" ? chatDrawer() : tutorDrawer(S.drawer.id)}</aside>` : ""}
    ${alarmHtml()}
    ${S.dialog ? dialogHtml() : ""}
    ${S.toast ? `<div class="toast ${S.toast.bad ? "bad" : ""}" role="status">${esc(S.toast.text)}</div>` : ""}`;
  }
  const hasData = () => (NEEDS[S.page] || []).every((n) => S.data[n] !== undefined);

  // Batch 3 (3.1): a password box with the show / hide eye (hidden by default).
  function pwInput(attrs) {
    return `<span class="pw-wrap"><input class="input" type="password" dir="ltr" ${attrs}><button type="button" class="pw-eye" data-act="eye" aria-label="${esc(t("pw_show"))}" title="${esc(t("pw_show"))}">👁</button></span>`;
  }
  function dialogHtml() {
    const d = S.dialog;
    if (d.form === "library") return libraryFormHtml();
    return `<div class="scrim" data-act="dialog-cancel"></div><form class="dialog" id="dialog-form" role="dialog" aria-modal="true">
      <h3>${esc(d.title)}</h3>
      ${d.info || ""}
      ${d.amount ? `<label class="field"><span>${esc(d.amountLabel || t("adjust_amount"))}</span><input class="input" id="dlg-amount" type="number" step="0.01" required${d.amountValue != null ? ` value="${esc(d.amountValue)}"` : ""}></label>` : ""}
      ${d.noText ? "" : `<label class="field"><span>${esc(d.label)}</span>${d.pw
        ? pwInput('id="dlg-text" minlength="10" required autocomplete="new-password" spellcheck="false"')
        : `<textarea class="input" id="dlg-text" rows="3" ${d.required ? "required" : ""}></textarea>`}${d.hint ? `<small class="muted">${esc(d.hint)}</small>` : ""}</label>`}
      <div class="row" style="justify-content:flex-end;flex-wrap:wrap"><button class="btn" type="button" data-act="dialog-cancel">${t("cancel")}</button>${d.alt ? `<button class="btn" type="button" data-act="dialog-alt">${esc(d.alt.label)}</button>` : ""}<button class="btn ${d.danger ? "bad" : "primary"}" type="submit">${esc(d.confirm)}</button></div>
    </form>`;
  }
  function ask(opts) { S.dialog = opts; render(); setTimeout(() => (document.getElementById(opts.amount ? "dlg-amount" : "dlg-text") || {}).focus?.(), 0); }

  function loginHtml(err) {
    return `<div class="login"><form id="login-form">
      <div class="brand" style="color:var(--ink);padding:0"><span class="brand-mark">د<i></i></span><div><b style="color:var(--ink)">${t("brand")}</b><small style="color:var(--text-3)">${t("console")}</small></div></div>
      <h2>${t("login_t")}</h2>
      <label class="field"><span>${t("email")}</span><input class="input" id="login-email" type="email" autocomplete="username" required dir="ltr"></label>
      <label class="field"><span>${t("password")}</span>${pwInput('id="login-pass" autocomplete="current-password" required')}</label>
      ${err ? `<div class="pill bad">${esc(err)}</div>` : ""}
      <button class="btn primary" type="submit" style="justify-content:center">${t("signin")}</button>
      <button class="btn" type="button" data-act="lang" style="justify-content:center">${t("lang")}</button>
    </form></div>`;
  }

  // Build 107 (14): admin two-step sign-in (Supabase Auth MFA, TOTP). First time: scan a QR code and confirm a code;
  // after that, a code at every sign-in. The database refuses admin actions until this step is done (migration 062).
  function mfaHtml() {
    const m = S.mfa;
    const qr = m.qr ? (String(m.qr).startsWith("data:") ? m.qr : "data:image/svg+xml;utf-8," + encodeURIComponent(m.qr)) : "";
    return `<div class="login"><form id="mfa-form">
      <div class="brand" style="color:var(--ink);padding:0"><span class="brand-mark">د<i></i></span><div><b style="color:var(--ink)">${t("brand")}</b><small style="color:var(--text-3)">${t("console")}</small></div></div>
      <h2>${t("mfa_t")}</h2>
      <p class="muted" style="margin:0">${t(m.mode === "enroll" ? "mfa_enroll_h" : "mfa_verify_h")}</p>
      ${m.mode === "enroll" && qr ? `<img id="mfa-qr" alt="QR" src="${esc(qr)}" style="width:200px;height:200px;justify-self:center;background:#fff;border-radius:12px;padding:8px">` : ""}
      ${m.mode === "enroll" && m.secret ? `<small class="muted">${t("mfa_key")}</small><code id="mfa-secret" dir="ltr" style="word-break:break-all;user-select:all">${esc(m.secret)}</code>` : ""}
      <label class="field"><span>${t("mfa_code")}</span><input class="input" id="mfa-code" inputmode="numeric" autocomplete="one-time-code" pattern="[0-9]{6}" maxlength="6" required dir="ltr"></label>
      ${m.err ? `<div class="pill bad">${esc(m.err)}</div>` : ""}
      <button class="btn primary" type="submit" style="justify-content:center">${t("mfa_go")}</button>
      <button class="btn" type="button" data-act="signout" style="justify-content:center">${t("signout")}</button>
    </form></div>`;
  }
  // "ok" when this session may go on (second step done, not required, or the database is older than 062).
  async function mfaStep() {
    let st = null;
    try { const r = await sb.rpc("admin_mfa_state"); if (!r.error) st = r.data; } catch (_) {}
    if (!st || !st.required) return "ok";
    const { data: lvl } = await sb.auth.mfa.getAuthenticatorAssuranceLevel();
    if (lvl && lvl.currentLevel === "aal2") return "ok";
    const { data: fl, error: le } = await sb.auth.mfa.listFactors();
    if (le) throw le;
    const ready = ((fl && fl.totp) || []).find((f) => f.status === "verified");
    if (ready) { S.mfa = { mode: "verify", factorId: ready.id }; return "wait"; }
    // a set-up that was never finished is removed first, so a new code can be made
    for (const f of ((fl && fl.all) || []).filter((x) => x.factor_type === "totp" && x.status !== "verified")) {
      await sb.auth.mfa.unenroll({ factorId: f.id });
    }
    const { data: en, error: ee } = await sb.auth.mfa.enroll({ factorType: "totp", friendlyName: "Dars admin " + new Date().toISOString().slice(0, 10) });
    if (ee) throw ee;
    S.mfa = { mode: "enroll", factorId: en.id, qr: en.totp && en.totp.qr_code, secret: en.totp && en.totp.secret };
    return "wait";
  }
  async function mfaConfirm(code) {
    const m = S.mfa;
    const { data: ch, error: ce } = await sb.auth.mfa.challenge({ factorId: m.factorId });
    const { error: ve } = ce ? { error: ce } : await sb.auth.mfa.verify({ factorId: m.factorId, challengeId: ch.id, code });
    if (ve) { S.mfa = { ...m, err: t("mfa_bad") }; return render(); }
    S.mfa = null;
    const { data } = await sb.auth.getUser();
    await afterLogin(data.user, true);
  }

  const root = () => document.getElementById("app");
  function render() {
    document.documentElement.lang = S.lang;
    document.documentElement.dir = S.lang === "ar" ? "rtl" : "ltr";
    if (!titleTimer) document.title = (S.lang === "ar" ? "درس — " : "Dars — ") + t(S.page);
    if (!S.ready) return;
    const active = document.activeElement;
    const focusId = active && active.id, selStart = active && active.selectionStart;
    root().innerHTML = S.user ? shell() : S.mfa ? mfaHtml() : loginHtml(S.loginError);
    if (focusId) { const el = document.getElementById(focusId); if (el) { el.focus(); try { if (selStart != null) el.setSelectionRange(selStart, selStart); } catch (e) { /* ignore */ } } }
  }

  // ------------------------------------------------------------------ events
  function go(page, tab) {
    if (!PAGES.includes(page)) page = "today";
    S.page = page; S.navOpen = false; S.drawer = null;
    if (tab) S.tab[page] = tab;
    if (location.hash.slice(1) !== page) history.replaceState(null, "", "#" + page);
    loadPage(false, true);
  }
  // Launch fixes (test 1c: balances stayed old until the page was reloaded and misled the tester): the open
  // page's lists load again when the tab comes back to the front and every minute while it is in front —
  // never while a dialog or side panel is open or something is being typed.
  const AUTO_REFRESH_MS = 60000;
  const idle = () => S.user && !S.dialog && !S.drawer && !S.busy
    && !(document.activeElement && /^(INPUT|TEXTAREA|SELECT)$/.test(document.activeElement.tagName));
  document.addEventListener("visibilitychange", () => {
    if (document.visibilityState !== "visible" || !S.user) return;
    if (idle()) loadPage(true, false, true);
    else if ((NEEDS[S.page] || []).some((n) => FRESH.includes(n))) loadPage(false, true);
  });
  setInterval(() => { if (document.visibilityState === "visible" && idle()) loadPage(true, false, true); }, AUTO_REFRESH_MS);
  // Z.11: on the recordings page the list follows faster (every 15 s), so "Recording now" and "Ready" show on time.
  // 24 Dec (premium test, note 6): the Premium plan page too, so a tutor who just joined shows within 15 s.
  const RECORDINGS_REFRESH_MS = 15000;
  // Build 107 (7): Today too, so a refused sign-up shows in its count within 15 s without pressing Refresh.
  setInterval(() => { if ((S.page === "recordings" || S.page === "premium" || S.page === "today") && document.visibilityState === "visible" && idle()) loadPage(true, false, true); }, RECORDINGS_REFRESH_MS);

  // 20 Dec (11): keep the month picked on the Export page across redraws
  document.addEventListener("change", (e) => { if (e.target && e.target.id === "export-month") S.exportMonth = e.target.value; });
  document.addEventListener("click", async (e) => {
    if (S.mode === "live" && S.user) unlockAudio();
    const el = e.target.closest("[data-act]");
    if (!el) return;
    const a = el.dataset.act, id = el.dataset.id;
    if (el.tagName === "TR" && e.target.closest("button, select, input")) return;
    switch (a) {
      case "eye": {
        const inp = el.parentElement.querySelector("input");
        const show = inp.type === "password";
        inp.type = show ? "text" : "password";
        el.setAttribute("aria-label", t(show ? "pw_hide" : "pw_show")); el.title = t(show ? "pw_hide" : "pw_show");
        el.classList.toggle("on", show);
        break;
      }
      case "nav": go(el.dataset.page); break;
      case "problem-status": act(() => api.setProblemStatus(id, el.dataset.status), ["problems", "today"]); break;
      case "problem-shot": { const w = window.open("", "_blank"); const u = await api.problemShot(el.dataset.path); if (u && w) w.location = u; else { if (w) w.close(); toast(t("error"), true); } break; }
      case "export": downloadExport(el.dataset.kind); break;
      case "goto": if (el.dataset.q) S.q[el.dataset.page] = el.dataset.q; go(el.dataset.page, el.dataset.tab); break;
      case "nav-open": S.navOpen = true; render(); break;
      case "nav-close": S.navOpen = false; render(); break;
      case "tab": S.tab[el.dataset.key] = el.dataset.val; render(); break;
      case "refresh": loadPage(true); break;
      case "crash-full": {
        // Test round 1 (23 Dec): the reconnect line was cut at 200 characters in Today; show the whole report in place
        const r = ((((S.data.today || {}).crashes) || [])).find((x) => String(x.id) === String(id));
        if (!r) break;
        api.crashFull(r.id).then((m) => { if (m) { r.message = m; r.full = true; render(); } }).catch((e) => toast(e.message || t("error"), true));
        break;
      }
      case "lang": S.lang = S.lang === "ar" ? "en" : "ar"; store.set("lang", S.lang); render(); break;
      case "close": S.drawer = null; S.thread = null; render(); break;
      case "chat": openChat(id, el.dataset.msg); break;
      case "report-chat": go("chats"); openChat(id); break; // Build 83 (3c): the reported chat, opened on the Chats page
      case "flag": act(async () => { await api.setFlag(id, el.dataset.status); S.openFlags = Math.max(0, (S.openFlags || 0) - 1); try { S.openFlags = await api.flagCount(); } catch (e2) { /* ignore */ } }, ["flags", "conversations"]).then(() => { if (S.thread) openChat(S.thread.id); }); break;
      case "alarm-enable": unlockAudio(); try { if ("Notification" in window && Notification.permission === "default") await Notification.requestPermission(); } catch (e2) { /* ignore */ } render(); break;
      case "alarm-silence": stopSiren(); flashTitle(false); S.alarm = null; render(); break;
      case "alarm-open": { const a = S.alarm; stopSiren(); flashTitle(false); S.alarm = null; if (a && a.conversation_id) openChat(a.conversation_id, a.message_id); break; }
      case "alarm-reviewed": { const a = S.alarm; stopSiren(); flashTitle(false); S.alarm = null; if (a) act(() => api.setFlag(a.id, "reviewed").then(async () => { try { S.openFlags = await api.flagCount(); } catch (e2) { /* ignore */ } }), ["flags", "conversations"]); else render(); break; }
      case "tutor": S.drawer = { type: "tutor", id }; render(); break;
      case "approve": act(() => api.verifyTutor(id, "approved"), ["tutors"]); break;
      case "age-ok": act(() => api.decideAge(id, true), ["agechanges", "students"], t("saved")); break;
      case "age-no": ask({ title: t("age_changes"), label: t("age_refuse_q"), confirm: t("reject"), danger: true, noText: true, run: () => act(() => api.decideAge(id, false), ["agechanges"], t("saved")) }); break;
      case "delete-now": ask({ title: t("delete_now"), label: t("delete_now_q"), confirm: t("delete_now"), danger: true, run: () => act(() => api.deleteNow(id), ["deletions", "students"]) }); break;
      case "changes-ok": act(() => api.reviewChanges(id, true), ["tutors"]); break;
      case "record-check": act(() => api.setRecordChecked(id, el.dataset.on === "1"), ["tutors"]); break;
      case "changes-no": ask({ title: t("reject_changes"), label: t("reject_reason"), confirm: t("reject_changes"), danger: true, required: true, run: (v) => act(() => api.reviewChanges(id, false, v), ["tutors"]) }); break;
      case "reject": ask({ title: t("reject"), label: t("reject_reason"), confirm: t("reject"), danger: true, required: true, run: (v) => act(() => api.verifyTutor(id, "rejected", v), ["tutors"]) }); break;
      case "block": act(() => api.setUserStatus(id, el.dataset.status), ["students", "tutors"]); break;
      case "secret-replace": {
        const inp = document.getElementById("set-" + el.dataset.key);
        if (inp) { inp.hidden = false; inp.value = ""; inp.focus(); el.hidden = true; }
        break;
      }
      case "ai-tutor": case "ai-add": {
        // Feature 8 (22 Dec): choose or remove a tutor for the AI assistant
        const who = a === "ai-add" ? (document.getElementById("ai-pick") || {}).value : id;
        if (!who) break;
        const list = aiTutors();
        const next = list.includes(String(who)) ? list.filter((x) => x !== String(who)) : [...list, String(who)];
        act(() => api.saveSettings({ ai_assistant_tutors: next }), ["settings", "aiassist", "tutors", "settings_changes"], t("saved"));
        break;
      }
      case "phone-lessons": {
        const list = phoneExceptions();
        const next = list.includes(String(id)) ? list.filter((x) => x !== String(id)) : [...list, String(id)];
        act(() => api.saveSettings({ tutor_phone_lesson_exceptions: next }), ["settings", "tutors", "settings_changes"], t("saved"));
        break;
      }
      case "password": ask({ title: t("set_password"), label: t("new_password"), hint: t("pw_hint"), confirm: t("save"), pw: true, required: true, run: (v) => act(() => api.setPassword(id, v), [], t("pw_saved")) }); break;
      case "adjust": {
        // Round I1b (1.7): typed in Syrian pounds when a rate is set (it was dollars without saying so:
        // typing 2400 added $2,400). Both amounts are shown, then a second confirm; a large one must be ticked.
        // Batch 3-fix2: the Students page loads the settings, so the rate is always known here (test 1b: the
        // page had not loaded them, the box asked for dollars and +66.67 became 10,001 pounds).
        if (S.data.settings === undefined) { toast(t("load_failed"), true); loadPage(true); break; }
        const rate = sypRate();
        const who = ((S.data.students || []).find((r) => r.id === id) || {}).full_name || "";
        ask({ title: t("adjust"), label: t("adjust_note"), hint: t("wallet_hint"), confirm: t("next"), amount: true, required: true,
          amountLabel: rate > 0 ? t("adjust_amount_syp") : t("adjust_amount_usd"),
          run: (note, typed) => {
            const usdAmt = M.sypToUsd(typed, rate);
            if (!usdAmt) return toast(t("adjust_too_small"), true);
            const large = M.isLargeAdjust(usdAmt);
            ask({ title: t("adjust_check"), noText: true, danger: large || usdAmt < 0, confirm: t(usdAmt < 0 ? "adjust_deduct" : "adjust_add"),
              info: `<p>${esc(who)}</p><p style="font-size:1.3em"><b>${usdAmt > 0 ? "+" : ""}${money(usdAmt)}</b></p>
                ${rate > 0 ? `<p class="small muted">${esc(t("adjust_typed"))}: ${Number(typed).toLocaleString("en-US")} ${S.lang === "ar" ? "ل.س" : "SYP"} = ${usd(usdAmt)}</p>` : ""}
                <p class="small muted">${esc(t("adjust_note"))}: ${esc(note)}</p>
                ${large ? `<label class="row" style="gap:8px"><input type="checkbox" id="dlg-large" required> <span>${esc(t("adjust_large"))}</span></label>` : ""}`,
              run: () => act(() => api.walletAdjust(id, usdAmt, note), ["students"]) });
          } });
        break;
      }
      case "group-cancel": {
        // Feature 6 (21 Dec): cancel a whole group lesson; every seat is refunded in full
        const r = (S.data.groups || []).find((x) => x.id === id);
        if (!r) break;
        const info = `<p style="font-size:1.15em"><b>#${esc(r.number)}</b> · ${esc(r.tutor_name || "—")} · ${fmtDateTime(r.starts_at)}</p>`
          + `<p>${esc(t("gr_seats"))}: <b class="num">${esc(r.seats_taken)}</b> (${esc(r.seats_paid)} ${esc(t("gr_paid"))})</p><p class="small muted">${esc(t("gr_cancel_info"))}</p>`;
        ask({ title: t("gr_cancel"), info, label: t("refund_note"), confirm: t("gr_cancel"), danger: true, run: (v) => act(() => api.cancelGroup(id, v), ["groups", "lessons", "payments"]) });
        break;
      }
      case "premium-grant": {
        // Feature 9 (22 Dec): give a tutor premium days by hand (no charge)
        const who = id || (document.getElementById("pr-pick") || {}).value;
        if (!who) break;
        const name = ((S.data.tutors || []).find((x) => String(x.user_id) === String(who)) || ((S.data.premium || {}).tutors || []).find((x) => String(x.tutor_id) === String(who)) || {}).full_name || "—";
        ask({ title: t("pr_grant"), info: `<p style="font-size:1.15em"><b>${esc(name)}</b></p><p class="small muted">${esc(t("pr_grant_info"))}</p>`, noText: true, amount: true, amountLabel: t("pr_grant_days"), amountValue: 30,
          confirm: t("pr_grant"), run: (v, days) => act(() => api.premiumGrant(who, Math.round(days)), ["premium"]) });
        break;
      }
      case "premium-refund": {
        // Feature 9 (22 Dec): refund one charge to the tutor's balance (once); optionally end the plan too
        const tutor = ((S.data.premium || {}).tutors || []).find((x) => String(x.tutor_id) === String(el.dataset.tutor)) || {};
        const c = (tutor.charges || []).find((x) => String(x.id) === String(id));
        if (!c) break;
        const info = `<p style="font-size:1.15em"><b>${esc(tutor.full_name || "—")}</b> · ${fmtDateTime(c.at)} · <b class="num">${money(c.amount)}</b></p><p class="small muted">${esc(t("pr_refund_info"))}</p>`;
        ask({ title: t("pr_refund"), info, label: t("refund_note"), confirm: t("pr_refund"),
          alt: { label: t("pr_refund_end"), run: (v) => act(() => api.premiumRefund(id, v, true), ["premium"]) },
          run: (v) => act(() => api.premiumRefund(id, v, false), ["premium"]) });
        break;
      }
      case "premium-end": {
        const r = ((S.data.premium || {}).tutors || []).find((x) => String(x.tutor_id) === String(id));
        if (!r) break;
        ask({ title: t("pr_end"), info: `<p style="font-size:1.15em"><b>${esc(r.full_name || "—")}</b></p><p class="small muted">${esc(t("pr_end_info"))}</p>`, noText: true,
          confirm: t("pr_end"), danger: true, run: () => act(() => api.premiumEnd(id), ["premium"]) });
        break;
      }
      case "recording-delete": {
        // Feature 7 (21 Dec): delete a lesson recording at once (its files are queued for removal)
        const r = (S.data.recordings || []).find((x) => x.id === id);
        if (!r) break;
        const info = `<p style="font-size:1.15em"><b>${r.lesson_number ? "#" + esc(r.lesson_number) : ""}</b> · ${esc(r.tutor_name || "—")} · ${esc(r.student_name || "—")} · ${fmtDateTime(r.started_at)}</p><p class="small muted">${esc(t("rec_delete_info"))}</p>`;
        ask({ title: t("rec_delete"), info, label: t("rec_delete_note"), confirm: t("rec_delete"), danger: true, run: (v) => act(() => api.deleteRecording(id, v), ["recordings"]) });
        break;
      }
      case "group-chat": {
        const msgs = (await api.groupMessages(id)) || [];
        ask({ title: t("gr_chat"), info: msgs.length ? msgs.map((m) => `<p><b>${esc(m.sender || "—")}</b> <small class="muted">${fmtDateTime(m.created_at)}</small><br><span dir="auto">${esc(m.body)}</span></p>`).join("") : `<p class="muted">${esc(t("gr_no_msgs"))}</p>`, confirm: t("close"), noText: true, run: () => {} });
        break;
      }
      case "refund": {
        // Build 83 (3b): the box shows the lesson number and what goes back (pounds with dollars, like the rest of the page)
        const row = (S.data.lessons || []).find((x) => x.id === id) || {};
        const pv = (await (api.refundPreview ? api.refundPreview(id) : null)) || {};
        const num = pv.number ?? row.number;
        const amt = Number(pv.amount ?? 0), mins = Number(pv.package_minutes ?? 0), earned = Number(pv.tutor_earning ?? 0);
        const known = pv.amount !== undefined;
        const info = `<p style="font-size:1.15em"><b>${esc(t("lesson_n"))}${esc(num ?? "—")}</b></p>`
          + (known ? (amt > 0 ? `<p>${esc(t("refund_back"))}: <b style="font-size:1.2em">${money(amt)}</b></p>`
            : mins > 0 ? `<p><b class="num">${mins}</b> ${esc(t("refund_minutes"))}</p>` : `<p class="muted">${esc(t("refund_nothing"))}</p>`)
            : row.price != null ? `<p>${esc(t("amount"))}: <b>${money(row.price)}</b></p>` : "")
          + (earned > 0 ? `<p class="small muted">${esc(t("refund_earning"))}: ${money(earned)}</p>` : "");
        ask({ title: t("refund"), info, label: t("refund_note"), confirm: t("refund"), danger: true, run: (v) => act(() => api.refundLesson(id, v), ["lessons", "reports", "payments", "packages"]) });
        break;
      }
      case "pk-refund": {
        // Build 83 (3a): close a package; the unused part goes back to the student's Dars balance (or nothing, if chosen)
        const r = (S.data.packages || []).find((x) => x.id === id);
        if (!r) break;
        if (r.receipt_waiting) { toast(t("pk_receipt_wait"), true); break; }
        const amt = Number(r.refund_amount) || 0;
        const head = `<p><b>${esc(r.student_name || "—")}</b> · ${esc(r.tutor_name || "—")} · ${Math.round((Number(r.used_minutes) || 0) / 6) / 10} / ${esc(r.total_hours)} ${esc(t("pk_hours"))}</p>`
          + `<p>${esc(t("pk_will_back"))}: <b style="font-size:1.2em">${amt > 0 ? money(amt) : esc(t("pk_nothing"))}</b></p>`
          + `<p class="small muted">${esc(t("pk_refund_info"))}</p>`
          + (Number(r.booked_lessons) ? `<p class="pill warn" style="white-space:normal">${esc(t("pk_booked"))}: ${esc(r.booked_lessons)}</p>` : "");
        const run = (refund) => (v) => act(() => api.refundPackage(id, v, refund), ["packages", "students"]);
        ask({ title: t("pk_refund_title"), info: head, label: t("pk_note"), confirm: amt > 0 ? t("pk_refund_do") : t("pk_refund_title"), danger: true, run: run(true),
          alt: amt > 0 ? { label: t("pk_remove_only"), run: run(false) } : null });
        break;
      }
      case "release": ask({ title: t("release"), label: t("release_note"), confirm: t("release"), run: (v) => act(() => api.releaseLesson(id, v), ["lessons", "reports"]) }); break;
      case "pay-ok": {
        const r = (S.data.payments || []).find((x) => x.id === id) || {};
        const topUp = r.purpose === "top_up";
        ask({
          title: t("confirm_payment"), confirm: t("confirm_payment"), noText: true,
          info: `<div style="text-align:center;padding:8px 0"><div class="mono" style="font-size:28px;font-weight:800;letter-spacing:2px;direction:ltr">${esc(r.reference || "—")}</div>
            <div style="font-size:30px;font-weight:800;margin-top:4px">${money(r.amount)}</div>
            <div class="small muted">${esc(r.user_name || "")} · ${t(r.method || "")}</div></div>
            <div class="pill bad" style="white-space:normal;line-height:1.5;padding:8px 10px">${t("check_wallet")}</div>`,
          // Round F: with a rate set, the admin types the pounds that arrived; the server keeps dollars
          amount: topUp, amountLabel: t("confirmed_amount") + (sypRate() > 0 ? (S.lang === "ar" ? " (ل.س)" : " (SYP)") : ""),
          // Batch 3-fix2: the same exact pounds ↔ dollars as the balance box (10,000 SYP stays 10,000).
          amountValue: sypRate() > 0 ? sypOf(r.amount) : r.amount,
          run: (v, amt) => {
            const got = amt == null ? null : M.sypToUsd(amt, sypRate());
            const same = got == null || (sypRate() > 0 ? sypOf(r.amount) === amt : got === Number(r.amount));
            return act(() => api.confirmPayment(id, topUp && !same ? got : undefined), ["payments", "lessons"]);
          },
        });
        break;
      }
      case "pay-fail": ask({ title: t("fail_payment"), label: t("fail_reason"), confirm: t("fail_payment"), danger: true, required: true, run: (v) => act(() => api.failPayment(id, v), ["payments", "lessons"]) }); break;
      case "payout": {
        const st = el.dataset.status;
        if (st === "approved") act(() => api.processPayout(id, st), ["payouts"]);
        else ask({ title: t(st === "paid" ? "mark_paid" : "reject"), label: t("payout_note"), confirm: t(st === "paid" ? "mark_paid" : "reject"), danger: st === "rejected", required: st === "rejected", run: (v) => act(() => api.processPayout(id, st, v), ["payouts"]) });
        break;
      }
      case "review": act(() => api.setReviewStatus(id, el.dataset.status), ["reviews"]); break;
      case "report": ask({ title: t(el.dataset.status === "resolved" ? "resolve" : "dismiss"), label: t("resolution"), confirm: t("confirm"), run: (v) => act(() => api.resolveReport(id, el.dataset.status, v), ["reports"].concat(LIB_LISTS)) }); break; // Session 2 (P.5): the library's report count too
      case "lib-add": if (S.data.subjects === undefined) { toast(t("load_failed"), true); break; } S.dialog = { form: "library" }; render(); break;
      case "lib-ok": act(() => api.reviewLibrary(id, true), LIB_LISTS); break;
      case "lib-no": ask({ title: t("reject"), label: t("lib_reject_reason"), confirm: t("reject"), danger: true, required: true, run: (v) => act(() => api.reviewLibrary(id, false, v), LIB_LISTS) }); break;
      case "lib-archive": ask({ title: t("lib_archive"), noText: true, info: `<p>${esc(t("lib_archive_q"))}</p>`, confirm: t("lib_archive"), danger: true, run: () => act(() => api.archiveLibrary(id), LIB_LISTS) }); break;
      case "add-subject": {
        const nameAr = document.getElementById("new-sar").value.trim(), nameEn = document.getElementById("new-sen").value.trim();
        if (!nameAr || !nameEn) { toast(t("subject_names_needed"), true); break; }
        act(() => api.addSubject(nameAr, nameEn), ["subjects"], t("subject_added")); break;
      }
      case "save-subject": {
        const row = { id, name_ar: document.getElementById("sar-" + id).value.trim(), name_en: document.getElementById("sen-" + id).value.trim(), active: document.getElementById("sact-" + id).checked };
        act(() => api.saveSubject(row), ["subjects"], t("saved")); break;
      }
      case "copy": {
        const text = el.dataset.text;
        try { await navigator.clipboard.writeText(text); toast(t("copied")); } catch (err) { toast(text); }
        break;
      }
      case "receipt": {
        if (S.mode === "live" && api.receiptUrl) { const url = await api.receiptUrl(el.dataset.path); if (url) window.open(url, "_blank", "noopener"); }
        else toast(el.dataset.path);
        break;
      }
      case "dialog-cancel": S.dialog = null; render(); break;
      case "dialog-alt": { const d = S.dialog; const v = (document.getElementById("dlg-text") || { value: "" }).value.trim(); S.dialog = null; if (d && d.alt) d.alt.run(v); break; }
      case "signout": await sb.auth.signOut(); S.user = null; S.mfa = null; S.data = {}; render(); break;
    }
  });

  document.addEventListener("input", (e) => {
    const el = e.target;
    if (el.dataset.input === "q") { S.q[el.dataset.key] = el.value; render(); }
  });
  document.addEventListener("change", (e) => {
    const el = e.target;
    if (el.dataset.change === "lead") act(() => api.updateLead(el.dataset.id, el.value), ["leads"]);
  });
  document.addEventListener("keydown", (e) => {
    if (e.key === "Escape" && (S.dialog || S.drawer || S.navOpen)) { S.dialog = null; S.drawer = null; S.thread = null; S.navOpen = false; render(); }
    if (e.key === "Enter" && e.target.matches("tr.clickable")) e.target.click();
  });
  document.addEventListener("submit", async (e) => {
    e.preventDefault();
    const f = e.target;
    if (f.id === "dialog-form") {
      const v = (document.getElementById("dlg-text") || { value: "" }).value.trim();
      const amtEl = document.getElementById("dlg-amount");
      const amt = amtEl ? Number(amtEl.value) : undefined;
      const run = S.dialog.run;
      if (amtEl && (!amt || isNaN(amt))) return;
      S.dialog = null; run(v, amt);
    } else if (f.id === "library-form") {
      const val = (k) => document.getElementById("lib-" + k).value.trim();
      const file = (document.getElementById("lib-file").files || [])[0] || null;
      S.dialog.vals = Object.fromEntries(["title", "type", "subject", "grade", "track", "year", "unit", "note"].map((k) => [k, val(k)]));
      if (!file && !val("note")) return toast(t("lib_need"), true);
      if (file && file.size > LIB_MAX_BYTES) return toast(t("lib_too_big"), true);
      if (file && !LIB_MIMES.includes(file.type)) return toast(t("lib_bad_file"), true);
      const item = { kind: "material", title: val("title"), material_type: val("type"), subject_id: val("subject") || null, grade: val("grade") || null,
        track: val("track") || null, exam_year: val("year") || null, unit: val("unit"), body: val("note") ? { note: val("note") } : {} };
      S.dialog = null;
      act(() => api.addLibraryItem(item, file), LIB_LISTS, t("lib_saved"));
    } else if (f.id === "settings-form") {
      const out = {};
      SETTINGS.forEach(([key, , kind]) => {
        if (kind === "curricula") {
          const boxes = [...document.querySelectorAll(`#set-${key} input[data-cur]`)];
          if (boxes.length) out[key] = boxes.filter((b) => !b.checked).map((b) => b.dataset.cur);
          return;
        }
        const el = document.getElementById("set-" + key);
        // a secret is sent only when Replace was pressed and a new value typed (blank = keep the old one)
        if (kind === "secret") { if (!el.hidden && el.value.trim()) out[key] = el.value.trim(); return; }
        const raw = el.value;
        out[key] = kind === "pct" ? Number(raw) / 100 : kind === "int" ? (parseInt(raw, 10) || 0) : kind === "num" ? (Number(raw) || 0) : (kind === "bool" || kind === "calls") ? raw === "true" : raw.trim();
      });
      if (!["off", "sms", "whatsapp"].includes(out.phone_signin)) out.phone_signin = "off";
      // Feature 8: only the values the server knows (it falls back to these too)
      if (!["chosen", "all"].includes(out.ai_assistant_scope)) out.ai_assistant_scope = "chosen";
      if (!["deepseek", "gemini"].includes(out.ai_assistant_provider)) out.ai_assistant_provider = "deepseek";
      // save only what changed, so the audit log (who changed what, when) stays readable
      const old = S.data.settings || {};
      const same = (a, b) => JSON.stringify(a ?? "") === JSON.stringify(b ?? "") || String(a ?? "") === String(b ?? "");
      const changed = Object.fromEntries(Object.entries(out).filter(([k, v]) => !same(old[k], v)));
      if (!Object.keys(changed).length) return toast(t("saved"));
      act(() => api.saveSettings(changed), ["settings", "settings_changes"], t("saved"));
    } else if (f.id === "login-form") {
      const email = document.getElementById("login-email").value, password = document.getElementById("login-pass").value;
      const { data, error } = await sb.auth.signInWithPassword({ email, password });
      if (error) { S.loginError = error.message; return render(); }
      await afterLogin(data.user);
    } else if (f.id === "mfa-form") {
      const code = String(document.getElementById("mfa-code").value || "").replace(/\D/g, "");
      if (code.length !== 6) { S.mfa = { ...S.mfa, err: t("mfa_bad") }; return render(); }
      await mfaConfirm(code);
    }
  });
  window.addEventListener("hashchange", () => { const p = location.hash.slice(1); if (p && p !== S.page) go(p); });

  // ------------------------------------------------------------------ boot
  function loadScript(src, integrity) {
    return new Promise((res, rej) => {
      const s = document.createElement("script"); s.src = src;
      if (integrity) { s.integrity = integrity; s.crossOrigin = "anonymous"; }
      s.onload = res; s.onerror = () => rej(new Error("Could not load " + src)); document.head.appendChild(s);
    });
  }
  async function afterLogin(user, mfaDone) {
    const { data: prof, error } = await sb.from("profiles").select("role, full_name").eq("id", user.id).maybeSingle();
    // A network hiccup must not sign the admin out — keep the saved session and try again shortly.
    if (error && !prof) { S.user = null; S.loginError = (error.message || "Network error") + " — retrying…"; render(); setTimeout(() => afterLogin(user), 5000); return; }
    if (!prof || prof.role !== "admin") { await sb.auth.signOut(); S.loginError = t("not_admin"); S.user = null; return render(); }
    if (!mfaDone) { // Build 107 (14): the second step before any admin page
      try {
        if (await mfaStep() !== "ok") { S.user = null; return render(); }
      } catch (e) { S.mfa = null; S.user = null; S.loginError = t("mfa_fail") + ((e && e.message) || t("error")); return render(); }
    }
    S.mfa = null;
    S.user = { id: user.id, name: prof.full_name || user.email }; S.loginError = null;
    go(PAGES.includes(location.hash.slice(1)) ? location.hash.slice(1) : "today"); // 20 Dec (4): Today first
    startMonitor();
  }
  async function boot() {
    if (CFG.supabaseUrl && CFG.supabaseAnonKey) {
      S.mode = "live";
      try {
        await loadScript(SUPABASE_CDN, SUPABASE_SRI);
        // Round I1c: the dashboard keeps its sign-in under its own name. With the default name it shared one
        // sign-in channel with the Dars web app on the same site, so signing in here (or a token refresh)
        // silently switched an open web-app tab to the admin account, and the other way round.
        const ADMIN_KEY = "dars-admin-auth";
        const OLD_KEY = "sb-" + new URL(CFG.supabaseUrl).hostname.split(".")[0] + "-auth-token";
        try {
          const old = localStorage.getItem(OLD_KEY);
          if (old && !localStorage.getItem(ADMIN_KEY)) localStorage.setItem(ADMIN_KEY, old); // stay signed in once
          if (old) localStorage.removeItem(OLD_KEY);
        } catch (_) {}
        sb = window.supabase.createClient(CFG.supabaseUrl, CFG.supabaseAnonKey, {
          auth: { persistSession: true, autoRefreshToken: true, storageKey: ADMIN_KEY },
        });
        api = liveApi(sb);
        S.ready = true;
        const { data } = await sb.auth.getSession();
        if (data.session) await afterLogin(data.session.user); else render();
        return;
      } catch (e) {
        // Connected dashboard: never fall back to sample data.
        S.ready = true; S.user = null; S.loginError = (e && e.message) || "Could not reach the backend"; render();
        return;
      }
    }
    S.mode = "demo"; api = demoApi(); S.ready = true;
    api.flagCount().then((n) => { S.openFlags = n; render(); });
    S.user = { id: "demo", name: S.lang === "ar" ? "مدير تجريبي" : "Demo admin" };
    go(PAGES.includes(location.hash.slice(1)) ? location.hash.slice(1) : "today"); // 20 Dec (4): Today first
  }
  boot();
})();
