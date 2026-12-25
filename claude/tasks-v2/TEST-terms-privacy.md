# Retest: Terms and Privacy version 2 (draft) — website only

No migration. No app build needed. The website changes when the PR is merged.

1. Open the website Terms page in Arabic and in English (/ar/legal/terms/, /en/legal/terms/).
   - An orange DRAFT box shows at the top, with "version 2".
   - The bottom line says Version 2, December 2026, draft.
2. Same for the Privacy page (/ar/legal/privacy/, /en/legal/privacy/).
3. Check each point you asked for is in the text (section numbers):
   - Chat monitoring and contact filter: Terms 5, Privacy 3
   - Lesson recording (board + voice, consent, parent 13-17, 30 days): Terms 6, Privacy 4
   - AI lesson report (off at launch) and AI assistant: Terms 8, Privacy 6
   - Participation meter: Terms 6, Privacy 5
   - Workspace and homework for student and parent: Terms 7, Privacy 7 and 9
   - Payment by transfer and refunds: Terms 3 and 4, and the Refund page
   - Minimum age: Terms 1, Privacy 7
   - Account deletion after 14 days: Terms 10, Privacy 9
4. Refund page (/ar/legal/refund/, /en/legal/refund/): no line about sending your balance to a bank account any more.
5. In the app (any build): sign-up tick and the "Terms" / "Privacy" buttons open these website pages.
6. Do NOT raise "terms_version" in admin Settings yet. Raise it to 2 only after you and the lawyer approve
   the text and legalDraft is set to false. Then every user sees the accept screen once on next sign-in
   (test that on dars-test first).
