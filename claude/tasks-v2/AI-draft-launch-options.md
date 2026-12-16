# Dars — AI lesson-report draft: launch options (16 Dec 2026)

No code in this file. It answers item 1 of the 16 Dec review: what to do with the Gemini lesson-report draft before launch.

## Where it stands today
- Built in PR #55. The tutor types quick points; the edge function `ai-lesson-draft` (Supabase, region eu-central-1, Frankfurt) sends subject, level, length, participation numbers, shared notes, the lesson plan and the points to Gemini (`gemini-3.5-flash-lite`, free tier). Names, phone numbers, emails, links and @handles are removed first. No audio is sent. The tutor edits the draft before anything reaches the student.
- On for testing with test accounts only (`ai_report_enabled` = true, 200 drafts a day, 3 tries per lesson).
- Off switch: Admin → الإعدادات → "AI lesson report draft". Turning it off hides the card and the AI switches; the summary and the participation line keep working.

## What the providers' own pages say (read 16 Dec 2026)

### Google Gemini API ([Additional Terms](https://ai.google.dev/gemini-api/terms), effective 23 Mar 2026)
- **Age:** "You must be 18 years of age or older to use the APIs", and you "will not use the Services as part of a website, application, or other service … that is directed towards or is likely to be accessed by individuals under the age of 18." The wording is about the whole app, not one feature. Dars is built for school students, so a gate around one screen may not be enough; only Google could confirm that in writing.
- **Free tier (Unpaid Services):** Google uses what is sent and the answers "to provide, improve" its products, and "human reviewers may read, annotate, and process your API input and output." Google asks not to send personal or sensitive information.
- **Paid tier (Cloud Billing):** Google doesn't use prompts or responses to improve its products; it keeps them for a limited time only to detect abuse.
- **Region (new finding):** "You may only access the Services (or make API Clients available to users) within an available region." **Syria is not on the [available regions list](https://ai.google.dev/gemini-api/docs/available-regions)** (page updated 22 Oct 2026). This applies to the paid tier too. Paying would also need a card on Cloud Billing, and payments are postponed.

### Other big providers
- **OpenAI:** Syria is not on its [supported countries list](https://developers.openai.com/api/docs/supported-countries). For apps used by minors it asks for extra safeguards and, for children under 13, zero data retention ([under-18 guidance](https://developers.openai.com/api/docs/guides/safety-checks/under-18-api-guidance)).
- **Anthropic (Claude):** Syria is not on its [supported countries list](https://www.anthropic.com/supported-countries).
- **Mistral:** its [commercial terms](https://legal.mistral.ai/terms/commercial-terms-of-service/) (effective 25 Sep 2026, §14.13) bar customers in sanctioned countries and name Syria. On minors it asks for parent or guardian consent and no personal data of children under 13.

So every hosted provider checked closes the door for an app whose users are in Syria, whatever the tier.

## Options

1. **Keep it off at launch (suggested).**
   Gets: no terms or privacy risk, no cost, nothing to explain on the Privacy page. Tutors still write the summary themselves and can add the participation line with one tap.
   Costs: no AI help for tutors at launch. The code stays, so it can come back later with a different provider by changing one function.

2. **Gemini paid tier, adults only, consent text.**
   What it would take: a Cloud Billing account with a card; the draft offered only when the student is 18 or over (Dars already has the birth year); consent from both people (already built: the per-person AI switch); a paragraph in the Privacy page (draft below).
   Problem: it still doesn't meet the region rule while Dars serves users in Syria, and the 18+ rule is about the whole app. Not suggested unless Google confirms both in writing.

3. **Another hosted provider.**
   OpenAI, Anthropic and Mistral don't serve Syria today (above). Worth checking again before launch, as lists change. I didn't check smaller or regional providers.

4. **An open-weight model on a server Dars controls.**
   An open model (for example one under the Apache 2.0 licence) runs on a server Dars rents or owns; lesson content never goes to an AI company, so no provider data-use or age terms apply. What it takes: a server with enough memory (a GPU server for fast answers), setting it up, and a test of Arabic quality. The hosting company's own terms on Syria still have to be checked. It costs money every month, so it fits after payments are back. I didn't price servers or test models for this.

## Draft consent text for the Privacy page (only if a provider is used later)
Arabic:
> **مسودة ملخص الدرس بالذكاء الاصطناعي (اختيارية).** يستطيع المعلّم أن يطلب مسودة لملخص الدرس. إذا وافق المعلّم والطالب كلاهما من إعدادات الإشعارات، نرسل إلى [اسم المزوّد] نقاط المعلّم السريعة وملاحظات الدرس المشتركة وخطة الدرس ونسبة المشاركة، بعد حذف الأسماء وأرقام الهواتف والبريد الإلكتروني والروابط. لا نرسل صوتاً ولا صوراً. لا يستخدم [اسم المزوّد] هذه البيانات لتدريب نماذجه، ويحتفظ بها مدة محدودة لمنع إساءة الاستخدام فقط. لا يصل شيء إلى الطالب قبل أن يراجع المعلّم المسودة ويرسلها. هذه الميزة للطلاب الذين أتمّوا 18 عاماً فقط، ويمكن إيقافها في أي وقت.

English:
> **AI lesson-summary draft (optional).** A tutor can ask for a draft of the lesson summary. Only if both the tutor and the student turn it on in notification settings, we send [provider] the tutor's quick points, the shared lesson notes, the lesson plan and the participation numbers, after removing names, phone numbers, emails and links. No audio or pictures are sent. [Provider] does not use this data to train its models and keeps it for a limited time only to prevent abuse. Nothing reaches the student before the tutor reviews and sends it. The feature is for students aged 18 or over only and can be turned off at any time.

(The sentence about training is true only on a paid tier or a provider with that promise; the free Gemini tier can't use it.) The Privacy page text lives in `my_tutor_website/lib/legal.ts`.

## While testing now
Testing from Syria is also outside Gemini's available regions. You chose to keep it on for testing with test accounts; I suggest turning it off once test group Q has passed, and keeping it off until one of the options above is chosen.
