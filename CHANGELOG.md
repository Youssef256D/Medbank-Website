# Changelog

All notable changes to MedBank are recorded here. This is a human-readable
companion to `AGENTS.md` and `docs/refactor-log.md` (which is the machine-oriented guide for AI coding
tools). Dates are YYYY-MM-DD.

The live site is a static SPA served from the committed files on GitHub Pages;
hosted Supabase is the source of truth.

## [Unreleased]

### 2026-12-12 — ER Shift removed
- ER Shift is gone from the app and the database (owner decision). The
  website's leftovers went with it: the "ER Shift for everyone" switch read
  and the `er-cases` admin page names.

### 2026-12-11 — The website no longer has an admin
- Every admin page now lives at **medbank-admin.pages.dev** (the MedBank app's
  admin web build). The website is for students and the MCQ Bank only.
- `/admin` shows "The admin has moved" with a link; an admin who signs in
  here is sent to medbank-admin. The "Admin Dashboard" button is gone.
- Removed the admin pages, `admin-parity.js`, the admin-only styles and their
  tests. `supabase/` (Edge Functions, migrations) is unchanged: medbank-admin
  still uses those functions.

### 2026-12-06 — Admin catches up with the app's admin
- Video courses → **Payments**: end-of-course reports with what each lecturer
  owes, discounts, part payments, mark as paid, payment screenshots to confirm
  or reject, a printable report and bill, and the billing settings.
- Video courses → **Payment links**: every lecturer's link payments, what
  needs attention (expiring orders, the same screenshot or reference twice,
  lecturers with no payout, link courses with no price, repeat rejections,
  lapsed orders, slow reviewers), by lecturer, course or order.
- A video course's page gains **Selling and end of course** (coupons, payment
  link or both; this course's price; end the course and bill it) and a
  "Move the student's name around the video" switch.
- People → **Hospitals**: residents' hospitals, and names residents typed that
  can be turned into a hospital.
- Users: an **ER Shift** access choice per student (Normal, Always on, Always off).
- Coupons: **Download PDF** of generated codes, one phone-sized page each.
- Courses search matches every word over title, code, lecturer and MedBank ID.
- Student results gain a **University** filter; university menus there and on
  the leaderboard list only MCQ Bank universities.
- Server errors raised by name (a chapter with students, a course with a
  report, a creator with no organization, a phone already used) read as
  plain sentences.

### 2026-12-03 — Notifications to one university or one organization
- Admin → Notifications → Audience gains "A university" and "An
  organization", each with its own picker. The same choice is in the app's
  Admin → Announcements.
- Only that university's accounts, or that organization's members, can read
  the notification (the read policy decides, not the browser); pushes reach
  their approved students.

### 2026-11-20 — Admin → ER Shift → Cases
- New super-admin page `#/admin/er-cases` to add and manage the app's ER Shift
  cases: copy the AI prompt, paste or upload the JSON, check it, save as
  drafts, switch a case on for players, copy a case's JSON, delete.
- Every case must also test doctor skills (communication, consent, teamwork,
  safety, ethics, priorities, documentation): at least two skill steps.

### 2026-11-19 — Stage picker for medicine graduates in the admin

- Admin **Users → Edit details** now shows a **Stage** picker for medicine
  students (Studying, Intern year 1/2 (Imtiyaz), Junior resident, Senior
  resident).
- Picking a stage saves immediately, moves the student to their program's last
  term (refreshing their subjects), and opens ER Shift in the app.

### 2026-11-17 — Reported questions are hidden at once; reports grouped by course

- A question a student reports turns into a draft immediately, so no other
  student sees it until an admin marks it **fixed** or **correct**, which
  publishes it again. A student withdrawing the only report also brings it
  back. Questions with open reports were hidden when this shipped.
- Admin **Question reports** is grouped by course: one folding row per course
  (loudest first, with question and report counts) and one line per question.
  Hidden questions are tagged **Hidden**.

### 2026-11-16 — The website admin manages any college's MCQ Bank

- A **College** picker on MCQ Subjects, Questions and Bulk Import: subjects,
  topics, questions and imports go to the college picked there. Its years and
  semesters follow that college.
- **Copy to another college** on a subject copies it with its topics and
  questions; the copy starts switched off. **Switched-off subjects** lists them
  per term with a Turn on button.
- Website students see their own college's subjects.
- Years 6–7 and a third semester are kept instead of being reset to 1.

### 2026-11-16 — Fix "Could not confirm the MCQ college"

- The MCQ college lookup passed `RELATIONAL_SYNC_TIMEOUT_MS`, a constant that
  does not exist, so it threw before sending any request. Every admin MCQ load
  and save then failed with "Could not confirm the MCQ college; nothing was
  saved." It now uses `SUPABASE_QUERY_TIMEOUT_MS`. The test sandbox had stubbed
  the missing name, which hid the bug.

### 2026-11-16 — Colleges / programs management & multi-program onboarding
- Sign-up and profile completion now load colleges per university dynamically,
  adapt year (up to 7) and semester (up to 3) pickers to each program, and show
  MCQ Bank availability per program instead of hardcoding Medicine only.
- Admin → Universities now includes per-university college management (add, edit,
  show/hide at sign-up, and toggle MCQ Bank availability).
- Website curriculum and question administration remain scoped to October 6
  University Medicine (`program_id`) while preserving backwards compatibility.

### 2026-11-14 — Weekly winners in the admin
- Student results has a Weekly winners tab (also in the sidebar): the top 3
  students of every class for each finished week, and a switch to pause or
  turn on the prize notification they get when a week ends.

### 2026-11-09 — Smaller previous-test history (ready, not switched on)
- Tests older than 30 days will keep only what scores and stats need; their
  review shows the question's current text, and a question removed from the
  bank says so. Scores never change. Switching it on is a separate step.

### 2026-11-09 — Move a single course between devices
- Admins can move one paid course from a student's device to another and
  leave the device's other courses where they are (Users → Devices).

### 2026-10-31 — MCQ leaderboard
- Students see a class leaderboard on their dashboard: their place and points
  this week or all time, with a switch to hide their name from classmates.
- Admins get a Leaderboard (People → Leaderboard, or the tab in Student
  results): every student's points by university and year; clicking a name
  opens that student's results.

### 2026-10-30 — iPhone app links go to the App Store
- The "get the app" sheet on phones and the landing page now link iPhone and
  iPad users to MedBank on the App Store instead of the TestFlight beta.

### 2026-10-27 — Audit clean-up
- Old copies of the user list (with two plain-text passwords) are deleted.
- Small database fixes: a missing index, two unused indexes removed, coupons
  no longer block deleting an admin, popup images are size-limited, and two
  clean-up jobs keep logs and deleted-account archives from growing forever.
- The privacy and deletion pages now say previous tests are kept for good
  (they still said 20 days).
- Every change now runs the tests and a check that signed-out visitors
  cannot read questions or user data.

### 2026-10-27 — Shared settings storage locked down
- The `app_state` table now only lets visitors read the maintenance notice
  and support number, lets students read the few shared settings they use
  plus their own backups, and lets only admins change shared settings.

### 2026-10-27 — One set of design tokens; Figtree on the website
- The website and the app now take their colours, corner radii, spacing and
  type scale from one file, so they can no longer drift apart. A check in CI
  fails if either side is out of date.
- The website's text font changes from Source Sans 3 to Figtree, the font the
  app already uses. Nothing else looks different.

### 2026-10-26 — Solved questions no longer turn unsolved
- In a test shared with the app, a question the student had solved on the
  website could open again as unsolved. The website now makes sure the solved
  answer reaches the shared test, and a refresh never unsolves a question.

### 2026-10-26 — Lighter cloud backup of tests in progress
- The full backup of a student's tests is now uploaded at most once a minute
  instead of after every answer. On 2026-10-25 these uploads were 93% of all
  database writes and froze the database for about 12 minutes. Answers still
  save straight away, and the backup is still sent at once when the tab is
  hidden or closed, on save and exit, and on logout.

### 2026-10-26 — Subjects, most-missed questions and CSV in Student results
- **Subjects** tab: how students do in each subject and, inside it, in each
  topic (weakest first), with how much of the bank they have covered.
- **Most missed** tab: the questions students get wrong most often, with how
  many picked each choice. When most students agree on one wrong answer, the
  card suggests checking the answer key. Open the question to fix it, or its
  reports.
- Every Results table can be exported to CSV (opens in Excel).

### 2026-10-26 — Student results in the admin
- New **Student results** page under People: an overview of all students
  (tests finished, questions answered, how many are right, active students,
  website vs app, tests per day) and a searchable student list.
- Open a student to see their progress in each subject and topic, every
  finished and unfinished test, their mistakes grouped by topic, and their
  profile and activity.
- The Users page now shows each student's last test and score, with a
  **Tests** button that opens their tests.

### 2026-10-26 — Groundwork for student results in the admin
- Every answer in every finished test (website and app) is now also saved in
  a form the admin can add up quickly, ready for the upcoming Results page:
  activity, scores per subject and topic, most-missed questions and each
  student's mistakes. Only admins with the People area can read it. Nothing
  changes for students yet.

### 2026-10-25 — Answers stay answered during a test
- Fixed answers on the website turning blank a few seconds after being given
  while a background sync ran (it reloaded an older saved copy of the test).

### 2026-10-25 — Answers from the app can no longer be wiped
- The website can no longer replace or clear an answer given in the app, and
  the database now refuses any write that would clear a picked answer.

### 2026-10-25 — Questions stuck as "Answer submitted" can be answered again
- Some questions in unfinished tests showed "Answer submitted" and were marked
  wrong although no answer was picked, and could not be changed. They now open
  for answering again, on the website and in the app.

### 2026-10-25 — Shared tests: fixed missing answers and question order
- Answers given on one device no longer disappear on the other.
- A shared test now shows the same questions in the same order in the app and
  on the website, even when some of its questions were removed from the bank.

### 2026-10-25 — Resume a test on the other device
- A test you leave unfinished in the app now shows "Resume" on the website,
  and a test left unfinished on the website now shows in the app's unfinished
  tests. Answers, the current question and the timer carry over. Finishing it
  on either side removes it from the other.

### 2026-10-24 — Cloudflare Stream prepared for the app (not deployed, hidden)
- `cloudflare-stream-token` also returns an `hlsUrl` for the app's own
  player, signs links for 4 hours instead of 1 (long lectures), and lets a
  creator play the lessons of their own courses.
- `cloudflare-stream-tus-upload` accepts creators as well as Video Courses
  admins, always asks Stream for signed playback with a 6-hour cap, ignores
  any other metadata from the client, and refuses files over 8 GB.
- Neither is deployed yet, and the website admin keeps
  `cloudflareStreamEnabled: false`. Nothing changes until the owner turns it on.

### 2026-10-24 — Admins can turn off the spoken MedBank ID per course
- The admin course page has a "Speak the student's MedBank ID" switch. Off
  stops the app's lessons in that course from saying the student's ID every
  few minutes; the name on the video stays.

### 2026-10-24 — Renaming a topic keeps its questions
- Renaming a topic in Admin → Courses now renames it in the database first,
  so every question stays on it. Before, only the questions in the admin's
  local copy moved (which is now one course or less), and the rest stayed on
  the old, switched-off topic: the renamed topic showed "No questions".

### 2026-10-24 — Admin loads questions one course at a time
- Admin → Questions loads only the subject on screen (at most ~3,100
  questions) instead of the whole 23,000-question bank; it reloads after
  3 minutes, and Bulk import no longer downloads anything.
- A course that fails to load says so on the page, with Retry, instead of
  quietly showing an old copy. Students see the same notice on Create Test
  when their download failed and an older copy is in use.
- The student download pages by question id (`get_question_catalog_page_after`),
  so questions imported mid-download are no longer skipped or doubled.
- Saving keeps each question's own position; new questions go after the
  highest position in the bank, so they land at the end of their course.
  Reordering only rewrites the moved questions.

### 2026-10-23 — Admin catches up with the app
- Question editor: "N students reported this question" banner, and after
  saving a reported question an offer to mark its reports fixed (with an
  optional note to students).
- Dashboard: a red "questions need urgent review" banner on top.
- MCQ subjects: a lock / unlock button on every subject row.
- Site access: the support WhatsApp number the app opens (`app_state`
  `g:support_whatsapp`); copies migration 20261022210000 (already applied).
- Users search: `id 1042`, `id:1042`, `ID1042` or `#1042` matches the
  MedBank ID only.
- Contact page: WhatsApp and call links use the admin-set support number
  (was the old +20 100 453 2728); email unchanged.

### 2026-10-23 — Students can report wrong questions
- "Report a problem" under every MCQ (exam and review): pick what's wrong,
  optionally the answer you think is right, and a note.
- Admin → Question reports: questions ranked by how many students agree
  (Urgent / High / Watch / Low), with what they said and "Mark fixed" /
  "It's correct". Students are notified either way.

### 2026-10-21 — Pop-ups can open a website
- Admin → Pop-ups: new "Website (external link)" destination with an https
  link field, plus "Join organization". The app opens the link in the browser
  when the pop-up or its button is tapped.

### 2026-10-20 — Website is for MCQ Bank students only
- A student without MCQ Bank access is signed out of the website and sent to
  https://medbank-links.pages.dev/ to download the MedBank app for courses.

### 2026-10-20 — Website vs mobile app on the admin dashboard
- The admin Dashboard shows how many students installed the mobile app
  (Android / iPhone, new this week) and, for the last 24 hours, 7 days and
  30 days, how many used the website, the app, or both.

### 2026-10-20 — Students by year on the admin dashboard
- The admin Dashboard has a new "Students by year" table: for each academic
  year, how many students are registered and approved, how many started a
  test in the last 7 and 30 days, how many are online now, and the share
  actually using the app.

### 2026-10-19 — Signup shows the current course names
- The signup and complete-profile course lists now load the live, active
  course names from the database instead of an old built-in list, so renamed
  courses show correctly. Migration `20261019150000` (read-only function).

### 2026-10-19 — Page numbers on long admin lists
- The admin Users list showed only the first 80 users. It now has page
  numbers (Prev, 1, 2, 3 … Next) so every user can be reached; the MCQ
  questions, sent notifications and organization members lists use the same
  page buttons instead of "Show more".

### 2026-10-19 — Hermes assistant removed
- The Hermes AI admin assistant is gone: its admin page, its Edge Function and
  its database tables (with their history). Migration
  `20261019200000_drop_hermes_admin_agent`.

### 2026-10-19 — Admin matches the MedBank app
- Admins can change a user's sign-in email from Users → Edit details.
- The Registered device dialog shows the Google Play device check result and
  can exempt a student's phone from it, as in the app.

### 2026-10-19 — Signup shows current course names
- The signup and complete-profile forms now load the active course list from
  Supabase, so renamed courses no longer appear under their old names.

### 2026-10-19 — Pop-ups by organization or university
- Admins can now send a pop-up to the members of one organization, the
  students of one university, or both together. Uses migration
  `20261018222954_popup_university_audience` (applied to the hosted project 2026-10-19).

### 2026-10-17 — Submitting a block no longer looks stuck
- "Submit all and finish" and "Finish and submit" waited for the cloud save
  with no time limit, so a slow or stuck sync made both buttons look dead.
  They now show "Submitting…", ignore extra clicks, and open the review after
  at most 5 seconds while the save carries on in the background.

### 2026-10-17 — Course cards show the right question count
- A new course could show the question count of an old, deleted course with a
  similar name (new "Obstetric" showed the 574 questions of the removed
  "Obstetric (Obs 501)"). Counts now only match the exact course name.

### 2026-10-15 — Deleted topics stay deleted
- An admin tab left open from before a delete could re-create deleted topics
  (Gyn 504 got 12 empty topics back) and an old course name (MBI 106). The
  sync now only creates a topic or course that was added in that browser;
  anything another admin removed is dropped from the stale tab instead.

### 2026-10-15 — Deleted courses stay deleted
- An admin tab left open from before a delete could switch deleted courses
  back on when it next synced. The sync now only re-enables a deleted course
  when an admin adds it again from the Courses page.

### 2026-10-13 — Lock MCQ modules per student or for everyone
- Admins can lock an MCQ module for all students (Subjects → Course tools →
  "Lock for all students") and unlock or lock it per student (Users → row menu
  → "Module locks").
- Students still see a locked module, with a lock and a "contact the admin"
  message, on the website (Dashboard, Create a Test) and in the app (Subjects,
  Create Test). Its questions are hidden by the database, not just the UI.
- Migration `20261013190634_user_course_locks` applied to the hosted DB on 2026-10-13.

### 2026-10-13 — Renaming a course keeps its questions
- Renaming a course in admin now renames the existing course instead of
  creating an empty copy and hiding the original (which made all its
  questions disappear).

### 2026-10-13 — Create a Test: question counts, start bar, tap-friendly setup
- Every topic shows how many questions it holds; empty topics are dimmed.
- Page is three numbered steps (Course → Topics → Test setup). Mode is two
  cards (Tutor / Timed) and "Questions from" is a row of pills with live counts
  (pills with 0 questions are disabled) instead of dropdowns. The timer field
  only appears in Timed mode.
- A sticky start bar ("53 questions ready · 3 topics · Tutor") keeps Start test
  in reach while picking topics; it sits above the mobile tab bar.
- The topic list fades at the bottom while more topics are below, so a cut-off
  last row no longer looks broken. Active test banner reworded.

### 2026-10-13 — Codex skills
- Imported the five MedBank Claude workflow skills and the OpenCode delegation
  skill into `.agents/skills/`. Updated hard-coded Claude skill paths in the
  poster and multi-source import guides.

### 2026-10-13 — Compact, searchable topic picker on Create a Test
- Courses with 40+ topics (Gyn 504) rendered as tall bordered pills in two
  columns beside a mostly empty Course card. Course/source now sit in one row
  above a full-width topic checklist; rows are compact, multi-column, and the
  list scrolls inside `.create-test-topic-scroll` (max ~420px / 55vh).
- New `#create-test-topic-search` hides non-matching rows client-side (no
  re-render). While searching, "Select all topics" becomes "Select matching"
  and adds only the visible topics to the current selection.
  `#create-test-topic-count` shows "N of M selected".
- CSS is one block at the end of `styles.css`, scoped to
  `.create-test-topics-group`; it overrides the older pill rules.

### 2026-10-13 — Search on Admin > Questions
- New search box in the Questions filter bar (`#admin-question-search`,
  `state.adminQuestionSearch`). It narrows the selected subject/topic list;
  every word must appear in the stem, an option, the explanation or the ID
  (`filterAdminQuestionsBySearch`). Reset clears it with the topic.
- `getVisibleAdminQuestions()` applies the same filter, so select-all and the
  bulk draft/publish/delete only touch the matching rows.
- Drag/swipe reordering is off while a search is active (rows are
  `draggable="false"`, hint hidden) so a partial list can't be reordered.
- Tests: `tests/admin-question-search.test.js`.
### 2026-10-13 — Deleted courses no longer come back from the old cloud backup
- **Bug:** deleting or renaming a Y2 S1 course (CVS, GIT & Liver, RES, SOB)
  worked, then the courses came back active. Cause:
  `restoreAdminContentFromSupabaseBackupIfNeeded()` (runs on admin data
  refresh) union-merged the `g:mcq_curriculum` / `g:mcq_course_topics` /
  `g:mcq_questions` app_state blobs into the local cache whenever the merge
  "added" anything or the DB had fewer rows, then saved and synced it. Those
  blobs stopped being written on 2026-06-13 when the keys became relational,
  so they still list everything deleted since (the questions blob holds 572
  questions no longer in the DB). Every delete was undone on the next refresh.
- The restore now only runs for a key when the DB read **succeeded and returned
  zero rows** (`isRelationalContentConfirmedEmpty`). `fetchRelationalContentCountsForRestore`
  returns `null` on any read error instead of counting it as 0.
  Removed the now-unused `countCurriculumCourses` / `countCourseTopicEntries`.
- Courses already brought back stay active until an admin deletes them again
  (the admin's local curriculum also holds them, so a DB-only fix would be
  re-synced).
- Tests: `tests/admin-backup-restore.test.js`.
### 2026-10-13 — Answer dots centred on the option text
- `.exam-choice`, `.exam-choice-hit`, `.exam-choice-radio-hit` and the phone
  overrides of `.exam-choice-indicator` / `.exam-choice-radio-hit` used
  `align-items: start` plus fixed `padding-top`, so the radio dot and ✓/✕
  stuck to the first line and drifted as the exam font size grew. All now use
  `align-items: center` (no top padding); verified 0 px offset at font scales
  1 / 1.35 / 1.8 on 375 px and 1280 px, including multi-line options.
### 2026-10-13 — Deleting topics now permanently deletes their questions
- **Bug:** "Delete all topics" moved every question into the default topic
  (`allowQuestionTopicCollapse`), so students kept seeing them; single-topic
  Delete only set `questions.status = 'archived'`. The user wants real deletes.
- New RPC `public.admin_delete_questions(uuid[])` (migration
  `20261013120000_admin_delete_questions`, SECURITY DEFINER, gated on
  `mcq.questions_delete`): deletes the questions' `test_block_items`
  (`test_responses` cascade), deletes test blocks left empty, fixes
  `question_count`/`current_index` on the rest, then deletes the questions
  (`question_choices` cascade). Needed because `test_block_items.question_id`
  is ON DELETE RESTRICT and browser deletes there need the `people` area.
- `permanentlyDeleteRelationalQuestions()` calls it from both
  `deleteRelationalQuestionsAndDependents` and
  `flushPendingRelationalQuestionDeletions`, so **every** question delete is now
  a hard delete. It falls back to archiving only if the RPC is missing.
- "Delete all topics" now also deletes the subject's questions.
- Pending topic deletions carry `deleteQuestions: true` for real deletes. Renames
  queue the old name **without** it — keep it that way, or a rename deletes the
  renamed topic's questions. With the flag, the course sync also deletes DB
  questions still on that topic that are **not** in the admin's local cache
  (partial cache = they used to stay published under a hidden topic). Local
  ones are left to the question sync, which runs after the topic sync.
- One-off purge (run in SQL Editor with the migration): all 1,219 archived
  questions (all came from deletes), 7,307 test items, 54 emptied test blocks,
  61 students affected.
- Tests: `tests/topic-delete-queue.test.js`.
### 2026-10-12 — Exam clock no longer writes the sessions blob every second
- The 1s session timer (`timerHandle` interval) calls `syncSessionSnapshot`,
  which ran `upsertSession` → `scheduleSessionStateSync` on every tick, so an
  open test upserted the whole `mcq_sessions` app_state blob (~30 KB to 1 MB+)
  to Supabase once a second per student (measured: 45 writes in 45 s).
- The tick now passes `persistOptions: { clockTick: true }`. A clock-only tick
  within `SESSION_CLOCK_CLOUD_SYNC_MS` (15 s) of the last cloud queue only sets
  `sessionSyncRuntime.clockDirty`; it does **not** set `dirty`, so the sync
  status count, logout flush and other `dirty` readers are unchanged. Measured
  after: 5 writes in 45 s.
- Unchanged: the browser copy still persists per tick; answers/flags/pause/
  submit sync after the usual 0.6 s; hide/pagehide (`immediate: true`) flush
  at once (measured 7 ms). `queueSessionStateForCloud` clears `clockDirty`
  and stamps `lastQueuedAt`.
- `clockDirty` is included in `hasPendingSessionSyncForId` and the hydration
  `hasPendingSessionWrites` guard so a remote snapshot can't roll back the
  local clock while a tick is held.
- Tradeoff: after a hard crash (no pagehide) the server copy of the timer can
  be up to 15 s behind; the same device's local copy is exact.
- **Only the timer tick may pass `clockTick: true`** —
  `tests/session-clock-sync.test.js` asserts this.
### 2026-10-11 — Faster app load, less polling
- **bootstrap.js loads in parallel.** The four support scripts
  (`APP_SUPPORT_SCRIPT_PATHS`) download together and execute in order
  (`async = false`); `main.js` is pre-fetched by `warmScriptCache()` but only
  executes after they all load, so it never runs without its config/helpers.
  Lucide, GSAP and the Supabase SDK no longer block `main.js` (all have
  fallbacks / `mcq:*-ready` hooks). Returning students warm `main.js` during
  the startup version check.
- **supabase-js pinned to 2.117.2** (UMD `dist/umd/supabase.js`). Exact
  versions are served `immutable` for a year; the `@2` range was cached for
  hours and could change under us. Bump deliberately.
- **Hidden tabs stop re-reading data.** `runBackgroundSyncTick` (hidden-only,
  15s) now only flushes queued writes; it used to run a profile query plus a
  full student/admin snapshot per hidden tab. The admin dashboard poll and the
  student background refresh skip hidden tabs. Return-to-tab rehydrates.
- **Access poll defers to realtime.** While `profile-access` is subscribed,
  the 6s `ensureStudentAccessPolling` tick only re-checks every
  `STUDENT_ACCESS_REALTIME_SAFETY_CHECK_MS` (2 min); `studentAccessLastCheckedAt`
  is stamped in `enforceCurrentStudentAccessStatus`.
- **Student data refresh** waits `STUDENT_DATA_REFRESH_REALTIME_LIVE_MS` (2 min)
  instead of 30s while `getStudentRealtimeConnectionState()` is `live`.
- Tests `app-popups-utils` / `universities-utils` now assert the new loader
  shape (support list + main.js after them) instead of `loadScript(` order.
- **Migration `20261011184347_performance_advisor_fixes` (applied).** 12
  foreign-key covering indexes, and `app_popup_views_own` /
  `content_protection_events_insert_own` now use `(select auth.uid())`
  (same predicate, same names). Rollback in `supabase/rollbacks/`.
- **Not done on purpose:** merging the advisor's "multiple permissive
  policies". The Flutter repo rewrites several of them by name; a merged
  policy would keep a stale copy of the old predicate.

### 2026-10-11 — Video Courses admin, rebuilt for clarity
- **Clear names, grouped by job.** The nine sections are now *All courses ·
  Course content · Review queue* (Courses), *Students · Join requests ·
  Activation codes* (Students) and *Announcements · Suggestions · Open /
  pause* (Reach students), in the sidebar and in a new in-page tab bar with
  the same groups. Waiting reviews and join requests show a count.
- **Every page says what it is for** in one always-visible line, and its
  buttons say what they do (*Refresh*, *New course*, *Enroll students*,
  *Generate codes*…) instead of bare ↻ / + / ⓘ icons.
- **"Working on" course card** on every per-course tab (content, students,
  codes, announcements): switch course, see its status and counts, and jump
  to the same course's other tabs. Activation codes now follow this course
  (they used to keep showing the previous course's codes).
- **All courses:** status pills, *Details / Content / Students* on every
  row; details open only for the course you pick, grouped into Basics,
  Status & joining, Cover & intro, Instructor and Audience, with one Save
  and *Delete* set apart. The audience choice is fixed (it rendered as
  stray radio dots).
- **Course content** no longer shows *Create course* next to a course you
  picked when the page was opened before courses loaded.
- **Activation codes:** four headline numbers and a breakdown line instead
  of nine tiles; date filters fold away. **Open / pause** reads as a plain
  status with one switch.
No backend change. Static cache bust: `2026-10-11.04`.

### 2026-10-11 — `admin-update-user-email` Edge Function
New function for the MedBank app's admin *Edit details* sheet: changes a
user's sign-in email in Auth and `profiles.email`, marks it confirmed, and
answers 409 when another account already uses the address. Needs the
`users.edit` action; only a super admin may change an admin's email. Deploy
with `--no-verify-jwt` (it verifies the JWT itself, like the other admin
functions). The website does not call it yet.

### 2026-10-11 — One organization code for students and creators
An organization's code now works for everyone: a student who types it joins as
a student member, a creator as a creator member. The *New code* dialog no
longer asks who a code is for, and every code reads "Students and creators".
Codes made before stay valid and now work for both. Uses migration
`20261011150000_one_organization_code_for_everyone` (rollback in
`supabase/rollbacks/`). Static cache bust: `2026-10-11.03`.

### 2026-10-11 — Pick organizations when adding a creator
The *Add user* dialog now shows an **Organizations** checklist when the role
is Creator, and requires at least one. Before, the website never sent any, so
`admin-create-user` refused every new creator ("A creator must belong to at
least one organization"). No migration or function deploy needed. Static cache
bust: `2026-10-11.02`.

### 2026-10-11 — Organization member search fixed; blocked members list
*Add member* on an organization now finds students again (searching by the
numeric user ID matches it exactly). Each organization shows a **Blocked**
list: people an admin removed, whose code for it no longer works. Admins can
**Unblock** them (they can join again with a code) or **Add back** (member
now). Needs migration `20261011120000_admin_organization_removals`. Static
cache bust: `2026-10-11.01`.

### 2026-10-09 — Tick-box admin permissions
Super admins can now choose exactly what each admin may do on the Admin access
page: tick a whole area or single actions such as *Add new users*, *Edit
questions* or *Send notifications*. Buttons for actions an admin does not hold
are hidden, and the database and admin Edge Functions refuse them. Existing
admins keep exactly what they had. Uses migration
`20261009235000_admin_action_permissions` and the four admin Edge Functions
redeployed. Static cache bust: `2026-10-09.04`.
### 2026-10-09 — Hide Video Courses from the website
Video Courses can now be hidden from all public and student website surfaces
with one `videoCoursesVisible` config flag. The current shipped value is off:
public marketing is MCQ/mobile-only, student launchers and navigation omit the
course portal, old links fall back silently, and student course data/realtime
loading is skipped. Admins retain the full Video Courses management area so
content work can continue. Static cache bust: `2026-10-09.01`.
### 2026-10-09 — Organizations on the website admin
- New **Organizations** admin page (People): manage organizations, their join
  codes, their members, and see the video courses each one includes — click a
  course to open it in the Course Builder.
- The Course Builder has an **Audience** setting: every student, or only
  members of chosen organizations.
- Fixed the admin and student Video Courses pages, which stopped loading after
  video courses lost their academic year and semester in the database.

### 2026-10-08 — Less load on the backend when it is struggling
Students saw spinners on every screen in the app and the site because the
backend was overloaded, and the site was adding to it. When a student refresh
failed, every open tab fell back to downloading a stale ~3 MB question backup
from `app_state`, which kept the backend overloaded. The site no longer
downloads that backup, waits longer between retries after a failure (30s
doubling to 5 min), and polls saved tests every 30s (was 6s) and the
maintenance gate every 60s (was 6s).

### 2026-10-07 — Lessons in order, and quizzes inside modules
Creators and admins can make a course open its lessons in order: each lesson
unlocks once the ones before it are finished. Coupons still decide which
modules a student owns. Courses can now contain quizzes between lessons or at
the end of a module, written by the creator or an admin, optionally required
to continue. Admins manage both from the Course Builder; students take quizzes
in the MedBank app.

### 2026-10-07 — "Get the app" prompt on mobile browsers
Visitors opening the website on a phone or tablet browser now see a skippable
sheet linking to Google Play (Android) and the TestFlight beta (iPhone/iPad).
Skipping hides it for 7 days. It never appears inside the app or during an exam.
The sheet has an English/العربية switch and opens in Arabic on Arabic-language phones.

### 2026-10-05 — Clearer "service unavailable" message on Supabase 402

When Supabase restricts the project (HTTP 402, e.g. egress quota exceeded), the
university picker and profile save now say MedBank is temporarily unavailable
instead of blaming the user's connection.

### 2026-10-03 — Refactor log moved to docs/refactor-log.md
- The AI refactor log moved from `AGENTS.md` to `docs/refactor-log.md`, so it is
  no longer loaded into every AI session. `AGENTS.md` keeps the hard rules and a
  short list of load-bearing traps. No site change.

### 2026-10-02 — MCQ access switch stays on
- Re-enabling MCQ Bank access for a student no longer flips back to off a moment
  later. Admin profile saves now update the existing row instead of upserting
  it, which a database trigger turned into "MCQ off". Static cache bust:
  `2026-10-02.02`.

### 2026-10-01 — Add user dialog, dialog footers, row menus
- Add user: Year and Semester only appear for students; "Add user" is in the
  footer next to Cancel.
- Every admin dialog footer now has proper inner spacing (buttons no longer
  touch the edge).
- The ⋯ row menu always opens downward, scrolling the page to make room,
  so "Edit details" is never hidden under the top bar. Static cache bust:
  `2026-10-02.01`.

### 2026-10-01 — Admin Questions: choose year before subject
- Admin → Questions now starts with Year, then shows only that year's MCQ
  subjects grouped by semester before Topic. The year is derived from the
  selected subject, just like Bulk Import. Static cache bust:
  `2026-10-02.01` (was `2026-10-01.03-local` in preview).
- A subject with no questions stays selected (it used to jump to another
  subject). Picking a year opens its first subject that has questions.

### 2026-10-01 — Landing page audit fixes
- Content no longer disappears on load: the marketing intro plays once per
  route instead of restarting on every boot re-render, and entrances start
  dimmed rather than invisible.
- Removed the tracked-caps labels above headings, the screenshot numbers and
  the pulsing dot; nothing functional is under 11px any more.
- The mobile section is no longer a card holding cards; the MCQ Bank and
  Video Courses points are a ruled list instead of boxes; the app showcase
  stays in view while the copy scrolls on desktop.
- "Explore:" reads "Jump to". Static cache bust: `2026-10-01.02-local`.

### 2026-09-30 — Admin layers (super admins and limited admins)
- **Super admins** can do everything. Other admins can be limited to areas:
  People, MCQ Bank, Video Courses, Messaging, System. Choose them on the new
  **System → Admin access** page (super admins only).
- A limited admin sees only their areas in the sidebar and on the Dashboard,
  and the database refuses their changes anywhere else, including from the
  app. Admin accounts, Site Access and Hermes are for super admins only.
- Both current admins become super admins. **Needs two database migrations
  and five Edge Function deploys before it takes effect**; see
  `docs/admin-layers-runbook.md`. Shipped as `2026-09-30.14`.

### 2026-09-30 — Instructor becomes the course owner
- Choosing an instructor for a Video Course also makes that creator the
  course's owner, so they can edit its details, modules, lessons and files in
  the app. Removing the instructor removes a creator's ownership. Shipped as
  `2026-09-30.13`.

### 2026-09-30 — Questions filters, Bulk Import spacing, course code and instructor
- **Questions**: subject and topic are chosen on the page and apply straight
  away (no Filters pop-up).
- **Bulk Import** has more space between fields and steps.
- **New Video Courses** get their course code automatically
  (e.g. `VC-Y1S1-01`); it is no longer typed.
- **Instructor** is chosen from the creator accounts, with search by name,
  email or MedBank ID.
- **Users** Filters has a **Role** option (Students / Creators / Admins).
  Shipped as `2026-09-30.12`.

### 2026-09-30 — Users: delete selected accounts
- The bulk bar on Admin → Users has a red **Delete** button next to Approve
  and Suspend. It permanently deletes the selected accounts after you type
  `DELETE` to confirm. Admin accounts and your own can't be selected, so they
  can't be deleted this way. Shipped as `2026-09-30.12`.

### 2026-09-30 — Admin pages: no more boxes inside boxes
- Shipped as `2026-09-30.10`.
- Inside every admin page, groups are now separated by spacing and a thin
  line instead of nested bordered boxes; lists are plain rows.
- **MCQ Subjects**: Year, Semester and search sit in one row; subjects are a
  list showing "4 topics · 8 questions", with "no questions yet" in amber and
  a › to open.
- **Dashboard**, **Bulk Import**, **Site Access**, **Activity** and all
  **Video Courses** pages (Catalog, Course Builder outline, requests,
  enrollments, coupons, approvals, suggestions, announcements) follow the same
  flat look. Pop-ups (dialogs) are unchanged.
- **Fixed:** the Catalog Semester and Status filters changed the Year filter
  instead (choosing Draft emptied the table).
- **Fixed:** the Notifications page could freeze the tab, retrying a failed
  Video Course list load in a loop; Activation Coupons had the same loop
  without a Supabase connection.

### 2026-09-30 — Bulk Import: pick the year before the subject
- Step 1 is now Year → Subject → Topic. The Subject list shows only that
  year's subjects, grouped by semester (subjects missing from the curriculum
  go under "Other"). Nothing new is stored: the year is worked out from the
  chosen subject. Cache bust `2026-09-30.09-local`.

### 2026-09-30 — Questions: inline edit/delete icons
- Admin → Questions rows show a pencil (Edit) and a red trash (Delete) icon
  button instead of the ⋯ menu. Same `admin-edit` / `admin-delete` handlers,
  same delete confirm. `renderAdminIconButton` gained `pencil` / `trash` icons
  and a `danger` variant. Cache bust `2026-09-30.08-local`.

### 2026-09-30 — Admin pages redesign
- **Dashboard** leads with "Needs your attention" (students awaiting approval,
  waiting for MCQ access, course requests, broken questions — each opens the
  right page already filtered), then Students / MCQ Bank / Video Courses
  panels. Detailed tables fold under "More statistics".
- **System messages** (e.g. "No active Supabase session…") show in the top
  bar and can be dismissed instead of taking space above every page.
- **Users**: one compact toolbar; filters, "Add user" and the approval
  switches open in pop-ups; active filters show as removable chips.
  **Export CSV now works** (the button did nothing before).
- **Users rows are read-only and calm**: name, email, ID, term, a status dot,
  MCQ/Video tags and one ⋯ menu per row (pending students also get a small
  Approve). Editing moves to an "Edit details" pop-up with one Save. The bulk
  bar only appears after you tick rows.
- **Universities**: icon buttons, a "How this page works" note, a ⋯ menu per
  row, and editing in a pop-up.
- **Sidebar**: Enrollment Requests moved under Video Courses.
- **Every other admin page** follows the same style: one header with a count,
  icon actions and a "How this page works" note; ⋯ menus instead of button
  rows; create forms in pop-ups; no red buttons on the page. **Logs open much
  faster** (100 entries at a time instead of all of them).

### 2026-09-29 — Admin panel: one grouped sidebar
- The admin panel has **one sidebar** listing every page, grouped as Overview,
  People, MCQ Bank, Video Courses, Messaging and System. The old
  "Questions / Video Courses" switch in the top bar is gone — Users,
  Notifications, Pop-ups, Site Access etc. no longer look like MCQ-only pages.
- Enrollment Requests sits under People; "Course metadata" is now **Catalog**;
  "MCQ Subjects" is **Subjects** under the MCQ Bank group.
- The current page is now actually highlighted (it never was — see AGENTS.md).
- The sync help text is folded under **About sync**.
- Tablet widths (641–960px) use the same one-row scrolling menu as phones.
- **Collapsible groups.** Each group has a header (arrow, name, page count)
  that opens and closes it. Only the group holding the current page starts
  open, so the sidebar fits on screen. A collapsed group still shows its
  pending count. Open/closed choices are remembered in this browser. On phones
  and tablets each group is a chip in the scrolling row, and the row scrolls to
  the current page.

### 2026-09-28 — Auto MCQ access switch on Admin → Users
- New **Auto MCQ access for new students** switch at the top of Admin → Users,
  with a one-line explanation of the current state. Off: new Medicine students
  at a university with the MCQ Bank get Video Courses only and wait for an admin
  ("Waiting for MCQ"). Turning it back on activates everyone still waiting; the
  confirmation shows how many (server count).
- Held students show a **Waiting for MCQ** badge, "waiting since <date>" and an
  **Activate MCQ** button (same write as the row's MCQ switch). New
  **MCQ activation** filter and a "Show waiting for MCQ" quick filter.
- Backend: migration `20260928125817_student_auto_mcq_access.sql` (already live;
  not re-applied). Static cache bust: `2026-09-28.04`.

### 2026-09-28 — University and college at sign-up; MCQ Bank for eligible students only
- Sign-up, Google onboarding and Complete profile ask for **University** and
  **College**. Only Medicine students at a university that offers the MCQ Bank
  (today: October 6 University) get it; everyone else gets Video Courses, and the
  form says so before they submit.
- Students without the MCQ Bank no longer see any MCQ UI (launcher card, nav
  tabs, home quick actions, MCQ notification links). Profile shows university
  and college. Students with a missing university/college are asked to fill it.
- New **Admin → Universities** page (add/edit/hide/delete, offer or turn off the
  MCQ Bank per university) and a **University** dialog on Admin → Users rows.
- Backend: migration `20260928083023` (already live). Known gap: signed-out
  visitors cannot read the universities list yet because the select policy
  calls `private.is_admin_user()`; see the AGENTS.md entry.
- New served file `universities-utils.js`. Static cache bust: `2026-09-28.03-local`.

### 2026-09-28 — Video Course lessons no longer silently hidden
- **New lessons and modules are published by default** in the website Course
  Builder, matching the app's Creator Studio. Previously the "Published" box
  started unchecked (and the DB column defaults to `false`), so a lesson added
  on the website was invisible to students until someone remembered to tick it.
- The syllabus outline shows a **Draft · Publish** pill on every unpublished
  lesson/module (one click publishes it) and a **Module draft** pill on
  published lessons inside a draft module.
- After **Add lesson / Add module**, the editor opens the new item instead of
  closing (the create call now returns the inserted id).
- App side (Medbank-App, same branch): admin chapter list shows draft-lesson
  counts with a **Publish drafts** action and supports pull-to-refresh; the
  student chapter list supports pull-to-refresh.
- No schema, RLS, or policy change. Static cache bust: `2026-09-28.02`.

### 2026-09-28 — Device limit exemptions
- Admins can exempt a student from the one-device limit (and remove the
  exemption) from the same **Device** dialog. Exempt students get the same
  "allowed, no limit" answer admins and creators already get, so the mobile app
  needs no update. `teststudent@medbank.com` is exempted by the migration.
- Migration `20260928010154_user_device_exemptions.sql` (rollback provided):
  new admin-only `user_device_exemptions` table + the device gate checks it.

### 2026-09-28 — Admin Users: registered device
- Student rows on the admin Users page have a **Device** button showing the one
  app installation the account is bound to ("Devices used: 0/1 of 1", device
  name, platform, registered, last seen) with a **Release device** action.
  Admins and creators get no button. The website only reads and deletes
  `user_devices`; it never calls `claim_user_device` / `check_user_device`.
- `20260927145744_one_device_per_student.sql` was copied from `Medbank-App` so
  the repo history matches production. It was already applied there; not
  re-applied.

### 2026-09-19 — Video Courses with module coupons can be deleted
- Deleting a Video Course whose coupons grant module access failed with
  `platform_course_coupon_modules_module_id_fkey`. The 2026-08-09 cascade fix
  missed that edge; it is now `NO ACTION DEFERRABLE INITIALLY DEFERRED`
  (hosted migration `20260919003526`, rollback provided). Deleting a single
  module that a coupon still references is still refused.

### 2026-09-19 — Video Courses admin tabs decluttered
- The full course table no longer sits on top of every Video Courses admin tab.
  Per-course tabs (Builder, Enrolled Users, Suggestions, Announcements) show a
  compact course switcher instead; the full table lives on Course metadata,
  which also gained an **Open in Course Builder** button. Coupons and Approvals
  get proper headings.

### 2026-09-19 — Bulk import upload history and CSV export
- Every successfully published bulk-import file (or pasted text) is now kept in
  a private admin-only Storage bucket and listed under **Upload history** on the
  Bulk Import page, with a Download button for the exact original.
- New **Export questions to CSV** card: download any MCQ subject, or one topic
  inside it, in the import-template format (all statuses or published only),
  read directly from Supabase.
- Migration `20260919120000_add_bulk_import_upload_history.sql` adds the
  `bulk-import-uploads` bucket and `bulk_import_uploads` table (append-only,
  admin-only). Until it is applied the history panel shows a "not set up yet"
  note and imports behave exactly as before.
- Static cache bust: `2026-09-19.01`.

### 2026-09-13 — Supabase Realtime subscriptions self-heal
All five long-lived Realtime channels now track their health and rebuild after
`CHANNEL_ERROR`, `TIMED_OUT`, or `CLOSED` with capped exponential backoff and
jitter. Visibility, online, and bfcache restore events resync subscriptions, and
a socket watchdog checks explicit disconnected state without treating quiet
channels as stale. Existing student polling fallbacks remain active while their
Realtime channels are unavailable. A read-only browser health snapshot is
available through `window.__medbankRealtimeHealth()`. The redundant per-row
`questions` subscription was dropped in favour of the one-row `content_versions`
signal that already covers it, cutting a 3,000-row bulk import from 3,000
realtime messages per student to one.

Video Courses are live for the first time: migration
`20260913090000_enable_video_course_realtime_publication.sql` adds the nine
student-facing `platform_*` / `app_feature_flags` tables to `supabase_realtime`
(publication membership only - no policy changed, RLS still enforced per
subscriber), and a new route-scoped `video-courses` channel refreshes the page
when a course, module, lesson, resource, announcement, enrolment, entitlement or
site flag changes. Coupon tables are deliberately excluded.

Realtime signals that arrive while a student is inside a block are now parked
and applied when they leave it, so nothing runs against the cloud mid-exam and
no button press is needed after finishing a test. The status line is derived
from real channel health (`Live` / `Reconnecting...`) instead of the previous
hard-coded "Live updates are enabled."; **Get Updates** remains as a manual
override. Cache version: `2026-09-13.02`.

### 2026-09-10 — "Email already exists" on an address that is actually free
Students whose old Google account was removed were told their email had already
been used when they tried to sign up again — while an admin searching for that
email found nothing. Both were right: the address was free on the server, but
the refusal came from the student's own browser.

The signup form checked a cached copy of the user list stored in the browser
before contacting the server at all. Logging out never cleared that cache, so a
deleted account lingered in it indefinitely and blocked the person it belonged
to from registering again. Signup now asks Supabase, which is the only thing
that actually knows. A genuinely taken email is still refused, with a clearer
message.

The same stale row had a second effect: signing up again would have quietly
adopted the deleted account's MedBank ID, join date and old test history. A
reused email address is now treated as a new person, so re-registering gives a
clean account.

745 of the removed accounts still have their email free and were affected; 34
people had already got through, on a device or browser without the stale copy.

### 2026-09-10 — Auto-approval now runs without an admin online
Auto-approval previously ran only inside an admin's browser while the admin
dashboard was open, so students who signed up when nobody was watching were
never approved - three were waiting, one for over an hour, untouched since
signup. Approval now happens in the database: a qualifying student is approved
the instant their profile is saved, with a once-a-minute backstop.

The eligibility rule is unchanged and is a tested port of the app's own, the
Auto-approve switch still turns it off, and an admin suspension is never undone.
The three waiting students were approved. Static cache bust: `2026-09-10.12`.

### 2026-09-10 — Admin pop-up campaigns for the mobile app
Added Pop-ups to the existing admin shell: campaigns with computed lifecycle
states, inactive drafts, editing, activation, confirmed deletion, public artwork
uploads, route/audience/schedule controls, and a live phone-width preview.
Performance reports unique accounts shown/dismissed/tapped and tap-through rate
from paginated read-only view rows. Missing backend tables disable editing with
an explanation; the Flutter migration is applied separately and was not changed.
New guarded UMD utilities hold validation and route/state/metric logic. Existing
notifications and website student flows are unchanged. Only Live carries a
coloured state badge; scheduled, ended and paused campaigns are neutral rather
than red. 38 tests, syntax, lint and
build pass; visual browser QA remains unverified because local file access was
blocked. Cache version: `2026-09-10.11`.

### 2026-09-10 — Pending accounts show why they were not auto-approved
Auto-approval was working; nothing explained its skips. Every message listed all
four required fields regardless of which were actually missing. Pending rows in
the admin Users list now read "Not auto-approved - needs phone number", and the
bulk-approve messages name only the real blockers. Course selection is not
reported until year and semester are set, since the term supplies the courses.

All 3 currently-pending students (of 613) are missing only a phone number. Two
of them signed in with Apple, which never provides one, and cannot log in to add
it because the Apple button is hidden - they need a password set or the Apple
provider re-enabled. Static cache bust: `2026-09-10.09`.

### 2026-09-10 — Real logo and favicon across the site
Link previews and browser tabs were still showing the old MedBank mark. Both now
come from the current brand files in `Assets/`.

Shared links (WhatsApp, Messenger, Telegram, X, Slack) get a proper 1200x630
preview card with the MedBank logo on white, instead of the old logo squeezed
into whatever shape the app chose. Browser tabs, bookmarks, the iOS home-screen
icon and the Android installed-app icon all use the current icon, trimmed so it
stays legible at 32 pixels.

Android home-screen icons are also fixed: the manifest previously marked the
transparent icons as "maskable", which lets Android crop the artwork and fill
the gaps with black. There are now separate maskable icons with a white
background and the artwork inside the safe zone.

### 2026-09-10 — Login notice, signup cleanup, dark mode paused
Six changes to the signed-out screens, shipped as `2026-09-10.04`.

**A one-time notice on the login page.** Anyone opening Log in sees a short
panel explaining that Google sign-in is gone and that they should sign up again
with the same email address. It has a *Create account* button and a *Got it*
dismiss, and once dismissed it never comes back on that browser. This is the
only in-app way to reach the people whose accounts were removed on 2026-09-10 —
they have no account and no device token, so a notification cannot find them.

**Invite code removed from signup.** The optional *Invite code* field is gone.
It only ever checked two demo codes held in browser storage, had no admin
screen behind it, and was never stored on the account.

**Phone examples moved into the field.** The accepted phone formats were spelled
out in the paragraph under *Create account* and are now the phone input's
placeholder, so the hint sits where it applies and disappears as soon as the
student types.

**The doubled box on login and signup is gone.** Both pages drew the form card
inside a second, larger panel, so the card appeared framed by another frame.
The outer panel now carries no background, border, or shadow — only the card
reads as a surface.

**Browsers now offer to save your password.** Chrome, Edge and Android's
password manager never offered to save MedBank logins, because the app handles
sign-in without a page navigation and they had nothing to react to. Logging in,
creating an account, or resetting a password now asks the browser to save the
credentials, so they land in Google Password Manager and the like. Safari and
Firefox use their own detection, which the login and signup forms already
support.

**Dark mode is temporarily switched off.** The theme button now alternates light
and comfort. Anyone already in dark mode is moved to light on their next load.
Nothing was deleted — the dark theme and all its styling are intact behind a
single flag.

### 2026-09-10 — Google-registered accounts removed so their emails are free
779 accounts that could sign in with Google were archived and deleted from
Supabase Auth: all 777 Google students (both the 661 who had no password and the
116 who also had one) plus 2 Google admin accounts. `code.youssefaayoub@gmail.com`
was deliberately kept, so admin access is intact.

Every email address is now released — those people register again at the normal
signup form with email and password. They get a **new MedBank ID** and start
unapproved, and their previous tests, progress, and enrollments are gone. Old
MedBank IDs are not reused, so admins searching by an old number will not find
anyone; the exported roster is how you map old IDs to new ones.

Before the delete, each account was snapshotted into a new `archive` schema
(`archive.deleted_accounts`) — profile, enrollments, test history, test blocks
and items, notifications, device tokens, and presence — as an audit record. The
archive schema is not exposed to the API. No RLS policy, gating column, or
frontend file changed; this was a data operation only.

Runbook and full verification: `docs/delete-google-users-runbook.md`.

### 2026-09-09 — Auto-approve pending students from the admin Users page
The Users page has an **Auto-approve** switch beside *Approve all pending*.
While it is on, every admin dashboard refresh approves the pending students who
already pass the eligibility rule that *Approve all pending* uses — a valid
phone number, year, semester, and course selection — so complete accounts no
longer wait for someone to click. Accounts still missing details are left alone
for a human, exactly as before.

The switch is site-wide (`app_feature_flags` -> `student_auto_approval`) and is
readable and writable only by admins, so it survives a reload and is shared
across admins. It is admin-session-driven by design: with no admin dashboard
open, nothing is approved. Approval itself still goes through the normal admin
path and Supabase RLS remains the real access gate — no policy, gating column,
or approval rule changed. Static cache bust: `2026-09-09.03-local`.

### 2026-09-06 — Home page improvements and layout alignment
On branch `homepage-improvements`:
1. **Pre-rendered all landing sections in `index.html`**: Added static fallback markup for MCQ Bank, Video Courses, and Contact sections to eliminate layout shift (CLS) on initial paint and ensure topbar anchor links resolve prior to script execution.
2. **Sticky topbar scroll alignment**: Added `scroll-margin-top: 5.5rem` to `.landing-scroll-section` so headings across all sections are not obscured behind the sticky header when scrolled into view.
3. **Hero state awareness and explore links**: When signed in, the hero CTA dynamically offers "Open MedBank" and "My profile" rather than login/signup. Added quick jump anchors to smoothly scroll to key platform sections.
4. **Footer copyright**: Added copyright notice in `.marketing-footer` in both static shell and dynamic template. Static cache bust: `2026-09-06.02`.

### 2026-09-06 — Hide Google login and signup buttons
Disabled the website Google buttons with `supabase.config.js -> googleOAuthEnabled`.
Login and signup omit the empty OAuth row and divider when both providers are
hidden, and signup copy now directs students to email. Hosted Google auth and
callback handling remain available. Static cache bust: `2026-09-06.01`.

### 2026-09-05 — Filter the admin Users list by approval status
The admin Users page has an **Approval** filter beside Year and Semester:
*All accounts*, *Not approved*, *Not approved · missing details*, and
*Approved*, each showing a live count. It composes with the existing search,
year, and semester filters, and because it narrows the list before the render
cap, pending accounts that were previously pushed off the end of a long user
list are now reachable. "Not approved" uses the same rule as the pending count
and **Approve all pending**, so the three always agree — which means a student
flagged approved in the database but still missing a phone, year, semester, or
course selection correctly appears as not approved. The extra "missing details"
option isolates exactly those accounts, since bulk approve skips them.

### 2026-09-05 — Android app is live on Google Play
The homepage mobile app section (and the standalone `#mobile-app` page) now
advertise the released Android build instead of a coming-soon placeholder. The
Google Play card is a real link to the public listing that opens in a new tab,
with a highlighted "Available now" state; the App Store and Huawei AppGallery
cards are unchanged and stay non-clickable until those builds ship.

### 2026-08-11 — Signup phone and year/semester stop disappearing
Details students entered at signup were being dropped when read back, not when
written. A `profiles.phone` that the website's phone validator rejects — the
mobile app accepts looser formats — resolved to an empty string, so the admin
row showed a blank phone and the next save wrote that blank back to Supabase,
erasing the number. Stored values are now kept and shown as-is when they cannot
be normalized, with valid numbers still preferred. Separately, a profile that
had a year but no semester (or the reverse) resolved to neither; a complete
year+semester pair from either the profile or the enrollment rows now wins, and
single values survive when no complete pair exists.

### 2026-08-11 — Bulk approve no longer aborts on one incomplete student
Approving a multi-user selection stopped at the first account whose row could
not be saved (missing/invalid phone, year, semester, or an already-approved
account with incomplete details) and showed only a validation toast, so nobody
was approved. The pre-save pass now skips unsaveable rows instead of aborting,
suppresses the per-row validation toasts during bulk actions, and the
confirm dialog plus result toast report how many accounts were skipped and
what they are missing. Same fix applied to **Approve all pending**.

### 2026-08-09 — Video Courses with coupons can be deleted
Deleting a Video Course failed once the course had generated or redeemed
coupons because the coupon and redemption foreign keys used `ON DELETE
RESTRICT`, while the rest of the course tree used `ON DELETE CASCADE`.

Hosted migration `20260809114410_fix_platform_course_coupon_delete_cascade.sql`
now treats the course as the aggregate deletion boundary: course-owned coupons
and redemptions cascade with the course. Coupon provenance references from
enrollments, module entitlements, and redemption records remain protected from
direct coupon deletion, but are deferred until transaction end so the course's
existing cascades can finish first. Two missing provenance indexes keep those
checks bounded to coupon-sourced rows. The admin confirmation now explicitly
mentions coupons and coupon redemption records.

Verified against the hosted project with a rollback-only synthetic course that
contained a redeemed coupon, coupon enrollment, and module entitlement: course
deletion removed the entire graph, direct coupon deletion stayed blocked, and
no verification rows remained. Static cache bust: `2026-08-09.02`.

### 2026-08-09 — Apple sign-in hidden and stale test users removed
The website's Apple sign-in and sign-up buttons are temporarily hidden by the
existing `appleOAuthEnabled` UI flag. The hosted Apple provider configuration
and OAuth implementation remain intact so the buttons can be restored later by
flipping the flag back on.

The hosted user audit found no account whose saved profile lacked both a name
and phone. A source-metadata audit found two clearly stale, unapproved
`codex_prevtests_*@example.com` accounts with synthesized email-local-part names
and no phone. Both had zero enrollments, tests, course data, push tokens,
coupon references, or Storage objects and were removed from Auth. The
legitimate-looking `medbank.study2026@gmail.com` profile was preserved.

Static cache bust: `2026-08-09.01`.

### 2026-08-07 — Google sign-in is no longer slow on both sides of the redirect
Two independent stalls were making "Continue with Google" feel slow.

**Before the redirect.** The button awaited the full `initSupabaseAuth()`
bootstrap and then pushed `signInWithOAuth` through the serialized auth queue,
so the click could sit behind a `getSession()` with a 30 s timeout. With
`skipBrowserRedirect: true` that call builds the provider URL locally and needs
no network at all. It now takes a client instance directly and runs unqueued;
the bootstrap continues in the background. Measured: ~0 ms to get the client,
1 ms to produce the Supabase authorize URL.

**After the redirect.** Returning students blocked on a full content warmup
(course catalog prime + courses/enrollment/question-catalog pass, up to ~25 s of
timeouts) before anything rendered, with the Google spinner still up. That wait
only exists to stop a first-time student seeing a false empty state, so it is
now conditional: students with no usable cached content still wait, everyone
else renders immediately and the refresh runs in the background — the same
treatment admins already got. Applies to the OAuth callback, `onAuthStateChange`
sign-in, session recovery, and password login.

Static cache bust: `2026-08-07.03`.

### 2026-08-07 — Sign-in survives a stalled first connection
"Supabase is temporarily unavailable" on sign-in was traced to a **network
routing fault, not to Supabase and not to the app.** DNS for
`fzjzjzdamehxbgikiskt.supabase.co` returns two Cloudflare anycast addresses;
from the affected network one of them (`104.18.38.10`) is blackholed — 100%
packet loss, traceroute dying in transit — while the other
(`172.64.149.246`) answers in ~66 ms. When a client picks the dead address the
TCP connect stalls ~22-30 s before falling back, which is longer than the
app's auth timeout. Supabase itself was `ACTIVE_HEALTHY` throughout and served
requests in ~130 ms once connected.

Because the browser reuses an established connection, only the *first*
connection is affected — which is exactly why the failure looked random and
hit only some students.

1. **`<link rel="preconnect">` to the Supabase host.** The handshake now starts
   at first paint instead of at form submit, so the stall is absorbed while the
   page is loading rather than surfacing as a login error.
2. **Sign-in retries transient failures once.**
   `runSupabaseSignInWithTransientRetry()` retries only timeouts / 5xx /
   network errors; a wrong password or a banned account is returned
   immediately and never retried, so a failed login cannot burn the auth rate
   limit.
3. **Static cache bust:** `2026-08-07.02`.

**Not fixed by this change:** the blackholed route itself is outside the app.
A Supabase **custom domain** would move the API onto a different address set
and is the durable fix.

**Files touched:** `main.js`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-08-07 — Transient Supabase reads no longer lock students out
Students were stuck on **"Course Access Needs Attention"** after a content
upload, and the profile page showed a permanent **"Loading..."** MedBank ID.
Both were client-side bugs; no student had actually lost access.

1. **A failed enrollment read was recorded as "no enrollment".** A timed-out or
   5xx `user_course_enrollments` read produced a blocking access issue that was
   then *persisted onto the local user*, so one blip during a post-upload
   traffic spike blocked every MCQ route until a fully successful refresh
   happened to land. `hydrateRelationalProfiles` was worse: it swallowed the
   error, leaving empty diagnostics that were read as a genuine
   `missing_enrollment`. Both paths now go through
   `resolveStudentEnrollmentAccessIssue()`, which distinguishes "the index is
   empty" from "the index was not read".
2. **Enrollment-derived issues are no longer sticky.** `getStudentAccessIssue()`
   discards a stored `enrollment_query_failed` / `missing_enrollment` /
   `inactive_enrollment` when the student currently resolves to real courses.
   Already-stuck students recover on their next page load — no admin force
   refresh, no data migration. Admin decisions (`not_approved`,
   `profile_incomplete`, `missing_enrollment_term`) stay authoritative.
3. **Failed reads no longer wipe cached enrollment.** Both paths keep the last
   known-good `enrolledCourses` instead of writing an empty list, and the
   enrollment write-repair no longer fires off a read that failed.
4. **Enrollment reads retry.** `runSupabaseQueryWithTransientRetry()` retries
   transient failures (timeout/5xx/rate limit) with exponential backoff.
5. **MedBank ID fixed.** `upsertLocalUserFromAuth()` accepted a `publicUserId`
   override but never wrote it to the user object, so every auth event rebuilt
   the local user without it and the profile card showed "Loading..." forever.
   It is now carried through and preserved across token refreshes.
6. **Static cache bust:** `2026-08-07.01`.

**Files touched:** `main.js`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-08-06 — Role changes no longer revert after an admin save
Changing a user's role in the admin dashboard could snap back to the previous
role a moment later. The database write was always correct; the revert was
purely a client-side race.

1. **Root cause: `overlayConcurrentAdminUserWrites()` never overlaid `role`.**
   The overlay exists so a profile hydration that started *before* an admin
   action cannot save its stale snapshot over the fresh change. It covered
   name/email/phone, approval, access flags, assigned courses, and year/semester
   -- but not `role`. A hydration landing mid-change therefore restored whatever
   role the server reported when that hydration began.
2. **The admin short-circuit made it worse.** The function returned early and
   unmodified when the fresh local role was `admin`, so promoting a user *to*
   admin was reverted by the same race. Role is now overlaid *before* that
   short-circuit, so both directions survive; the early return still prevents
   student-shaped fields being overlaid onto an admin.
3. **Creator scope is normalized in the overlay.** When the fresh role is
   `creator`, assigned/enrolled courses are cleared and year/semester are nulled,
   matching what the role-change handler writes.
4. **Non-racing hydration is unchanged.** When no admin write landed during the
   hydration window the snapshot still passes through untouched, so ordinary
   server-wins behavior is preserved.
5. **Static cache bust:** `2026-08-06.01`.

**Verified** by driving the real admin UI in local demo mode (student -> creator
and admin -> creator both persist) and by simulating the hydration race directly
against `overlayConcurrentAdminUserWrites()`: a stale `admin` snapshot now
resolves to `creator`, a stale `student` snapshot resolves to `admin`, and the
no-race case still lets the server value win.

**Files touched:** `main.js`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-08-05 — Assign the creator role from the admin dashboard
The `creator` role existed in the database but could not be assigned from the
app. Adding the UI required fixing a latent data-corruption bug first.

1. **Role coercion no longer demotes creators.** 18 sites in `main.js` coerced
   `role` to `"admin" | "student"`, including the profile write-back at
   `syncProfilesToRelational`. A `creator` profile was flattened to `student` on
   hydration and that demotion was then **written back to Supabase** on the next
   admin save. All 18 now use the new `sanitizeUserRole()` helper, which
   preserves `creator` and falls back to `student` for unknown values.
2. **Two coercions are deliberately kept.** `user_presence` and
   `user_activity_sessions` have `check (role in ('student','admin'))`, so a
   creator is reported as a student in that telemetry. Both sites carry a
   comment; do not "fix" them without widening the CHECK constraints first.
3. **Admin Users row: role selector.** The two-way "Make admin / Make student"
   button is now a Student/Creator/Admin `<select>` (`data-action=set-user-role`,
   was `toggle-user-role`). Switching to creator clears MCQ year/semester and
   assigns no curriculum courses; creators are auto-approved because an admin
   provisions them deliberately. The self-edit guard is unchanged.
4. **Add-user form** offers Creator alongside Student and Admin, and
   `admin-create-user` accepts `creator` (it previously normalized any
   non-`admin` role to `student`, silently downgrading the request).
5. **Static cache bust:** `2026-08-05.02`.

**Files touched:** `main.js`, `styles.css`, `index.html`,
`supabase/functions/admin-create-user/index.ts`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-08-05 — Activation modal redesign, in-site YouTube player, short MedBank IDs
- Redesigned the Video Course "Activate a course" modal as a voucher-style
  dialog: ticket glyph header, dashed activation-code panel with monospace
  uppercase entry, full-width activate action, and an animated "Course
  activated" success state with module chips.
- YouTube lessons now play inside the MedBank lesson player instead of showing
  the raw YouTube embed. The site's own controls (play/pause, seek, time,
  speed, mute, fullscreen) drive the privacy-enhanced embed over postMessage;
  a click shield hides YouTube chrome and end screens, and the watermark layer
  now covers YouTube lessons too.
- Admin Users search now matches a numeric MedBank ID exactly before the
  digits-only query is treated as a phone-number search (previously an ID query
  returned no results).
- Authored migration `20260805031500_shorten_public_user_ids` (with rollback)
  to renumber MedBank IDs from 8 digits to compact IDs starting at 100.
  Pending application to the hosted project. Local demo accounts use 901-903.
- Static cache bust: `2026-08-05.01`.

### 2026-08-04 — Video Course public IDs, YouTube lessons, and activation coupons
- Added immutable numeric MedBank IDs for all 1,290 existing profiles and every
  new profile while retaining Auth UUIDs as canonical keys. Profile copy UI,
  admin display, and numeric-ID search are included.
- Added normalized YouTube lesson authoring with live admin preview and
  privacy-enhanced student embeds. Existing upload and Cloudflare paths remain;
  private uploaded video signing is now authorized against the exact lesson.
- Added hash-only, globally one-time full-course and multi-module coupons,
  atomic redemption, additive module entitlements, access-source metadata,
  admin bulk generation/filtering/export/statistics, student activation, and
  locked-module rendering. Full access includes future published modules.
- Tightened lesson/resource/progress/Storage RLS to the centralized full/module
  resolver. Deployed `course-video-url` and the updated
  `cloudflare-stream-token` Edge Functions.
- Applied hosted migrations `20260804205400` and `20260804211839`. Rollback-only
  database tests, real authenticated-role RLS checks, and a two-session race
  test passed; the tagged race fixture was removed. Static cache bust:
  `2026-08-04.06`.

### 2026-08-04 — Sign in with Apple enabled
- Enabled the website Apple OAuth feature flag after configuring the Apple App
  ID, web Services ID, callback URL, private key, and hosted Supabase provider.
- Kept the Services ID first in the Supabase client-ID list so web OAuth uses
  `com.medbank.web` while native sign-in continues to accept `com.medbank`.
  Static cache bust: `2026-08-04.02`.

### 2026-08-03 — Account deletion moved to a footer-linked page
- Removed the duplicated account-deletion instructions from the public Contact
  section. The existing standalone `deletion.html` page remains the single
  public source for the request steps, deleted/retained data, and retention
  periods.
- Added a responsive legal footer to every public marketing route and the
  static first-paint fallback, with direct links to the Privacy Policy and
  Account Deletion pages. Static cache bust: `2026-08-03.06`.

### 2026-08-03 — Mobile app campaign header simplified
- Removed the duplicate horizontal MedBank wordmark from the mobile app
  campaign and kept the square mobile app icon beside the coming-soon status.
  Updated both the SPA and static first-paint markup. Static cache bust:
  `2026-08-03.05`.

### 2026-08-03 — Mobile store cards no longer wrap awkwardly
- Replaced the cramped three-column store-card layout with three compact
  platform rows. Each row now keeps its icon, store name, and device badge in a
  predictable reading order without splitting names such as AppGallery.
- On narrow phones, the device badge moves below the store name to preserve
  readable spacing. Verified at 1000 px and 390 px. Static cache bust:
  `2026-08-03.04`.

### 2026-08-03 — Mobile app page now uses the real product assets
- Added **MedBank App** to the public top bar. On the homepage it scrolls to
  the mobile-app campaign; from other public pages it opens the new dedicated
  `#mobile-app` route.
- Replaced the illustrative phone mockup with the real MedBank app icon,
  wordmark, and six English iPhone screenshots imported from the Flutter
  `Medbank-App` project: learning overview, MCQ Bank, tutor explanations,
  results review, Video Courses, and profile/settings.
- Expanded the copy from the prepared store listings to cover focused tutor or
  timed tests, notes and mistake review, video-course progress, notifications,
  English/Arabic support, themes, and phone/tablet layouts. Screenshots are
  resized for the web and lazy-loaded. Static cache bust: `2026-08-03.02`.

### 2026-08-03 — Announce the upcoming mobile apps
- Added a prominent homepage launch panel announcing that MedBank is coming
  soon to Google Play, Apple's App Store, and Huawei AppGallery.
- The announcement uses non-clickable store cards so visitors are not sent to
  unavailable listings, plus a responsive MedBank phone preview that highlights
  Video Courses, the MCQ Bank, progress tracking, and cross-device sync.
- Updated the static first-paint fallback so the announcement is visible before
  the SPA finishes loading. Static cache bust: `2026-08-03.01`.

### 2026-07-28 — Repair Google indexing signals after the Pages URL rename
- Confirmed the former indexed Pages URL
  (`/o6u-medbank-app/`) returned a hard 404 after the repository was renamed to
  `Medbank-Website`, leaving Google without a site-move redirect.
- Made the new home page's title and descriptions specific to MedBank's medical
  MCQ bank and protected video courses, and added crawlable Organization +
  WebApplication structured data with the canonical URL and logo.
- Added an explicit sitemap discovery link, refreshed accurate sitemap
  modification dates, and retained the existing index/follow and Search Console
  verification signals.
- Published a small compatibility Pages site at the old repository path with
  instant, canonical meta-refresh redirects for the former home and privacy
  URLs. GitHub Pages cannot emit custom HTTP 301 responses, so this uses
  Google's documented permanent client-side fallback for static hosting.
- Static cache bust: `2026-07-28.03`.

### 2026-07-28 — Expand privacy policy for the mobile apps
- Updated the canonical and live privacy policy to cover iOS, iPadOS, and
  Android in addition to the website.
- Documented Supabase-backed mobile data, Firebase Cloud Messaging push tokens,
  device registration, protected mobile session storage, local preferences,
  notification choices, and the absence of advertising or cross-app tracking.
- Clarified that optional Sentry diagnostics are disabled in the current mobile
  release and require updated policy/store disclosures before future use.

### 2026-07-28 — Unblock admin approvals and cloud refresh
- Admin user approval/access sync and both sidebar refresh actions no longer
  wait for the device-push notification outbox. In-app notification delivery
  stays independent and retries in the background.
- Notification retries are single-flight, capped at five jobs per pass, bounded
  to 25 seconds per job, and use exponential backoff. A notification already
  saved in Supabase with no eligible registered device is now treated as
  complete instead of retrying forever.
- Added abort timeouts to enrollment and admin-presence reads, plus a 90-second
  manual admin-refresh failsafe that clears the busy state and shows an error
  instead of leaving the button on `Refreshing...`.
- The cloud status pill now reports `Refreshing cloud data...` and
  `Sending student refresh...` while those operations are active.
- New students now receive only notifications created on or after their account
  profile was created. Migration
  `20260728152618_restrict_notifications_to_post_signup.sql` enforces the cutoff
  in RLS, the SPA applies the same cutoff to queries and cached notifications,
  and deployed `send-push-notification` v8 excludes newer accounts from older
  push audiences.
- Static cache bust: `2026-07-28.02`.

### 2026-07-24 — Google Play account-deletion web resource
- Expanded the public Contact destination with prominent account-deletion
  steps, a pre-addressed support-email action, the account data deleted, the
  limited data retained, and 20/30/90-day retention and processing periods.
- Added a script-free `deletion.html` resource for Play Console and linked it
  from the Contact destination, privacy policy, sitemap, and legal docs.
- Static cache bust: `2026-07-24.02`.

### 2026-07-24 — Update public support email
- Replaced the public Contact page email and its `mailto:` link with
  `Code.Youssefaayoub@gmail.com`, the support address used for the Flutter app
  store listing.
- Static cache bust: `2026-07-24.01`.

### 2026-07-22 — Interactive notification deep links
- Admins can choose where a notification opens: Apps home, the MCQ Bank
  dashboard, Create Test, MCQ analytics, Video Courses, or Profile.
- Create Test notifications can preselect a specific MCQ Subject and topic.
  Video Course notifications can open a specific published course directly.
- In-app notification rows and the top-bar notification menu now expose
  accessible click targets, mark the selected notification read, and navigate
  through the existing SPA router. Existing notifications without a destination
  continue to open the Notifications page from the top bar.
- Migration `20260722104608_add_notification_destinations.sql` adds the nullable,
  allowlisted `notifications.target_route` column. The Firebase push function
  forwards the same safe route and learning context in its data payload.
  Migration `20260722110548_add_notification_deep_link_targets.sql` adds the
  optional MCQ Subject/topic and Video Course context. Static cache bust:
  `2026-07-22.03`.

### 2026-07-22 — Roll back one-device enforcement
- The one-registered-device feature was disabled after it blocked existing
  devices. Migration `20260722032411_rollback_one_registered_device.sql`
  removes its table, RPCs, RLS/Storage gates, and helper overrides, restoring
  the prior student access behavior.
- The website and Cloudflare Stream function no longer claim or check a device.
  The forward and rollback migrations remain in source control only to match
  the hosted migration ledger. Static cache remains `2026-07-22.01`.

### 2026-07-22 — Deliver admin announcements as device push notifications
- Added private device-token registration and push-delivery tracking tables,
  exposed to the Flutter app only through authenticated RPCs.
- Added the admin-only `send-push-notification` Edge Function. It resolves
  individual, year-group, or all-user audiences and sends through Firebase
  Cloud Messaging HTTP v1 without exposing server credentials to the browser.
- The admin notification outbox now invokes push delivery after the relational
  announcement is saved and retains failed jobs for retry.
- Delivery becomes active once the Firebase mobile client values are included
  in app builds and `FIREBASE_SERVICE_ACCOUNT_JSON` is set as a Supabase Edge
  Function secret. Static cache bust: `2026-07-22.01`.

### 2026-07-21 — Rename the enrolled-video tab to “My Courses”
Changed the student Video Courses enrolled tab and its matching access-request
message from “My Video Courses” to the shorter “My Courses”. The overall
product name remains “Video Courses”, and MCQ curriculum units remain “MCQ
Subjects”. Static cache bust: `2026-07-21.05`.

### 2026-07-21 — Restore Supabase connections after billing suspension
- Confirmed the restored project resolves and serves Auth/Data APIs; production
  browser bootstrap reads now return `200` instead of timing out.
- Updated hosted Supabase Auth `site_url` and redirect allowlist to the renamed
  GitHub Pages URL. Google OAuth initiation accepts the new redirect (`302`).
- Added `appleOAuthEnabled: false` and hid Apple login/signup buttons because
  the Apple provider is not configured in Supabase.
- Reconciled local migration filenames with the actual hosted history, fetched
  the five remote-only July 16 migrations, and applied the pending additive
  `20260721120000_add_mcq_subject_alias_views.sql` migration.
- Verified all seven Edge Functions are ACTIVE, required core tables and
  Storage buckets exist, and both MCQ alias views use `security_invoker=true`.
- Static cache bust: `2026-07-21.04`.

### 2026-07-21 — Fix URLs after the repo rename (OAuth + SEO)
The GitHub repo was renamed `o6u-medbank-app` -> `Medbank-Website`, which moved
the Pages URL. GitHub does **not** redirect renamed Pages sites, so the old URL
404s. Every hardcoded reference to the old path was updated (17 occurrences):

- **`supabase.config.js` `authRedirectUrl`** — this was the urgent one. OAuth
  sign-in returned users to the dead URL, breaking Google/Apple login in
  production. Requires the new URL to be added to the Supabase Auth redirect
  allowlist to take effect.
- **`index.html` / `privacy.html`** — `canonical`, `og:url`, `og:image`,
  `twitter:image`. The canonical tag was pointing Google at a 404, which
  actively signals deindexing.
- **`manifest.webmanifest`** — `id`, `start_url`, `scope`; installed PWAs were
  launching to a dead page.
- **`sitemap.xml`** (+ `lastmod` refreshed to prompt a recrawl), `robots.txt`.

Static cache bust: `2026-07-21.03`.

### 2026-07-21 — Remove the MCQ section tab bar
Removed the Dashboard / Create Test / Analytics pill row (`renderMcqSectionTabs()`,
`.courses-tabs.mcq-tabs`) from the top of the dashboard, create-test, and
analytics panels at the owner's request. The function, its three call sites, and
the orphaned `body.native-app .mcq-tabs` CSS rule are all gone. Navigation to
those routes is unchanged — the dashboard quick-actions and the mobile bottom
tab bar still reach them. Static cache bust: `2026-07-21.02`.

### 2026-07-21 — "Video Courses" vs "MCQ Subjects" naming split
The video learning platform and the MCQ question bank were both called
"Courses", which confused students and caused AI agents (notably the Flutter app
agent) to merge two unrelated products.

- The video LMS is now **Video Courses** everywhere; its route is
  `video-courses` and its admin page id is `video-courses`.
- The MCQ curriculum unit is now an **MCQ Subject**; the admin page id is
  `mcq-subjects`. The product is still **MCQ Bank**.
- Legacy ids (`courses`, `course-platform`) are aliased forward, so old
  bookmarks, saved route memory, and shipped mobile builds keep working.
- Added read-only `security_invoker` alias views `mcq_subjects` /
  `mcq_subject_topics` over `courses` / `course_topics`. The tables themselves
  were **not** renamed — that would have meant rewriting 34 RLS policies, 12 FK
  constraints and 12 SQL functions on live student data.
- New canonical vocabulary doc: `docs/NAMING.md`, including a copy-paste
  instruction block for the Flutter app agent.

### 2026-07-10 — MCQ section nav bar
Design/navigation only; no auth/access/sync/data behavior changed.

- **MCQ tab bar mirroring the Courses tabs.** Added `renderMcqSectionTabs()` (a
  `.courses-tabs .mcq-tabs` rounded pill row: Dashboard / Create Test /
  Analytics, `data-nav` navigation, active state on `state.route`) at the top of
  `renderDashboard()`, `renderCreateTest()`, and `renderAnalytics()`. Reuses the
  existing `.courses-tabs` styling so it matches the Courses nav exactly in
  light/dark/comfort and on mobile. Verified: renders on all three routes and
  switches the active pill on click.
- **Static cache bust bumped.** `index.html` app-version is `2026-07-10.04-local`.

### 2026-07-10 — Mobile app polish batch (auth, courses, privacy, demo MCQs)
Mobile/native-focused changes. No auth/access/sync/data-model behavior changed.

- **Compact OAuth buttons.** Google + Apple sign-in are now a single
  `.auth-oauth-row` (side by side) on both login and signup; on mobile (≤640px)
  they collapse to icon-only buttons so the auth screen isn't a long stack.
- **Courses default to List on mobile.** `state.coursesLayout` defaults to
  `list` when the viewport is ≤640px (desktop still defaults to the card grid);
  an explicit saved choice always wins.
- **App-switcher privacy screen is app-wide in the native app.**
  `setCoursePrivacyObscured()` now shows the "Protected course content" overlay
  across the whole native app while signed in (not just course routes), so the
  backgrounded app-switcher preview never leaks content.
- **Course/lesson back button floats.** On mobile the `.course-back-btn` circle
  overlaps the card below it (`position:relative; z-index; negative margin`)
  instead of reserving a full row, so content sits higher.
- **Working demo MCQs.** Added `DEMO_MCQ_QUESTIONS` (8 published questions mapped
  to the real Year 1 / Sem 1 course "Introduction to Body Structure (BOS 101)")
  seeded on localhost demo builds, so the demo student can exercise create-test /
  session / review / analytics without Supabase content.
- **Static cache bust bumped.** `index.html` app-version is `2026-07-10.03-local`.

### 2026-07-10 — Native app opens on login (no marketing site)
Routing only; no auth, access, sync, or data behavior changed. Web (GitHub
Pages) is untouched — it still opens on the landing page.

- **Native mobile app skips the public marketing pages.** Added
  `isNativeMobileAppShell()` (Capacitor/Cordova/RN/`capacitor:`/`ionic:`/`file:`
  protocol, or the `__MEDBANK_MOBILE_APP__` / `forceMobileAuthRedirect` flags).
  In the native shell the initial route resolves to `login` instead of
  `landing`, and any marketing route (`landing`, `mcqs`, `courses-platform`,
  `features`, `pricing`, `about`, `contact`) is redirected in `render()` to
  `login` when signed out (or straight to the app when signed in).
- **Static cache bust bumped.** `index.html` app-version is
  `2026-07-10.01-local` (drop `-local` before production).

### 2026-07-07 — Courses cleanup + mobile course-detail polish
Design/structure only; no auth, access, sync, or data behavior changed.

- **Removed all student-facing announcements UI:** the "New Announcements"
  sidebar card and announcements stat on the Courses dashboard, the
  "Announcements" card and "X new announcements" badge on course cards/detail.
  Admin announcement management is untouched.
- **Removed the course-detail instructor card** (avatar/badge/name/bio).
- **Courses dashboard stat cards are now interactive buttons** that navigate to
  the matching tab (Enrolled/Completed/Progress → My Courses; Suggestions →
  Explore), with focus-visible outline and press state.
- **Mobile course-detail fixes:** compacted the lesson-viewer header (stacked,
  smaller title, full-width action button); fixed the large empty gap under the
  course-detail hero CTA (the base `flex: 1.3 1 400px` on `.course-detail-copy`
  forced a 400px column in the mobile flex-column — now `flex: 0 0 auto`);
  **course curriculum modules are now collapsible** via native
  `<details>`/`<summary>` (collapsed on mobile via `isCoursesMobileViewport()`,
  open on desktop) with a rotating chevron. Note: `.course-module-card` uses
  `display:grid`, which defeats native `<details>` hiding, so a
  `:not([open]) > .course-lesson-list { display:none }` rule enforces collapse.
- **Static cache bust bumped.** `index.html` app-version is `2026-07-07.24-local`.

**Files touched:** `main.js`, `styles.css`, `index.html`, `CHANGELOG.md`.

### 2026-07-07 — Mobile native app shell (Capacitor prep), phase 1
- Scoped the recent Courses redesign (flattened shell/toolbar, single-row stats, grid/list toggle) to mobile only; tablet/desktop keep their previous look.
- Added a native-style bottom tab bar (`#mobile-tabbar`) for logged-in students on mobile — Apps / MCQ Bank / Courses / Profile — with safe-area padding, active states, and press feedback. Hidden on desktop/tablet (top nav stays) and during the focused exam session/review.
- Added `viewport-fit=cover` and content clearance (`body.has-mobile-tabbar .app-shell`) so the fixed bar coexists with notch/gesture-bar safe areas.
- Base 44px touch-target floor for nav buttons and `.btn` on mobile; reduced-motion respected.
- Reuses existing body-level `[data-nav]`/`[data-action]` click delegation (no new wiring).
- **Single navigation path (mobile):** the redundant top `#private-nav` section tabs are now hidden whenever the bottom bar is present (`body.has-mobile-tabbar`). They only duplicated it — the app-launcher tabs mirror the bottom bar, Courses section tabs also render in-page (`.courses-tabs`), and MCQ Create/Analytics live in the dashboard quick-actions. Admins (no bottom bar) keep their top nav. Also added compact app-bar `env(safe-area-inset-top)` padding, momentum scroll / overscroll-contain, and tap-highlight removal — all mobile-only.
- **Card/list polish (mobile):** panels read as lighter screen sections (smaller radius/shadow/padding), the sticky hover-translate is neutralised on touch, and tappable cards get a native press-scale (reduced-motion respected).
- **Courses dashboard/tabs (mobile):** compact welcome header, redundant "Back to Apps" button hidden (bottom bar covers it), tighter section rhythm, the in-page `.courses-tabs` render as a full-width segmented control, and comfortable touch heights on update/lesson list rows.
- **Courses filters + stats (My Courses / Explore, mobile):** fixed the Explore filter toolbar which overflowed on phones (desktop 5-column grid → 2-column stack with full-width search/clear), inputs pinned to 16px to stop iOS zoom-on-focus, and stat-card labels bumped from ~8px to ~10px for readability.
- **Course cards (My Courses / Explore grid, mobile):** neutralised the sticky hover-lift and cover zoom on touch (these use `.course-card:hover`, higher specificity than the generic card fix), added a subtle press-scale, tightened the grid gap, and trimmed cover height.
- **Course detail + lesson (mobile):** compact detail hero (smaller padding/title, wrapped facts), trimmed lesson-viewer chrome so the 16:9 video gets more screen, smaller lesson title. Left the tuned video control bar (720px block: hides duration/mute, 4-col) untouched to avoid regressing it.
- **Course detail hero cover fix (mobile):** the hero cover is a `.course-cover-container` (not a bare `<img>`), so the desktop height rule never caught it — in the mobile column layout its `flex: 0 0 340px` basis made it a full-width square that filled the whole screen. Constrained it to a 132px banner (with a `body`-prefixed selector to beat the later-in-source base rule), shrank the oversized initials, and made the standalone instructor card compact.
- **Apps launcher (mobile):** hid the decorative animated glow blobs for a clean Coursera-style white surface (2-column portal cards kept).
- **Course curriculum (mobile):** compacted module cards and kept lesson rows as a clean horizontal row (icon · title · duration) on phones instead of the fully-stacked ≤820px layout, with a 52px touch height; enrollment/side card spacing tidied.
- **Course curriculum header (mobile):** compacted the "Course Curriculum" section header (smaller title, tighter spacing) with the module-count badge pinned right.
- Bumped `app-version` to `2026-07-07.24-local`.

### 2026-07-06 — Landing first-paint fallback fix
- Replaced the stale static `index.html` fallback hero ("Medical MCQ practice platform.") with the current simplified landing hero, so refresh/first-load no longer flashes the old landing before `main.js` renders.
- Bumped `app-version` to `2026-07-06.06-local`.

### 2026-07-06 — Restore MCQ card green
- Restored the light-theme MCQ solving card to the previous soft green-blue panel (`#c4dde5` with `#b9d3da` border), matching the older question-screen look the owner preferred. Answer selection/correct/wrong state colors remain unchanged.
- Bumped `app-version` to `2026-07-06.05-local`.

### 2026-07-06 — Supabase sync overhaul: approval reverts, stale question banks, admin/DB speed
- **Approval state is now server-authoritative (fixes "approved user snaps back to pending").** Every admin user mutation stamps a per-user `profileUpdatedAt` on the local row (centrally in `save()` for ADMIN-scoped writes; the approval path additionally stamps the server's own `profiles.updated_at` returned by the update). `hydrateRelationalProfiles()` / `shouldPreferRecentLocalUserData()` now compare that per-user timestamp against the server row's `updated_at` instead of a global 30-second wall clock, so the merge survives reloads, slow hydrations, and multiple tabs. The `overlayConcurrentAdminUserWrites` fallback also covers name/email/phone now.
- **Stale pending writes can no longer re-push old approval/access data.** The relational flush sends the freshest local users snapshot instead of the queued (possibly stale) one, and `force`-scheduled writes can bypass/unblock a previously access-denied storage key.
- **`admin-set-user-access` Edge Function hardened (v6 deployed).** The auth ban/unban step retries once with backoff; if lifting a ban still fails during an approval, the profile's `approved` flag is reverted (consistent-deny) and reported via a new `revertedProfileIds` response field.
- **Students detect new questions automatically (fixes "stuck unable to see newly added questions").** New `content_versions` table + statement-level triggers on `questions`/`question_choices` (hosted migration `20260706140112_add_content_versions.sql`, applied to hosted DB). The student refresh compares the one-row server version against a local `mcq_question_content_version` and forces a question re-hydration when it moves; the content-live realtime channel also subscribes to `content_versions` updates for instant push. The hardcoded `REQUIRED_QUESTION_CATALOG_REFRESH_VERSION` constant and manual admin broadcast remain as legacy backstops.
- **Admin dashboard sync is lighter and faster.** The 30-second background poll now runs a single head query (newest `profiles.updated_at` + exact count) and skips the full paged profile hydration when nothing changed; `fetchRowsPaged` fetches follow-up pages in parallel waves of 4 (first page stays a single request for small tables).
- **Database performance/security hardening (hosted, migrations committed).** `20260706141024_add_missing_fk_indexes.sql` adds 19 advisor-flagged FK indexes. `20260706141100_consolidate_duplicate_rls_policies.sql` merges duplicate permissive SELECT/INSERT/UPDATE policies on `questions`, `question_choices`, `courses`, `course_topics`, `profiles`, `app_feature_flags`, `test_block_items` (also replacing the overlapping `items_write` ALL policy) and wraps `auth.uid()`/helper calls in initplan-safe subselects — verified behavior-preserving via before/after row-count equality under real student and admin JWT claims (rollback file included). `20260706141320_lock_down_definer_rpcs.sql` revokes anon/authenticated EXECUTE on internal SECURITY DEFINER RPCs (`bootstrap_student_enrollments_from_auth_metadata`, `delete_old_test_history_entries`), revokes anon on `get_admin_question_count_summary`, and pins `search_path` on `private.course_code_key`/`course_name_key`. The filenames now match the actual hosted migration history; the earlier local-only timestamps were removed during the post-billing connection audit.
- Deleted the stray uncommitted duplicate `database/migrations/20260701_remove_forced_admin_promotion.sql`.
- Manual follow-up for the owner: enable **leaked-password protection** in the Supabase Auth dashboard (advisor warning; cannot be set via SQL).
- Bumped `app-version` to `2026-07-06.04-local`.

### 2026-07-06 — Landing contact routing, owner details, GSAP motion, mobile auth trim
- The **Courses** CTA now routes to Contact instead of sign-up (`data-nav="contact"`, labelled "Contact us about courses") — course owners deal with the platform directly rather than self-serving.
- **Contact ("Get in touch") now shows the platform owner's direct details** instead of a generic message form: Youssef Ayoub · MedBank owner, phone `+20 100 453 2728` (click-to-call `tel:`), and `youssefayoub2525@gmail.com` (`mailto:`), framed for contact and pricing. The standalone `contact` route (`renderContact`) reuses the same `landingContactBodyHtml()` so the scroll section and the deep-linked page match.
- **GSAP animations on the landing.** Extended the existing marketing-motion system to the new `.landing-simple` markup: the home hero (`.lp-eyebrow`/`.lp-hero-title`/`.lp-hero-lede`/`.lp-hero-actions`/`.lp-hero-note`) and product-section heads animate in on load, and the point cards (`.lp-points li`) + contact card reveal on scroll via ScrollTrigger. All gated behind the existing `prefers-reduced-motion` check.
- **Mobile auth trim.** The marketing "Welcome back" copy + benefit chips (`.auth-public-copy`) are hidden at ≤960px so phone/tablet users land straight on the login/sign-up card. Desktop is unchanged.
- Bumped `app-version` to `2026-07-06.03-local`.

### 2026-07-06 — Simplified landing + split into MCQ Bank / Courses pages
- Replaced the loud single-scroll landing (two-column MCQ-specimen hero, six feature cards, four-tier pricing table, About timeline) with a calm, simple layout. `renderLanding` now has four sections: a neutral centered Home hero, an **MCQ Bank** section, a **Courses** section, and a trimmed Contact form.
- The Home hero is minimal and centered — `MEDBANK` eyebrow, `Protected courses + a medical MCQ bank.` (the `+` is a teal signature tying the two products together), a one-line lede, and Log in / Sign up. Reuses the existing `#landing-home` full-viewport centering.
- Split the product story into **two dedicated pages**: `MCQ Bank` (route `mcqs`) and `Courses` (route `courses-platform`). Each is both a scroll section on the landing page and a standalone route (deep-link / direct nav), sharing markup via `landingMcqBankSectionHtml()` / `landingCoursesSectionHtml()`. Each has a calm three-card point list and a Create-account CTA.
- Top nav trimmed from Home / Features / Pricing / About / Contact to **Home / MCQ Bank / Courses / Contact**. The old `features` / `pricing` / `about` routes and their render functions are retained (still reachable by direct URL) but are no longer linked in the nav — nothing was deleted, so the change is reversible.
- All new styling is scoped under `.landing-simple` in `styles.css` and uses existing design tokens; the older `.mb-hero` / `.mcq-specimen` / `.feature-showcase` / `.pricing-tier` classes are left in place, now unused by the landing.
- Verified home, both product sections, contact, nav scroll + scroll-spy, and the standalone `#mcqs` page at desktop (1200px) and mobile (375px) with no console errors.
- Bumped `app-version` to `2026-07-06.02-local`.

### 2026-07-06 — Mobile exam-session visual refresh
- Calmed the mobile MCQ exam screen, which read as loud/cramped. Design-only, CSS-plus-one-glyph; no exam logic, scoring, sync, or access behavior touched.
- Replaced the ambiguous struck-through "S" eliminate control (a bordered box top-aligned down the right of every option) with a quiet, vertically-centered strikethrough icon. The control is now near-transparent at rest (`opacity: 0.45`, no border), reveals a subtle background on hover/focus, and turns red only when a choice is actually eliminated. Swapped the `<span>S</span>` glyph for an inline strikethrough SVG in `main.js`.
- Softened the saturated teal question card (`#c4dde5`) to a clean white surface with a hairline border and a subtle shadow, so it stops competing with the blue selected / green correct / red wrong states. Added faint dividers and rounded, padded option rows so each choice reads as its own row and the selected option shows as a clear blue pill (selected tint bumped `0.06 → 0.10`). Dark/comfort theme overrides are unchanged.
- Rounded the quiz-navigation grid cells (`6px → 9px`) for cohesion with the refreshed card.
- Verified at 375px in the preview against the real `styles.css`.
- Bumped `app-version` to `2026-07-06.01-local` (preview/local testing — drop `-local` when shipping to production).

### 2026-07-05 — CSS custom-property alias fix
- Fixed 7 orphan `var()` references in `styles.css` — rules used `--text`, `--border`, `--brand-dark`, `--accent-strong`, `--shadow-tiny`, `--radius-xs`, and `--shadow-medium`, but only the differently-named canonical tokens (`--ink`, `--line`, `--brand-strong`, `--accent`, `--shadow-soft`, `--radius-sm`, `--shadow`) were ever defined. Rules using the orphan names inherited nothing themselves; whatever value showed depended on ancestor inheritance rather than the intended theme-aware token.
- Added the 7 as aliases in `:root` (`--text: var(--ink);`, etc.). Since the canonical tokens are redefined per theme (`body.theme-dark`, `body.theme-comfort`), a single `:root`-level alias resolves correctly in every theme without per-theme duplication.
- Surfaced during a `/design-sync` re-sync (`design-sync` tool's `[TOKENS_MISSING]` validator flagged the 7 names as referenced-but-undefined). Also corrected the sync's `runtimeFontPrefixes` config, which still listed the long-removed "Bricolage Grotesque" instead of the current "Source Sans 3" + "Inter".
- Bumped the production `app-version` to `2026-07-05.01`.

### 2026-07-01 — Approval no longer reverts to unapproved

- Fixed the bug where approving a user could silently revert to "pending" a moment later, forcing a re-approval. The cause was a race in `hydrateRelationalProfiles()`: it snapshots the local users and the server `profiles` rows when it *starts*, then does slow paged reads. If an admin approved (or changed access) while those reads were in flight, the hydration saved its now-stale snapshot back over the fresh change — and the existing "prefer recent local data" guard made it worse by locking in the stale `approved=false`.
- Added `overlayConcurrentAdminUserWrites()`: right before a profile hydration saves, if an admin-scoped user write landed *after* the hydration began reading (detected via `relationalSync.lastUserLocalWriteAt`, which only admin approve/suspend/access writes stamp), the freshly-written `isApproved` / `approvedAt` / `approvedBy` / `mcqAccessEnabled` / `coursesAccessEnabled` / enrollment fields are overlaid onto the hydration result so the admin action wins. The hydration's own `server_backfill` writes do not stamp that timestamp, so normal hydration is unaffected.
- No change to the approve action's own sync sequence (enrollment sync → DB approval → auth-access sync); that ordering is required for RLS. The reported "syncing takes a while" is inherent to those sequential round-trips, but the approval now sticks instead of bouncing back.
- Bumped the production `app-version` to `2026-07-01.05`.

### 2026-07-01 — CSP connect-src sourcemap fix

- Silenced the repeated `Refused to connect to 'https://cdn.jsdelivr.net/sm/....map'` CSP console errors. When DevTools is open the browser tries to fetch the sourcemaps for the CDN libraries (Lucide / GSAP / supabase-js) from jsDelivr's `/sm/` sourcemap service, but `connect-src` only allowed `self` + Supabase, so every fetch was blocked and logged.
- Added `https://cdn.jsdelivr.net` and `https://unpkg.com` to the CSP `connect-src` directive in `index.html`. These hosts are already trusted in `script-src`, so this only permits sourcemap/companion fetches from the same script CDNs — no new origin exposure.
- Bumped the production `app-version` to `2026-07-01.04`.

### 2026-07-01 — Marketing "Answer Key" redesign

- Gave the public landing / features / pricing routes a distinct visual identity built around the product's own world: a hero **MCQ specimen card** (a clinical question with A–E options, the correct one resolved with a check and a sliver of explanation) as the signature element that embodies MedBank's differentiator.
- Replaced the decorative 01–06 feature numbering with meaningful mono "exam section" codes (`MCQ / Video / Blocks / Review / Devices / Admin`) and reworked pricing into a 4-tier table with tabular figures plus a quiet `Storage / Wallet / Money-back` billing-notes bar.
- One restrained motion moment: the specimen's correct answer + explanation reveal once on load, gated by `prefers-reduced-motion`. All colours derive from existing theme tokens (`--brand`, `--accent`, `--text`, surfaces) so light/dark/comfort stay coherent; the new CSS is additive and scoped to the marketing routes.
- Also carried the earlier landing/pricing repositioning + active-student pricing content. Marketing/display only — no billing or Stripe wiring exists or was added; access remains approval-based.
- Bumped the production `app-version` to `2026-07-01.03`.

### 2026-07-01 — Question sync 409 cleanup

- Fixed a relational question sync 409 where stale local `dbId` values could make the browser try to update a Supabase `questions.id` that already had `question_choices` references.
- Question sync now always refreshes the server `external_id` → `id` map before upserting question rows, keeping Supabase as the source of truth and preventing local cache drift from changing primary keys.
- Bumped the production `app-version` to `2026-07-01.02`.

### 2026-07-01 — Production hardening and auth cleanup

- Removed the hardcoded forced-admin email promotion path from frontend profile bootstrapping/admin controls and added the canonical Supabase migration that keeps new signups as unapproved students unless `profiles.role` is changed server-side.
- Tightened Edge Function CORS handling so admin/agent/video functions no longer emit `Access-Control-Allow-Origin: *` and always vary by origin when reflecting an allowed origin.
- Added a GitHub Pages meta Content-Security-Policy with matching inline-script hashes, plus Apple OAuth buttons that reuse the existing Supabase OAuth redirect flow.
- Bumped the production `app-version` to `2026-07-01.01`.

### 2026-06-30 — Landing/pricing repositioning (course platform + MCQ + active-student pricing)

- Rewrote the landing hero and Features sections (`renderLanding`/`renderFeatures`) to lead with secure medical course streaming while positioning the integrated, course-aligned MCQ bank as MedBank's unique differentiator versus pure-LMS competitors.
- Replaced the placeholder Student/Faculty/Department pricing with a pay-per-active-student model (15 / 5 / 4 / 3 EGP per active student/month across 1–100, 101–500, 501–1,000, 1,001+ tiers), plus storage (80 EGP/GB one-time, volume discount, free at 1,000+ students), wallet billing, and 14-day money-back notes — in both the landing `#landing-pricing` section and the standalone `renderPricing` route. Marketing copy only; no billing/Stripe wiring exists or was added.
- Bumped the local preview `app-version` to `2026-06-30.05-local` before the production hardening update moved it to `2026-07-01.01`.

### 2026-06-30 — Admin create authorization validator fix

- Fixed the `admin-create-user` Edge Function UUID validator so real Supabase Auth IDs pass the acting-admin authorization check instead of returning "Unauthorized."
- Bumped the local preview `app-version` to `2026-06-30.04`.

### 2026-06-30 — Admin-created user cloud login fix

- Added the canonical `admin-create-user` Supabase Edge Function so admin-created accounts are created in Supabase Auth before appearing as added in the dashboard.
- Changed the Admin Users "Add user" flow to call the cloud creation endpoint for signed-in Supabase admins, preventing local-only accounts that cannot log in.
- Allowed the same form to repair a local-only duplicate by re-adding the same email after cloud sync is healthy.
- Retried account creation after refreshing a stale admin session when Supabase returns an unauthorized response.
- Kept the existing profile/enrollment sync after account creation so student course assignments still flow through the relational sync path.
- Bumped the local preview `app-version` to `2026-06-30.03`.

### 2026-06-30 — Legal page content source and public privacy URL

- Added canonical Markdown copy for Privacy Policy, Terms of Service, Support Policy, and Data Deletion Instructions under `docs/legal/`.
- Added a standalone public `privacy.html` page for Apple App Store Connect and Google Play Console at `https://youssef256d.github.io/o6u-medbank-app/privacy.html`.
- Added the privacy page to `sitemap.xml`.
- Covered MedBank's actual static GitHub Pages + hosted Supabase architecture, optional Google sign-in, Cloudflare Stream course video flow, admin/audit workflows, and 20-day previous-test retention.
- Left app routing and design sync generation unchanged so the legal pages can be wired into the sync layer separately.

### 2026-06-29 — Previous tests 20-day retention

- Added a hosted Supabase retention helper, write guard, and cron job for `test_history_entries`, keeping only the last 20 days of previous-test history.
- Pruned matching `mcq_sessions` app-state backups so deleted old tests do not rehydrate into student dashboards.
- Blocked stale open tabs from re-inserting previous-test rows older than the 20-day retention window.
- Added a Previous Tests warning that older test history is automatically deleted, matched local cache filtering to the 20-day window, and bumped the local preview `app-version` to `2026-06-29.09-local`.

### 2026-06-29 — Cloud status pending-count cleanup

- Stopped counting session recovery/app-state backup writes as extra user-visible cloud changes while keeping the backup sync active.
- Avoided double-counting dirty session state once a relational session-history write is already queued.
- Stopped re-queueing completed test-history sessions that already have Supabase `dbId`s; Aside confirmed the stuck live tab had 69 already-synced `mcq_sessions` in the pending relational payload.
- Bumped the local preview `app-version` to `2026-06-29.08-local`.

### 2026-06-29 — Student question catalog cache refresh

- Published a cloud student-refresh signal for the repaired question bank so open tabs pull `mcq_questions` again.
- Added a one-time student question-catalog refresh marker so browsers with the old local bank force a fresh Supabase question read after the full question repair.
- Made the forced catalog refresh participate in the automatic student refresh check, removed the old 500-question Create Test cap, and bumped the local preview `app-version` to `2026-06-29.07-local`.

### 2026-06-29 — Full question usability repair and fade cleanup

- Restored/repaired hosted Supabase question data so all 3,024 stored questions are published and usable, including all 572 Gynecology questions.
- Rebuilt missing/empty answer choices from the preserved `g:mcq_questions` backup instead of inventing MCQ content.
- Fixed interrupted route animations that could leave the dashboard faded during/after student refreshes.
- Bumped the local preview `app-version` to `2026-06-29.05-local`.

### 2026-06-29 — Student refresh button reliability

- Centralized the student cloud refresh button wiring so dashboard, analytics, and create-test loading/error states all run the same targeted refresh action.
- Fixed create-test loading/error refresh buttons that could render without a click handler while content access or question hydration was still recovering.
- Added safe question-choice indexes to the admin question-count migration so choice existence/correct-answer checks and choice hydration use indexed lookups.
- Bumped the local preview `app-version` to `2026-06-29.04-local`.

### 2026-06-29 — Admin/student Supabase sync count reliability

- Added a database-backed admin question-count summary RPC and frontend fallback so dashboard/course counts no longer depend on partially hydrated question rows.
- Made admin refresh update lightweight profile/course/notification data and fresh question totals without loading the full question bank unless the Questions/Bulk Import screens need row data.
- Added admin dashboard question visibility/usability totals by status/course, including published-but-unusable counts for data-quality monitoring.
- Bumped the local preview `app-version` to `2026-06-29.03-local`.

### 2026-06-29 — Gynecology topic alias filter fix

- Canonicalized stale Gynecology topic aliases in client-side matching so `Gynecological endocrinology` maps to `Gynecologic Endocrinology` and `Female genital infection` maps to `Female Genital Infections`.
- Deduped create-test topic options by normalized topic key, preferring topic names that actually appear on published usable questions.
- Bumped the local preview `app-version` to `2026-06-29.02-local`.

### 2026-06-29 — Faster student Supabase sync

- Split student refresh into a critical first pass and a background non-critical pass so login/page-load routes stop waiting on notifications, session-history hydration, and legacy app-state reads after the course/question catalog is ready.
- Parallelized the critical student course/profile/question reads so the question catalog no longer waits for course/topic and profile hydration to finish first.
- Increased the Supabase question catalog page size from 500 to 1000 rows to reduce round trips for large course banks and admin question hydration.
- Kept manual/full refresh paths intact and bumped the local preview `app-version` to `2026-06-29.01-local`.

### 2026-06-29 — MCQ question visibility data repair

- Added and applied a hosted Supabase migration to clean up MCQ rows that admins could see but students could not receive in generated tests.
- Removed invalid duplicate published question rows when a usable same-stem copy already existed in the same course.
- Moved remaining published rows with missing answer choices or missing correct-answer flags back to draft so they no longer appear published while being silently excluded from student blocks.
- Merged duplicate Gynecology topic labels such as Basic/General Gynecology, Female Genital Infections, and Gynecologic Endocrinology.
- Verified the live database now has zero published questions across all courses with unusable choice/correct-answer data and zero case/spacing duplicate topic-name groups.

### 2026-06-28 — Student dashboard icon refresh

- Added Lucide icons via the static bootstrap CDN fallback chain for cleaner student dashboard iconography.
- Swapped the dashboard stat/action icons to Lucide targets, timers, list checks, database, and action symbols while keeping inline SVG fallbacks if the CDN fails.
- Bumped the local preview `app-version` to `2026-06-28.12-local`.

### 2026-06-28 — Public hero scale cleanup

- Reduced public marketing hero heading sizes across landing, features, pricing, about, and contact so the headers no longer dominate the viewport.
- Removed the landing login/create-account container card while keeping the buttons and helper text visible.
- Bumped the local preview `app-version` to `2026-06-28.10-local`.

### 2026-06-28 — Public-only full-frame shell

- Scoped the edge-to-edge shell and flattened top-level panel to public marketing routes only (`landing`, `features`, `pricing`, `about`, `contact`).
- Restored logged-in/private pages to the centered card-style app shell while keeping admin/session width exceptions intact.
- Restricted GSAP route item and scroll reveal targets to public marketing routes so inner app cards no longer appear while scrolling.
- Bumped the local preview `app-version` to `2026-06-28.08-local`.

### 2026-06-28 — Home and auth page simplification

- Simplified the landing route after visual review: shorter headline, less competing mockup content, centered copy, and a stronger login/create-account call-to-action card.
- Rebuilt login, signup, Google onboarding, and forgot-password routes with a two-column public auth layout, clearer form card, stronger primary submit buttons, and responsive mobile stacking.
- Added the new auth/landing elements to GSAP route reveal targets and bumped the local preview `app-version` to `2026-06-28.06-local`.

### 2026-06-28 — Public page visual polish

- Added three static SVG About illustrations for study workspace, review flow, and progress analytics so the About route is less text-heavy without adding runtime dependencies.
- Reworked the landing route into a richer marketing hero with a simulated MCQ/review preview and proof cards.
- Rebuilt Pricing and Contact as polished marketing pages with plan cards, process cards, contact method cards, a support form, and FAQ tiles.
- Extended GSAP marketing-page animation hooks to the new About visual cards plus landing, pricing, and contact cards while keeping reduced-motion behavior intact.
- Added the new About SVGs to the service-worker precache and bumped the local preview `app-version` to `2026-06-28.05-local`.

### 2026-06-28 — Public About and Features refresh

- Rebuilt the Features route with a polished marketing hero, feature highlight cards, and concise copy for focused blocks, exam rhythm, review, analytics, and admin workflows.
- Rebuilt the About route with richer MedBank positioning, an "Our start" vertical story timeline, milestone labels, and principle cards.
- Added GSAP-specific marketing page motion for hero text, feature cards, and the About timeline while preserving reduced-motion behavior and CSS fallback layout.
- Bumped the local preview `app-version` to `2026-06-28.04-local`.

### 2026-06-28 — MedBank identity refresh

- Renamed the public-facing product identity from the previous university-branded name to MedBank across page titles, metadata, navigation, landing copy, admin/report labels, docs, package metadata, and static cache labels.
- Added new MedBank social/brand logo assets and pointed Open Graph, Twitter, service-worker precache, and landing logo references at the new asset.
- Kept the current GitHub Pages URL path unchanged because the deployed repository is still served from `/o6u-medbank-app/`.
- Bumped the local preview `app-version` to `2026-06-28.03-local`.

### 2026-06-28 — Typography refresh

- Replaced the playful Bricolage Grotesque heading face with Geist for a cleaner, more premium medical-study interface.
- Loaded 400/500/600/700 weights for Geist and Inter so headings, buttons, stats, and MCQ reading surfaces render without browser-synthesized weights.
- Kept Inter as the body/MCQ reading font and bumped `index.html` `app-version` to `2026-06-28.01` so static clients fetch the updated typography.

### 2026-06-27 — Student content loading speed

- Stopped the student dashboard from staying on the "Checking Your Course Bank" loading panel while the first question-bank refresh is still running.
- Let create-test and analytics skip blocking only when usable cached/local course questions already exist, preserving their first-load safety.
- Kept the Supabase refresh running in the background and showed the dashboard question-bank stat as syncing until questions arrive.
- Bumped `index.html` `app-version` to `2026-06-27.03` so static clients fetch the updated student readiness logic.

### 2026-06-27 — Custom font system

- Swapped the static SPA font loading from a CSS `@import` to document-head Google Fonts links with preconnects, `font-display=swap`, and only Bricolage Grotesque 500/700 plus Inter 400/500.
- Added centralized `--font-heading` and `--font-body` variables, kept the older font variables as aliases, and routed headings, UI labels, timers, metrics, MCQ stems, options, and explanations through those variables.
- Bumped `index.html` `app-version` to `2026-06-27.02` so installed/PWA clients fetch the updated shell and stylesheet.

### 2026-06-27 — GSAP animation runtime

- Installed the official GSAP agent skills into the workspace and added GSAP/ScrollTrigger CDN loading through `bootstrap.js` so the static GitHub Pages app can use GSAP without a build step.
- Added GSAP-powered route intro timelines, card hover motion, and scroll reveal hooks with CSS fallbacks and `prefers-reduced-motion` support.
- Bumped `index.html` `app-version` to `2026-06-27.01` so static clients fetch the updated scripts/styles.

### 2026-06-22 — Admin user create refresh fix

- Preserved recently entered admin-side user fields during the immediate Supabase profile refresh, preventing stale/partial profile rows from wiping name, role, phone, approval, or enrollment details right after adding a user.
- Added a safe debug log for this merge decision and bumped `index.html` `app-version` to `2026-06-22.03` so static clients fetch the corrected script.

### 2026-06-22 — Mobile responsiveness polish

- Added phone-only CSS refinements for the MCQ solving view so answer controls keep larger tap targets without changing the desktop exam layout.
- Added a mobile scroll fade to the admin sidebar navigation to make the horizontal tab rail clearer on very narrow screens.
- Bumped `index.html` `app-version` to `2026-06-22.02` so static clients fetch the updated stylesheet.
- Verified public auth, student dashboard, courses, lesson placeholder, MCQ session/review, profile, and admin users/dashboard at phone widths with Playwright.

### 2026-06-22 — Student content access reliability

- Made post-auth student warmup wait for the first Supabase profile/enrollment/question refresh before rendering empty dashboard/create-test/analytics states.
- Added explicit student question-read status (`idle`/`loading`/`success`/`error`) so query failures and still-loading states no longer look like zero questions.
- Added safe access-decision diagnostics with row counts/status only; question text, answers, tokens, and secrets are not logged.
- Wired Courses platform enrollment mutations to the existing student refresh signal so admin enrollment changes prompt quick student-side course reloads.
- Bumped `index.html` `app-version` to force static clients onto the updated served files.

### 2026-06-18 — Safety & tooling pass (no behavior change to the live site)

A multi-part hardening/cleanup pass. **No served file changed behaviorally and
the live deploy model is unchanged.** Everything here is reversible.

#### Security: innerHTML / XSS escaping audit
- Enumerated all 60 `.innerHTML` assignments in `main.js` and every `${...}`
  interpolation into HTML element, attribute, `href=`/`src=`/`style=`/`data-`
  contexts.
- **Result: verified clean — no patches were needed.** The existing
  `escapeHtml()` helper (used 525×) provides consistent escaping.
- The single field that appeared unescaped, `choice.id` at the session/review
  render sites, was traced through the full data flow and confirmed safe:
  `normalizeQuestionChoiceLabel` whitelists choice ids to exactly
  `A`–`E` before any render path, discarding all other values.
- No fabricated patches were added to `main.js`. The escaping discipline already
  in place is sound.

#### Build tooling (optional — not wired into the deploy)
- Added `package.json` with `devDependencies`: `esbuild`, `eslint`; scripts
  `build`, `build:minify`, `lint`.
- Added `build/esbuild.config.js`: reads committed `main.js`/`bootstrap.js`,
  emits optional output to `dist/` with non-colliding names (`*.built.js` by
  default, `*.min.js` via `build:minify`).
- Added `eslint.config.cjs` with a conservative correctness/security config.
- `dist/` is gitignored. The committed, un-minified `main.js` remains the served
  source of truth. Flipping the deploy to serve built output is a future,
  explicit decision.

#### CI
- Extended `.github/workflows/validate-changes.yml` to run `npm ci`,
  `npm run lint`, and `npm run build` alongside the existing `node --check` and
  file-existence checks. Keeps the optional build pipeline healthy without
  changing what GitHub Pages deploys.

#### Admin endpoint deprecation
- Marked the `/api` Node serverless layer (`api/admin-delete-user.js`,
  `api/admin-set-user-access.js`, `api/admin-set-user-password.js`,
  `api/_supabase.js`) as `@deprecated` with headers pointing to the canonical
  Supabase Edge Functions. Files retained for the optional Vercel/Netlify
  hosting path. In the current GitHub Pages deploy the frontend always uses the
  Edge Functions (`serverApiBaseUrl` is empty in `supabase.config.js`), so this
  changes nothing at runtime.
- Added a "Canonical admin endpoints" note to `README.md`.

#### Schema source-of-truth clarification
- Added non-authoritative banner comments to root `schema.sql` and
  `database/schema.sql` clarifying they are historical snapshots and that
  `supabase/migrations/` is canonical. No SQL content changed.

#### Documentation
- Created `AGENTS.md` — cross-tool instruction file (Codex, Antigravity, Zcode,
  Claude, Cursor, Windsurf) covering project rules, codebase layout, the build
  pipeline, schema authority, and a refactor log.
- Created this `CHANGELOG.md`.
