# قائمة إعادة الاختبار — إصلاحات 24 كانون الأول / Retest list — fixes 24 Dec

قبل الاختبار: شغّل ملف الهجرة 058 على المشروع الحقيقي، ثم ادمج الـ PR. بنود التطبيق (5 و6 و7) تحتاج نسخة جديدة (102 على الويب، والموبايل بعد موافقتك).
Before testing: run migration 058, merge the PR. App items (5, 6, 7) need a new build.

1. **إلغاء الدرس الجماعي بعد إلغاء متأخر:** طالب يلغي مقعده متأخراً، ثم يلغي المعلم الدرس كله → يعود للطالب المبلغ كاملاً، وأرباح المعلم من هذا المقعد = 0. / Late seat-cancel then group cancel → student fully refunded, tutor earns 0 for that seat.
2. **مكافأة الدعوة:** درس الصديق يُسلَّم → الداعي يأخذ المكافأة → نزاع → الإدارة تسترد → تُسحب المكافأة من الداعي. / Reward taken back after dispute refund.
3. **لا رصيد سالب:** إذا سحب الداعي المكافأة قبل الاسترداد، يبقى رصيده 0 (لا يصير سالباً)، ويظهر النقص في سجل الإدارة. / Inviter who already withdrew stays at 0, shortfall logged.
4. **خصم الدعوة مجدداً:** بعد الاسترداد الكامل في البند 2، الحجز التالي للصديق يظهر فيه خصم الدعوة. / Friend's next booking shows the invite discount again.
5. **A.6:** نموذج نشر الدرس الجماعي فيه "المرحلة الدراسية (اختياري)". انشر بمرحلة "ثانوي" → طالب جامعي لا يستطيع الحجز. / Publish with a level → other levels can't book.
6. **B.3:** احذف حسابات التحويل من الإدارة، وطالب رصيده 0 → زر الحجز معطّل مع رسالة "الدفع بالتحويل غير متاح حالياً"، ولا يُحجز مقعد. / No transfer accounts → booking blocked, no seat held.
7. **B.5 / A.5:** مقعد لدرس غداً → لا يظهر "انضم للدرس" اليوم؛ يظهر قبل 15 دقيقة. عنوان طويل لا يلتصق بالسعر (عربي وإنجليزي، Redmi والتابلت). / Join shows 15 min before; long title doesn't touch price.
8. **التقرير الأسبوعي:** تقرير واحد للأسبوع حتى لو شُغّل الجمعة والسبت. درس حضوري مُسلَّم يظهر "حضر" لا "غاب". / One report per week; in-person delivered = attended.
9. **الاتصالات:** افتح لوحة Metered → Usage وتأكد هل وصل الاستهلاك إلى 500 MB. / Check Metered usage.
