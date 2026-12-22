# Tester list — AI assistant for tutors (feature 8, 22 Dec)

Before testing: the owner ran `20261222000056_ai_assistant.sql` in the Supabase SQL editor, the PR is merged, the new
build is installed, and for parts B to F:
- the provider's key is a Supabase secret: `DEEPSEEK_API_KEY` (DeepSeek, prepaid balance needed) or `GEMINI_API_KEY`
  (already there from the lesson report draft),
- the `ai-assistant` edge function is deployed (Verify JWT on),
- Admin → Settings → **AI assistant for tutors** = on, provider = `deepseek` or `gemini`, budget $10, 20 drafts a day,
- Admin → AI assistant → tutor T added (or the tutor's page → "Allow the assistant").
No change to the minimum app build is needed: older apps never show the assistant.

Accounts: tutor T (chosen), tutor U (approved, not chosen), student S, parent P.

| # | Item | Steps | Expected | Device |
|---|---|---|---|---|
| A.1 | Off | Admin switch off; T → Teaching tools | No ✨ button in the top bar, no "Draft … with the AI assistant" buttons | Tutor laptop (web) |
| A.2 | Not chosen | Switch on; U → Teaching tools | Still nothing for U | Second tutor |
| A.3 | Students and parents | S and P look everywhere (they have no Teaching tools) | No assistant anywhere | Redmi |
| B.1 | Open | T → Teaching tools | ✨ in the top bar; under "New game or test" a button "Draft a game with the AI assistant"; same on Lesson plans and My materials tabs | Tutor laptop |
| B.2 | | T → the ✨ | The panel: 4 kinds, subject and year, topic, notes, "Left today: 20", the line about what is sent | Tutor laptop |
| B.3 | No topic | Press "Write a draft" with an empty topic | "Write the topic" | Tutor laptop |
| C.1 | Game | Game or test, Maths, Grade 7, topic «جمع الكسور ذات المقامات المختلفة», 8 questions, all 4 kinds → Write a draft | In 10-40 s the game editor opens with the orange "draft, not saved" banner, a title and up to 8 questions | Tutor laptop |
| C.2 | | Read every question | Arabic, fits Grade 7, right answers marked right. Note any wrong answer here | Tutor laptop |
| C.3 | | Back without saving | "Leave without saving?"; Leave → nothing new in the list | Tutor laptop |
| C.4 | | Draft again, fix one question, Save | Toast "Saved in your teaching tools"; back in the list the game is there; "Try it" plays it | Tutor laptop |
| C.5 | | Send it as homework to S the usual way | S gets it like any other game | Tutor + Redmi |
| D.1 | Plan | Lesson plan, 60 min, topic «قانون نيوتن الثاني» | The plan template editor opens with the banner and 3-8 timed steps (about 60 min), no ready-made plan chips | Tutor laptop |
| D.2 | | Save, then use it in a lesson's plan | The template shows in the lesson's plan picker as usual | Tutor laptop |
| E.1 | Homework | Homework, topic «الجمل الاسمية» | Title and homework text appear under the button, with the banner | Tutor laptop |
| E.2 | | Change a line, press Copy | "Copied"; paste into My students → New homework shows the edited text | Tutor laptop |
| E.3 | Explanation | Explanation, topic «الكسور العشرية» | Main idea, a worked example and a common mistake; Copy works | Tutor laptop |
| F.1 | Names stay out | Topic «تمارين لـ ليان» (a real student of T) and notes with a phone number and an e-mail | The draft has «الطالب» / [رقم] / [بريد], never the name or the number. (Only the subject, year, topic and notes are sent) | Tutor laptop |
| F.2 | Count | After 3 drafts | "Left today: 17" | Tutor laptop |
| F.3 | Daily limit | Admin: drafts per tutor per day = 3 (T already used 3) → T tries again | "You have used today's drafts. Try again tomorrow."; button off after reopening | Tutor laptop |
| F.4 | Budget | Admin: monthly budget = 0.01 → T reopens the panel | Red line "paused until next month"; button off. Set it back to 10 | Tutor laptop |
| F.5 | No key | (only if one provider has no key) Admin: provider = the one without a key → draft | "The assistant is not set up yet."; "Left today" doesn't drop | Tutor laptop |
| G.1 | Dashboard | Admin → AI assistant | Cost this month / budget, drafts, failed, last 24 hours; T's row with drafts by kind and cost; no text of any draft | Admin |
| G.2 | | Remove T on that page, T reopens Teaching tools | The assistant is gone for T | Admin + laptop |
| G.3 | | Settings → AI provider = "openai" → Save | Saved as deepseek (only deepseek or gemini are kept) | Admin |
| H.1 | Phone | Repeat C.1 and E.1 on the Redmi (tutor account) | Same as on the laptop; the panel scrolls; Copy works | Redmi |
| H.2 | Windows app | Repeat B.1 and E.1 in the Windows app | Same | Windows |

Report for each row: ✅ / ❌ + a screenshot when ❌. For C.2, D.1, E.3 also note how good the Arabic and the content were
(1-5), since that decides whether the provider is good enough.

## Setup the owner does (once)
1. Run `20261222000056_ai_assistant.sql` in the Supabase SQL editor (before merging the PR).
2. Get the provider's written OK that it serves Syria, and a key (DeepSeek: platform.deepseek.com → API keys; it is
   prepaid, so it needs a balance; Gemini: Google AI Studio → Get API key).
3. Supabase → Edge Functions → Secrets → `DEEPSEEK_API_KEY` (or reuse `GEMINI_API_KEY`).
4. Deploy `ai-assistant` (dashboard → Edge Functions → Deploy a new function, paste `index.ts` and `logic.ts`; Verify JWT on).
5. Admin → Settings → AI assistant: provider, budget, prices from the provider's price page → ✓ on. Admin → AI assistant → add the test tutors.
