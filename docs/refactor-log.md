# MedBank refactor log (most recent first)

Moved from `AGENTS.md` §7 on 2026-10-03 so it is no longer loaded into every agent session. Add new entries at the top. Before editing an area, search this file for the function, table, or file you are touching — many entries hold load-bearing "do not" warnings.

### 2026-12-12 — ER Shift removed everywhere
Owner decision. Medbank-App removed the game and applied
`20261212160000_remove_er_shift` to production (copied here, since this repo
owns the history): the `er_*` tables, `user_er_shift_access`, every ER
function, `organizations.er_shift_enabled` and the `er_shift_everyone` flag
are gone. Removed here: `ER_SHIFT_EVERYONE_FEATURE_KEY`, the
`erShiftEveryone*` state, `loadErShiftEveryoneFlag` and its hydrate call, and
`er-cases` from `ADMIN_DATA_PAGES` / `ADMIN_SUPER_ONLY_PAGES`.
`profiles.training_stage` and `TRAINING_STAGES` stay: the stage outlived the
game. Older entries below that mention ER Shift describe code that no
longer exists.

### 2026-12-11 — Website admin removed; medbank-admin is the only admin
Owner decision: one admin, the app's admin web build at
`https://medbank-admin.pages.dev/` (Medbank-App, `ADMIN_WEB_ONLY=true`). An
audit of all 20 website admin pages and every Supabase call found everything
already there except moving one course to another device, added to the app
first (Medbank-App PR #67).
- `render()`'s `admin` case now draws `renderAdminMoved()`; `wireAdminMoved()`
  sends an admin to `MEDBANK_ADMIN_URL`. The `admin` route stays known so old
  links land somewhere. Post-sign-in still routes admins to `admin`, which
  forwards them. `#admin-link` removed from `index.html`.
- `renderAdmin`/`wireAdmin` and every top-level declaration no longer
  reachable from what remains were deleted mechanically (reachability over
  identifier references from every non-declaration statement and every name
  the other served files mention): 752 declarations, about 26,000 lines.
  Admin-role branches inside shared code (sync, sign-in) were left alone —
  they are harmless and an admin never stays on the site.
- `admin-parity.js` deleted (bootstrap, `sw.js` precache, deploy build, lint
  script updated). CSS rules whose selectors need an `admin` class or id no
  served file uses were removed (1,459 selectors, about 6,700 lines).
- Tests that covered only admin pages were deleted; mixed files keep their
  student tests.
- **Do not delete `supabase/functions`**: medbank-admin calls
  `admin-create-user`, `admin-delete-user`, `admin-set-user-access`,
  `admin-set-user-password`, `admin-update-user-email`,
  `cloudflare-stream-token`, `cloudflare-stream-tus-upload` and
  `send-push-notification` from here. Migrations also stay here.

### 2026-12-06 — Admin parity with the app (`admin-parity.js`)
- New support script `admin-parity.js` (loaded by `bootstrap.js`, listed in
  `sw.js`, `package.json` lint and `build/deploy-build.js`) holds the pages
  ported from the app's admin: Payments (`course_term_reports`,
  `admin_record_course_term_payment`, `admin_set_course_term_discount`,
  `admin_delete_course_term_payment`, `admin_review_course_term_payment_proof`,
  `course_billing_settings`), Payment links (`admin_payment_links_overview`;
  `apBuildOverview` must stay in step with the app's
  `PaymentLinksOverview` — `tests/admin-parity.test.js` ports its tests),
  the course money card (`get_course_sales_mode`, `admin_set_course_sales_mode`,
  `course_billing_overrides`, `admin_preview_course_term`,
  `admin_end_course_term`), Hospitals (`hospitals`,
  `admin_list_unlisted_hospitals`, `admin_link_unlisted_hospital`), the ER
  Shift access dialog (`user_er_shift_access`) and the coupon PDF.
- Pages paint themselves into `[data-…-body]` like the device-limit page and
  use their own `<dialog>` (`apModal`); `[hidden]` is forced with
  `!important` because `.ap-modal label` sets `display:flex`.
- `NAMED_SERVER_ERRORS` in `getErrorMessage` mirrors the app's
  `friendlyErrorText` for names a person can hit; add a line for each new one.
- Student results send `p_university_id` (`getAdminResultsFilterParams`);
  `getAdminResultsUniversityOptions` keeps menus to `mcq_bank_available`
  universities plus the one already picked.
- Course save sends `watermark_moving` only when its switch is rendered.

### 2026-12-03 — Notification audiences: university and organization
- `external_id` prefixes `university:<uuid>::<base>` and
  `organization:<uuid>::<base>` (`NOTIFICATION_GROUP_EXTERNAL_ID_PATTERN`,
  `buildNotificationExternalId`, `parseNotificationExternalIdMetadata`,
  `targetGroupId` on the normalized record). The app writes the same prefix
  (Medbank-App `notification_audience.dart`); change both together.
- Unlike `yearN::`, these are enforced by the server: migration
  `20261203100000_notification_university_org_audience` adds
  `private.notification_audience_allows` to `notifications_select` and to
  `pending_push_targets` / `claim_pending_push_targets`. The
  `send-push-notification` copy in this repo is stale and was not changed —
  the deployed one (Flutter repo) reads its audience from the claim RPC.
- The composer loads universities (`ensureUniversitiesLoaded`) and
  organizations (`loadAdminOrganizations`) on the Notifications page and
  re-renders with `refreshAdminNotificationsView`.

### 2026-11-20 — Admin ER Shift cases page (`er_cases`)
- `renderAdminErCasesSection` / `wireAdminErCases` and the `adminErCasesPage`
  object in `main.js`; page id `er-cases`, super-admin only
  (`ADMIN_SUPER_ONLY_PAGES`), sidebar group "ER Shift". Writes go straight to
  `public.er_cases` (RLS: admins write). Same flow and rules as the app's
  Admin → ER Shift cases.
- `validateErCase` must stay in step with the app's `ErCaseValidator`
  (Medbank-App `lib/features/er_shift/domain/er_case_validator.dart`), and
  `ER_CASE_PATIENT_IMAGES` with the app's `ErArtwork` patient pictures.
  `tests/admin-er-cases.test.js` runs it on a copy of the app's guided case.
- The prompt's example is read live from the guided case row, so it never
  goes stale.

### 2026-11-19 — Admin Stage picker for medicine graduates (`profiles.training_stage`)
- Added `TRAINING_STAGES`, `normalizeTrainingStage`, `getTrainingStageLabel`,
  `readProfileTrainingStageFields`, `renderAdminUserTrainingStageField`, and
  `saveAdminUserTrainingStage` in `main.js`.
- Admin **Users → Edit details** renders `#admin-user-edit-stage`
  (`data-action="set-user-training-stage"`, intentionally without `data-field` so
  it stays outside the enrollment draft) for `student` accounts with
  `college === "medicine"`.
- Picking a stage writes directly to `profiles.training_stage` with
  `runWithTimeoutResult` and `beginAdminUserMutation`/`endAdminUserMutation`;
  when the DB trigger (`trg_profiles_ab_training_stage`) moves the graduate to
  the program's last term, `saveAdminUserTrainingStage` refreshes
  `user_course_enrollments`, updates the local cache via `saveLocalOnly` (plus
  `clearPendingEnrollmentScopeOverride` and `lastUserLocalWriteAt`), and syncs
  any open enrollment draft's `academicYear`/`academicSemester` so edited
  name/phone fields are kept without snapping the term back on Save.
- Added `training_stage` to all full `profiles` selects,
  `loadAdminUserUniversityIntoDialog`, `saveOwnUniversityCollege`, and
  `overlayConcurrentAdminUserWrites`.
- Allowlisted `20261119120000` (`er_shift`) and `20261120090000`
  (`er_shift_graduates`) in `supabase/migration-drift-allowlist.json`.
- Tests: `tests/admin-training-stage.test.js` and `tests/auto-mcq-access.test.js`.

### 2026-11-17 — Reported questions hidden until reviewed
- Migration `20261117130000_hide_reported_questions`: `report_question` drafts a
  published question on report and records it in `private.question_report_holds`;
  `admin_close_question_reports` republishes held drafts and drops the hold;
  trigger `trg_question_reports_release_hold` does the same when the last open
  report is withdrawn. **Do not** republish drafts that have no hold — those
  were drafted by an admin on purpose.
- `report_question` still lets a student edit their own open report on a held
  (draft) question.
- Admin list: `renderAdminQuestionReportGroups` / `renderAdminQuestionReportRow`
  replace the card list; queue loads 200 rows (the RPC max).

### 2026-11-16 — MCQ admin works on any college (college picker)
- `getWebsiteMcqProgramId()` is now role-aware: an admin gets the college picked
  on MCQ Subjects / Questions / Bulk Import (`medbank_admin_mcq_program` in
  localStorage, stored only for a non-default college), a student gets their
  own university + college, anyone else gets October 6 University · Medicine
  (`getDefaultWebsiteMcqProgramId()`, the old lookup).
- **Do not** let one college's cached name-based data reach another:
  `medbank_mcq_local_program_id` records which college the local curriculum,
  topics and questions belong to. Every MCQ write path calls
  `resolveWebsiteMcqProgramScope({ forWrite: true })`, which throws when it
  differs. `hydrateRelationalCoursesAndTopics` drops cached questions when the
  college changed. `switchAdminMcqProgram` flushes pending writes first and
  reverts the pick if the new college fails to load.
- **Do not** fill an empty term with `DEFAULT_MEDBANK_CURRICULUM` outside the
  default college: `normalizeCurriculum` reads `getMcqCurriculumShape()` (the
  college's years/semesters, `useDefaults` only for the default college). The
  admin backup restore and the app_state backup merge are skipped for any
  other college — an empty new college looks exactly like a wiped database.
- `sanitizeAcademicYear`/`Semester` allow 1..7 / 1..3 (the DB's range).
- MCQ Subjects: year/semester lists follow the college, "Copy to another
  college" (`admin_copy_mcq_subject`), and a "Switched-off subjects" list with
  Turn on (copies start switched off).
- Tests: `tests/admin-mcq-program.test.js`; `tests/admin-backup-restore.test.js`
  covers the non-default college.

### 2026-11-16 — Fix: undefined `RELATIONAL_SYNC_TIMEOUT_MS`
- The college lookup threw a ReferenceError before sending a request, so every
  admin MCQ load/save failed with "Could not confirm the MCQ college". Test
  sandboxes must not define names main.js lacks; run eslint with `no-undef`
  when adding globals.

### 2026-11-16 — Multi-program MCQ eligibility (`university_colleges`) & O6U Medicine curriculum scoping
- Backend migration `../Medbank-App/supabase/migrations/20261116090000_mcq_programs.sql`
  introduces `public.university_colleges` (`university_id`, `college_key`, `name`,
  `name_ar`, `years_count` 1..7, `semesters_per_year` 1..3, `mcq_bank_available`,
  `is_active`, `sort_order`), scopes `public.courses` via `program_id` with new
  unique key `(program_id, course_name, academic_year, academic_semester)`, and
  adds RPCs `get_signup_programs()` and `get_signup_course_catalog(p_program_id)`.
- Added cached `getWebsiteMcqProgramId()` in `main.js` to resolve the October 6
  University + `medicine` program id and `resolveProgramIdForUniversityCollege()`
  to resolve any student's `(university_id, college)` program id (both returning
  `null` and marking `universityCollegesTableMissing` on `42P01`/`PGRST205` so
  old backends continue working unchanged). Admin, curriculum sync, import,
  analytics, universal locks, and admin result course-name lookups stay scoped
  to O6U Medicine via `getWebsiteMcqProgramId()`. Student-side enrollment and
  session-history sync (`syncUserCourseEnrollmentsToRelational`,
  `syncSessionsToRelational`) resolve each student's own program via
  `resolveProgramIdForUniversityCollege()` (and `user_course_enrollments`
  fallback in `syncSessionsToRelational`) rather than pinning students to O6U
  Medicine. `syncCoursesTopicsToRelational` attaches `program_id` and uses
  `onConflict: "program_id,course_name,academic_year,academic_semester"` when
  `programId` is resolved.
- Updated `universities-utils.js` and onboarding/admin helpers (`normalizeCollege`
  pattern `^[a-z][a-z0-9_]{1,39}$`, `getCollegeLabel`, program-level
  `resolveMcqEligibility`, `formatMcqIneligibleNote`, `getProgramTermBounds`,
  `validateUniversityCollegeDraft`).
- Sign-up and Complete Profile now load programs via `get_signup_programs()`,
  adapt Year (1..7) and Semester (1..3) pickers/validation to the chosen program,
  clear out-of-range terms when switching colleges, and pass `p_program_id` +
  bounds into `refreshSignupCourseCatalog`. Admin → Users filters, Add user, Edit
  user, and the user University dialog use dynamic program terms and colleges.
- Admin → Universities now renders a per-university Colleges list with Add, Edit,
  Shown/Hidden toggle, and MCQ Bank toggle (showing server error text on failure;
  no Delete action).

### 2026-11-14 — Migration files caught up with the hosted ledger
- `20261027130000_shared_test_write_rpcs` and `20261027140000_server_side_grading`
  (+ their rollbacks) were live but only on the unmerged branches
  `claude/shared-test-rpcs` and `claude/adoring-feynman-cf55c5`. Only the
  migration and rollback files were copied to `main`; those branches'
  `main.js` changes are still unmerged and not shipped. Every object the two
  files create was checked present in production first.
- Also committed `20261111020211`, `20261111225508` and `20261113010000`
  (applied 2026-11-11..13, see the 2026-11-12 entry). `20261113015500` is the
  same SQL applied a second time from the Flutter repo and stays allowlisted.
- `check-migration-drift.mjs --ledger` passed against all 160 hosted versions.

### 2026-11-14 — Admin: Student results → Weekly winners
- New `winners` tab in `ADMIN_RESULTS_TABS` (and its own sidebar entry under
  People, `resultsTab: "winners"`). `getAdminResultsSidebarTab` decides which
  of the three Student-results sidebar entries is active; use it rather than
  comparing to `"leaderboard"` when adding another tab with its own entry.
- `renderAdminResultsWinners` calls `admin_get_mcq_weekly_winners` (top 3 +
  ties per university + year, finished weeks only, 26 weeks) and groups rows
  into week cards. A name opens the student; Back returns to the tab.
- The switch on top writes app_state `g:weekly_winner_notifications`
  (`{enabled: bool}`), the same row the app's Admin → Leaderboard → Winners
  uses. Restrictive RLS lets only an admin write it, and the payload must
  carry a boolean `enabled`. A missing row means on.
- Both RPC and switch come from the Flutter repo's migrations
  `20261114200000_admin_leaderboard_weeks` and
  `20261115000000_mcq_weekly_winner_notifications` (applied 2026-11-14).
  The second also schedules pg_cron `mcq-weekly-winner-notifications`
  (Fridays 21:05 and 22:05 UTC), which sends the prize notifications.

### 2026-11-12 — Reverted experimental MCQ reliability changes
- At the user’s request, restored the Flutter implementation that preceded the
  exam draft/finalization work. Earlier Creator Studio changes were preserved.
- Production migration `20261111225508_rollback_atomic_test_finalization` removes
  only the additive `20261111020211` functions, trigger and empty private result
  table. Existing attempts, responses, history and legacy RPCs are preserved;
  the legacy RPC definitions were verified unchanged after rollback.
- Removed this work’s empty `medbank-staging` preview branch and GitHub staging
  environment. Both applied migration files remain as deployment history.

### 2026-11-09 — Slim old test history (approved; migration not applied)
- `20261109120000_slim_old_history_snapshots` (+ rollback):
  `private.slim_question_snapshot(jsonb)` and procedure
  `private.run_history_slimming(max_rows, batch, min_age)`, cron
  `slim-old-history-snapshots` at 04:23 UTC (2,000 rows a night, batches of
  200 with a commit each). Tests completed more than 30 days ago keep, per
  question: ids, course/topic names, status, difficulty, `correct` and the
  choice labels; stem, choice text, explanation and images are dropped. The
  row gets `payload.snapshotsSlimmedAt` and a new `updated_at`.
  `test_history_answers` is rebuilt by its trigger and comes out identical
  (it reads only `dbId`, course/topic and `correct`). **Not applied.**
- Website: a snapshot without `stem` is slim. `getQuestionSnapshotFromSession`
  expands it through `expandSlimQuestionSnapshot` (live text, the snapshot's
  own answer key, or a "removed from the bank" placeholder with
  `removedFromBank: true`). `mergeSessionQuestionSnapshots` keeps slim
  snapshots and `ensureSessionQuestionSnapshots` never refills them, so a row
  never grows back. Hydrated rows have a `dbId` and are never re-uploaded.
  Tests: `tests/history-slim-snapshots.test.js`.
- App side shipped earlier (Medbank-App `da3a966`).

### 2026-11-09 — Admin: move one course to another device
Served files: `main.js`, `index.html` (app-version `2026-11-09.01`).
- Users → Devices: every paid course on a device (or a released device) now
  has its own "Move" control (`moveAdminUserCourseToDevice`). "Move all
  courses" stays, shown only when the device has two or more courses.
- No migration. It reuses existing People-admin writes: `admin_bind_course_device`
  with `p_replace: false` adds the target device, then a delete of that one
  `course_device_bindings` row removes the source device. **Do not use
  `p_replace: true` here** — a course can sit on several devices and that
  would strip all of them. If the delete fails the course is left on both
  devices, never on none.

### 2026-10-31 — MCQ leaderboard (students and admins)
Served files: `main.js`, `index.html`, `styles.css` (app-version `2026-10-31.01`).
- Ported from the Flutter app. Points live in the database: one per question
  a student gets right for the first time (`mcq_correct_answers`, filled by a
  trigger on `test_responses`). Migrations `20261031150000_mcq_leaderboard`
  and `20261031170000_admin_mcq_leaderboard` live in the **Flutter repo** and
  are applied; they are in `supabase/migration-drift-allowlist.json`.
- Student dashboard: "Class leaderboard" (`renderDashboardLeaderboard`,
  `get_mcq_leaderboard`, top 10 plus the student's own row), This week / All
  time, and "Show my name to classmates" (`set_my_leaderboard_hidden`). An
  empty answer means no class (no MCQ access, no university/year), and the
  section is not shown.
- Admin: a **Leaderboard** tab in Student results
  (`renderAdminResultsLeaderboard`, `admin_get_mcq_leaderboard`), also its own
  sidebar entry under People (`resultsTab` on the nav item). Full names, even
  hidden ones (marked); clicking a name opens the student's results, and Back
  returns to the leaderboard (`results.returnTab`).

### 2026-10-30 — iOS app is on the App Store (TestFlight removed)
Served files: `main.js`, `index.html`, `styles.css` (app-version `2026-10-30.01`).
- `APP_STORE_APP_URL` (next to `GOOGLE_PLAY_APP_URL` in `main.js`) replaces
  `TESTFLIGHT_APP_STORE_URL` / `TESTFLIGHT_INVITE_URL`. The mobile "get the app"
  sheet now shows one App Store button (same `.map-store-btn` as Google Play);
  the `.map-ios` / `.map-step-*` styles are gone.
- The App Store card on the landing page (both `index.html` and the
  `main.js` render) is now a live link; the URL is hardcoded in `index.html`
  like the Google Play one. Only Huawei AppGallery is still "Coming soon".

### 2026-10-27 — Signed-in RLS check
- `supabase/tests/rls_signed_in.sql` (`npm run check:rls`, in CI via
  `build/check-rls.mjs` and the Management API): inside a transaction that
  always rolls back, sets `request.jwt.claims` to a real approved student, an
  unapproved student and an admin, and checks app_state allow-list and writes,
  other users' profiles/history/blocks/enrollments, unpublished questions,
  self-promotion to admin and self-approval. Passes on 2026-10-27; a
  mutated copy fails as expected.
- When adding a `g:` key students read, add it to `student_readable_globals`
  in that file too.
- Note: 2 unapproved students have `mcq_access_enabled = true`; they still
  read no questions (approval gates it).

### 2026-10-27 — Migration drift check
- `build/check-migration-drift.mjs` (`npm run check:migrations`, in CI):
  compares `supabase/migrations/` with the hosted ledger (Management API,
  `SUPABASE_ACCESS_TOKEN` secret; `--ledger <file>` for offline runs; skipped
  when neither is given). Fails on a version applied but not committed, or
  committed but not applied.
- `supabase/migration-drift-allowlist.json` lists the 14 versions applied from
  the Medbank-App repo and `20260909101500` (unapplied on purpose). Add to it
  when a migration is applied from the app repo.
- On 2026-10-27 it flags only `20261027130000` and `20261027140000` (applied,
  in open PRs #54/#55); merging those clears it.

### 2026-10-27 — Audit follow-ups (everything except billing)
- `20261027120100_delete_legacy_app_state_user_blobs`: deletes `mcq_users` /
  `g:mcq_users` (legacy user lists, two plain-text passwords). No rollback on
  purpose. `g:mcq_questions`, `g:mcq_curriculum`, `g:mcq_course_topics` and
  `g:mcq_system_logs` are kept (admin-only after the lockdown) because
  `restoreAdminContentFromSupabaseBackupIfNeeded` still reads the first three.
- `20261027120200_db_hygiene` (+ rollback): index on
  `question_reports.resolved_by`; drops unused `idx_profiles_role_approved`
  and `idx_profiles_role_approved_mcq`; PK `(version, question_id)` on
  `private.question_change_log`; coupon `created_by`/`disabled_by` FKs now
  `ON DELETE SET NULL` (deleting an admin who made coupons used to fail;
  `created_by` is nullable now); `popup-images` limited to 5 MB images; crons
  `prune-cron-run-details` (14 days) and `purge-deleted-accounts-archive`
  (90 days, as `docs/legal/deletion.md` promises).
- Checked, no change needed: every SECURITY DEFINER RPC the advisor lists
  checks its caller (directly or through a guarded `private.*` helper).
- Not done, needs a decision: 2 published questions with ≠1 correct choice
  (`9a122e93-…`, `294c974f-…`, Elective 3; 58 drafts too), so no
  one-correct-choice constraint yet; 108 phone numbers shared by >1 profile,
  so no UNIQUE on phone; `test_history_entries.payload.questionSnapshots`
  (~85 kB/test, 322 MB total) kept — the owner asked to approve any
  compaction first.
- The 20-day history docs were stale (history is permanent since
  `20260716151050`): fixed `docs/legal/privacy.md`, `docs/legal/deletion.md`,
  `docs/ARCHITECTURE.md`, and the app's English strings (Medbank-App branch
  `claude/history-is-permanent-copy`; Arabic was already right).
- `dispatch-notification-pushes` source is in the Flutter repo (checked
  byte-identical to the deployed one); CLAUDE.md/AGENTS.md said it was lost.
- CI now runs `npm test` and `npm run check:anon`
  (`build/check-anon-access.mjs`: signed-out GETs against the hosted project;
  fails if `app_state` returns any key besides the two public ones, or if any
  of 9 protected tables returns rows). **It fails until
  20261027120000 is applied.**
- Removed unused `framer-motion`; new `docs/backup-restore-runbook.md`.

### 2026-10-27 — app_state locked down (migration 20261027120000)
- Before: `app_state_*_anon` and `app_state_*_authenticated` let anyone (anon
  key, no session) read and write every `g:%` key and the legacy raw keys,
  including the frozen `g:mcq_questions` backup, `g:mcq_users`/`mcq_users`
  and `g:mcq_system_logs`.
- Now: anon reads only `g:mcq_site_maintenance` and `g:support_whatsapp`;
  signed-in users read those plus `g:mcq_course_topic_groups`,
  `g:mcq_course_notebook_links`, `g:mcq_topic_new_catalog`,
  `g:mcq_auto_approve_student_access`, `g:mcq_student_refresh_trigger` and
  their own `u:<uid>:*` rows; only admins (`private.is_admin_user()`) read the
  rest or write any `g:%`/legacy key. The three restrictive key guards stay.
- The read list is the website's signed-in hydrate list (search
  `STORAGE_KEYS.studentRefreshTrigger,` near `loadCoursesComingSoonFlag`) plus
  the support number; the Flutter app reads only maintenance, support number
  and notebook links. **A new global key a student must read needs adding to
  `app_state_select_authenticated`**, or it silently comes back empty.
- Students already never wrote global keys (`scheduleSupabaseWrite` returns
  early for students on non-user-scoped keys). The student fallback
  `hydrateQuestionsFromSupabaseBackup` now gets nothing, by design (stale
  2026-06-13 data). Edge Functions use the service role and are unaffected.
- Rollback: `supabase/rollbacks/20261027120000_lock_down_app_state.down.sql`.

### 2026-10-27 — Design tokens: one tokens.json for the website and the app; Figtree everywhere
- `design-tokens/tokens.json` now owns the colours of all three themes, radii,
  spacing, the type scale and the font. `design-tokens/generate.mjs` (no
  dependencies) rewrites the marked `design-tokens:light|dark|comfort` regions
  inside the `:root`, `body.theme-dark` and `body.theme-comfort` blocks of
  `styles.css`, and the Flutter app's `lib/core/theme/app_tokens.g.dart`.
- **Do not edit a variable between the `design-tokens:*` markers in
  `styles.css`**: change `tokens.json` and run `npm run tokens`. CI
  (`npm run tokens:check`) fails when the regions are stale. The regions stay
  where the old declarations were, so the cascade is unchanged; values are
  identical except the font (checked by diffing every variable of the three
  blocks before and after).
- New, unused-for-now variables: `--radius-xl`, `--space-*`, `--type-*`.
- Font: both products use **Figtree** (owner decision 2026-10-27). The Google
  Fonts link in `index.html` and `privacy.html` loads Figtree 400–700 instead
  of Source Sans 3 + Inter, and `--font-heading`/`--font-body` are Figtree
  only. (CLAUDE.md's "Geist/Inter" line was already stale; now updated.)
- The app repo keeps byte-identical copies of `tokens.json` and
  `generate.mjs` and its CI compares them with this repo's `main`, so merge a
  token change here first. See `design-tokens/README.md`.
- Audit findings not fixed here (they would change the look): brand teal
  `#177e89` on mint `#f2f7f5` is 4.43:1, just under WCAG AA 4.5:1 for small
  text (4.79:1 on white; 3.79:1 on a `--brand-soft` chip); `#177b86` would
  reach 4.6:1. On the 375px landing page 21 controls are under 44px tall
  (nav pills 32px, Login/Sign up 34px, hero "explore" pills 26px, footer
  links 22px, language toggle 29px, theme toggle 36px).

### 2026-10-26 — Solved questions no longer come back unsolved (shared tests)
- Cause: in `syncLiveTestBlocks` a changed answer whose compare-and-set
  missed fell back to an insert with `ignoreDuplicates`. When the row already
  held the unsubmitted pick (the device's `liveBlockAnswerSigs` entry was
  stale or missing, e.g. after a merge with an older session copy), the
  insert was silently skipped, but the sig was still recorded as sent. The
  next pull (`applyLiveTestBlockResponses`) then saw the local answer as
  "untouched" and replaced it with the row's unsubmitted copy.
- Push: the fallback upsert now returns the inserted ids; a skipped row
  carrying a submitted answer is read back and, unless the row already holds
  a submitted answer (a real answer from the app, left for the pull), updated
  straight over it.
- Pull: a solved local answer (selection + `submitted`) is never replaced by
  an unsubmitted remote copy; if the sig said it was sent, the sig is dropped
  so the next push resends it. Side effect: un-submitting a question in the
  app does not reach the website while it is solved there.
- Tests: `tests/live-block-solved-answers.test.js` (fake `test_responses`).
- Related, app side (Medbank-App `claude/test-question-order`): the app showed
  every shared test last-question-first because postgrest-dart's `order()`
  defaults to descending (`.order('position')` in `fetchBlockQuestionIds`).
  The website and `test_block_items` were always in the right order; do not
  "fix" the order on the website.

### 2026-10-26 — app_state mcq_sessions backup throttled (DB froze 2026-10-25)
- Incident: Postgres hung at 23:03 UTC on 2026-10-25 and was killed and
  restarted at 23:13 (Micro, 1 GB RAM). After the restart, one statement — the
  PostgREST upsert into `app_state` — was 93% of all WAL (439 of ~470 MB in an
  hour, ~99 kB per call, 4.5k calls/h). The `u:<uid>:mcq_sessions` rows are up
  to 1.3 MB, and the busiest client re-sent its row every ~7 s.
- Cause in code: `renderSession()`/`wireSession()` call `syncSessionSnapshot`
  with `persistOptions: { immediate: true }`, so every question render (not
  only the clock) ran `queueSessionStateForCloud` → `scheduleSupabaseWrite`.
- Fix: the app_state part now goes through `queueSessionStateBackup`, at most
  once per `SESSION_STATE_BACKUP_SYNC_MS` (60 s); a held backup sets
  `sessionSyncRuntime.backupDirty` and `backupTimer` sends it.
  `flushPendingSyncNow` calls `queueSessionStateForCloud({ forceBackup: true })`
  (hide, pagehide, beforeunload, save and exit, logout, pre-cloud-read).
  The relational completed-history write and `scheduleLiveTestBlockSync`
  (test_responses / test_blocks) are unchanged and still immediate.
- **`backupDirty` is part of `hasPendingSessionSyncForId` and the
  `hydrateRelationalState` session guard**, so a cloud pull cannot replace
  answers whose backup is still held. It must never stay set when
  `scheduleSupabaseWrite` returns false (signed out / backup off), or session
  hydration would be blocked for good — `queueSessionStateBackup` clears it
  before trying. Tests: `tests/session-backup-throttle.test.js`.

### 2026-10-26 — Admin Student results, phase 3 (Subjects, Most missed, CSV)
- Subjects tab: every subject with students, tests, answers, % right and
  bank covered; a subject opens its topics (weakest first, or by name / most
  answered). Most missed tab: questions most often answered wrong, filtered by
  subject, topic and a minimum number of answers (5/10/20/50); each card shows
  how many students picked each choice (choice texts read from
  `question_choices`), opens the question editor (`mcq.questions_edit`) or its
  open reports (`question-reports` page access).
- `getAdminResultsKeyWarning`: "Check the answer key" shows when a question has
  at least 10 answers, one wrong choice got at least half of them and more
  than twice the picks of the key. It is a hint, not a verdict.
- `openAdminQuestionEditorForDbId(questionId)` was pulled out of
  `wireAdminQuestionReportDecision` so Results can open the editor too.
- CSV export on every Results table (`runAdminResultsExport`): columns use
  `toCsvCell` (formula guard), the file starts with `\ufeff` for Excel.
  Paged lists (students, most missed) are read in pages of 200, up to
  `ADMIN_RESULTS_EXPORT_MAX_ROWS` (5,000).
- Migration `20261026150000_results_coverage_published_only`: "bank covered"
  counts only answered questions that are still published in that subject or
  topic (before, deleted or moved questions made it read e.g. 743 of 571).
- `.admin-results-table-wrap` is `position: relative` so the screen-reader-only
  header labels stay inside the scroll box (they widened the page).

### 2026-10-26 — Admin Student results, phase 2 (Results page + Users column)
- New admin page `results` ("Student results", People group): in
  `ADMIN_DATA_PAGES`, `ADMIN_NAV_GROUPS`, `ADMIN_PAGE_AREAS` (`people`) and
  `ADMIN_PAGE_PERMISSIONS` (any `users.*` action; the database checks the
  area). Code is one block in `main.js` starting at
  `// Admin Student results (People area).`; `tests/admin-results.test.js`
  slices it by that marker and `window.__MCQ_ON_GSAP_READY__`, so keep both.
- Tabs: Overview (tiles, website/app split, finished tests per day) and
  Students (search, sort, pages of 50). A student opens a view with
  Progress (per subject + topics weakest first), Tests (finished and
  unfinished), Mistakes (latest 300 wrong answers by topic) and Profile &
  activity. Filters: finished in last 7/30/90 days or all time, year, semester.
- Each query lives in a slot (`loadAdminResultsSlot`) keyed by its filters; a
  reply for an older key is dropped and a failed key waits for Reload, so a
  render never loops on a failing RPC.
- Users page: new "Last test" column (`renderAdminUserLastTestCell`, data from
  `admin_results_last_tests`, migration `20261026140000`) with a "Tests"
  button, and a "Results" row-menu item; both open the student with
  `returnTo: "users"`, so the back button returns to Users. The phone card
  layout gives the cell a full row (`.admin-user-last-test-cell`).
- Migration `20261026130000_results_time_zero_is_unknown`: the app always
  sends `timeSpentSec: 0`, so 0 is now stored as null. Time per question is
  website-only; the tile says so.
- Website/app colors are `--results-website` / `--results-app` (validated for
  colour-blind separation in light and dark); the dark theme's `--brand` is a
  gray and must not carry a series.

### 2026-10-26 — Admin Student results, phase 1 (database only)
- New table `test_history_answers`: one row per answered question per
  finished test, copied from `test_history_entries.payload` by the triggers
  `trg_test_history_answers_insert` / `_update` (→
  `private.refresh_test_history_answers`). Backfilled 141,918 rows from 4,258
  tests (migrations `20261026120000_admin_student_results`,
  `20261026120100_backfill_test_history_answers`; rollback in
  `supabase/rollbacks/`). Both the website and the app write these tests.
- `is_correct` uses the answer key saved in the test (`questionSnapshots.correct`),
  falling back to the current `question_choices` only when the test has no
  copy. `client` = `website` when the payload has `originSessionId` (only the
  website writes it), else `app`. `time_spent_sec` over 3,600 is stored as
  null (payloads hold junk values in the millions).
- **No foreign key to `test_history_entries` on purpose**: deleting old tests
  (there was a 20-day prune job once) must not wipe the results. Deleting the
  profile does delete the rows.
- The trigger swallows its own errors (`raise warning`), so a bug here can
  never stop a student's finished test from saving. Keep it that way.
- Read access: RLS policy and every function require
  `private.admin_has_area('people')`; no client can write the table. Admin
  RPCs: `admin_results_overview`, `_subjects`, `_topics`,
  `_missed_questions`, `_students`, `_student`. Students only (role
  `student`). No existing policy or access flag changed.
- Applied with `supabase db query --linked -f` plus a ledger insert in the
  same transaction, because `db push` refuses (remote has Flutter-repo
  migrations that are not in this repo).
- Phase 2 (the admin Results page in `main.js`) is not built yet; it must go
  in `ADMIN_NAV_GROUPS`, `ADMIN_PAGE_AREAS` (`people`) and
  `ADMIN_PAGE_PERMISSIONS`.

### 2026-10-25 — Answers no longer undone a few seconds after they are given
- Website: `getRawStoredSessions()` read the browser copy of the sessions,
  which trails the in-memory store by up to `SESSION_BROWSER_PERSIST_THROTTLE_MS`
  (10 s). Its callers (`hydrateLiveTestBlocks`, `hydrateRelationalSessions`,
  vault restore, sync-key merge) save the list back, which replaces the
  in-memory store, so answers from the last few seconds of a test vanished.
  The shared-tests pull (every hydrate while on `session`) made it frequent,
  and admins were never covered by the student-only
  `persistInProgressSessionSnapshot` flush. Now `flushPendingSessionStorePersist()`
  writes a pending persist before every read. Keep it there.
- App (Medbank-App, branch `claude/keep-answers-in-test`): the test runner
  read the catalog with `ref.watch`, so any catalog/profile/sign-in refresh
  rebuilt the runner from the server and blanked answers still being saved;
  and pick + submit were two parallel upserts that could land out of order.
  Now `ref.read` and one write queue.

### 2026-10-25 — Shared answers can't be overwritten or cleared
- Students' iPhone answers kept disappearing after the first two fixes. Edge
  logs show website pushes from many browsers; tabs loaded between the first
  deploy and their next reload still run the first version, which re-sent
  whole answer sets with empty selections. The lost answers are not
  recoverable (no prior copy anywhere).
- **Database guard** (migration `20261025200000_protect_test_response_answers`):
  BEFORE INSERT/UPDATE trigger `trg_protect_test_response_answer` on
  `test_responses` keeps the previous selection, `submitted` and
  `answered_at` when an update brings an empty selection, and never stores
  an empty selection as submitted. It also runs the one-time unlock of open
  blocks. This holds against any client, including stale tabs.
- **Website** (`syncLiveTestBlocks`): an answer is written only over the
  value this device last saw. Never-synced questions are insert-only
  (`ignoreDuplicates`), changed ones are a compare-and-set on the previous
  `selected_choice_labels`; a mismatch is left for the next pull. Flags and
  notes still upsert alone.

### 2026-10-25 — Unlock questions "submitted" with no answer
- `normalizeSession` now sets `submitted: false` on any response of an
  in-progress session that is submitted with an empty selection. The website's
  submit button refuses an empty selection, so such rows only come from sync
  faults (the first shared-tests version, and older ones back to July); they
  showed "Answer submitted", marked wrong, and could not be answered.
- The app locks the same rows (`selectAnswer` returns when `submitted`), so
  open blocks were repaired once in SQL: `test_responses.submitted = false`
  where the selection is empty and the block is `in_progress` / `suspended`.
  Completed blocks were left as they are.

### 2026-10-25 — Shared tests: answers per question, same order on both devices
- Fixes three faults in the first version (same day, below):
  - **Answers were overwritten.** The website re-sent every answer on every
    save, so an answer given in the app after the website's last copy was
    replaced, and a website copy holding `submitted: true` with no selection
    blanked the app's answer. Now `liveBlockAnswerSigs` (keyed by DB question
    id) records what was last pushed or pulled per question: only answers
    changed on this device are sent, only untouched ones take the app's
    value, and an empty selection is never sent (flag/note go in a separate
    upsert without `selected_choice_labels` / `submitted`). Tests shared by
    the first version wait for one pull before pushing answers.
  - **Different question order.** The app hides questions it can't show
    (many app tests hold questions unpublished since), so its
    `current_index` counts only visible ones. The website now translates the
    index through the question id (`toAppLiveTestBlockIndex` /
    `fromAppLiveTestBlockIndex`, "visible" = in this browser's question bank),
    and app tests brought in drop those questions too.
  - **Finished tests could reopen.** In-progress pushes now carry
    `.neq("status", "completed")`.
- Pulls read one block at a time (row cap) and always merge the app's answers;
  progress moves only when this device hasn't moved since its last push.
- Answers already blanked on 2026-10-25 between the two deploys are not
  recoverable (both copies hold the empty value).

### 2026-10-25 — Unfinished tests shared between the website and the app
- Before this, the app kept unfinished tests in `test_blocks` /
  `test_block_items` / `test_responses`, while the website kept them only in
  the browser and the `u:<uid>:mcq_sessions` app_state backup. Neither read
  the other's, so a test left half-done on one never showed "Resume" on the
  other. Finished tests already crossed over via `test_history_entries`.
- New section in `main.js` (search `liveTestBlockRuntime`):
  - `syncLiveTestBlocks()` (debounced from `upsertSession`, 4 s, not reset
    by clock ticks) creates a block for each website in-progress session
    through the app's RPC `create_test_block_with_items` with
    `p_external_id = session.id` (idempotent), then upserts answers into
    `test_responses` and progress/status into `test_blocks`. When the website
    finishes a linked test it sets the block `completed`.
  - `hydrateLiveTestBlocks()` runs at the end of `hydrateRelationalSessions`
    (so never during the `session` / `review` route). It brings in the
    newest open app block (only one per pass: the website ends the active
    test when a new one starts) as a local session **whose id is the block
    id**, so the history entry from either side lands under the same
    external_id. It refreshes a linked local session when the block's
    `updated_at` moved and the local copy hasn't changed since the last push,
    and drops a local in-progress copy whose block the app completed (the
    app's history entry replaces it).
  - Session fields added: `liveBlockId`, `liveBlockSig` (signature of the
    last pushed state), `liveBlockRemoteAt` (block `updated_at` last seen),
    `liveBlockClosed`.
- Sessions whose questions have no DB uuid are skipped. No schema, RLS or
  app change; the app already reads these rows.

### 2026-10-24 — Cloudflare Stream functions ready for the app (not deployed)
- `cloudflare-stream-token`: adds `hlsUrl`
  (`customer-<code>.cloudflarestream.com/<token>/manifest/video.m3u8`) for the
  app's own player, asks Cloudflare for a 4-hour `exp`, and lets a creator who
  owns the course play its lessons. The organization audience check now runs
  for students only (admins and owning creators skip it).
- `cloudflare-stream-tus-upload`: creators may upload too (admins still need
  the Video Courses area). The function rebuilds `Upload-Metadata` itself —
  only `name` comes from the client; `requiresignedurls` and
  `maxdurationseconds` (6h) are always set — and sends `Upload-Creator`.
  **Never pass the client's metadata through**: it could drop
  `requiresignedurls` and create a public video.
- The app shows the upload only when the `cloudflare_stream_uploads` flag row
  exists and is on; its migration waits in the app repo's `supabase/pending/`.
  Deploy both functions (and set the Cloudflare secrets) before turning it on.

### 2026-10-24 — Per-course switch for the spoken MedBank ID
- Migration `20261024150000_course_spoken_watermark_switch` adds
  `platform_courses.spoken_watermark_enabled` (default true). The app's
  lesson player reads it: off, lessons in that course never speak the
  student's MedBank ID. The on-screen watermark is unchanged.
- Both admin course forms carry the switch behind a hidden
  `spoken_watermark_field`, like `progression_mode_field`, so other callers of
  `coerceAdminCourseMetadataPayload` leave it alone.
- **Only an admin may change it**: a trigger refuses a creator's change and
  forces it on for a creator's new course. Do not expose it in creator UI.

### 2026-10-24 — Topic rename happens in the database first
- `course-topic-save` calls `renameCourseTopicOnServer` before the local
  rename: it updates `course_topics.topic_name` in place (same id, so every
  question stays), or, when a row with the new name exists, moves the
  questions to it and reactivates it. A failure stops the rename.
- **Do not go back to moving questions only in the local copy** — the local
  copy is partial since admin questions load per course, and the questions
  left behind sit on a deactivated topic (IHI 103 lost four exam topics this
  way on 2026-10-23).

### 2026-10-23 — Question reports (students flag wrong MCQs)
- Migration `20261023120000_question_reports` (also in the Flutter repo):
  `question_reports`, written only through `report_question` (one open
  report per student per question; 30 a day), and admin RPCs
  `admin_question_report_queue` / `_summary` / `_details` /
  `admin_close_question_reports`. The level and order are the server's —
  reporters and their share of the students who answered — never recompute
  them in `main.js`.
- Students: "Report a problem" in the exam's question box and in Review
  (`renderQuestionReportLink`); the dialog lives on `<body>`, outside `#app`,
  so renders never close it. Clicks are caught by one capture-phase listener
  on `[data-report-question]`. The old `mcq_feedback` panel was never shown
  (no button opened it) and is left untouched.
- Admin: new page `question-reports` (in `ADMIN_DATA_PAGES`,
  `ADMIN_NAV_GROUPS`, `ADMIN_PAGE_AREAS`, `ADMIN_PAGE_PERMISSIONS`), a
  sidebar badge, and a "Reported questions" dashboard card. Closing reports
  notifies every reporter (database trigger).

**Files touched:** `main.js`, `styles.css`, `index.html`, `supabase/migrations/20261023120000_question_reports.sql`.

### 2026-10-21 — Pop-up editor can link to a website
- The admin Pop-ups editor now offers the two destinations the hosted
  `app_popups_target_route_check` already allowed (Flutter migration
  `20261009233200_popup_external_links`): **Website (external link)**
  (`target_route = 'external'`) and **Join organization**.
- Website shows a "Website link" field saved to `app_popups.target_url`.
  `validatePopupCampaign` mirrors the DB checks: https only, dotted host,
  <= 2048 chars, and the link exists only with the external route
  (`app_popups_target_url_pairing`). Changing the destination clears it.
- Before this, editing an app-made external pop-up on the website failed
  validation ("Choose a supported pop-up destination").
- Notifications have no URL column; this is pop-ups only. No schema change.

**Files touched:** `app-popups-utils.js`, `main.js`, `tests/app-popups-utils.test.js`, `index.html`.

### 2026-10-20 — Students without MCQ access are sent to the mobile app
- A signed-in student whose `profiles.mcq_access_enabled` is false can no
  longer use the website: `render()` calls `shouldCheckWebsiteMcqAccessGate`,
  `enforceWebsiteMcqAccessGate` re-reads the profile, and only a confirmed
  `false` signs them out (`logout({ awaitSignOut: true })`), shows
  "Get the MedBank app" and redirects to `https://medbank-links.pages.dev/`.
- A failed or empty read never counts as "no access" (re-checked at most once
  a minute). Admins, students completing their profile, and the native app
  shell (`isNativeMobileAppShell`) are skipped. Held students
  (`mcq_access_held_at`) are included — they also have no MCQ access.
- No DB/RLS change; the database's eligibility trigger still decides the flag.

### 2026-10-20 — Dashboard "Website vs mobile app" section
- New dashboard section (people area): app installs (students with a
  `user_devices` row: total, Android, iPhone, new in 7 days, share of
  registered students) and, for 24h / 7d / 30d, students on the website,
  the app, both, website only, app only and total active.
- Sources: `user_presence.last_seen_at` = website (the Flutter app only reads
  that table); `user_devices.last_seen_at` = mobile app (device registration
  live since 2026-09-28, so app history starts there). "Installed" is not a
  store download count — that lives in Play Console / App Store Connect.
- Pure helper `buildAdminDashboardChannelUsage` (in the test-sliced helper
  range). Loader tasks `websiteVisitorsLast30Days` / `appInstalls` put rows in
  `state.adminDashboardActivity.websiteVisits` / `.appDevices`. Paging is now
  shared: `readAdminDashboardPagedRows(buildQuery, timeoutMessage)` (replaces
  `readAdminDashboardTestBlockUsers`). No RLS change: admins already read both.

### 2026-10-20 — Dashboard "Students by year" usage table
- New full-width section on the admin Dashboard (people area only): per
  academic year 1–5 (+ "Year not set" when any), students, approved, active
  in 7 / 30 days (started a test), online now, and % using the app (30 days).
- Pure helper `buildAdminDashboardYearUsage(users, activity, options)` sits
  between the `// Admin dashboard summary helpers.` marker and
  `buildAdminUserStatistics` — `tests/admin-dashboard.test.js` slices that
  range, so keep it there. Users are matched to activity by every identity
  alias (`getStoredUserIdentityAliases`).
- `loadAdminDashboardCounts` now stores id sets in `state.adminDashboardActivity`
  (`activeLast7Days`, `activeLast30Days`, `onlineNow`; null = that read failed,
  shown as a dash). The active-students read is now 30 days of `test_blocks`
  paged in 1000-row pages (`readAdminDashboardTestBlockUsers`, max 20 pages)
  instead of one `limit(5000)` read that PostgREST's row cap could truncate;
  `onlineNow` reads `user_presence.user_id` rows instead of a head count.

### 2026-10-19 — Numbered pages for long admin lists
- The Users list was hard-capped at `ADMIN_USER_RENDER_LIMIT` (80) rows with
  no way to reach the rest. Users, MCQ questions, sent notifications and
  organization members now use numbered pages (Prev · 1 2 3 … · Next).
- Shared helpers: `getAdminListPage(items, pageSize, page)` (1-based, clamps
  to the last page), `getAdminPagerSlots`, `renderAdminPager(name, info)` and
  `wireAdminPager(name, onPage)`; styles under `.admin-pager`.
- State: `adminUsersPage` (+ `adminUsersFilterKey`, which resets to page 1
  when search/filters change), `adminQuestionsPage` (replaces
  `adminQuestionsVisibleLimit`), `adminNotificationsPage` (replaces
  `adminNotificationsVisibleCount`; the 200-row `ADMIN_NOTIFICATION_RENDER_CAP`
  still applies), `adminOrganizationMemberPage` (replaces
  `adminOrganizationMemberLimit`). The `admin-questions-show-more` and
  `admin-notifications-show-more` actions are gone.
- Changing page clears the bulk selection (select-all covers only the page shown).

### 2026-10-19 — Hermes AI admin assistant removed (website, DB, Edge Function)
- Owner decision. Last agent activity was 2026-06-11. Removed: the
  `ai-agents` admin page and all its code/state/CSS, the `admin-agent-tool`
  Edge Function (source, `config.toml` entry, and the deployed function via
  `supabase functions delete`), and the four tables `admin_agents`,
  `admin_agent_permissions`, `admin_agent_approval_requests`,
  `admin_agent_action_log` (migration `20261019200000_drop_hermes_admin_agent`).
- **No backup** of the 4,103 action-log rows, by the owner's choice.
- The app's admin Logs page read `admin_agent_action_log` only, so it was
  removed on the app branch `claude/admin-parity-with-web`; `/admin/logs`
  redirects to Activity. App builds already installed show an error on that
  page until updated. The website's Logs page is unrelated (local system
  logs) and stays.
- `set_updated_at()` is shared and was kept. No RLS policy on any other table
  changed.

### 2026-10-19 — Admin parity with the MedBank app (web side)
- Audited every admin page against the Flutter admin (`Medbank-App`,
  `lib/features/admin`). The backends were already shared; only two app
  features were missing here:
  - **Sign-in email edit** in Users → Edit details. Goes through the
    deployed `admin-update-user-email` Edge Function
    (`updateSupabaseAuthUserEmailAsAdmin`), never a plain `profiles` write:
    Auth owns the address. The email changes first; a refused address stops
    the save. Field shows only with `users.edit`.
  - **Google Play device check** in the Registered device dialog: latest
    `device_integrity_verdicts` row and the `device_integrity_exemptions`
    toggle, same wording as the app. An unread state shows as unavailable,
    never "not exempt".
- The app got the web-only pieces on branch `claude/admin-parity-with-web`
  (MCQ subject locks, question CSV export, upload history). Still web-only on
  purpose: Hermes assistant console, local system-log clear/export, "force
  student refresh" (app_state). Still app-only: admin inbox, appearance.
- No migration, RLS or Edge Function change.

### 2026-10-19 — Signup shows the live course names (renamed courses)
- Bug: signed-out visitors cannot read `courses` (RLS `courses_select` is
  admin/enrolled only), so the signup and complete-profile course checklists
  used the hardcoded `DEFAULT_MEDBANK_CURRICULUM` or a cached copy, showing
  pre-rename names (BOS 101, MBI 106, the old Year 2 S1 list...).
- Fix: `public.get_signup_course_catalog()` (migration `20261019150000`,
  security definer, granted to anon) returns only name + year + semester of
  ACTIVE courses. `refreshSignupCourseCatalog()` loads it and
  `refreshCourseOptionsFromSignupCatalog()` re-renders the checklist, keeping
  the student's picks. Skipped for admins and while course writes are pending.
  `DEFAULT_MEDBANK_CURRICULUM` now mirrors the active rows (fallback only).
- Enrollment itself was never affected: the profile term trigger enrolls by
  year/semester on the server. No RLS policy was changed.
- Applied to the hosted project via SQL with the ledger row inserted by hand
  (the popup migration is applied as `20261018222954`).

### 2026-10-19 — Pop-ups can target an organization and/or a university
- New columns `app_popups.university_audience` ('everyone' | 'university')
  and `target_university_id` (FK `universities`, on delete set null), same
  shape as the existing `organization_audience` / `target_organization_id`.
  Migration `20261018222954_popup_university_audience.sql` also replaces
  `get_my_active_popups()` to match `profiles.university_id`. Organization
  and university **combine with AND**.
- A deleted organization/university leaves the audience set with a null id:
  the pop-up reaches nobody (never widens). The admin editor shows it as
  "Deleted … (reaches nobody)" with the sentinel value `deleted`, never as
  "Any university", and refuses to save until a real one is picked.
- Web admin Pop-ups editor: new Organization and University pickers; the
  list's Audience column names them. `validatePopupCampaign` checks pairing.
- The Flutter admin console does not know the university columns yet; its
  updates leave them untouched.

### 2026-10-18 — IBS answer key fixes (data only, hosted DB)
- Owner-approved content fix for course "INTRODUCTION TO BODY STRUCTURE ( IBS )"
  (`9e435020-...`): 25 questions had the wrong `question_choices.is_correct`
  (or 2 correct options). Fixed answers and explanations, and reworded options
  on 6 of them (left lung, 3× primary cartilaginous joint, spinal segments,
  joints rotation) plus one stem ("morula" → "blastocyst").
- Source: `IBS Final Book .docx`. **The book's own key is wrong in several
  places**, so do not bulk re-sync answers from it. Review list:
  `reports/ibs-answer-review-2026-10-18.md`. Old values:
  `reports/ibs-answer-fix-backup-2026-10-18.json`.
- No code changes; `content_versions` bumped itself through the choices trigger.
- 2026-10-19 follow-up: 6 more questions fixed (the "your call" section of the
  review). The stems of the lysosome, most-cranial-part and cilium questions
  were reworded. Old values: `reports/ibs-answer-fix-backup-2-2026-10-19.json`.
- The `reports/ib*-answer-*` and `*-publish-drafts-*` files hold real
  questions with their answer keys, and this repo is public and served as-is
  on GitHub Pages. They are gitignored and were untracked again on 2026-10-19
  (briefly committed in `9858d90`, so they remain in git history). The owner's
  copies are in `reports/` locally and in `Medbank Files/answer-reports-backup-2026-10-19`.

### 2026-10-17 — Block submit no longer hangs on the cloud flush
- **Bug:** both submit buttons (`data-action="submit-session"`, sidebar "Submit
  all and finish" and last-question "Finish and submit") went through
  `handleSessionClick`, which awaited `flushPendingSyncNow` with no timeout
  before `navigate("review")`. A slow/stuck relational flush left the student
  on the session page with no feedback, and repeat clicks re-ran the flow.
- Fix: the wait is raced against `SESSION_SUBMIT_SYNC_WAIT_MS` (5 s); on timeout
  the review opens with the existing "keep this tab open" warning and the flush
  keeps running. `sessionSubmitInFlight` blocks re-entry and the buttons show
  "Submitting…". A throw from `finalizeSession` now toasts instead of failing silently.
- Do not put the submit back behind an unbounded network await.

### 2026-10-17 — Admin course cards no longer show another course's question count
- **Bug:** the new "Obstetric" course (0 questions) showed "574 questions":
  the count of the deactivated "Obstetric (Obs 501)". `get_admin_question_count_summary`
  groups by `course_name` only, and `getAdminCourseQuestionCount` matched rows
  with `doCourseNamesMatch`, which drops the "(code)" part and also matches
  on a shared code (e.g. "Endocrinology (SM 406)" vs "Surgery Medical 406 (SM 406)").
- Fix: exact name match first, then a case-insensitive one; the fuzzy
  `doCourseNamesMatch` is used only for the local (non-DB) fallback snapshot.
- **Do not** go back to fuzzy matching on remote snapshots. A real fix would
  group the RPC by `course_id`.
- Data (owner-approved, hosted DB): hard-deleted the 574 questions of the
  inactive "Obstetric (Obs 501)" course (`c24ef8a8-...`) with their choices,
  plus the 40 `test_blocks` (14 students, items + responses) that used them.
  `test_block_items.question_id` is ON DELETE RESTRICT, so blocks go first.

### 2026-10-15 — A stale admin tab can no longer bring deleted topics back
- **Bug:** 12 deleted Gyn 504 topics (Basic Gynecology, Clinical Applications,
  Infertility, ...) and the old MBI 106 course name were re-created as new rows
  on 2026-10-14 21:28 UTC by the same stale tab as the course entry below. The
  topic upsert wrote every topic in the browser's local map, and a course with
  no DB row was always inserted.
- Topics: new local snapshot `mcq_course_topic_db_snapshot` (keys
  `course::lowercased topic`) of what this browser last saw active in the DB.
  Saved by `hydrateRelationalCoursesAndTopics` and at the end of
  `syncCoursesTopicsToRelational`; seeded from the saved local map on first run
  (`seedCourseTopicDbSnapshotFromLocal` in `seedData`), because `seedData`
  re-saves the old local map on every load. `selectTopicsNeedingUpsert` only
  creates or reactivates a topic that is NOT in the snapshot (= added here);
  the rest are dropped from the local map (`removeLocalCourseTopicsDeletedElsewhere`)
  and kept in the snapshot as tombstones. The hydrate merge of pending local
  topics skips snapshot topics too.
- Courses: `selectCoursesNeedingUpsert` now also needs a queued addition
  (`queuePendingCourseAddition`, Add course form) to insert a course with no row.
- **Do not** let the local topic map create rows on its own again; deletes are
  soft and every stale browser would undo them. Question sync can still
  auto-create a topic a question points at (`missingTopics`), by design.
- Tests: `tests/course-topic-sync-deleted-elsewhere.test.js`,
  `tests/course-sync-reactivation.test.js`.

### 2026-10-15 — A stale admin tab can no longer bring deleted courses back
- **Bug:** CVS 202, GIL 203, RES 201 and SOB 204 (Y2 S1) came back active again
  on 2026-10-14 21:28 UTC, after the 2026-10-13 backup fix. Edge logs: a second
  admin's long-open iPad tab woke up, refreshed its token and synced its local
  curriculum. `syncCoursesTopicsToRelational` upserted every course in the
  browser's local curriculum with `is_active: true`, so any stale copy switched
  deleted rows back on (and their topics, via the inactive-row fallback).
- Fix: `selectCoursesNeedingUpsert()` skips a desired course whose only DB row
  is inactive, unless its key is in `mcq_pending_course_additions`
  (`queuePendingCourseAddition`, written by the Add course form) or it is the
  target of a rename that fell back to retiring the old row. New courses (no
  row) are still inserted. Topic upserts now only target active courses.
- **Do not** go back to "local curriculum is truth" for `is_active`: deletes are
  soft, so every stale browser would undo them.
- Tests: `tests/course-sync-reactivation.test.js`.

### 2026-10-13 — MCQ module locks (universal + per student)
- Migration `20261013190634_user_course_locks` (rollback in
  `supabase/rollbacks/`): `course_locks` (module locked for every student,
  area `mcq`, action `mcq.subjects`) and `user_course_locks` (per-student
  override, `locked` true/false, area `people`, action `users.access`).
  Effective rule: the student's override if any, else the universal lock.
- Enforced in `private.can_current_user_access_question` (final NOT EXISTS),
  so `questions_select`, `choices_select` and every catalog RPC
  (`get_accessible_question_catalog_page`, `accessible_catalog_rows`, ...) hide
  a locked module's questions. `courses_select` and enrollments are untouched:
  the module stays visible so the UI can show a lock.
- Website: `ensureStudentCourseLocksFresh()` / `resolveEffectiveCourseLocks()`
  (tested in `tests/course-locks.test.js`); `getPublishedQuestionsForUser` and
  the Create a Test picker use `getUnlockedCoursesForUser`. Locked modules show
  via `renderStudentLockedCoursesNotice` on Dashboard and Create a Test.
  `getAvailableCoursesForUser` deliberately still returns locked modules (the
  access-issue logic must not read "all locked" as "no enrollment").
- Admin: Users row menu → "Module locks" (`openAdminUserModuleLocksDialog`,
  body-appended like the device dialog); Subjects → Course tools → "Lock for
  all students" (`toggleAdminCourseUniversalLock`). The per-student dialog only
  keeps an override row where the student differs from the universal state.
- Flutter app (`Medbank-App`, same branch name): `McqSubject.isLocked`,
  `lockedMcqSubjectsProvider`, `LockedSubjectCard`. The catalog `accessKey`
  excludes locked subject ids — **keep it that way**: the change feed does not
  report questions that only became hidden, so a lock must force a full refetch.

### 2026-10-13 — Course rename updates the row in place
- Bug: `curriculum-rename` queued the old name on `pendingCourseDeletions`, so
  the name-keyed `syncCoursesTopicsToRelational` upserted a NEW `courses` row
  (fresh topics, auto-enrollments, 0 questions) and deactivated the old row,
  which still owned every question. Hit on MBI 106 → IMB 104 (881 questions).
- Fix: the handler calls `queuePendingCourseRename()` (storage key
  `mcq_pending_course_renames`). The sync applies these right after the first
  course fetch, updating `course_name`/`course_code` by id. If the target name
  already has a row it falls back to queueing the old name for deletion.
- **Do not** go back to delete-and-recreate for renames: questions, topics,
  enrollments and history all hang off `courses.id`.
- Test: `tests/course-rename-queue.test.js` slices the three queue helpers and
  the rename handler by name.

### 2026-10-13 — Create a Test: question counts, start bar, tap-friendly setup
- `renderCreateTest()` now wraps everything in `.create-test-page`; the Start
  button lives in `.create-test-startbar` outside the form and submits via
  `form="create-test-block-form"`. `#create-test-filter-summary` is now the
  start bar's meta line (plain text from `getCreateTestStartBarCopy()`);
  `#create-test-start-help` was removed.
- Mode and question source are radio inputs (`name="mode"` / `name="source"`,
  `data-role="create-test-mode"` / `"create-test-source"`); the old
  `#create-test-mode-select` / `#create-test-source-select` are gone. FormData
  names are unchanged, so the submit handler is untouched.
- New helpers: `getCreateTestTopicQuestionCounts()` (one pass, caches topic
  resolution) and `getCreateTestSourceCounts()` (calls `applySourceFilter` for
  each source; recomputed on every topic change).
- Styles: block at the end of `styles.css` scoped to `.create-test-page`.

### 2026-10-13 — Import Claude workflows for Codex
- Added the five MedBank-specific Claude skills and `opencode-delegate` to
  `.agents/skills/`, the repo-local skill directory Codex can load.
- Updated MedBank poster/import skill script references to use these repo-local
  copies. Existing GSAP, design, and Supabase skills were already shared with
  Codex and were not duplicated.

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

### 2026-10-11 — Add user: organizations for new creators
- `admin-create-user` (deployed v13) already took `organizationIds` and
  refuses a creator without them (`CREATOR_NEEDS_ORGANIZATION`), but the
  website's Add user dialog never sent any. The draft now carries
  `organizationIds`; a `data-add-user-creator-only` fieldset lists active
  organizations (`renderAdminAddUserOrganizationOptions`, loaded on demand by
  `ensureAdminAddUserOrganizationsLoaded`, patched in place without a full
  render); submit refuses a creator with none and
  `createSupabaseAuthUserAsAdmin` sends them.
- The website has no role-change control on the user page, so creation is the
  only place this was needed.

### 2026-10-11 — Organization member search; Blocked members
- **Search bug:** `searchAdminOrganizationMemberCandidates` used
  `public_user_id.ilike.%…%`, but `profiles.public_user_id` is a **bigint**, so
  Postgres rejected every search. It now ilikes `full_name`/`email` and adds
  `public_user_id.eq.<n>` only for an all-digit query. Do not ilike that column.
- **Blocked list:** `private.organization_removals` (removals stick) is not
  readable from the browser. Migration `20261011120000_admin_organization_removals`
  adds `admin_list_organization_removals(org)` and
  `admin_clear_organization_removal(org, user)` (security definer, require
  `private.admin_can('users.organizations')`; rollback in `supabase/rollbacks/`).
  The org detail page loads them in `loadAdminOrganizationRemovals`, which never
  rejects, so the page works before the migration is applied. Rows offer
  *Unblock* (RPC) and *Add back* (member insert; the after-insert trigger clears
  the removal).
### 2026-10-09 — Admin layers part 3: single-action permissions (tick boxes)
- Super admins can now tick single actions for each admin on the **Admin
  access** page instead of whole areas: People (add users, edit details,
  approve/suspend/access switches, set passwords, remove users,
  universities & organizations), MCQ Bank (subjects & topics, add / edit /
  delete questions, bulk import), Video Courses, Messaging (notifications,
  pop-ups), System (activity & logs).
- Data: new nullable `admin_permissions.permissions text[]`
  (migration `20261009235000_admin_action_permissions`, rollback in
  `supabase/rollbacks/`). **Null = every action in the admin's areas**, so all
  existing rows keep exactly what they had. The website saves `areas` as the
  areas with at least one ticked action (`buildAdminAccessRow`), so the old
  area guards stay consistent.
- Enforcement is **triggers, not RLS**: the site saves questions/profiles/topics
  through upserts, and an INSERT policy is checked even when the upsert
  updates, so RLS cannot tell add from edit. AFTER INSERT / BEFORE UPDATE OR
  DELETE row triggers (`private.guard_admin_action`, `guard_admin_question_action`,
  `guard_admin_profile_action`) check `private.admin_can(action)`. They skip
  non-admins, `auth.uid() is null` (service role / Edge Functions), nested
  trigger/cascade work (`pg_trigger_depth() > 1`), no-op updates, and an
  admin's own profile row. The BEFORE triggers are named `trg_<table>_aa_*`
  so they fire before the other BEFORE triggers and see only what the client
  sent. **Question delete is an archive** (`status -> 'archived'`), so that
  update needs `mcq.questions_delete`.
- Profiles: changing `approved`, `mcq_access_enabled`, `courses_access_enabled`,
  `auto_approval_blocked_at` or `mcq_access_held_at` needs `users.access`; any
  other column needs `users.edit`.
- The four admin Edge Functions select `*` from `admin_permissions` (works
  before and after the column exists) and check their action with `adminCan`
  (`users.create` / `users.delete` / `users.password` / `users.access`).
- Website: `ADMIN_PERMISSIONS`, `ADMIN_PAGE_PERMISSIONS`, `adminAccessCan()`;
  pages show when the admin holds any of their actions; Users and Questions
  hide the buttons and row-menu items for actions not held; the auto-approval
  sweep needs `users.access`. Video Courses / Notifications / Pop-ups /
  Subjects / Bulk import / Organizations / Logs are gated by page.
- **Adding an action** = `ADMIN_PERMISSIONS` + the migration check constraint
  (a test compares them) + a trigger or Edge Function check. The action's
  prefix decides its area in SQL (`private.admin_permission_area`).
### 2026-10-09 — Video Courses website visibility flag
- `supabase.config.js` now exposes `videoCoursesVisible`. When it is exactly
  `false`, `isVideoCoursesHidden()` removes the public/student Video Courses
  product while preserving every admin course-management page. Set it to
  `true` (or omit it) to restore the product.
- The hidden state redirects `courses-platform` and instructor `pricing` to the
  landing page, sends student/legacy `video-courses` routes to the app launcher,
  no-ops `courses-*` actions, and skips student course payload, Coming soon, and
  Video Courses realtime reads. The database-driven Coming soon control remains
  separate and unchanged for when the product is visible.
- Public landing, mobile-app, Features, About, Contact, top navigation, student
  launchers/navigation, notification destinations, and MCQ-access copy now omit
  Video Courses while hidden. `index.html` mirrors the hidden first paint and
  uses app version `2026-10-09.01`; only the requested JSON-LD metadata block
  changed among inline script bodies, and its CSP hash was recomputed.
- Regression coverage lives in `tests/video-courses-visibility.test.js`.
### 2026-10-09 — Admin Organizations page; video courses lose year/semester
- **Video course reads stopped requesting dropped columns.** Migration
  `20261009230000_drop_video_course_terms` (applied to the hosted DB) dropped
  `platform_courses.academic_year/academic_semester` and
  `platform_course_suggestions.target_academic_year/target_semester`, but the
  website still selected and ordered by them, so every admin and student
  Video Courses query failed. Removed from `COURSE_PLATFORM_COURSE_SELECT`,
  the admin/notification queries, course payloads, course-builder forms,
  filters, labels and the context-bar grouping. Course codes are now assigned
  by the `platform_courses_set_code` trigger (create sends `course_code: null`;
  `buildNextAdminCourseCode` is gone). Suggestions target an organization
  (`target_organization_id`) instead of a term. **MCQ `courses` and
  `profiles` keep their year/semester — do not touch those.**
- **New admin page `organizations`** (People area; `ADMIN_DATA_PAGES`,
  `ADMIN_NAV_GROUPS`, `ADMIN_PAGE_AREAS`). Mirrors the app's admin
  Organizations screens: list (create/edit/hide/delete, member counts), detail
  with Codes (`admin_create_organization_code` RPC, copy, revoke), Courses
  (rows from `platform_course_organizations`; a click opens the course in the
  Course Builder via `data-action="admin-course-platform-section"`), and
  Members (search, 50 per page, add with `source: 'admin'`, remove). Dialogs
  render in `adminGlobalOverlay`.
- **Course Builder → Audience** (`renderAdminCourseAudienceForm`,
  `adminSaveCourseAudience`): public vs. organization-only plus organizations.
  Same order as the app: insert new links, then set `visibility`, then delete
  removed links — `trg_platform_courses_guard_audience` refuses a published
  organization-only course with no links. Making a course public keeps its
  links (they are ignored).
- Member search selects `id,full_name,email,public_user_id,role` on purpose:
  `tests/auto-mcq-access.test.js` requires every `select("id,public_user_id,…")`
  (the admin user lists) to include `mcq_access_held_at`.

### 2026-10-08 — app_state fallback no longer pulls users/questions; refresh backoff
- `refreshStudentDataFromSupabaseState` (the fallback when the relational
  refresh fails) no longer hydrates `STORAGE_KEYS.users` / `STORAGE_KEYS.questions`.
  `g:mcq_questions` is a stale ~3 MB legacy blob (last written 2026-06-13); edge
  logs showed ~1,300 fetches/hour of it during an overload, because the
  fallback only fires when the backend is already failing. **Do not add them
  back** — relational tables are the source for both.
- `noteStudentDataRefreshFailure()` / `noteStudentDataRefreshSuccess()` set
  `studentDataRefreshBackoffUntil` (30s doubling, 5 min cap), checked in
  `shouldRefreshStudentData`.
- `STUDENT_SESSION_LIVE_REFRESH_MS` 6s → 30s (realtime-down fallback poll that
  re-reads the up-to-1.3 MB `mcq_sessions` blob); `SITE_MAINTENANCE_GATE_REFRESH_MS`
  6s → 60s.
- Same day, outside this repo: pg_cron jobs 2 (push dispatch) and 3 (student
  auto-approval sweep) moved from every minute to `*/5 * * * *` via
  `cron.alter_job` on the live project. No migration yet — re-applying the
  migration that schedules the push dispatcher will revert it.

### 2026-10-07 — Sequential courses + in-module quizzes (migration 20261007160000)
Applied to the hosted project from the Flutter repo (`apply-migration` skill);
the file is copied here so the ledger and the repo agree.
- `platform_courses.progression_mode` — `open` (default) or `sequential`. In a
  sequential course `private.platform_lesson_sequence_open()` gates each lesson
  on every earlier **blocking** lesson in a module the student **owns**
  (`private.student_owns_platform_module()` = full enrollment or entitlement).
  Coupons decide *what* a student owns; the mode only decides the *order*.
  Free previews and any lesson the student already opened (a progress row
  exists) stay open. Enforced in `can_access_platform_lesson` and the student
  SELECT policy on `platform_course_lessons`, so locked rows are withheld.
- **Do not confuse** `student_owns_platform_module` with the pre-existing
  `private.owns_platform_module`, which means "the creator owns this module".
- Quizzes: a lesson with `lesson_type = 'quiz'` + `platform_course_quizzes`
  (settings), `_quiz_questions`, `_quiz_options` (holds `is_correct`; students
  have no SELECT at all), `_quiz_attempts`. Students read through
  `get_platform_quiz` and are graded by `submit_platform_quiz`; a trigger on
  `platform_lesson_progress` refuses a client write that completes a quiz
  without a passing attempt (`quiz_not_passed`). A quiz with no questions never
  blocks the sequence. `get_my_platform_course_progression` returns the
  outline with locked/available/completed per lesson.
- Admin tools: `get_platform_quiz_stats` (per-student rows for admins only),
  `admin_reset_platform_quiz_attempts`, `admin_unlock_platform_lesson`.
- Website: Course Builder metadata has "Unlock lessons in order"
  (`renderAdminCourseProgressionField`, only forms with the hidden
  `progression_mode_field` may change it); lesson type "Quiz"; the lesson
  editor shows `renderAdminQuizEditor` for quiz lessons. Students see locked
  lessons as "Continue in the MedBank app" (`loadStudentCourseProgressions`),
  and quizzes / sequential video lessons have no "Mark complete" on the site —
  they are finished in the app. Pure helpers are in `video-courses-utils.js`.

### 2026-10-07 — Mobile browser "get the app" sheet
`showMobileAppPrompt()` (next to `GOOGLE_PLAY_APP_URL` in `main.js`) shows a
skippable bottom sheet once boot finishes (`scheduleMobileAppPrompt()` at the end
of `init()`) when the site is opened in an Android/iOS/iPadOS browser. Links:
Google Play, plus the two-step TestFlight flow (`TESTFLIGHT_APP_STORE_URL`,
`TESTFLIGHT_INVITE_URL`); the visitor's own platform is listed first.
- Never shown inside the native shell (`isNativeMobileAppShell()`), nor on the
  `session`/`review` routes.
- Close, backdrop, Esc or "Continue in browser" snooze it for 7 days via
  localStorage `mcq_mobile_app_prompt_dismissed_at`.
- Rendered on `document.body`, outside `render()`, so re-renders don't touch it.
  Styles: `.map-*` block at the end of `styles.css`.
- English/Arabic switch inside the sheet (`MOBILE_APP_PROMPT_COPY`); defaults to
  Arabic when `navigator.language` is Arabic, choice kept in localStorage
  `mcq_mobile_app_prompt_lang`. Arabic renders with `dir="rtl"` on the sheet only.
- iOS now links to the App Store, not TestFlight (see the 2026-10-30 entry).

### 2026-10-05 — Clear message when Supabase restricts the project (HTTP 402)
Served files: `universities-utils.js`, `index.html` (app-version `2026-10-05.01`).

On 2026-10-04/05 the hosted project was restricted for `exceed_egress_quota`:
every REST call returned 402 with `{"message":"Service for this project is
restricted ..."}`, and the university picker said "Check your connection",
which was wrong. `MedBankUniversities.isServiceRestrictedError()` detects it
(status 402, or the gateway message text, since supabase-js drops the status
from the error) and `describeUniversityError()` now returns a neutral
"temporarily unavailable" line. Billing/quota wording is never shown to students.
Scope is deliberately narrow: `runRelationalQueryWithTimeout` was **not**
changed to attach `status` to errors, because `isLikelyTransientSupabaseError`
and `isProfileUpsertConflictError` read `error.status` and 123 callers would
change behaviour.

### 2026-10-03 — Refactor log moved out of AGENTS.md
Docs only; no served file changed, so no cache bust.

`CLAUDE.md` imports `AGENTS.md` with `@AGENTS.md`, so every Claude session
loaded the whole log (~200k characters, ~50k tokens) before any work started.
The log now lives here, verbatim. `AGENTS.md` §7 keeps a pointer and a short
"Load-bearing traps" list of the rules most likely to be broken by accident.
**Keep that list short** — it is loaded every session; the detail belongs here.
Stale line numbers in `AGENTS.md` / `CLAUDE.md` were replaced with search hints
(`function escapeHtml`, `const state =`, `function render()`).

**Files touched:** `AGENTS.md`, `CLAUDE.md`, `docs/refactor-log.md` (new),
`CHANGELOG.md`.

### 2026-10-02 — Admin MCQ re-enable no longer saved as "off"
Frontend only; no schema, RLS or trigger change. Static cache bust: `2026-10-02.02`.

Turning MCQ access back on for an eligible student showed "MCQ Bank access
enabled", then the switch fell back to off. **Cause:** `syncProfilesToRelational`
wrote admin fields with `upsert`. Postgres runs BEFORE INSERT triggers on an
upsert even when it ends as an update, and `trg_profiles_mcq_eligibility`
(`private.enforce_profile_mcq_eligibility`, from migration `20260928083023`)
saw a row with no `university_id`/`college` (the sync never sends them), judged
it ineligible and set `mcq_access_enabled := false`; `ON CONFLICT DO UPDATE`
then copied that `false` into the real row. The post-toggle re-read showed the
truth. It hit every admin profile save of an eligible student (approve, edit
details), not only the switch. Proved on the hosted DB in a rolled-back block:
upsert → `false`, plain update → `true`.

**Fix:** when admin-managed fields are written, each row is sent as
`update().eq("id")` (5 in parallel); only rows that update nothing (profile not
created yet) fall through to the old upsert. **Do not switch this back to a
plain upsert**, and remember any other client (Flutter) that upserts
`mcq_access_enabled` has the same problem. A database-side alternative (the
INSERT branch of the trigger skipping rows that already exist) was not done:
that trigger gates access and lives in the Flutter repo.

**Files touched:** `main.js`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-10-01 — Add user dialog by role; dialog footers; row menus open downward
Frontend only. Static cache bust: `2026-10-02.01`.

1. **Add user**: Year and Semester sit in one row
   (`[data-add-user-student-only]`) shown only for Student. The role select
   toggles `hidden` in place (no `render()`). Admin and creator records already
   saved `null` year/semester (and `admin-create-user` nulls them server side);
   only the form changed. "Add user" moved into the dialog footer as
   `type="submit" form="admin-add-user-form"`; the submit handler finds it by
   that `form` attribute for the "Creating..." state.
2. **`.admin-dialog-actions` now has its own inset** (`0.9rem 1.2rem 1rem`,
   safe-area bottom on phones). It had only `padding-top`, so footer buttons
   touched the panel edge in **every** admin dialog. Footers that live inside
   an already-padded body opt out: `.admin-user-edit` (padding 0) and
   `.admin-university-editor` (top only). A new dialog with its footer inside
   a padded form needs the same opt-out.
3. **Row ⋯ menus always open downward.** `positionAdminRowMenu` no longer flips
   upward (on short pages the flipped menu went under the sticky top bar,
   hiding "Edit details"). If the menu would pass the bottom of the screen it
   scrolls the page down first; when the page is too short to scroll that far
   it adds a temporary bottom spacer to `appEl` (`adminRowMenuSpacer`,
   removed by `closeAdminRowMenus` and on the next open). The window scroll
   listener ignores scrolls for 250 ms after that self-scroll
   (`adminRowMenuSelfScrollUntil`), otherwise it would close the menu it is
   making room for. A menu taller than the screen scrolls inside itself.

**Files touched:** `main.js`, `styles.css`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-10-01 — Admin Questions: choose year before subject
Frontend only. Admin → Questions now starts its filters with Year, and the MCQ
subject select shows only that year's subjects grouped by semester. It reuses
the Bulk Import year-group helpers; the year is derived from the selected
subject, so there is no new state. Static cache bust: `2026-10-02.01` (was `2026-10-01.03-local` in preview).

**`resolveAdminQuestionListView` no longer swaps an empty subject for another.**
It used to replace a picked subject that had no questions with the first
subject that had some, which made the Year select bounce back to Year 1. A
picked subject now stays, with "No questions found". Only when no subject is
chosen yet does it start on the first subject with questions; the Year change
handler does the same within the chosen year.

**Files touched:** `main.js`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-10-01 — Landing page audit fixes (impeccable audit)
Frontend only. Static cache bust: `2026-10-01.02-local`.

1. **The marketing intro plays once per route** (`gsapMarketingIntroRoute`,
   next to `setupGsapMarketingPageMotion`). Boot re-renders the same route
   several times, and each new `.marketing-page` node replayed the intro from
   `autoAlpha: 0`, so the hero sat invisible or half-faded for seconds. Intro
   and scroll reveals now start from a dimmed but readable state (opacity
   0.3–0.35), never hidden, so a trigger that never fires cannot hide content.
2. **`body.is-public-marketing-route { overflow-x: clip }`.** `body`'s global
   `overflow-x: hidden` makes it a scroll container that never scrolls, which
   silently disables every `position: sticky` inside it. `clip` keeps the
   no-horizontal-scroll guarantee. Scoped to public routes on purpose; the
   same fix would apply app-wide but was not tested there.
3. Kickers (`.lp-eyebrow`, `.lp-kicker`), the "Inside the app" label and the
   01–06 screenshot numbers were removed from both `main.js` and the
   `index.html` first-paint fallback — keep the two in sync.
4. CSS is one appended block, "Landing refinement (2026-10-01)", after the
   `.lp-*` mobile rules: flattened `.lp-app-release`, ruled `.lp-points`, text
   at or above 11px, sticky showcase at >960px, 20px phone gutter.
5. **Verified** in the preview at 1024px and 375px, light and comfort: no
   horizontal scroll, sticky engages, text contrast 5.7:1+. The impeccable
   detector went from 35 to 12 findings; the rest are the shared marketing
   background (brand teal glows), a hidden `::before` it still reads, and
   pixel contrast sampled mid-fade. `npm run lint`, `npm test` (76) clean.

**Files touched:** `main.js`, `styles.css`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-09-30 — Admin layers: super admins and admins limited to areas
Adds super admins and per-admin areas (People, MCQ Bank, Video Courses,
Messaging, System), **enforced in the database**. Static cache bust:
`2026-09-30.14`. **Not applied to production yet** (the agent was not allowed
to run SQL or deploy on the hosted project): follow
`docs/admin-layers-runbook.md`. Until the migrations run, every admin keeps
full access.

1. **Migration `20260930030000_admin_permission_areas`** (rollback provided):
   `public.admin_permissions (user_id, is_super, areas[])`, the checks
   `private.is_super_admin()`, `private.admin_has_area(area)`,
   `private.admin_write_allowed(area)` (true for every non-admin) and
   `private.admin_super_allowed()`. Only super admins write the table; an
   admin reads their own row. **Every existing admin is seeded as super.** A
   missing row = no areas. Two triggers: `trg_admin_permissions_before_write`
   (stamps, and refuses to lose the last super admin) and
   `trg_profiles_guard_admin_accounts`: a non-super admin cannot create,
   promote, demote, edit, suspend or delete an **admin** account, or change
   their own role; nobody can demote/suspend/delete the last super admin.
   Backend jobs (auth.uid() null) and super admins pass.
2. **Migration `20260930030100_admin_area_enforcement`** (rollback provided):
   **additive only, no existing policy touched.** Adds RESTRICTIVE
   insert/update/delete policies `<table>_area_guard_*` on 29 tables + flags
   (by key), `*_super_guard` (all commands) on the 4 Hermes tables,
   `storage_objects_area_guard_*` by bucket, and super-only guards for the
   Site Access key `g:mcq_site_maintenance` in `app_state` (anon gets its own
   function-free policy, because anon cannot execute private functions; see
   the universities 42501 note of 2026-09-28). **Reads are not restricted.**
   Own-row writes (own profile, presence, own tests, notification reads,
   own lesson progress / requests) stay allowed. The coupon generator,
   coupon disable and course review RPCs are patched in place (their
   `is_admin_user()` becomes `admin_has_area('video_courses')`).
3. **Verified on a local Postgres 16 copy** (not production): the stand-in
   schema recreates `profiles` (with the `app_user_role` enum),
   `private.is_admin_user()`, the tables and columns the guards use, the
   admin/own-row permissive policies, `app_state`, `storage.objects` and the
   three RPCs. 46 checks, including: an MCQ admin updates questions but 0
   universities/students/Site Access, cannot insert notifications, upload
   course videos, generate coupons, read Hermes or make themselves super;
   a People admin cannot promote to admin, suspend a super, delete a super or
   demote themselves; students, creators and anon behave as before; the last
   super admin cannot demote themselves or delete their row. Rollback removes
   everything and the migrations re-apply.
4. **Edge Functions** (`admin-create-user`, `admin-delete-user`,
   `admin-set-user-access`, `admin-set-user-password`: People; creating or
   changing an **admin** needs super. `cloudflare-stream-tus-upload`: Video
   Courses). They use the service role, so the profile trigger does not cover
   them; each checks `admin_permissions` itself and treats a missing table as
   full access. Deployed copies were compared with the repo first and
   matched. **`send-push-notification` is intentionally unchanged: the
   deployed version is newer than the repo copy (Flutter repo, shared
   dispatcher). Never deploy it from here.** Two more deployed functions have
   no source in this repo: `delete-my-account`, `verify-play-integrity`.
5. **Website.** `ADMIN_AREAS`, `ADMIN_PAGE_AREAS`, `ADMIN_SUPER_ONLY_PAGES`
   (site-access, ai-agents, admin-access) and the pure helpers
   `normalizeAdminAccess` / `adminAccessHasArea` / `canAdminAccessPage` /
   `describeAdminAccess` live in one marked block after
   `isAdminNavItemActive` (tested in `tests/admin-access.test.js`). The
   signed-in admin's row loads every 60 s (`ensureCurrentAdminAccessFresh`,
   called from `renderAdmin`); **until it loads, and in the local demo,
   nothing is hidden**. The sidebar drops pages outside the areas and empty
   groups; `renderAdmin` sends such a page to the Dashboard; the Dashboard
   drops cards/panels for missing areas; the Users page offers the Admin role
   and ⋯ menus on other admins' rows to super admins only; the auto-approval
   sweep needs People. New **System → Admin access** page
   (`renderAdminAccessSection` / `wireAdminAccess`): super switch + area
   boxes per admin, per-row Save (upsert), friendly message when the DB
   refuses to lose the last super.
6. **Every new admin page must be added to `ADMIN_PAGE_AREAS` or
   `ADMIN_SUPER_ONLY_PAGES`** (a test fails otherwise; unknown pages are
   super-only). **Every new table an admin writes needs an `_area_guard_`
   policy**, or limited admins can write it.
7. **Found, not fixed:** `app_state` global keys (`g:*`) are writable by
   anyone including signed-out visitors; only the Site Access key is now
   protected.

**Files touched:** `main.js`, `styles.css`, `index.html`,
`tests/admin-access.test.js` (new), two migrations + two rollbacks,
five Edge Functions, `docs/admin-layers-runbook.md` (new), `CHANGELOG.md`,
`AGENTS.md`, `CLAUDE.md`.

### 2026-09-30 — Picking an instructor makes that creator the course owner
Frontend only; no schema or RLS change (the admin insert/update policies
already allow any `owner_id`). Static cache bust: `2026-09-30.13`.

1. The instructor picker (`renderAdminInstructorPicker(name, ownerId)`) now has
   a second hidden input, `owner_id`, set to the picked creator's profile id.
   `getAdminCreatorOptions()` returns `id` and skips rows without a UUID.
2. **What ownership grants** (migration `20260805120000_add_course_creator_role`):
   the creator can read and update the course row and manage its modules,
   lessons and resources. They cannot change `owner_id` or review fields (the
   `platform_courses_creator_guard` trigger). Admin-created courses start
   `approved`, so an owning creator's edits and publish/unpublish go live
   without another review, the same as for any approved creator course.
3. **Clearing** the instructor removes the owner only when the owner is a
   creator. A course owned by an admin (older rows had `owner_id` backfilled
   from `created_by`) keeps its owner.
4. `coerceAdminCourseMetadataPayload` includes `owner_id` **only when the form
   sent one**, so callers without the picker never touch ownership.
5. **Verified** in the preview with stubbed creators: a pick sends the
   creator's id, clearing a creator owner sends null, an admin owner survives
   a clear, an untouched edit keeps the owner, and a payload built without the
   field has no `owner_id` key. Not run against the hosted project.
   `node --check`, lint, 69 tests.

**Files touched:** `main.js`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-09-30 — Questions filters on the page; Bulk Import spacing; course code + instructor picker; Users role filter
Frontend only; no schema, RLS or access change. Static cache bust:
`2026-09-30.12`.

1. **Questions**: the Course/Topic filter dialog is gone. The same
   `#admin-question-filter-form` / `#admin-filter-course` /
   `#admin-filter-topic` now render as an `.admin-flat-toolbar` under the
   header and **apply on change** (a new subject resets the topic; both clear
   the question selection). "Reset" (`#admin-clear-filters`) shows only while a
   topic is set and clears the topic, keeping the subject. The
   `questions-filters` entry was removed from `adminSimpleDialogSpecs`;
   `state.adminQuestionsFiltersOpen` is now unused.
2. **Bulk Import spacing**: CSS only, in the `.admin-main` scope. Each step is a
   grid with a 1.1rem gap and 1.6rem vertical padding, labels sit 0.45rem
   above their control, and buttons keep their natural width.
3. **Video Course codes are generated.** `buildNextAdminCourseCode(year,
   semester, courses, skip)` returns `VC-Y{year}S{semester}-{NN}`, the lowest
   number not used in that term (case-insensitive, matching the DB's unique
   index `platform_courses_course_code_uniq` on `upper(course_code)`).
   `adminCreatePlatformCourse` ignores any submitted code, inserts with the
   generated one and, on a 23505 that names `course_code`
   (`isCourseCodeConflictError`), retries with the next free code (up to 5
   attempts). The create form shows the code read-only and keeps it in step
   with Year/Semester. In the two edit forms the code is read-only, but it is
   still submitted, so saves leave it unchanged. Hosted DB had **0** Video
   Courses when this was written, so there were no older codes to migrate.
4. **Instructor = a creator account.** `renderAdminInstructorPicker(name)` +
   `wireAdminInstructorPicker(el)` (wired in `wireAdminCoursesPlatformBuilder`)
   replace the free-text Instructor field in the create form and both edit
   forms. The list comes from `getAdminCreatorOptions()` (users cache + Video
   Courses profiles, role `creator`, one entry per email) and is searchable by
   name, email or MedBank ID, with keyboard support. The chosen **name** goes
   into a hidden `instructor_name` input, so drafts and the existing save path
   are unchanged. Typed text that is not a pick reverts on blur; an empty
   field clears the instructor. **It does not set `platform_courses.owner_id`**:
   that column carries creator edit rights, and changing it from here was left
   as a separate decision.
4a. **Users: Role filter** (All roles / Students / Creators / Admins, with
   counts) in the Filters dialog: `state.adminUserFilterRole`,
   `normalizeAdminUserRoleFilter`, a removable chip, included in Reset, the
   filtered CSV export and the active-filter count. The check is written
   **inline** in `matchesAdminUserFilters`, not as a helper, because
   `tests/auto-mcq-access.test.js` loads that function alone. Verified with a
   demo creator: each option shows only that role and the chip clears it.
5. **Verified** in the preview with stubbed data (2 creators, a course already
   holding `VC-Y1S1-01`): the preview shows `-02`, follows the year, the list
   filters and picks by mouse and keyboard, free text reverts, the pick
   survives a re-render, and a stubbed 23505 on the first insert retried with
   the next code. No overflow at 375px. Not run against the hosted project.
   `node --check`, lint, 69 tests.

**Files touched:** `main.js`, `styles.css`, `index.html`, `CHANGELOG.md`,
`AGENTS.md`.

### 2026-09-30 — Admin Users: bulk Delete
Frontend only; no schema, RLS or Edge Function change. Static cache bust:
`2026-09-30.12` (shipped together with the entry above).

1. **`deleteAdminUserAccount(target)`** (next to `deleteSupabaseAuthUserAsAdmin`)
   is the single delete path: Supabase Auth via the `admin-delete-user` Edge
   Function (which also removes the user's `app_state` rows), then the profile
   row, with the existing queued "pending cloud cleanup" fallback. It has no
   confirm, toast or flush. The row menu's **Remove** and the new bulk
   **Delete** both call it, so they cannot diverge; do not re-inline it.
2. **Bulk bar: Approve · Suspend · Delete · Clear.** Delete
   (`data-action="admin-bulk-delete-users"`, handled in the
   `#admin-users-section` delegated listener) acts only on rows that
   `canBulkSelectAdminUser` allows, so admins and the signed-in account can
   never be bulk-deleted. It asks the admin to type `DELETE` (case-insensitive)
   in a `window.prompt`. Cancel or any other text deletes nothing. Accounts are
   deleted **one at a time** (a parallel burst would hit the Edge Function's
   rate limit), then one `flushAdminUserAccountSyncNow`, then a summary toast
   (deleted / pending cleanup / failed with the first failure reason).
3. Suspend's loading label now checks `adminBulkActionType === "suspend"`
   instead of `!== "approve"`, so it does not spin during a delete.
4. **Verified** in the preview as the local demo admin: the admin row is
   pruned from the selection; Cancel and a wrong word delete nothing; `DELETE`
   removes both students and clears the bar; row **Remove** still works.
   Not run against real Supabase accounts. `node --check`, lint, 69 tests.

**Files touched:** `main.js`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-09-30 — Admin pages: one box level (flatten pass)
Frontend only; no schema, RLS, auth or access change. Static cache bust:
`2026-09-30.10` (shipped to `main` 2026-09-30). Spec:
`docs/admin-ui-style-guide.md` (rules F1–F6).

1. **One CSS block, scoped to `.admin-main`**, appended at the end of
   `styles.css` under `/* Admin flatten: one box level */`. Grouping
   containers inside the page card lose border, background and shadow and are
   separated by a hairline instead. Dialogs render in `adminGlobalOverlay`
   (outside `.admin-main`), so they keep their own styling on purpose. Do not
   widen these selectors to unscoped class names: `.admin-settings-row`, for
   one, is also used in the Users settings dialog.
2. **Shared pieces, reuse them:** `.admin-flat-toolbar` (one filter row, no
   visible labels, `aria-label` on each control), `.admin-flat-list` /
   `.admin-flat-row` (divided rows, chevron, hover `--brand-soft`),
   `.admin-flat-stats` / `.admin-flat-stat` (number strip), `.admin-flat-warn`
   with the new themed token `--admin-warn-fg` (amber; light/comfort/dark), and
   `.admin-flat-grid`, which draws dividers between grid items whatever the
   column count (each item has a `-1px -1px` hairline shadow, and the grid's
   `overflow: hidden` clips the ones on its outer edge). An automated box
   counter will count those shadows as boxes; they are dividers.
3. **Markup changes (handlers untouched; ids and data-actions kept):**
   MCQ Subjects is the approved target: filters in one toolbar row and the
   subjects as a divided list (`.admin-course-picker-row`, "4 topics ·
   8 questions", amber "no questions yet", chevron instead of OPEN). Activity
   stats are a `.admin-flat-stats` strip. The Video Courses catalog filters are
   one toolbar row, the Course Builder context bar shows "3 modules · 9 lessons
   · …" as muted text instead of pills. The `card` class was removed from boxes
   nested inside the page card (Bulk Import tool cards, coupon stats/report/
   insights, approval cards), per F6.
4. **Deliberately kept as the one inner surface:** the Site Access student
   preview, the Hermes setup panel, the Pop-ups phone mock-up, the Course
   Builder editor panel, the "save these codes" coupon notice, and error
   notices. Status badges (PENDING, PUBLISHED…) were left as they are; turning
   them into dot + text across every page is a separate pass.
5. **Three pre-existing bugs fixed on the way (all also on `main`):**
   - Notifications: a failed Video Course options load (no session, timeout,
     network) re-rendered the page, which retried the load at once — a tight
     loop that froze the tab and would hammer Supabase while the query kept
     failing. It now re-renders only after a successful load.
   - Activation Coupons: with no Supabase client the coupon load returned
     `false` without recording an error, so the same re-render loop ran. It
     now re-renders after a load or a recorded error only.
   - Catalog filters: all three selects share
     `data-action="admin-course-table-filter"` and the handler matched that
     attribute in its Year branch, so choosing a Semester or Status wrote that
     value into the Year filter (Status → Draft emptied the table). It now
     dispatches by id only.
6. **Verified** in the preview as the local demo admin, with a stubbed Video
   Courses dataset (7 courses, modules, lessons, requests, enrollments,
   announcements, suggestions, one course awaiting review), at 1366, 768 and
   375px: box depth inside `.admin-main` is ≤ 2 on every page except Site
   Access (the badge inside the student preview) and Course Builder (the
   editor panel's own icon and quick-action buttons); no horizontal overflow
   at any width. Clicked through: a subject row opens the subject dialog,
   Year/Semester/search filter the list (search keeps focus), the Catalog
   Year/Semester/Status filters and search narrow the table. Warn colour
   checked in comfort and dark. Not verified with a real Supabase admin
   session. `node --check`, lint, 69 tests.

**Files touched:** `main.js`, `styles.css`, `index.html`,
`docs/admin-ui-style-guide.md`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-09-30 — Admin pages: Dashboard, top-bar notice, Users toolbar, Universities
Frontend only; no schema, RLS, auth or access change. Static cache bust:
`2026-09-30.07-local` (drop `-local` before shipping).

1. **Shared admin UI pieces** (block above `function renderAdmin()`, plus
   helpers near the sidebar code): `renderAdminPageHeader({ id, title, count,
   actions, notes })` (title, icon actions, ⓘ "How this page works" note —
   open state per page in localStorage `medbank_admin_help_open_v1`, toggled
   DOM-only by ONE delegated listener in `wireAdminSharedUi`),
   `renderAdminIconButton`, `renderAdminRowMenu` (⋯ menu) and
   `renderAdminDialog` (centered dialog, sheet on phones). **Adopt these for
   the remaining admin pages instead of writing new ones.** Two parallel
   implementations were merged into one: never add a second
   `admin-help-toggle` listener — two listeners toggle the note twice and it
   never opens.
1a. **Render every admin dialog through `adminGlobalOverlay`, never inside the
   page content.** `.panel.admin-shell` has `backdrop-filter`, and a hovered
   `.card` gets a GSAP `transform: translateY(-2px)` — either one becomes the
   containing block for `position: fixed`, so a dialog inside them only covers
   that card and slides under the top bar. Universities was moved out for this
   (`renderAdminUniversityDialog`); its wiring therefore looks the dialog up via
   `appEl`, not the section. A `:has(.admin-dialog)` rule also drops the shell
   blur while a dialog is open, as a backstop.
2. **Row menu inside the blurred panel.** `.panel.admin-shell` has
   `backdrop-filter`, which makes it the containing block for
   `position: fixed`; `positionAdminRowMenu` measures where the list landed and
   cancels the offset. Any future fixed popover inside the admin shell needs
   the same correction (or must be portalled to `body`).
3. **Dialog focus survives re-renders.** Dialogs are re-rendered from state
   (the 30 s poll, a filter change), which dropped focus to `<body>` and broke
   Escape. `trackAdminDialogFocus` / `restoreAdminDialogFocusAfterRender`
   restore focus to the last focused element inside the dialog.
4. **Dashboard** (`admin-dash-*`): needs-attention cards open pages
   pre-filtered via `data-action="admin-dashboard-open"`;
   `loadAdminDashboardCounts` does count-only reads, each isolated (a failure
   shows "—"), cached 60 s, no extra polling. Student numbers come from the
   local users cache via the pure `buildAdminDashboardUserSnapshot` (tested in
   `tests/admin-dashboard.test.js`) so they always agree with the Users page.
   `resetAdminUserFilters()` is the single reset used by the cards, the chips
   and "Reset filters".
5. **Top-bar notice** (`#topbar-system-notice`, created in `syncTopbar`):
   `state.adminDataSyncError` is shown there, not in the page body. Dismissal
   is per message text (`state.adminSystemNoticeDismissed`) and clears when the
   error clears.
6. **Users page**: one toolbar (search, pending chip, Filters / Export / Add
   user / Approval settings icons), removable filter chips; the filters,
   add-user form and approval switches live in dialogs whose open state is in
   `state` (`adminUsersFiltersOpen`, `adminAddUserPanelOpen`,
   `adminUsersSettingsOpen`). `shouldDeferAdminUsersAutoRender` also defers
   while Filters is open. **Export CSV had no click handler on production** —
   `downloadAdminUsersCsv` was never called; it is now wired to the filtered
   list.
7. **Universities**: header + notes, ⋯ row menu, add/edit in a dialog with an
   unsaved-changes confirm.
6a. **Questions rows use inline icon buttons, not a ⋯ menu** (owner request):
   pencil = `admin-edit`, red trash = `admin-delete` (still confirms). New
   `renderAdminIconButton` icons `pencil` / `trash` and `variant: "danger"`
   (`.admin-icon-btn.is-danger`) — reuse them where a row has only 1–2 actions.
6b. **Bulk Import step 1 is Year → Subject → Topic.**
   `buildAdminCourseYearGroups(allCourses)` groups subjects by
   `MEDBANK_CURRICULUM` year/semester ("Other" for the rest);
   `renderAdminCourseYearGroupOptions` renders the semester `<optgroup>`s. The
   year is derived from `state.adminImportCourse`; there is no year state.
   Reuse these for any other year-first subject picker.
7a. **Users table rows are read-only** (2026-09-30). Name, phone, year,
   semester and role are edited in an "Edit details" dialog
   (`state.adminUserEditId`); everything else lives in the row's ⋯ menu.
   **Load-bearing design:** the dialog root is `[data-user-edit-root][data-user-id]`
   and carries the same `data-field` inputs and `save-user-enrollment` button the
   old inline row had, so `saveUserEnrollmentFromRow()` saves from it
   unchanged; the save and role handlers look up
   `closest("tr[data-user-id], [data-user-edit-root][data-user-id]")`. Menu
   items stay inside the `<tr>`, so every other row handler's
   `closest("tr[data-user-id]")` still works. When an element has no inputs (a
   read-only row during bulk approve / Approve all pending),
   `saveUserEnrollmentFromRow` now falls back to the stored name, phone and
   term instead of failing with "Full name is required". The dialog keeps a
   draft while typing (pauses the poll and the auto-approval sweep) but never
   auto-saves. `patchAdminUserRowUi` updates the status dot, term, access
   tags, the inline Approve (hidden once approved) and the menu labels. The
   bulk bar renders only while rows are selected; select-all moved to the
   table header.
8. **Sidebar**: Enrollment Requests moved from People to Video Courses.
8a. **Every admin page now uses the shared pieces** (2026-09-30): MCQ Subjects,
   Questions, Bulk Import, Notifications, Pop-ups, Site Access, Hermes,
   Activity, Logs and all nine Video Courses sections have a
   `renderAdminPageHeader` header with notes; row actions are ⋯ menus; create
   forms (add subject, question filters, new notification, coupon batch,
   announcement, suggestion) are `renderAdminDialog`s in `adminGlobalOverlay`,
   registered in `adminSimpleDialogSpecs` (renamed from
   `adminUsersDialogSpecs`) or, for Video Courses, wired on `appEl` in
   `wireAdminCoursesPlatformBuilder` (the section `root` cannot see them).
   `is-admin-dialog-open` is set generically from the DOM at the top of
   `wireAdmin` — do not add per-page toggles. Long lists render in pages with
   "Show more": Logs 100 (was every entry, ~9,600 nodes), Questions 100,
   Notifications 50 up to the old 200 ceiling, enrollments/coupons/requests
   100. Logs have no severity field, so there is no level filter.
   `renderAdminPopupsSection` stays inside the test-sliced region, so its
   header is added in the renderAdmin branch instead.
9. **Verified** in the preview as the local demo admin at 1366px, 768px and
   375px (dialogs, menus, focus, Escape, chips, CSV contents, card
   navigation). Not verified with a real Supabase admin session. Implemented by
   Codex (Dashboard, top-bar notice, Universities — all three stopped at the
   ChatGPT usage limit after passing gates) and Claude Sonnet (Users); merged,
   fixed and reviewed by the orchestrator. `node --check`, lint, 69 tests.

**Files touched:** `main.js`, `styles.css`, `index.html`,
`tests/admin-dashboard.test.js` (new), `CHANGELOG.md`, `AGENTS.md`.

### 2026-09-29 — Admin panel: one grouped sidebar (step 1 of the admin split)
Navigation only; no data, sync, Supabase, auth or access behaviour changed.
Static cache bust: `2026-09-29.03-local`.

1. **`ADMIN_NAV_GROUPS`** (next to `ADMIN_DATA_PAGES`) is the single nav
   definition. An item is `{ page }` (a data page, `data-action="admin-page"`)
   or `{ section }` (a Video Courses section, `data-action="admin-course-platform-section"`).
   **Every one of the 12 data pages and 9 sections appears exactly once** —
   add a new admin page here or it is unreachable. Page/section ids,
   `KNOWN_ADMIN_PAGES` and `ADMIN_COURSES_PLATFORM_SECTIONS` are unchanged.
2. **`renderAdminSidebarNav(activeAdminPage, activeCoursePlatformSection)`**
   replaces `renderAdminDataSidebarNav` + `renderAdminCoursesPlatformSidebarNav`.
   Section items are active only while `adminPage === "video-courses"`. The
   per-item SVG icons were dropped; the requests/approvals badges are kept.
   `tests/app-popups-utils.test.js` slices main.js up to this function name —
   rename it and that test silently loads the rest of main.js.
3. **Top-bar admin tabs removed** (`privateNavEl` is hidden for admins). Safe
   because admins are always forced to `route = "admin"`. The `admin-top-tab`
   body handler is left in place, unused.
4. **`applyAdminPageTransition(previousPage, nextPage)`** holds the page-leave
   cleanup (question/user selection, topic modals, agent token, presence
   polling) and is now called from **both** nav handlers. Before, the section
   handler skipped it, which was harmless only while the two sidebars were
   separate: Users → Course Builder would otherwise keep a stale user selection
   and Activity → any section would keep presence polling running.
5. **The active highlight never worked, and needs `!important`.** The global
   "Outline & Ghost Button Overrides" block sets every `.btn.ghost` to
   `background: transparent !important; box-shadow: none !important`, so
   `.admin-sidebar-nav .btn.is-active` never showed in any theme. The fix is a
   scoped `body .admin-sidebar-nav .btn.ghost.is-active` rule with `!important`
   (brand-soft tint + 3px inset brand bar). In dark mode (currently paused) the
   bar uses `--brand` `#2a2a2a` and is barely visible; the tint still shows.
6. **Tablet track blow-out.** At 641–960px the nav is a single nowrap flex rail
   (~2,800px). With `grid-template-columns: 1fr` the grid track grows to the
   rail's min-content and the whole admin page became ~2,900px wide. That block
   now uses `minmax(0, 1fr)` + `.admin-sidebar { min-width: 0 }` (the 640px block
   already had its own guards). Group labels render inline in the rail via
   `.admin-nav-group { display: contents }`.
7. Desktop sidebar scrolls internally (`max-height: calc(100vh - 2rem)`).
7a. **Collapsible groups.** Each group except Overview (`collapsible: false`,
   rendered as a plain item) has a header button
   (`data-action="admin-nav-group-toggle"`). Toggling is **DOM-only** — it flips
   `is-open`/`is-collapsed` + `aria-expanded` and saves; it never calls
   `render()`, so it cannot reset a half-filled admin form. Open state lives in
   `state.adminNavOpenGroups`, persisted to `localStorage`
   `medbank_admin_nav_open_groups_v1` (try/catch; a UI preference, not synced).
   Missing key = collapsed. `renderAdminSidebarNav` opens the group holding the
   current page **only when the current page changed** (tracked in
   `state.adminNavLastActiveKey`), so every navigation path (sidebar, in-page
   "Open in builder" links, first load) reveals the active item, while the
   30 s admin poll re-render does not undo an admin's deliberate collapse. A
   collapsed group shows the summed requests/approvals badge on its header.
   In rail mode (≤960px) groups are chips; an open group's items render inline
   (`display: contents`), and `wireAdmin` scrolls the rail (`scrollLeft`, not
   `scrollIntoView`, so the page does not jump) to the current page.
   The helpers (`getAdminNavOpenGroups`, `setAdminNavGroupOpen`,
   `isAdminNavItemActive`) are placed **after** `renderAdminSidebarNav` on
   purpose — `tests/app-popups-utils.test.js` slices main.js up to that function.
8. **Verified** in the preview as the local demo admin: 6 groups / 21 buttons;
   Users → Catalog → Enrollment Requests → Activity → Course Builder → Users
   each opens the right page with exactly one `aria-current`; top tabs hidden;
   highlight measured in light/comfort/dark; no page overflow at the pane's
   phone width, 768px or 1366px. Not verified against a real Supabase admin
   session. Implemented via the Codex implement lane; the highlight and tablet
   fixes were added in review. `node --check`, `npm run lint`, `npm test` (67) clean.

**Files touched:** `main.js`, `styles.css`, `index.html`,
`tests/app-popups-utils.test.js`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-09-28 — Auto MCQ access for new students (admin switch)
Backend: migration `20260928125817_student_auto_mcq_access.sql` (authored with
the Flutter app; already live — **do not re-apply**). Flag
`app_feature_flags.student_auto_mcq_access` (missing row = off, as
`private.is_app_feature_enabled` reads it). Off: a new eligible student is
created with `mcq_access_enabled = false` and `profiles.mcq_access_held_at`
stamped. Setting `mcq_access_enabled = true` clears the hold (trigger); flipping
the flag false → true activates every held student (trigger on the flag row).
Static cache bust: `2026-09-28.04`.

1. **Pure helpers in `universities-utils.js`**: flag key/description (a test
   checks both against the migration), `FEATURE_FLAG_LABELS` /
   `getFeatureFlagLabel`, `normalizeMcqAccessHeldAt`, `isMcqAccessHeld` (student
   + stamp + access still off, so a just-activated row never shows the badge),
   `formatMcqHeldSince`, `describeAutoMcqAccessState`,
   `buildAutoMcqAccessConfirmMessage`. There is no generic flags list on the
   website to add the label to; the map exists for when there is one.
2. **Local user field `mcqAccessHeldAt`**, read by `readProfileMcqHoldFields`
   (null = read and empty, absent = not read) wherever
   `readProfileUniversityFields` is used. All five full profile selects plus the
   university save/dialog selects now include `mcq_access_held_at`. The website
   never writes the column.
3. **Main.js section "Auto MCQ access for new students"** (just above University
   administration): `loadStudentAutoMcqAccessFlag`, `loadMcqAccessHeldCount`
   (`count: 'exact', head: true`, `role = student`, held not null),
   `saveStudentAutoMcqAccessFlag` (upsert; its conflict path is the UPDATE the
   release trigger listens for), `toggleStudentAutoMcqAccess`. **Nothing is
   applied locally after a write** — the flag, `hydrateRelationalProfiles` and
   the count are all re-read, and the switch shows what the server says. A failed
   flag read keeps the last value and the switch stays disabled until one read
   succeeds.
4. **Per-row**: `renderAdminUserMcqHold` (badge, "waiting since", Activate MCQ),
   always emitted for students (hidden when not held) so `patchAdminUserRowUi`
   can swap it. The MCQ switch and Activate MCQ share
   `setAdminUserMcqAccessFromRow` (the old inline handler, moved verbatim), which
   after an enable re-reads that profile's `mcq_access_enabled` /
   `mcq_access_held_at` into the cache via `applyServerUniversityFieldsToLocalUser`
   and re-counts. Activate is wired by delegation on `#admin-users-section`.
5. **Filter**: `state.adminUserFilterMcqHeld` → `matchesAdminUserFilters({ mcqHeld })`,
   an "MCQ activation" select and a quick-filter button in the switch panel; Reset
   filters clears it. Filtering happens before `ADMIN_USER_RENDER_LIMIT`.
6. The admin poll re-reads the flag with the other flags and the held count while
   the Users page is open.
7. **Not verified end-to-end** as a signed-in admin (no session available to the
   agent). Tests (`tests/auto-mcq-access.test.js`) run the real main.js functions
   against a fake server that mimics both triggers; the panel/row markup was
   rendered in the served page for a visual check.

**Files touched:** `main.js`, `universities-utils.js`, `styles.css`, `index.html`,
`tests/auto-mcq-access.test.js` (new), `CHANGELOG.md`, `AGENTS.md`.

### 2026-09-28 — University + college decide MCQ Bank access
Backend: migration `20260928083023_universities_and_college_mcq_eligibility.sql`
(authored with the Flutter app; already live — **do not re-apply**). Only students
whose university has `mcq_bank_available` AND whose college is `medicine` may use
the MCQ Bank; a trigger keeps `profiles.mcq_access_enabled` false for everyone
else, and re-decides a university's students when its flag changes. Static
cache bust: `2026-09-28.03-local`.

1. **New served file `universities-utils.js`** (UMD, `window.MedBankUniversities`,
   loaded by `bootstrap.js` before `main.js`, precached in `sw.js`, linted, tested
   in `tests/universities-utils.test.js`): college vocabulary (must equal the
   `profiles_college_ck` list — a test parses the migration), eligibility,
   draft validation, friendly error mapping (23503 → "hide it instead", 23505,
   `UNIVERSITY_NOT_AVAILABLE`, 42501).
2. **Local user fields `universityId` / `college`** are read from every profile
   select (all five now include `university_id,college`). `null` = read and
   empty; absent = not read yet. Only a known null makes
   `isStudentProfileCompletionRequired` send the student to complete-profile
   (or the Google onboarding form). This is deliberately **not** part of
   `hasCompleteStudentProfile`, which feeds approval — a missing university
   must prompt, never suspend. They are never written through the local-cache
   profile sync; only direct `profiles.update` calls write them, and the
   returned row replaces the cached values.
3. **Sign-up / onboarding / complete-profile** require University + College.
   Metadata carries `university_id` + `college` for the auth trigger; the Google
   onboarding and complete-profile forms also write them directly first (a
   refusal stops the submit). When the chosen pair is not eligible the note
   "The MCQ Bank is available for Medicine students at October 6 University…"
   appears and the MCQ subject picker is hidden (all term subjects are enrolled,
   as "Select all" would).
4. **MCQ UI is hidden, not disabled** for ineligible students:
   `isUserMcqAccessEnabled` also returns false when eligibility is *known* false
   (unknown defers to the server flag). Web launcher drops the MCQ card; native
   home drops Start test / Review incorrect / accuracy ring; the top nav on
   Profile/Notifications shows Apps + Video Courses instead of MCQ tabs; MCQ
   notification destinations lose their "Open …" link; the courses coming-soon
   page drops "Open MCQ Bank". Profile shows University and College.
5. **Admin → Universities** page (`renderAdminUniversitiesSection` /
   `wireAdminUniversities`, placed just above the pop-up admin): add, edit
   name / Arabic name / sort order, show/hide at sign-up, offer/turn off MCQ Bank
   (confirm explains the effect), delete (FK error → friendly message). Every
   write re-reads the list; an MCQ availability change also re-runs
   `hydrateRelationalProfiles` because the database changed many profiles.
6. **Admin → Users**: student rows show "University · College" and an
   MCQ-eligible badge; a **University** button opens a dialog (same pattern as
   the Device dialog: body-level, token-guarded, re-read after save). The MCQ
   switch is disabled for known-ineligible students, since the trigger would
   refuse it anyway.
7. **Known backend gap (not fixed here — no DB changes in this task):** the
   `universities_select` policy is `is_active or (select private.is_admin_user())`.
   The initplan runs for signed-out visitors too, and `anon` cannot execute
   `private.is_admin_user`, so an anonymous read fails with
   `42501 permission denied for function is_admin_user` and the sign-up list
   shows "No universities available" plus a retry. Needs a separate
   `for select to anon using (is_active)` policy (or an execute grant).
8. Admin-created users (Add new user) get no university/college; they are
   prompted on first sign-in, or an admin sets it from the Users row.

**Files touched:** `main.js`, `styles.css`, `index.html`, `bootstrap.js`, `sw.js`,
`package.json`, `universities-utils.js` (new), `tests/universities-utils.test.js`
(new), `CHANGELOG.md`, `AGENTS.md`.

### 2026-09-28 — Video Course lessons published by default; drafts visible
Reported as "a new lesson doesn't appear" and "I forget to tick Publish".
Students only see a lesson when the lesson **and** its module are
`is_published` (RLS `platform_lessons_select_student_visible`), and both columns
default to `false`. The app's Creator Studio always inserts `is_published: true`;
the website's create forms defaulted the checkbox to off. Static cache bust:
`2026-09-28.02`.

1. **Create forms default to published** (module + lesson). Unticking still
   creates a draft on purpose. Labels read "Published (visible to students)".
2. **Draft state is surfaced in the outline.** `renderOutlinePublishControl()`
   renders a clickable **Draft · Publish** pill (`admin-set-course-item-published`
   -> `adminSetCourseItemPublished(kind, id, bool)`) and a passive **Module draft**
   pill for a published lesson whose module is a draft.
3. **`adminCreateModule` / `adminCreateLesson` return the inserted row**
   (`.select("id").single()`); the submit handlers already expected `.id` and
   were closing the editor because they got `true`.
4. **Deliberately not changed:** the DB column defaults and RLS. Both clients
   write `is_published` explicitly, so the defaults are not what hid lessons.
5. **App (Medbank-App):** `AdminCourseModule.draftLessonCount` (from
   `platform_course_lessons(is_published)`), a **Publish drafts** action per
   chapter, pull-to-refresh on the admin course and student chapter screens.

**Files touched:** `main.js`, `styles.css`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-09-28 — Device limit exemptions
Follow-up to the registered-device entry below. Static cache bust:
`2026-09-28.02-local`.

1. **Separate table, not a profiles column.** `public.user_device_exemptions`
   (`user_id` PK -> `auth.users` on delete cascade, `created_at`, `created_by`)
   with admin-only SELECT/INSERT/DELETE via `private.is_admin_user()`. Keeping it
   off `profiles` leaves the access-gating table and its policies untouched.
2. **The gate returns the admin/creator answer for exempt accounts**
   (`status: allowed`, `devices_used: 0`, `device_limit: null`), checked right
   after the role check and before any claim. The Flutter `DeviceAccess` model
   already parses a null limit, so no app release is needed. An exempt account
   claims nothing; a row registered before the exemption is kept and applies
   again once the exemption is removed.
3. **`private.user_device_gate` is now defined by this migration.** Its body is
   the `20260927145744` body plus one block. If the Flutter repo ever changes
   the gate, it must keep that block, or exemptions silently stop working.
   The rollback restores the original body verbatim and drops the table.
4. **UI:** the Device dialog reads the exemption alongside the device. A failed
   exemption read is shown as an error with no toggle, never as "not exempt".
   A duplicate insert (23505) counts as success.
5. `teststudent@medbank.com` is exempted by the migration itself.
6. **Applied to production 2026-09-28** (version `20260928010154`) after
   confirming the live gate body was byte-identical to `20260927145744`.
   Verified in a rollback-only block: the test student claiming a brand-new
   device gets `allowed` / limit null; a normal student's first device is
   `allowed` and a second is `another_device_active`; a student reads 0
   exemption rows and cannot insert one (RLS); the admin reads 1.

**Files touched:** `main.js`, `styles.css`, `index.html`,
`supabase/migrations/20260928010154_user_device_exemptions.sql`, its rollback,
`CHANGELOG.md`, `AGENTS.md`.

### 2026-09-28 — Admin Users: registered device (one device per student)
One-device-per-student is **live again**, via the Flutter app: migration
`20260927145744_one_device_per_student.sql` (authored in `Medbank-App`, applied
to production there, copied here verbatim so the history matches — **do not
re-apply or `db push` it**). This supersedes the 2026-07-22 "rolled back" entry
below: `public.user_devices` exists again, with a different design (one row per
account; the primary key *is* the limit). Static cache bust:
`2026-09-28.01-local`.

1. **The website is read/release only, and must stay that way.** It selects
   `device_name, platform, registered_at, last_seen_at` (never `device_id`) and
   deletes the row to release. It must **never** call `claim_user_device` /
   `check_user_device`: the limit applies to the app only, and website sign-ins
   are not device-limited. RLS allows admins SELECT/DELETE only; students cannot
   read the table.
2. **Where it lives.** There is no admin user-detail page on the website, so the
   section is a dialog opened by a **Device** button on student rows of the
   Users table (`openAdminUserDeviceDialog`, next to the enrollment-picker
   portal helpers). Admin and creator rows have no button.
3. **Rendered outside `render()` on purpose.** The Users page re-renders on the
   admin poll; the dialog is appended to `body` so a poll cannot close it, and a
   token discards responses from a dialog that was closed or reopened. The row
   is never stored in `state` or merged into the users cache — after a release it
   is re-read from Supabase, per the spec. It reuses the enrollment-picker modal
   shell classes plus a size modifier; no new colours.
4. **English only.** The Flutter spec includes Arabic strings, but the website
   has no localisation layer; the English copy matches the app's. The
   confirmation uses `window.confirm`, like every other admin destructive action
   here, so its buttons read OK/Cancel rather than Cancel/Release device.
5. **Verified** in the preview with a stubbed client (device shown and escaped,
   empty name → "another device", empty platform hidden, local times, confirm
   copy, delete → toast → re-read → "0 of 1", server error shown as-is, Escape
   closes, button absent on the admin row), and on production RLS in a
   rollback-only block: a student reads/deletes 0 rows; the admin reads 1,
   deletes 1, re-reads 0. The live row was untouched. Not verified end-to-end as
   a signed-in Supabase admin in the browser (no session available to the agent).
   `node --check` and `npm run lint` clean.

**Files touched:** `main.js`, `styles.css`, `index.html`,
`supabase/migrations/20260927145744_one_device_per_student.sql` (copy),
`CHANGELOG.md`, `AGENTS.md`.

### 2026-09-19 — Coupon module links no longer block Video Course deletion
Follow-up to the 2026-08-09 entry below, which cascaded the course -> coupon
edges but missed `platform_course_coupon_modules.module_id`. That edge was still
`ON DELETE RESTRICT` against `platform_course_modules`, and RESTRICT is checked
immediately: the course -> modules cascade hit it before the parallel
course -> coupons -> coupon_modules cascade had removed the referencing rows. So
any course with a module-scoped coupon (5 of the hosted courses) failed to
delete.

Hosted migration `20260919003526_fix_coupon_modules_course_delete.sql`
(rollback provided) makes it `NO ACTION DEFERRABLE INITIALLY DEFERRED`, matching
the other coupon provenance edges. **Direct module deletion stays protected:**
deleting a module a coupon still references is rejected at commit. Verified in
a rollback-only transaction on the hosted DB: the course with 12 coupon-module
rows deleted with 0 modules/coupons left, and a direct module delete still
raised `foreign_key_violation`. No served file changed, so no cache bust.

**Files touched:** migration + rollback `20260919003526_fix_coupon_modules_course_delete.sql`,
`CHANGELOG.md`, `AGENTS.md`.

### 2026-09-19 — Video Courses admin: course table no longer on every tab
`renderAdminCourseSelector` rendered the full course table (search, three
filters, 8 columns) above every Video Courses sub-tab once there were more than
3 courses, burying each tab's real content. Static cache bust:
`2026-09-19.02-local`.

1. **`renderAdminCourseContextBar`** replaces it: one slim row with a course
   `<select>` grouped by `Year N · Semester S`, the four stat pills, and an
   **All courses** button that jumps to Course metadata. It keeps the id
   `admin-course-builder-course-select`, so the existing change handler drives it.
2. **Shown only on per-course tabs:** builder, enrollments, suggestions,
   announcements. Coupons has its own course picker; requests, approvals and
   availability are cross-course, so they get none.
3. **Course metadata (overview) is the catalog:** stats + full filterable table
   always, then the edit form, which gained **Open in Course Builder**.
4. Coupons and Approvals now have their own heading copy instead of the generic
   "Courses learning platform" fallback.
5. **Verified** in the preview with 7 stub courses: bar/table/title correct on
   all 8 tabs, switching course, All courses, row-select + Open in Course
   Builder all work; no horizontal overflow at 375px. `node --check` and
   `npm run lint` clean.

**Files touched:** `main.js`, `styles.css`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-09-19 — Bulk import upload history + per-subject CSV export
Prompted by losing the GIT (SM 503) and Nephrology (SM 502) banks: their rows
had no correct answers, the 2026-06-28 shell cleanup deleted them, and no
source file had been kept anywhere. Static cache bust: `2026-09-19.01`.

1. **Upload history.** After `persistImportedQuestionsNow` succeeds, every
   source with `added > 0` is uploaded byte-for-byte to the private
   `bulk-import-uploads` bucket (`<yyyy>/<mm>/<uuid>-<name>`) and recorded in
   `public.bulk_import_uploads` via `saveBulkImportSourceToHistory()`. Pasted
   text is saved as `pasted-import-<ts>.csv|json`. The Bulk Import page lists
   the newest 50 with a Download button (60 s signed URL).
2. **History can never fail an import.** Upload/insert errors are caught and
   surface as one warning toast; the import result is unchanged. A missing
   table/bucket (migration not applied) renders a calm "not set up yet" note.
3. **Admin-only, append-only.** Migration
   `20260919120000_add_bulk_import_upload_history.sql` (rollback provided)
   gates select/insert on `private.is_admin_user()` for both the table and the
   bucket objects, and deliberately has **no update/delete policy** — this is a
   record of sources, and deleting it is the failure it exists to prevent.
   Additive only; no existing policy or gating column touched.
4. **CSV export** (`exportAdminQuestionsCsv`) reads straight from Supabase —
   not the local cache — by course and optional topic, all statuses or
   published only, in the exact import-template column order with a UTF-8 BOM.
   Round-trip verified through the real `parseCsvRecords`/`normalizeImportCorrect`.
   It does **not** fabricate choices or answers for broken rows.
5. **`toCsvCell(value, { guardFormula: false })`** — the Users export keeps the
   formula guard; question CSVs opt out because the apostrophe would corrupt
   stems like "-ve ..." on re-import. Do not flip the default.
6. **Single file vs. textarea:** selecting one file loads it into the textarea;
   the source is recorded as that *file* unless the textarea was actually edited.
   The comparison normalises CRLF/LF because textareas rewrite line endings —
   without that every Excel CSV was recorded as "pasted" and lost its name.
7. **Known importer limitation (not changed):** `importQuestionsFromRaw` maps
   `archived` to `published` and defaults a blank `correct` to `A`. So an
   "All statuses" export re-imported as-is would publish archived rows and
   invent answers for answerless ones. Export is a faithful backup; re-import it
   with care (or choose "Published only").

**Files touched:** `main.js`, `styles.css`, `index.html`, migration + rollback
`20260919120000_add_bulk_import_upload_history.sql`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-09-13 — Supabase Realtime subscriptions self-heal
The five long-lived browser subscriptions now share a health registry and
managed subscribe path. `CHANNEL_ERROR`, `TIMED_OUT`, and `CLOSED` schedule a
capped exponential-backoff rebuild with jitter; a pending retry is cancelled
whenever deliberate teardown releases that channel's health entry.

1. **Early returns require a healthy matching channel.** A matching channel
   object/key is no longer enough: the registry must also report `SUBSCRIBED`.
   This prevents a dead object from blocking reconstruction for the rest of the
   tab lifetime.
2. **Polling fallbacks are preserved.** Student refresh, notification, and
   session status failures still start their existing polling paths. Their
   create paths explicitly run those poll ensure functions after registering a
   channel, so the clear/recreate closures restore them too; healthy early-return
   paths retain the same calls they had before.
3. **Lifecycle recovery is explicit.** Visible, online, and `pageshow` events
   resync all eligible channels. `pagehide` now also clears profile-access and
   the watchdog; logout clears the watchdog too.
4. **The watchdog trusts only explicit socket state.** Every 45 seconds it calls
   `realtime.isConnected()` only while registry entries exist and resyncs solely
   when the result is exactly `false`; `undefined` is treated as unknown. Quiet
   channels are never rebuilt based on elapsed event time.
5. **Diagnostics are non-mutating.** `window.__medbankRealtimeHealth()` returns
   plain copied status data, timestamps, retry count, and a retry-pending flag;
   it does not expose registry entries, timeout handles, or rebuild callbacks.
6. **Retry counters deliberately live outside the health registry, and this is
   load-bearing.** A rebuild is `clearX() -> ensureX()`, and `clearX()` calls
   `releaseRealtimeChannelHealth()`, which *deletes* the entry. A `retryCount`
   stored on the entry is therefore reset to 0 by every rebuild, so the backoff
   never grows past its first step and a persistently failing channel retries
   every ~1s forever. `isBrowserOffline()` does not save you here — it only
   covers a fully offline browser, not a server-side or auth failure while the
   browser is online. `realtimeChannelRetryCounts` survives the teardown and is
   cleared only on a successful subscribe and on deliberate teardown (logout /
   `pagehide`). **Do not move this counter onto the health entry.**
7. **The redundant per-row `questions` subscription was removed from the content
   channel; `course_topics` was deliberately kept.** Confirmed on the hosted DB
   that `content_versions` is bumped by `trg_questions_bump_content_version` and
   `trg_question_choices_bump_content_version` — so it already covers everything
   the raw `questions` row events covered, in one message instead of one per
   row. A 3,000-row bulk import previously fanned out 3,000 events to every
   connected student, which is the real Realtime quota risk at 600+ accounts.
   **`course_topics` has no such trigger and is NOT covered by
   `content_versions`**, so its subscription must stay — dropping it would
   silently kill live topic updates. Do not "symmetrically" remove it.
8. **Already present, do not re-add: the content-version guard.**
   `refreshStudentDataSnapshot` already does a cheap one-row
   `fetchRemoteQuestionContentVersion()` read and only re-pages the question
   catalog when the version actually moved (`questionContentVersionMoved` ->
   `needsFullSync`). Note that `force: true` bypasses that guard entirely, which
   is why the realtime hydration path is intentionally the only heavy caller.
9. **Video Courses are now live, via a sixth managed channel.** Migration
   `20260913090000_enable_video_course_realtime_publication.sql` (applied to the
   hosted project; rollback provided) adds nine tables to `supabase_realtime`:
   the seven student-facing `platform_*` tables plus
   `platform_course_enrollment_requests` and `app_feature_flags`. **This is
   publication membership only** — no policy was created or altered, and
   Realtime still evaluates the existing RLS per subscriber, so it cannot widen
   access. `platform_course_coupons` and `platform_course_coupon_modules` are
   **deliberately excluded**: RLS is on with *zero* policies (a deny-all, since
   codes are hash-only and redeemed through `redeem_platform_course_coupon()`),
   so publishing them would emit traffic for rows nobody may select. Do not
   "complete the set".
10. **`ensureVideoCourseRealtimeSubscription` is scoped to the `video-courses`
    route on purpose.** The data is only visible there, and `syncTopbar()` re-runs
    every ensure on each render, so the channel is built on entering the route and
    torn down on leaving it. Catalog tables are subscribed unfiltered (a publish
    must reach everyone); the three per-student access tables are filtered
    `user_id=eq.<profileId>` so one student's enrolment change does not wake every
    other connected student. Verified on the hosted DB that all three of those
    tables really do have a `user_id` column — a wrong filter fails silently.
11. **Realtime signals are parked during a block, not applied.**
    `runContentRealtimeHydration()` returns early on `isExamFocusRoute()`
    (`session` or `review`) and sets `pendingRealtimeContentRefresh`;
    `flushPendingRealtimeContentRefresh()` runs it from `syncTopbar()`, which
    re-runs on every render, so leaving the block applies it. This is what
    removes the need to press **Get Updates** after finishing a test.
    `refreshStudentDataSnapshot` already suppressed the *re-render* on those
    routes, but it still performed the cloud reads and flushed local session
    state mid-block — deferring leaves the exam completely undisturbed.
    **Do not "optimise" this into simply re-rendering on exit**; the point is
    that nothing runs during the block at all (verified: zero hydrations).
12. **The status line is derived, never asserted.** The notifications page used
    to hard-code "Live updates are enabled." even while every channel was dead.
    `getStudentRealtimeConnectionState()` reads the health registry and returns
    `live` / `reconnecting` / `idle`, and `syncRealtimeStatusIndicators()`
    patches any `[data-realtime-status]` element's `textContent` in place.
    **In place, on purpose** — forcing a route re-render on a reconnect could
    disturb whatever the student is doing. The **Get Updates** button is
    deliberately kept as a manual override; it is no longer the only way to
    get fresh data.
14. **`runProfileAccessRealtimeCheck` had the same mid-exam flaw and is fixed;
    one sibling deliberately is not.** It passed
    `rerender: state.route !== "session" && ...` to `refreshStudentDataSnapshot`,
    which only suppressed the *repaint* — the full forced cloud read still ran
    underneath a student answering questions. Caught by driving a real student
    session on production: the content signal parked correctly but
    `studentDataLastSyncAt` still advanced. It now parks the snapshot refresh
    like the content path, while `enforceCurrentStudentAccessStatus` still runs
    during a block on purpose, so a revoked student is stopped immediately.
    **Still unguarded, knowingly:** `revalidateApprovedStudentAccess(...,
    { refreshSnapshot: true })` inside `enforceCurrentStudentAccessStatus`
    (~L18555) carries the same `rerender:` pattern. It is a conditional
    access-*repair* path rather than the frequent one, and was left alone rather
    than altering access-repair behaviour as a side effect of a latency fix.
    Revisit deliberately.
15. **Verification:** `node --check main.js` and `npm run lint` pass. The backoff
   curve was verified by lifting the real `getRealtimeChannelHealthEntry` /
   `scheduleRealtimeChannelRetry` / `releaseRealtimeChannelHealth` out of
   `main.js` into a Node harness that simulates the true rebuild path with
   deterministic jitter: 1000, 2000, 4000, 8000, 16000, 30000 ms (capped). The
   same harness run against a copy with only the counter-seeding line reverted
   produces a flat 1000, 1000, 1000 ms — confirming the test discriminates
   rather than passing vacuously. Static cache bust: `2026-09-13.02`.

**Files touched:** `main.js`, `index.html`, `CHANGELOG.md`, `AGENTS.md`,
`supabase/migrations/20260913090000_enable_video_course_realtime_publication.sql`,
and its rollback. Hosted: migration applied (9 tables added to supabase_realtime).

### 2026-09-10 — Signup refused emails that were actually free
Reported as "users try their old Google email, the site says it has been used
before, but as admin I cannot find that email". Both halves were true and the
cause was entirely client-side. Shipped as `2026-09-10.13`.

**Hosted state at diagnosis** (this is what ruled out every server explanation):
632 `auth.users` = 632 `profiles`, **0** auth rows without a profile, **0**
soft-deleted (`deleted_at`), **0** unconfirmed, 1 remaining Google identity.
Of the 779 archived accounts, 745 emails were still free and 34 had already
re-registered — the 34 were on a device or browser with no stale cache.

1. **The refusal came from `getUsers()`, before any network call.** The signup
   handler ran `users.some((user) => user.email.toLowerCase() === email)` and
   returned "Email already exists." `users` is the local
   `STORAGE_KEYS.users` cache. **`logout()` removes
   `STORAGE_KEYS.currentUserId` but never `STORAGE_KEYS.users`**, so a row
   survives the account it describes — and these accounts were deleted
   server-side while their owners' browsers kept the row forever. Nothing
   server-side can clear it, and the owner cannot log in to trigger a refresh,
   so it is permanent for that browser. The check is now gated on
   `!authClient`: with Supabase reachable it decides, per hard rule §2. The
   local-demo path keeps the guard because there is no server to ask.
2. **Deferring is safe because email confirmation is off** on this project (all
   41 signups since the cleanup have `email_confirmed_at <= created_at + 2s`).
   GoTrue therefore returns an explicit `User already registered` for a real
   duplicate rather than the obfuscated fake user it returns when confirmation
   is enabled, and the existing `toast(error.message)` surfaces it. **If email
   confirmation is ever turned on, revisit this** — `signUp` would then resolve
   with a fake user and no error, and the handler would fall through to a false
   "Account created" for a duplicate.
3. **`upsertLocalUserFromAuth()` matched that same stale row by email**, third
   in its fallback chain after `supabaseAuthId` and legacy `id`. Merging into
   it gave the new account the dead one's `publicUserId` (so the student would
   see their **old MedBank ID**, contradicting both the announcement and the
   server's freshly assigned value), its `createdAt`, cached `password`,
   approval stamps and `studentAccessIssue` — and `migrateLocalUserReferences()`
   would re-point the deleted account's local sessions and test history onto the
   new user. Fixing only the signup gate would have made all 745 of them hit
   this instead. An email-only match whose row carries a **different non-empty**
   `supabaseAuthId` is now treated as a recycled address: the stale row is
   overwritten in place rather than inherited from.
4. **A matched row with no `supabaseAuthId` is still merged** — that is the
   local-only account being upgraded to a real identity (2026-06-30). Do not
   collapse these two cases; the emptiness of `supabaseAuthId` is what
   distinguishes them.
5. **Deliberately not done: clearing `STORAGE_KEYS.users` on logout.** It would
   be the tidier root fix, but `logout()` flushes pending sync with
   `throwOnRelationalFailure: false`, so a failed flush would then discard an
   admin's unsynced user edits. The two fixes above make the staleness harmless
   at the points where it did damage. Revisit only with a deliberate decision
   about that flush.
6. **Verified** against the real shipped functions in the browser, with no
   account created on the hosted project. `upsertLocalUserFromAuth`: a recycled
   email yields `publicUserId: null`, a fresh `createdAt`, an empty password and
   no alias linking to the dead id, overwriting the stale row in place
   (1 row, not 2); a row with no `supabaseAuthId` still merges and keeps its
   `publicUserId`; the same account re-authenticating still merges. Signup:
   with a stale cached row for the exact email typed, the form reaches
   `signUp` and the only toast is Supabase's `User already registered` — it is
   no longer refused locally — and with the auth client stubbed to null the
   local guard still fires. `node --check` and `npm run lint` clean.

**Files touched:** `main.js`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-09-10 — Auto-approval moved into the database
"Auto-approval is on but users are still not approved" was correct, and the
earlier badge work (same date, below) diagnosed only half of it. The sweep lived
**only** in `ensureAdminDashboardPolling()`, so it ran inside an admin's browser
while the admin dashboard was open and nowhere else. Proof on the hosted project:
three students with a valid phone, year 5 / semester 2 and five enrolments each
sat unapproved with `updated_at` still equal to `created_at` — nothing had ever
processed them. It looked intermittent because opening the dashboard approved
everyone in a batch.

Migration `20260910160000_server_side_student_auto_approval.sql` (rollback
provided) moves the decision into Postgres. **The client sweep is unchanged and
is now redundant rather than load-bearing** — do not delete it expecting a
behaviour change, and do not "fix" a perceived duplicate by removing the trigger.

1. **`profiles.auto_approval_blocked_at` is the load-bearing part, and the whole
   design turns on it.** `profiles.approved` is `NOT NULL DEFAULT false`, so a
   never-decided account and a deliberately suspended one are *identical* in the
   schema. A sweep that simply approved every complete-but-unapproved student
   would therefore re-approve anyone an admin suspended, on the next run —
   suspension would silently stop working. The trigger stamps this column when
   `approved` goes true -> false and clears it whenever `approved` is set true;
   both the trigger and the cron skip a non-null hold. **Never add another
   approval path that ignores this column.** Because the stamping lives in the
   trigger rather than in `main.js`, every client — website, Flutter app, admin
   agent, raw SQL — gets the protection without knowing about it.
2. **`private.student_phone_is_valid()` is a line-by-line port of
   `validateAndNormalizePhoneNumber()`**, including `normalizePhoneInput` and all
   eight `PHONE_COUNTRY_RULES` with the longest-dialling-code-first match order.
   It was **differential-tested against the real JS validator over 50 cases**
   (every country rule, both Egypt forms, the `00` prefix, punctuation, length
   boundaries, junk) with perfect agreement before the trigger was created. If
   the two ever diverge the admin Users page contradicts itself: the row badge
   from 2026-09-10 says "needs phone number" on an account the database already
   approved. Change them together.
3. **`private.student_profile_is_complete()` ports `hasCompleteStudentProfile` +
   `hasSelectedStudentCourses`**, including the rule that a valid term whose
   curriculum offers courses satisfies course selection on its own. It is
   SECURITY DEFINER because the trigger fires on a *student's own* profile write,
   and under RLS that student cannot read `public.courses`; a false negative
   there would silently withhold approval.
4. **Grant only, and never at the cost of the write.** Nothing here sets
   `approved` to false. The grant is wrapped in its own exception block so a
   fault in the eligibility check can never stop a student saving their profile.
   The trigger is BEFORE, mutating `NEW`, so there is no second UPDATE and no
   recursion. It is named to sort after `trg_profiles_assign_public_user_id` and
   before `trg_profiles_updated_at`, so `set_updated_at` still stamps the row and
   the admin poll's `skipIfUnchanged` change-detection keeps working.
5. **The `student_auto_approval` flag still governs both paths**, so the admin
   switch remains the off switch — verified in both directions.
6. **Cron `student-auto-approval` runs every minute** as a backstop for
   eligibility that becomes true without a profiles write of its own (an
   enrolment landing later, the flag being switched on, a course added to a
   curriculum). Confirmed firing: `succeeded`, 20 ms.
7. **Verified** with rollback-only transactions against real rows: suspension
   survives an unrelated later edit *and* a full cron sweep, and re-approving
   clears the hold; a profile becoming eligible is approved by the write itself
   with no cron and no admin; with the switch off neither path approves and the
   sweep returns 0. The three students waiting at the time (1.3 h, 0.2 h and
   2 minutes old) were approved. Afterwards: 618 approved, 3 pending, 0 eligible
   still pending. The 3 remaining have no phone at all — two are the Apple
   accounts that still cannot sign in to add one (see the entry below).
8. **The admin copy was corrected.** It still read "It runs while an admin
   dashboard is open", which is now false. Static cache bust: `2026-09-10.12`.

**Files touched:** `main.js`, `index.html`,
`supabase/migrations/20260910160000_server_side_student_auto_approval.sql`,
its rollback, `CHANGELOG.md`, `AGENTS.md`. Hosted: migration applied, cron job
scheduled, 3 students approved.

### 2026-09-10 — Mobile pop-up campaign admin surface
Adds **Pop-ups** to the existing admin data shell. Static cache bust:
`2026-09-10.11`. This website only administers mobile campaigns.

1. **The Flutter migration is the contract, and is still unapplied.** Read
   `../Medbank-App/supabase/migrations/20260910120000_app_popups.sql`; no SQL or
   Flutter files changed. Missing relations produce a calm migration panel and
   disable editing. Missing storage has its own migration explanation. Generic
   request failures do not expose raw database errors.
2. **`app-popups-utils.js` follows the video utility UMD pattern.** Browser
   namespace `MedBankAppPopups`, guarded in the admin renderer, loaded before
   `main.js`, precached, and included in lint. Its separate seven-route vocabulary
   includes `notifications`; the notification send path is unchanged. State
   resolution uses start-inclusive/end-exclusive windows, with inactive taking
   precedence. Validation rejects incompatible context and invalid CHECK values.
3. **Drafts start inactive.** Subject and course are optional destinations; a
   topic requires a subject. Switching routes clears incompatible context. Dates
   are entered in browser-local time and stored as ISO timestamps. Live edits
   and campaign deletion require confirmation. Writes explicitly allowlist
   campaign columns and verify a returned row; views are only ever selected.
4. **Artwork uploads use unique, non-upsert paths and public URLs.** PNG, JPEG,
   and WebP are accepted up to 5 MB, with under 1 MB recommended. Upload starts
   on selection; campaign save is separate. Removing/replacing an image or
   deleting a campaign does not delete storage objects, which may be reused.
   Preview mirrors the Flutter contain advert / cover banner distinction,
   hides advert text/buttons, and keeps the close position visible. CSS reuses
   existing light/comfort/dark tokens; no font-weight override was added.
5. **Metrics are unique accounts, not summed impressions.** Client aggregation
   reports shown (`seen_count > 0`), dismissed, tapped and tapped/shown percent.
   Dismissed and tapped can overlap. Campaign and view reads paginate with
   deterministic ordering until an empty page, including when the hosted row
   cap is smaller than the requested page size. Refresh updates status/metrics.
6. **`escapeHtml()` collapses `0` to an empty string, and a lenient test stub
   hid it.** The helper is `String(value || "")`, so `escapeHtml(0)` returns
   `""` — priority defaults to 0 and a new campaign has 0 impressions, so the
   first campaign an admin created rendered blank cells and an empty *required*
   priority input that blocked its own save. Numbers now go through
   `popupNumberText()` before being escaped. Do not "fix" this in `escapeHtml`
   itself: 525+ call sites depend on its falsy coercion, and `??` would start
   rendering `null` as the text "null". The reason the suite did not catch it is
   the more important half — the admin harness stubbed `escapeHtml` with `??`
   instead of `||`, making the mock more forgiving than production and blinding
   every falsy-rendering test. That stub now mirrors the real function exactly;
   keep the two in step, and check any new stub against the function it replaces.
7. **Only `Live` uses a coloured badge; the other three states are `neutral`.**
   The list exists to answer one question at a glance -- can students see this
   right now -- so `Live` is `badge good` and Scheduled, Ended and Inactive are
   all `badge neutral`. None of them is a fault: scheduled is queued, ended is
   finished, inactive is deliberately paused, and `badge bad` on any of them
   reads as an error report. The label already distinguishes the three.
   `state.adminPopupsMissing` is also cleared with its siblings on the admin
   state reset, so a stale missing-tables panel cannot survive a sign-out.
8. **Artwork is deliberately never deleted from storage.** Replacing an image or
   deleting a campaign leaves the object in `popup-images`. That is a choice,
   not an oversight: deletion is irreversible, the objects are capped at 5 MB
   and a handful per campaign, and an admin who has pasted a public URL
   elsewhere would have it broken from under them. Revisit only with a
   deliberate retention decision.
9. **Verification:** 38 Node tests pass, including utility boundary/targeting
   cases and isolated tests of the actual admin functions for missing tables,
   absent global, pagination, upload success/missing bucket, escaped preview,
   live-save cancellation, payload allowlisting and failed-write draft retention.
   Syntax checks, lint and build pass. Browser visual checks could not run:
   Aside was unavailable and browser security policy blocked the local file URL.
   No dev server, hosted writes, schema changes, staging or commits were used.

**Files touched:** `main.js`, `app-popups-utils.js`, `bootstrap.js`, `sw.js`,
`index.html`, `styles.css`, `package.json`, `tests/app-popups-utils.test.js`,
`AGENTS.md`, `CHANGELOG.md`.

### 2026-09-10 — Why a pending student is not auto-approved is now visible
Reported as "auto-approval is on but some users still are not approved". It is
working: on the hosted DB, recent signups are approved 27/27 and 7/7, and the
only 3 unapproved students of 613 all have `phone IS NULL`, which
`hasCompleteStudentApprovalProfile` correctly refuses. The defect was that
nothing said so — every message recited the same "phone number, year, semester,
and course selection" sentence whether one field was missing or all four.

1. **`describeMissingStudentApprovalFields(user)`** (with the other approval
   predicates) decomposes the exact checks inside `hasCompleteStudentProfile` /
   `hasSelectedStudentCourses` and returns `[]` whenever
   `hasCompleteStudentApprovalProfile` already passes. That early return is the
   invariant: a row can never name a blocker on an account the sweep would
   approve, or stay silent on one it would skip. Keep it in step if the approval
   rule changes.
2. **Course selection is suppressed until year and semester are both valid.**
   Below that, `hasSelectedStudentCourses` cannot consult the curriculum and
   falls through to the usually-empty explicit assignment list, so it would tell
   an admin to pick courses that setting the term supplies by itself. The badge
   re-evaluates live as the row is filled in.
3. **Row badge + specific messages.** Pending rows render "Not auto-approved —
   needs ..." under the MedBank ID, and the four generic toasts now call
   `summariseMissingApprovalFields()` over the accounts actually skipped. The
   admin row already has an inline phone input, so the badge points at the fix.
4. **`--data-warn` was the wrong token and is a trap.** It is declared once at
   `:root` and never re-declared per theme, so it is frozen to the light palette
   exactly like `--text` (see 2026-09-10 login-notice entry). `--danger` is
   themed but `theme-comfort` sets it to `#ef4444`, a light red for dark
   surfaces, which measured **3.14:1** on comfort's parchment card. New
   `--approval-gap-fg` carries a complete palette: `#99201f` at `:root` (comfort
   inherits it) and `#f87171` under `theme-dark`. Measured 8.14 / 6.79 / 6.54:1
   in light / comfort / dark.
5. **Do not add another `font-weight` `!important`.** `html body :where(*, ::before, ::after)`
   forces `400 !important` app-wide, with opt-in allowlists below it. The badge
   joins the existing medium-emphasis `:is(...)` list instead of competing.
6. **Two of the three stuck accounts cannot self-heal, and this is not fixed
   here.** They are Apple sign-ins: Apple never returns a phone, and
   `appleOAuthEnabled: false` (2026-08-09) removed the Apple button, so they
   cannot log in to reach `complete-profile` (which does collect a phone). They
   have no password identity either. Same lockout shape as the Google cohort.
   Unblocking needs an owner decision — set a password for them (the row's
   **Set password** button is only hidden for `google`, so it works on Apple),
   or re-enable the Apple provider. The third is a legacy `invite_code` email
   signup that can log in and will be routed to `complete-profile` on its own.
7. **Verified** by lifting the real predicates into a Node harness (23 checks:
   the three real account shapes, the never-contradict invariant in both
   directions, per-field accuracy, term-gated course suppression, non-students,
   null input, and the aggregate wording) and by driving the admin Users page:
   badges match the hosted rows exactly, the eligible pending account gets none,
   a badge narrows as fields are filled and clears on completion, the sweep then
   approves that account, and bulk approve now reports the real blockers.
   Contrast measured in all three themes. `node --check` and `npm run lint`
   clean. Static cache bust: `2026-09-10.09`.

**Files touched:** `main.js`, `styles.css`, `index.html`, `CHANGELOG.md`,
`AGENTS.md`.

### 2026-09-10 — Brand assets regenerated from the current logo files
Link previews and favicons were still serving the previous MedBank mark. All of
it is now generated from `Assets/Fav icon.png` (2048x2048, transparent) and
`Assets/web Logo.png` (2528x1696, transparent) - **those two are the sources of
truth; regenerate from them rather than hand-editing anything in
`Assets/branding/`.** Shipped as `2026-09-10.05`.

1. **Both sources carry real alpha and a lot of empty margin.** Their content
   bounding boxes are 1387x1084 and 1569x474. Everything below is trimmed to the
   alpha bbox first and then re-padded deliberately - resizing the raw files
   gives a glyph that is illegible at 32px.
2. **Generated:** `favicon.png` (512), `favicon-192x192.png`, `favicon-32x32.png`
   - transparent, glyph at 86% of the canvas; `apple-touch-icon.png` (180)
   flattened onto white at 76%, because iOS composites transparency onto black
   and rounds the corners itself; `medbank-logo.png` (1400x423, transparent),
   which is what the privacy/deletion page `<img>` and the JSON-LD logo point at;
   and `og-image.png` (1200x630, opaque white), the Open Graph card.
3. **`og-image.png` is opaque on purpose.** Several preview clients render a
   transparent PNG on black. It is also the standard 1.91:1 - the old tag pointed
   at the 1400x939 logo, which is why previews cropped it into a square. `og:image`
   and `twitter:image` in `index.html` and `privacy.html` now point at it, with
   explicit `og:image:width`/`height`/`type`.
4. **The manifest's maskable icons were wrong and are now split.** Every icon was
   declared `"purpose": "any maskable"` while being transparent with the glyph at
   full bleed - Android crops a maskable icon to its own shape and fills the rest
   with black. The transparent icons are now `"any"`, and new `maskable-192.png` /
   `maskable-512.png` are opaque white with the glyph at 58% so it survives the
   safe-zone crop. Do not re-merge those purposes.
5. **`favicon-32x32.png` existed but was never linked** - added to `index.html`,
   `privacy.html` and `deletion.html`. Browsers prefer it for the tab strip.
6. **`sw.js` precache** gained the 32px favicon and both maskable icons. The
   cache name is keyed on the version query, so the cache-bust re-fetches the
   replaced image files; no separate invalidation is needed.
7. **Left alone:** `Assets/branding/medbank-logo.svg` (old artwork, referenced by
   nothing served), `favicon-source.png`, and `web-logo-hero.png`, which is a
   default course cover in `main.js`, not branding.
8. **Verified** in the browser: all eight files load at their intended
   dimensions, `og:image` resolves to the 1200x630 card, the four icon links and
   the four manifest entries resolve, and the manifest is valid JSON.

**Files touched:** `Assets/branding/*` (regenerated), `index.html`,
`privacy.html`, `deletion.html`, `manifest.webmanifest`, `sw.js`, `CHANGELOG.md`,
`AGENTS.md`.

### 2026-09-10 — Login notice, signup cleanup, dark mode paused
Frontend batch shipped as `2026-09-10.04`. No auth, access, RLS, or sync
behaviour changed.

1. **`googleMigrationNoticeHtml()` + `hasDismissedGoogleMigrationNotice()`**
   (defined just above `renderAuth`) render a one-time panel at the top of the
   login card, dismissed via `medbank_google_migration_notice_v1` in
   `localStorage`. **Browser-scoped and dismissal-based on purpose:** the reader
   is signed out so there is no user row to record against, and a notice that
   burned itself on first render would fail exactly the person who opened the
   page and left without reading. Both storage calls are wrapped in try/catch —
   a private window that throws re-shows the notice rather than hiding it.
2. **`.auth-notice` CSS is deliberately not token-based.** It lives inside
   `.auth-public-card`, which stays `rgba(255,255,255,0.9)` in all three themes,
   while `--ink`, `--muted`, `--brand` and `--brand-soft` all flip to light
   values under `body.theme-dark` — that combination rendered near-white text on
   a white card. The card itself dodges this by using `var(--text)`, which
   resolves once at `:root` and is therefore **frozen to the light palette**
   (note: the 2026-07-05 entry claims these aliases follow the active theme;
   they do not, and `--text` reading `#102a43` while `--ink` reads `#f5f5f5`
   under `theme-dark` is the proof). The notice uses fixed light-surface colours
   instead. Its button selectors are prefixed with `body` because
   `body.theme-dark .btn.ghost` is (0,3,1) and outranks `.auth-notice .btn.x`
   at (0,3,0).
3. **Invite code deleted from signup** — the field, the `data.get("inviteCode")`
   read, and the `STORAGE_KEYS.invites` check. It validated against two seeded
   demo codes in browser storage, had no admin UI, and never reached the
   profile. `STORAGE_KEYS.invites` and its seed are left in place: they are
   inert once nothing reads them, and the key appears in two sync-key lists that
   are not worth disturbing for a dead field.
4. **Phone examples moved from the signup subtitle to the input placeholder**
   in both signup variants (normal and the Google-onboarding flow). The full
   list clips on narrow phones, showing the first two formats — accepted
   trade-off for putting the hint where it applies.
5. **`THEME_DARK_ENABLED = false`** (next to `THEME_COMFORT`) pauses dark mode
   in four places: `getStoredThemePreference` resolves a stored `dark` to light,
   the `toggle-theme` cycle skips it, both button-label paths, and `applyTheme`
   as a last-resort guard. **The `index.html` first-paint bootstrap has its own
   copy of this guard and must stay in sync** — without it a browser holding a
   `dark` preference flashes a dark first paint before `main.js` corrects it.
   Restore dark by flipping both flags; nothing was deleted.
6. **`body .panel.auth-public-shell` strips the outer auth frame.** The auth
   routes render `.auth-public-card` inside a `.panel.auth-public-shell`, so the
   card sat inside a second painted box on login and signup. The shell keeps its
   grid (marketing copy beside the card) and drops background, border, radius,
   shadow, backdrop-filter and padding. The `body` prefix is load-bearing:
   `body.theme-dark .panel` / `body.theme-comfort .panel` are (0,2,1) and repaint
   background + box-shadow, so a plain `.panel.auth-public-shell` at (0,2,0) lost
   to them and the frame survived in those two themes. At (0,3,1) it also beats
   the `.auth-public-shell` padding/radius inside the <=640px block, since media
   queries add no specificity.
7. **`offerPasswordToBrowserManager()` (just above `wireAuth`) makes password
   managers offer to save.** Every auth form calls `preventDefault()` and the
   route re-render then removes the form from the DOM, so Chrome/Edge saw no
   submission and never prompted. The helper calls
   `navigator.credentials.store()` with a `PasswordCredential`. Wired at four
   sites: password login, the offline/local login fallback (real accounts land
   there when Supabase is unreachable, not just demo ones), signup (placed
   before the approved/awaiting-approval branch so it covers both), and the
   password-reset success path so the stored entry gets updated.
   - **Callers deliberately do not await it.** The prompt is browser chrome and
     survives the re-render; blocking sign-in behind it buys nothing. The helper
     swallows every error and attaches its own `.catch()`, so a dismissed prompt
     can never fail a login or raise an unhandled rejection.
   - **Safari and Firefox do not implement `PasswordCredential`** and fall back
     to their own heuristics. That is why the auth forms must remain real
     `<form>` elements carrying `autocomplete="username"` /`"current-password"` /
     `"new-password"` — on those browsers the attributes are the only signal.
     Do not remove them.
   - `window.isSecureContext` is required by `store()`; localhost qualifies.
8. **The CSP inline-script hashes were recomputed** because the theme bootstrap
   changed. When you do this, mask HTML comments first: the CSP maintenance note
   at the top of `index.html` contains a literal `<script>` that a naive regex
   matches, which swallows the JSON-LD block and silently drops its hash.
   Verified afterwards that every inline script's hash is present in the
   directive and that only the edited script's hash moved.
9. **Verified** in the browser at desktop and 375px: notice renders, dismiss
   persists across reload, *Create account* navigates and counts as
   acknowledged; legible in light, dark and comfort (dark checked before it was
   paused); signup has no invite field and the placeholder carries the formats;
   a stored `dark` preference resolves to light with no dark first paint; the
   toggle alternates light/comfort and never reaches dark; the auth shell
   reports no background, shadow, border or padding on both routes in light and
   comfort. Credential storage was exercised end to end - a real form submit
   reaches `navigator.credentials.store()` with the typed email, the password
   and the account name, and the app still routes to app-launcher - plus every
   guard: no `PasswordCredential` (Safari-like) returns false, missing
   email/password returns false, and a rejecting `store()` neither throws nor
   leaves an unhandled rejection. `node --check` and `npm run lint` clean.

**Files touched:** `main.js`, `styles.css`, `index.html`, `CHANGELOG.md`,
`AGENTS.md`, `docs/announcements/2026-09-10-google-account-migration.md`.

### 2026-09-10 — 779 Google-registered accounts archived and deleted
Every account that could sign in with Google was removed from Supabase Auth so
its email address is released for email+password re-registration: 777 students
(661 google-only, 116 google+password) and 2 admins. `code.youssefaayoub@gmail.com`
was excluded by name and still has admin access; `testadmin@medbank.com` was
never in scope. **This was data, not schema or policy** — no RLS, gating column,
or served file changed.

1. **`auth.identities` is the ground truth for "is this a Google account",
   not `profiles.auth_provider`.** That column comes from a one-time backfill
   (`20260218054626`) and is best-effort thereafter, so it can be stale or null.
   Every query here joined `auth.identities`.
2. **The delete targets `auth.users`, nothing else.** `profiles.id` is
   `REFERENCES auth.users(id) ON DELETE CASCADE` and eight tables cascade from
   `profiles`, so one delete removes the graph. Deleting the `profiles` row
   alone would *not* release the email — the `auth.users` row still holds it and
   signup keeps failing with "already registered".
3. **`archive.deleted_accounts` (migration `20260909224007`) is the record.**
   Each account was snapshotted as JSONB immediately before deletion: auth user
   + identities, full profile, enrollments, test history, blocks and items,
   platform enrollments and lesson progress, notifications and reads, device
   tokens, presence, `app_state` keys, and an activity-session summary. The
   `archive` schema is **not** in the PostgREST exposed schemas and the table has
   RLS on with no policies, so anon/authenticated cannot reach it. It is an audit
   record, not an undo button — restoring would mean new auth ids and remapping
   every `user_id`.
4. **`app_state` has no FK to `auth.users`.** 1,740 user-scoped rows (18 MB,
   keys `u:<uid>:*`) would have been left orphaned behind the deleted accounts,
   so they were deleted in the same transaction. Their keys are in the archive.
   Any future account-deletion path must do this too, or it leaks rows.
5. **Two FK groups can block a delete like this** and were checked first:
   `platform_course_coupon_redemptions.user_id` and the three
   `platform_course_coupons` provenance columns are RESTRICT against `profiles`.
   Zero targets held any, so the delete ran clean. Check them again next time —
   a coupon redemption will abort the whole statement.
6. **The delete ran inside a `DO` block that raises on a row-count mismatch**,
   so a wrong target set rolls back rather than committing. Verified after:
   0 targets remain, 0 of the 779 emails still taken, 0 orphan identities,
   profiles, enrollments, test-history, or `app_state` rows; `auth.users` and
   `profiles` both 587.
7. **Not done, and it matters:** the hosted **Google provider is still enabled**.
   The website hides the buttons (`googleOAuthEnabled: false`, 2026-09-06) but
   the Android app can still sign in with Google, which would recreate a
   google-only account and undo this. Disabling the hosted provider is an auth
   change under rule §1 and needs explicit confirmation.

**Files touched:** `supabase/migrations/20260909224007_add_account_archive.sql`,
its rollback, `docs/delete-google-users-runbook.md`, `CHANGELOG.md`, `AGENTS.md`.
Hosted data: 779 Auth users archived and deleted, 1,740 `app_state` rows removed.

### 2026-09-09 — Auto-approval switch on the admin Users page
Adds an **Auto-approve** switch beside *Approve all pending*. While it is on,
each admin dashboard poll approves the pending students who already qualify.

1. **One eligibility rule, one write path.** `approveEligiblePendingStudents()`
   (next to the approval predicates) is now the whole body of both the
   *Approve all pending* click handler and the automatic sweep. Do not
   reimplement either side: the button and the sweep must never be able to
   disagree about who qualifies (`hasCompleteStudentApprovalProfile`, per
   2026-09-05) or about how approval is written (relational profile update,
   then `syncAdminAccessChangeNow`). The handler keeps only what is genuinely
   its own — the confirm dialog, the busy flag, and the toast.
2. **`syncEnrollmentRows` is a parameter, not a dependency.** That row save is
   DOM-driven and lives inside `wireAdmin`, so only the button can pass it. The
   sweep passes nothing and instead refuses to run while any row draft is
   unsaved, so it only ever acts on stored profile data — it can never approve
   an account out from under an admin who is mid-edit.
3. **The sweep is deliberately admin-session-driven.** It runs from
   `ensureAdminDashboardPolling()`; with no admin dashboard open, nothing is
   approved. Approving without an admin present would mean writing to the
   approval gate from the database itself (a trigger or cron on
   `profiles.approved`), which is a separate decision under rule §1 and was
   explicitly not taken here.
4. **`canRunStudentAutoApprovalSweep()` is the safety gate**, and every clause
   in it is load-bearing: flag on, current user is an admin, no manual bulk
   action or force refresh running, no sweep already in flight, no unsaved row
   drafts or settling saves, no active admin user mutation or its cooldown, and
   a 15s minimum between sweeps. Do not relax these to make it feel snappier —
   the toggle already fires an immediate sweep on enable.
5. **The flag is a site setting, not local state.** `app_feature_flags` ->
   `student_auto_approval`, whose existing RLS already limits select/insert/
   update to admins, so a non-admin cannot enable auto-approval even by calling
   the helper (verified: the write is rejected with a row-level security error
   and the switch stays off). A failed *read* leaves the last known value rather
   than defaulting to on. A missing row reads as off.
6. **No schema, policy, or gating change.** Migration
   `20260909101500_add_student_auto_approval_feature_flag.sql` only seeds the
   flag row (`on conflict do nothing`); the app upserts it anyway, so applying
   it is optional and the feature works without it. Rollback provided.
7. **Verified** by lifting the real predicates into a Node harness (16 account
   shapes; pending/eligible partition, subset, agreement with the Users
   approval filter, and each missing field held back) and the real sweep guard
   into a second harness (16 blocking conditions), and by driving the running
   admin Users page: switch renders and toggles, an eligible pending student is
   auto-approved with the same stamps as the manual path, an incomplete one is
   untouched, the refactored button still refuses incomplete-only batches and
   still reports skipped counts, and a non-admin write is refused by RLS.
   `node --check` and `npm run lint` clean.
8. **Static cache bust:** `2026-09-09.03-local` (drop `-local` before shipping).

**Files touched:** `main.js`, `index.html`,
`supabase/migrations/20260909101500_add_student_auto_approval_feature_flag.sql`,
`supabase/rollbacks/20260909101500_add_student_auto_approval_feature_flag.sql`,
`CHANGELOG.md`, `AGENTS.md`.

### 2026-09-06 — Home page improvements and layout alignment
Changes on branch `homepage-improvements`:
1. **First-paint parity in `index.html`**: `index.html` previously omitted `#landing-mcqs`, `#landing-courses-platform`, and `#landing-contact`, causing noticeable layout shift when `renderLanding()` executed and leaving topbar links with missing targets before JS evaluation. All 5 sections are now pre-rendered.
2. **Sticky header scroll offset**: `.landing-scroll-section` now includes `scroll-margin-top: 5.5rem`, preventing section titles from sliding beneath the sticky `.topbar`.
3. **Dynamic hero state & explore links**: Authenticated users viewing the landing page see "Open MedBank" and "My profile", while visitors see "Log in" and "Sign up". Quick-jump anchors (`[data-scroll-to]`) allow direct exploration of the key sections.
4. **Footer copyright**: Added copyright notice to both static shell and `marketingFooterHtml()`.
5. **Static cache bust**: `2026-09-06.02`.

### 2026-09-06 — Google sign-in hidden on the website
`supabase.config.js -> googleOAuthEnabled` is now `false`, mirroring the
`appleOAuthEnabled` pattern from 2026-08-09. This is **UI visibility only** —
the hosted Google provider, `startGoogleOAuthSignIn()`, the OAuth callback in
`bootstrap.js`, and the `complete-profile` onboarding route are all untouched,
so existing Google accounts still sign in and the mobile app is unaffected.
Restore the website buttons by flipping only this flag.

1. **The empty OAuth row is removed, not just the button.** Both the login and
   signup forms wrap the whole `.auth-oauth-row` (plus login's `or` divider and
   signup's `or sign up with email` divider) in a
   `googleOAuthEnabled || appleOAuthEnabled` guard. With both providers off the
   markup would otherwise render an empty flex row and a stray divider.
2. **Wiring needed no change.** `wireAuth()` already reads both buttons with
   `document.getElementById(...)` and attaches via `googleButton?.
   addEventListener`, so an absent button is a no-op.
3. **Signup copy follows the flag.** "Use Google or sign up with email." becomes
   "Sign up with email." when Google is hidden; the phone-format examples are
   unchanged.
4. **Static cache bust:** `2026-09-06.01`.

**Files touched:** `main.js`, `supabase.config.js`, `index.html`,
`CHANGELOG.md`, `AGENTS.md`.

### 2026-09-05 — Admin Users list filters by approval status
Adds an **Approval** select to the admin Users filter form, following the
existing year/semester pattern exactly (`state.adminUserFilterApproval` →
`matchesAdminUserFilters` → render).

1. **One predicate, three consumers.** `matchesAdminUserApprovalFilter()` (next
   to `matchesAdminUserFilters`) is built on `isUserAccessApproved`, the same
   function behind the pending count and **Approve all pending**, so the filter
   can never disagree with those. Do not "simplify" it to read `isApproved`
   directly: `isUserAccessApproved` also reports a student with an incomplete
   profile as not approved even when `isApproved` is true, and those accounts
   are exactly the ones an admin needs to find.
2. **Buckets.** `pending` = `!isUserAccessApproved`; `approved` = its
   complement (the two partition the list); `incomplete` = pending **and**
   `!hasCompleteStudentApprovalProfile`, a strict subset of pending that
   isolates the accounts bulk approve skips (see 2026-08-11). Admins and
   creators are approved by construction unless explicitly unapproved, and
   non-students are never "incomplete".
3. **Unknown values are ignored, not empty.** `normalizeAdminUserApprovalFilter`
   whitelists to `ADMIN_USER_APPROVAL_FILTERS`, so a stale or hand-edited value
   falls back to "all accounts" rather than filtering everything out.
4. **Filtering happens before `ADMIN_USER_RENDER_LIMIT`**, so this is what makes
   pending accounts reachable in a long user list rather than a cosmetic filter.
5. **Selection is not cleared on filter change** — the render path already
   prunes `adminSelectedUserIds` to visible rows via `normalizeAdminUserIdList`,
   so clearing would only lose still-valid selections.
6. **No new CSS.** The field reuses the form's existing `.form-row` grid and
   stacks full-width on mobile.
7. **Verified** by lifting the real predicates into a Node harness (7 account
   shapes; partition, subset, and unknown-value invariants) and by driving the
   live admin Users page: All 6 → Not approved 1 → Approved 5 → back to 6, with
   the reset button enabling and disabling correctly. The `incomplete` bucket
   was exercised against synthetic objects through the shipped in-page
   functions, because the only hosted accounts available are real student rows.
8. **Static cache bust:** `2026-09-05.02`.

**Files touched:** `main.js`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-09-05 — Android app released; Google Play card is now a real link
The mobile app section was built with all three store cards deliberately
non-clickable (2026-08-03) because no listing URL existed. The Android build is
now published, so the Google Play card is an `<a>` to
`https://play.google.com/store/apps/details?id=medbank.com`
(`GOOGLE_PLAY_APP_URL`, defined just above `landingMobileAppsSectionHtml()`),
opening in a new tab with `rel="noopener noreferrer"`.

1. **One shared source, two copies.** `landingMobileAppsSectionHtml()` feeds
   both the homepage `#landing-mobile-app` section and the standalone
   `renderMobileAppPage()` route, so the SPA needed one edit — but the static
   `index.html` first-paint fallback mirrors the same markup and had to be
   edited to match, or the released badge would flicker back to "coming soon"
   on every load. Keep those two in sync.
2. **The other two cards are untouched.** App Store and Huawei AppGallery stay
   `<div role="listitem">` with coming-soon copy. Only the Google Play card
   carries `is-live`.
3. **Copy changes.** Status pill "Mobile apps · Coming soon" → "Android app ·
   Out now on Google Play"; card "Coming soon on / Google Play" → "Get it on /
   Google Play" with an "Available now" dot replacing the "Android" platform
   label; access note "Free to download" → "Free on Google Play". The section
   `aria-label` dropped "coming soon".
4. **CSS is appended at the end of `styles.css`**, token-based so all three
   themes work: `a.lp-store-card` resets link color/decoration, `.is-live`
   gives the brand-tinted surface and filled icon, and hover/`:focus-visible`
   states are gated behind `prefers-reduced-motion`.
5. **Static cache bust:** `2026-09-05.01`.

**Files touched:** `main.js`, `index.html`, `styles.css`, `CHANGELOG.md`,
`AGENTS.md`.

### 2026-08-11 — Stored phone/term details are no longer discarded on read
Signup details "not being recorded" was a **read** bug, not a write bug, plus a
cross-client validator mismatch. Do not re-introduce either drop.

1. **A stored phone this app cannot validate was thrown away.** Both
   `refreshCurrentUserFromRelationalProfile` (~L4647) and
   `hydrateRelationalProfiles` (~L9749) did
   `validation.ok ? validation.number : ""`, so any `profiles.phone` the website
   validator rejects resolved to empty. The admin row then rendered an empty
   phone input, and the next row save wrote `phone: null` back to Supabase —
   the student's number was erased. The Flutter app
   (`Medbank-App/lib/features/auth/models/student_profile_details.dart`)
   accepts *any* value with 8+ digits and ≤20 characters, so mobile signups
   store formats like `1004532728` or a landline that
   `validateAndNormalizePhoneNumber` rejects. That is the "some users" cohort.
   New `resolveStoredPhoneValue()` keeps the raw stored text when it cannot be
   normalized; a valid number still wins over a raw one from either source.
   Approval gating is unchanged — `hasCompleteStudentProfile()` still requires a
   valid number — so the admin now *sees* the bad number and can fix it instead
   of being told the student never entered one.
2. **A half-filled term resolved to no term at all.** Year and semester were
   gated on `hasProfileEnrollmentTerm` (both non-null) before either was used,
   so a profile with a year but no semester showed neither. New
   `resolveEnrollmentTermPair(primary, fallback)` prefers a complete pair from
   either source and only then falls back to whichever single values exist. Both
   hydration paths use it.
3. **Not fixed here:** the two clients still disagree on what a valid phone is.
   The durable fix is to align the Flutter validator with
   `validateAndNormalizePhoneNumber`, or to relax this one. Until then the
   website preserves and displays what the app stored.
4. **Verified** with a Node harness that lifts the real helpers out of `main.js`
   (12 cases: valid/normalizing formats, mobile-app formats this validator
   rejects, empty input, and all six term-pairing combinations). `node --check`
   and `npm run lint` clean. Static cache bust: `2026-08-11.02`.

**Files touched:** `main.js`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-08-11 — Bulk approve tolerates incomplete accounts
`syncEnrollmentRowsForUserIds()` saves every selected admin Users row before a
bulk approve. It previously returned `false` on the first row that failed to
save — including the "Approved students need a valid phone number, year,
semester, and course selection" case — which aborted the whole batch, so a
single incomplete account blocked approving everyone else.

It now returns `{ ok, failedUserIds }` and takes `tolerateRowFailures`. Both
bulk-approve call sites pass it: unsaveable rows are recorded and skipped, the
flush still fails the whole action (`ok: false`). `saveUserEnrollmentFromRow()`
gained `suppressValidationToast` so the batch does not emit one toast per bad
row. The confirm dialog and the result toast now state how many accounts were
skipped and what is missing. Eligibility itself is unchanged —
`hasCompleteStudentApprovalProfile()` is still the gate, so no incomplete
student is approved. Static cache bust: `2026-08-11.01`.

**Files touched:** `main.js`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-08-09 — Coupon foreign keys no longer block Video Course deletion
`adminDeletePlatformCourse()` correctly issued a direct `platform_courses`
delete, but migration `20260804205400` made both
`platform_course_coupons.course_id` and
`platform_course_coupon_redemptions.course_id` restrictive. Any course with a
coupon therefore failed before the existing module/lesson/enrollment cascades
could run.

Hosted migration `20260809114410_fix_platform_course_coupon_delete_cascade.sql`
changes the two direct course edges to `ON DELETE CASCADE`. Coupon provenance
edges from redemptions, enrollments, and module entitlements are now `NO ACTION
DEFERRABLE INITIALLY DEFERRED`: direct coupon deletion is still rejected, but a
course deletion can remove both sides of those relationships before the check
runs at transaction end. Partial indexes on the two previously unindexed
`source_coupon_id` columns keep FK checks and cascades fast. The admin warning
now names coupons and redemption records explicitly.

Verified on the hosted project with rollback-only synthetic data covering a
redeemed coupon, full-course enrollment, and module entitlement. Course delete
cascaded the full graph, direct coupon deletion remained protected, and zero
test rows remained. Static cache bust: `2026-08-09.02`.

**Files touched:** `main.js`, `index.html`, `CHANGELOG.md`, `AGENTS.md`,
`supabase/migrations/20260809114410_fix_platform_course_coupon_delete_cascade.sql`,
and its matching rollback.

### 2026-08-09 — Apple sign-in hidden; stale no-contact test users removed
`supabase.config.js -> appleOAuthEnabled` is now `false`, which removes the
Apple buttons from login/signup while leaving the configured hosted provider
and `startAppleOAuthSignIn()` path intact. Restore the website UI later by
flipping only this flag. Static cache bust: `2026-08-09.01`.

The hosted audit contained 1,308 Auth users before cleanup. No profile lacked
both its saved name and phone. Two unapproved `codex_prevtests_*@example.com`
accounts had neither user-supplied name metadata nor a phone; their visible
names were only the signup trigger's email-local-part fallback. Both had zero
enrollments, tests, course data, push tokens, coupon references, and Storage
objects and were deleted from Auth. `medbank.study2026@gmail.com` also lacked
source name/phone metadata but has a saved profile name and was deliberately
preserved.

**Files touched:** `supabase.config.js`, `index.html`, `CHANGELOG.md`,
`AGENTS.md`. Hosted data: two stale test Auth users removed.

### 2026-08-07 — Google sign-in latency on both sides of the redirect
Two unrelated stalls, both fixed. Read this before re-adding an `await` to
either path.

1. **Pre-redirect: don't bootstrap auth to build a URL.**
   `getSupabaseAuthClientForInteractiveSignIn()` used to `await
   initSupabaseAuth()` — the full callback/getSession/profile/warmup bootstrap,
   whose `getSession()` alone has a 30 s timeout — before the button could
   redirect. It now uses `getSupabaseAuthClient() ||
   getOrCreateSupabaseBrowserClient()` and fires `initSupabaseAuth()` in the
   background. `startGoogleOAuthSignIn` / `startAppleOAuthSignIn` also no longer
   go through `queueSupabaseAuthRequest`: with `skipBrowserRedirect: true`,
   `signInWithOAuth` only constructs the provider URL and writes the PKCE
   verifier, so queuing it behind an in-flight `getSession`/refresh bought
   nothing. **Do not re-queue these two calls** — the queue exists for calls
   that share the storage lock *and* hit the network.
2. **Post-redirect: the student warmup is blocking only when it must be.**
   New `runStudentPostAuthRefresh(user, reason)` (next to
   `schedulePostAuthDataWarmup`) replaces four direct
   `await ensureFreshStudentDataAfterAuth(...)` sites: the OAuth/session
   bootstrap in `initSupabaseAuthNow`, the `onAuthStateChange` SIGNED_IN path,
   the session-recovery path, and the password-login handler. It awaits the
   warmup only when `hasUsableLocalStudentContent(user)` is false; otherwise it
   defers to `schedulePostAuthDataWarmup()`. The 2026-06-22 invariant is
   preserved — a student with no cached catalog still waits, so create-test and
   analytics cannot render a false "no questions" empty state — and
   `getStudentContentReadiness()` already reports the background pass through
   `isPostAuthDataWarmupActive()` / `state.studentDataRefreshing`.
3. **Verified** in the preview: client acquisition 0 ms and authorize-URL
   construction 1 ms against the real hosted project (previously gated on the
   bootstrap), and both branches of `runStudentPostAuthRefresh` exercised with
   stubs — no cached content takes the blocking path, cached content returns
   immediately and schedules the background warmup. `node --check` and
   `npm run lint` clean.
4. **Static cache bust:** `2026-08-07.03`.

**Files touched:** `main.js`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-08-07 — Sign-in survives a stalled first connection (ISP routing fault)
**Read this before debugging "Supabase is temporarily unavailable" again — the
cause was not Supabase and not the app.**

`fzjzjzdamehxbgikiskt.supabase.co` resolves to two Cloudflare anycast
addresses. From the affected network `104.18.38.10` is **blackholed** (100%
packet loss; traceroute dies at `195.22.198.195`, an international transit hop)
while `172.64.149.246` answers in ~66 ms. Measured with
`curl --resolve`: the dead address never connects, the live one completes the
whole request in 0.39 s. A client that picks the dead address stalls ~22-30 s in
TCP connect before falling back — longer than `AUTH_SIGNIN_TIMEOUT_MS`.
Meanwhile the project reported `ACTIVE_HEALTHY` on db/auth/rest/realtime/storage
and a warmed browser fetch returned in 234 ms.

Diagnosis recipe (do this first next time, it takes a minute):
```
curl -o /dev/null -w "dns:%{time_namelookup} connect:%{time_connect} firstbyte:%{time_starttransfer}\n" https://<ref>.supabase.co/auth/v1/health
```
A near-zero `dns` with a huge `connect` means routing, not database load. Then
`dig +short <host>` and test each address with `curl --resolve host:443:<ip>`.

1. **`preconnect` + `dns-prefetch` for the Supabase origin** in `index.html`
   move the handshake to first paint. Keep them next to the font preconnects;
   they are load-bearing on bad networks, not a micro-optimization.
2. **`runSupabaseSignInWithTransientRetry()`** retries sign-in once, but *only*
   for transient errors. It returns immediately on
   `isInvalidLoginCredentialsMessage` / `isSupabaseAccessRevokedMessage` — do
   not widen this, or a wrong password will consume the auth rate limit.
3. **Deliberately not done:** the app cannot choose which IP the browser
   connects to, so there is no further client-side fix. The durable fix is a
   Supabase **custom domain** (different address set).
4. **Static cache bust:** `2026-08-07.02`.

**Also observed while diagnosing (not fixed, worth a low-traffic cleanup):**
severe table bloat with `last_autovacuum` null on the hot tables —
`test_history_entries` is 322 MB for 861 rows, `app_state` 472 MB for 2,985
rows, `user_course_enrollments` 13 MB for 4,773 rows. Planner stats are stale
(`n_live_tup` reads 0 for several populated tables). `VACUUM (ANALYZE)` is the
safe first step; `VACUUM FULL` takes an ACCESS EXCLUSIVE lock and must wait for
a low-traffic window. See `docs/supabase-disk-io-runbook.md`.

**Files touched:** `main.js`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-08-07 — Transient Supabase reads no longer lock students out
After a bulk content upload, many students were stuck on **"Course Access Needs
Attention"** and the profile page showed a permanent **"Loading..."** MedBank ID.
Neither was a real access or database problem.

1. **Invariant added: an unread enrollment index is not an empty one.** A
   timed-out/5xx `user_course_enrollments` read used to become a blocking
   `enrollment_query_failed`, which was then *persisted* onto the local user.
   `hydrateRelationalProfiles()` was worse — it swallowed the error and left
   `enrollmentDiagnosticsMap = {}`, which downstream read as a genuine
   `missing_enrollment`, so a load spike fabricated "you have no enrollment" for
   whole cohorts. Both paths now call `resolveStudentEnrollmentAccessIssue()`.
   **Do not reintroduce a code path that derives an access issue from enrollment
   data without first checking whether the read succeeded.**
2. **`ENROLLMENT_DERIVED_ACCESS_ISSUE_CODES` are non-sticky.**
   `getStudentAccessIssue()` drops a stored `enrollment_query_failed` /
   `missing_enrollment` / `inactive_enrollment` when the student currently
   resolves to courses (`getAvailableCoursesForUser`, which falls back to
   curriculum courses from the approved year/semester). Stuck students therefore
   self-heal on the next page load with no migration and no admin force refresh.
   `not_approved` / `profile_incomplete` / `missing_enrollment_term` are admin
   decisions and remain authoritative. RLS is still the real gate — the frontend
   issue is a UX affordance only, so letting a student through on a failed read
   cannot leak content.
3. **Failed reads preserve cached enrollment.** Both paths fall back to the
   existing `enrolledCourses` instead of writing `[]`, and
   `shouldBackfillStudentEnrollment` is gated on `!enrollmentFetchFailed` so a
   failed read cannot trigger a bogus enrollment "repair" write.
4. **`runSupabaseQueryWithTransientRetry()`** (next to
   `runSupabaseQueryWithAbortTimeout`) retries transient errors with exponential
   backoff; the enrollment batch read uses it.
5. **`upsertLocalUserFromAuth()` now persists `publicUserId`.** It accepted the
   override but never wrote it into `nextUser`, so every auth event/token
   refresh rebuilt the local user without it. `profiles.public_user_id` is NOT
   NULL server-side, so a missing local value always means a lost merge, never
   missing data.
6. **Static cache bust:** `2026-08-07.01`.

**Verified** by lifting the real `resolveStudentEnrollmentAccessIssue` /
`getStudentAccessIssue` out of `main.js` into a Node harness (11 cases: failed
read with and without fallback, fabricated `missing_enrollment`, genuine empty
and inactive enrollment, stale-issue clearing, admin decisions preserved), and by
driving the running app: a demo student given the exact stuck
`enrollment_query_failed` state now renders dashboard/create-test/analytics/
profile normally with the MedBank ID shown, while unapproved and
incomplete-profile students are still routed to their gates.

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
Three changes; no auth/access/RLS behavior touched.

1. **Coupon modal redesign.** `renderCourseCouponModal()` now renders a
   voucher-style dialog (`.course-coupon-card`, `.course-coupon-voucher`,
   `.course-coupon-success`). All wiring ids/actions are unchanged
   (`course-coupon-form`, `course-coupon-code`, `courses-close-coupon`,
   `courses-open-activated-course`); only markup/CSS changed. New CSS is
   appended at the end of `styles.css`, token-based for all three themes.
2. **YouTube lessons use the internal player.** `renderLessonViewer` routes
   YouTube lessons through `renderYouTubeLessonVideoPlayer()`: a
   `youtube-nocookie` embed with `controls=0&enablejsapi=1` driven by the
   shared `.lesson-video-controls` bar over the widget postMessage protocol
   (`wireYouTubeLessonVideoPlayerControls`, `youtubeLessonRuntime`). No
   external YouTube script is loaded (CSP unchanged; `frame-src` already
   allowed the embed host). A click shield + paused/ended overlays hide
   YouTube chrome; the watermark layer now renders over YouTube lessons.
   Controls markup is shared via `renderLessonVideoControlsMarkup()`. Note:
   re-renders reload the iframe (iframes cannot be detached without reload);
   the runtime restores position/rate/mute on the iframe `load` event.
   Fullscreen prefers native element fullscreen, falling back to the existing
   pseudo-fullscreen helpers.
3. **Short MedBank IDs + admin ID search fix.** `matchesAdminUserSearchTerm`
   now returns an exact match on `publicUserId` before the digits-only query
   falls into the exact-phone path (that path previously swallowed all-digit
   ID searches). Migration `20260805031500_shorten_public_user_ids.sql`
   (rollback in `supabase/rollbacks/`) renumbers `profiles.public_user_id`
   from the 8-digit range to sequential IDs starting at 100 by disabling the
   immutability trigger inside the migration only; the sequence and check
   constraint move to `>= 100`. **Not yet applied to the hosted project** —
   apply before shipping frontend copy that assumes short IDs. Demo accounts
   now use 901/902/903.
4. **Static cache bust:** `2026-08-05.01`.

**Files touched:** `main.js`, `styles.css`, `index.html`,
`supabase/migrations/20260805031500_shorten_public_user_ids.sql`,
`supabase/rollbacks/20260805031500_shorten_public_user_ids.sql`,
`CHANGELOG.md`, `AGENTS.md`.

### 2026-08-04 — Video Course public IDs, YouTube lessons, and activation coupons
Video Courses now use centralized full-course/module access. Do not treat the
presence of a `platform_course_enrollments` row as proof that every module is
open: inspect `access_scope` or call `get_my_platform_course_access()`. Existing
rows were backfilled to `full/manual`; full access includes future modules and
always overrides additive `platform_course_module_entitlements`.

Profiles have an immutable `public_user_id` numeric display/admin key; UUIDs
remain canonical. YouTube lessons store only a normalized 11-character
`youtube_video_id` plus the original URL and render through
`youtube-nocookie.com`. Coupons are globally one-time, hash-only, and redeemed
only through `redeem_platform_course_coupon()` using `auth.uid()` plus a row
lock. Plain codes are returned once by the admin generation RPC. Protected
lesson/resource rows now require exact module/full access. Uploaded Video Course
files are signed through `course-video-url`; direct student Storage SELECT was
removed. Flutter contract: `docs/video-courses-mobile-integration.md`. Static
cache bust: `2026-08-04.06`.

**Files touched:** `main.js`, `styles.css`, `bootstrap.js`, `sw.js`,
`video-courses-utils.js`, `package.json`, Video Course migrations/tests/docs,
`supabase/config.toml`, `course-video-url`, `cloudflare-stream-token`,
`CHANGELOG.md`, `AGENTS.md`.

### 2026-08-04 — Sign in with Apple enabled
The hosted Apple provider is configured for web and native sign-in. The primary
App ID is `com.medbank`; the web Services ID is `com.medbank.web`; and Supabase
accepts `com.medbank.web,com.medbank` in that order. The Apple callback points
to the hosted Supabase Auth callback, and the website feature flag is now
enabled. The client-secret JWT and `.p8` key remain outside the repository.
Static cache bust: `2026-08-04.02`.

**Files touched:** `supabase.config.js`, `index.html`, `CHANGELOG.md`,
`AGENTS.md`.

### 2026-08-03 — Account deletion moved to the legal footer
The full account-deletion block was removed from the public Contact destination.
The standalone `deletion.html` resource is now the single public page for the
request process, deleted/retained data, and retention periods. Every public
marketing route receives a shared footer with Privacy Policy and Account
Deletion links, and the static first-paint fallback mirrors it. Static cache
bust: `2026-08-03.06`.

**Files touched:** `main.js`, `styles.css`, `index.html`, `CHANGELOG.md`,
`AGENTS.md`.

### 2026-08-03 — Mobile app campaign header uses the app icon only
The duplicate horizontal MedBank wordmark was removed from the mobile app
campaign header. The square mobile app icon remains beside the coming-soon
status in both the SPA render and static first-paint fallback. Static cache
bust: `2026-08-03.05`.

**Files touched:** `main.js`, `styles.css`, `index.html`, `CHANGELOG.md`,
`AGENTS.md`.

### 2026-08-03 — Mobile store availability rows fixed
The MedBank App campaign's three store cards are now full-width compact rows
instead of narrow three-column tiles. Explicit CSS grid placement keeps icon →
store name → device badge order stable, prevents AppGallery from breaking onto
an orphaned final letter, and moves the badge below the name at 420px and
narrower. Static cache bust: `2026-08-03.04`.

**Files touched:** `styles.css`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-08-03 — Dedicated MedBank App page with real store assets
The public top bar now includes **MedBank App**. It scrolls to
`#landing-mobile-app` while already on the homepage and otherwise opens the
dedicated public `#mobile-app` route. `mobile-app` is part of `KNOWN_ROUTES`,
`PUBLIC_MARKETING_ROUTE_SET`, and `AUTH_ENTRY_ROUTE_SET`; keep those entries in
sync if this page is renamed.

The campaign uses the actual Flutter app icon, wordmark, and six English iPhone
store screenshots copied from the sibling `Medbank-App` project into
`Assets/mobile-app/`. The copies are web-sized and lazy-loaded; do not point the
website at sibling-project paths because GitHub Pages cannot serve them. The
gallery is horizontally scrollable with keyboard focus and scroll snapping.
The static `index.html` first-paint fallback mirrors the SPA markup. Static
cache bust: `2026-08-03.02`.

**Files touched:** `main.js`, `styles.css`, `index.html`, `CHANGELOG.md`,
`AGENTS.md`, `Assets/mobile-app/*`.

### 2026-08-03 — Upcoming mobile apps announced on the homepage
The public homepage now includes a responsive launch panel immediately below
the hero announcing upcoming releases on Google Play, Apple's App Store, and
Huawei AppGallery. Store cards are intentionally non-clickable until real
listing URLs exist. A phone-shaped MedBank study-loop preview provides the
single visual signature, and reduced-motion users do not receive the status-dot
animation. The same announcement appears in the static `index.html` first-paint
fallback. Static cache bust: `2026-08-03.01`.

**Files touched:** `main.js`, `styles.css`, `index.html`, `CHANGELOG.md`,
`AGENTS.md`.

### 2026-07-28 — Google indexing migration repaired after Pages URL rename
The earlier repository rename changed the public path from
`/o6u-medbank-app/` to `/Medbank-Website/`, but the old Pages URL returned a
hard 404. A separate compatibility repository now serves instant meta-refresh
redirects from the former home and privacy URLs to their canonical new
locations. Keep that legacy Pages repository live for at least one year; GitHub
Pages cannot provide custom HTTP 301 rules.

The canonical home page now has a descriptive search title/description,
Organization + WebApplication JSON-LD, an explicit sitemap discovery link, and
accurate sitemap modification dates. Its JSON-LD block is covered by the CSP
hash in `index.html`; if the block changes, recompute that hash. Static cache
bust: `2026-07-28.03`.

**Files touched:** `index.html`, `sitemap.xml`, `CHANGELOG.md`, `AGENTS.md`.
External compatibility site: `Youssef256D/o6u-medbank-app`.

### 2026-07-28 — Privacy policy now covers web and mobile releases
The canonical `docs/legal/privacy.md` and public `privacy.html` now disclose
iOS/iPadOS/Android behavior: Supabase account and learning data, Firebase Cloud
Messaging tokens and delivery information, device registration, protected
mobile session storage, local preferences, and notification controls. The
policy states that MedBank has no ads or cross-app tracking and that Sentry is
disabled in the current mobile release.

**Files touched:** `privacy.html`, `docs/legal/privacy.md`, `CHANGELOG.md`,
`AGENTS.md`.

### 2026-07-28 — Admin approval/refresh no longer blocked by push retries
The admin `Refreshing...` hang was a frontend queue-coupling problem, not a
normal Supabase free-tier request cap.

1. `flushPendingSyncNow()` no longer drains the device-push notification outbox
   unless explicitly requested. Admin approval/access writes and **Force
   student refresh** therefore finish independently from old notification jobs.
2. Notification delivery is now single-flight and bounded to five jobs per
   pass, with a 25-second per-job timeout and exponential retry backoff. When
   the notification row was saved but no registered device matches its
   audience, the job is complete (the in-app notification remains available)
   rather than being retried indefinitely.
3. Enrollment hydration and admin-presence reads have abort timeouts. Manual
   **Refresh from cloud** has a 90-second outer failsafe that clears
   `state.adminDataRefreshing`, surfaces the timeout, and restores the button.
4. The cloud status pill distinguishes admin reads (`Refreshing cloud
   data...`) from student refresh publication (`Sending student refresh...`).
5. New students no longer inherit old notifications. Hosted migration
   `20260728152618_restrict_notifications_to_post_signup.sql` adds a
   `profiles.created_at <= notifications.created_at` eligibility condition to
   the notification SELECT policy. The SPA repeats the cutoff for relational
   queries and local cached rendering.
6. Deployed `send-push-notification` v8 applies the same profile-creation cutoff
   before loading device tokens, so retrying an old notification cannot push it
   to a newer account. Student-role verification returned zero visible
   pre-signup notifications while preserving valid post-signup notifications.
7. Static cache bust: `2026-07-28.02`.

**Files touched:** `main.js`, `index.html`, `CHANGELOG.md`, `AGENTS.md`,
`supabase/functions/send-push-notification/index.ts`, migration and rollback
`20260728152618_restrict_notifications_to_post_signup.sql`.

### 2026-07-24 — Google Play account-deletion web resource
The public deletion pathway is now explicit and crawler-friendly.

1. `#contact` prominently explains how to request deletion, exposes a
   pre-addressed email action, lists deleted/retained data, and discloses the
   20-day previous-test window, normal 30-day completion target, and maximum
   90-day residual-record window unless longer retention is legally required.
2. Standalone `deletion.html` is the preferred Google Play Console deletion URL;
   it works without the SPA runtime and is linked from Contact,
   `privacy.html`, `sitemap.xml`, and the canonical legal docs.
3. Static cache bust: `2026-07-24.02`.

**Files touched:** `main.js`, `styles.css`, `index.html`, `deletion.html`,
`privacy.html`, `sitemap.xml`, `README.md`, `docs/legal/README.md`,
`docs/legal/privacy.md`, `docs/legal/deletion.md`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-07-24 — Public support email updated
The shared landing/Contact card now displays and links to
`Code.Youssefaayoub@gmail.com`, matching the Flutter app store support address.
Static cache bust: `2026-07-24.01`.

**Files touched:** `main.js`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-07-22 — Interactive notification destinations and learning deep links
Admin notifications can deep-link to allowlisted student SPA routes and exact learning context.

1. Admin Notifications has an **Open when clicked** selector for Apps home,
   MCQ Bank dashboard, Create Test, MCQ analytics, Video Courses, and Profile.
2. Migration `20260722104608_add_notification_destinations.sql` adds nullable
   `notifications.target_route` with a database CHECK constraint. Never replace
   this with arbitrary URLs; frontend and Edge Function allowlists are defense
   in depth against unsafe redirects.
3. Top-bar notification items and destination-enabled cards are accessible
   buttons. Opening one marks it read locally, queues relational read sync, and
   navigates through `navigate()`. Legacy rows with no destination remain valid.
4. `send-push-notification` forwards the selected route in the FCM data payload,
   falling back to `/notifications` for legacy rows. Its data payload also
   forwards optional MCQ Subject/topic and Video Course identifiers.
5. Create Test destinations can preselect an MCQ Subject and topic. Video
   Courses destinations can open a selected published course directly while
   the normal MCQ access and Video Course enrollment gates remain authoritative.
6. Migration `20260722110548_add_notification_deep_link_targets.sql` adds the
   constrained deep-link context columns. Static cache bust: `2026-07-22.03`.

**Files touched:** `main.js`, `styles.css`, `index.html`,
`supabase/functions/send-push-notification/index.ts`, migrations `20260722104608`
and `20260722110548`,
`CHANGELOG.md`, `AGENTS.md`.

### 2026-07-22 — One-device enforcement rolled back
The one-registered-device feature is **not active**. It was applied briefly and
then disabled because it blocked existing devices.

1. Migration `20260722032411_rollback_one_registered_device.sql` removes
   `user_devices`, the public device RPCs, private helpers, and every added
   restrictive RLS/Storage policy, restoring the previous access functions and
   anonymous `app_state` policies.
2. The static SPA and Cloudflare Stream token function contain no device claim
   or session-device gate. Do not assume `user_devices`, `claim_user_device`, or
   `check_user_device` exists in the hosted schema.
3. Both `20260722025152_enforce_one_registered_device.sql` and its rollback stay
   in the repository because both were applied to the hosted migration ledger.
4. Static cache remains `2026-07-22.01`.

**Files touched:** `main.js`, `index.html`, both device migration files,
`supabase/functions/cloudflare-stream-token/index.ts`, `CHANGELOG.md`,
`AGENTS.md`.

### 2026-07-22 — Firebase device-push delivery for admin notifications
Admin announcements now have a secure server-side push path in addition to the
existing in-app notification rows.

1. **Tokens remain private.** `push_device_tokens` has RLS enabled and no direct
   client grants. The app can register/unregister only its own token through
   authenticated RPC wrappers backed by `private` SECURITY DEFINER functions.
2. **Delivery is admin-only and idempotent.** The
   `send-push-notification` Edge Function independently validates the bearer
   token and admin profile, targets recipient/year/all audiences, sends through
   FCM HTTP v1, and records each token result in
   `push_notification_deliveries` so retries skip successful sends.
3. **Credentials stay server-side.** Never add a Firebase service-account JSON
   to the repo or frontend. Store it only as the Supabase secret
   `FIREBASE_SERVICE_ACCOUNT_JSON`. Firebase client identifiers/API keys are
   injected into the mobile build through `env.json`.
4. **Outbox retries failures.** `createRelationalNotification()` invokes the
   function after saving the row; a zero-device or provider failure is returned
   as unsuccessful so the existing browser outbox retries it.
5. **Static cache bust:** `2026-07-22.01`.

**Files touched:** `main.js`, `index.html`, `supabase/config.toml`,
`supabase/functions/send-push-notification/index.ts`, migrations
`20260722020710` and `20260722021623`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-07-21 — Post-billing Supabase restoration + renamed-site connection audit
The hosted project was restored after billing suspension and audited end to end.

1. **Auth URL corrected live.** Supabase Auth `site_url` now points to
   `https://youssef256d.github.io/Medbank-Website/`; the redirect allowlist
   includes the new URL, old URL (compatibility), and localhost. Google OAuth
   is enabled and its authorize endpoint accepts the new callback (`302`).
2. **Apple UI feature-gated.** Apple OAuth is disabled in the hosted project.
   `supabase.config.js → appleOAuthEnabled: false` now hides the Apple buttons
   instead of advertising a broken provider. Enable only after configuring the
   Apple provider and credentials in Supabase.
3. **Migration history reconciled.** The four July 6 migrations had been
   applied remotely under timestamps `20260706140112`, `20260706141024`,
   `20260706141100`, and `20260706141320`, while the repo retained older local
   timestamps. The repo now uses the real hosted timestamps and includes the
   five remote July 16 migrations. A dry run then showed only
   `20260721120000_add_mcq_subject_alias_views.sql`; it was applied successfully.
4. **Connection checks passed.** GoTrue health `200`; browser `app_state` reads
   `200`; invalid-password auth reaches `/auth/v1/token` and returns normal
   `400` (not a fetch failure); all seven Edge Functions are ACTIVE; admin
   mutation endpoint rejects unauthenticated requests with `401`; all six core
   tables exist; all four required Storage buckets exist; alias views have
   `security_invoker=true`.
5. **Cloudflare is intentionally dormant.** `cloudflareStreamEnabled` remains
   false, so video courses use Supabase Storage. Cloudflare functions are
   deployed but cannot be enabled until `CLOUDFLARE_STREAM_API_TOKEN` is added.
6. **Static cache bust:** `2026-07-21.04`.

**Files touched:** `supabase.config.js`, `main.js`, `index.html`, hosted Auth
configuration, migration history files, `CHANGELOG.md`, `AGENTS.md`.

### 2026-07-21 — "Video Courses" vs "MCQ Subjects" naming split
**Read `docs/NAMING.md` before touching anything course-related.** MedBank has
two unrelated products that were both called "Courses"; that ambiguity was the
single biggest source of agent error in this repo.

1. **Video LMS → "Video Courses".** Student route `courses` → `video-courses`;
   admin page id `course-platform` → `video-courses`
   (`ADMIN_COURSES_PLATFORM_PAGE`). Tables unchanged (`platform_*`).
2. **MCQ curriculum unit → "MCQ Subject".** Admin page id `courses` →
   `mcq-subjects` in `ADMIN_DATA_PAGES`; sidebar label "Course Topics" →
   "MCQ Subjects". The product name stays "MCQ Bank".
3. **The trap, restated:** `public.courses` / `public.course_topics` are the
   **MCQ subjects**, not the video LMS. The 13 `.from("courses")` call sites in
   `main.js` were deliberately left untouched by the rename.
4. **Legacy ids alias forward.** `LEGACY_ROUTE_ALIASES` /
   `LEGACY_ADMIN_PAGE_ALIASES` + `canonicalizeRoute()` /
   `canonicalizeAdminPage()` (defined next to the route sets) map `courses` →
   `video-courses` and `course-platform` → `video-courses`, applied in
   `readRouteFromHash()`, `resolveInitialRoute()`, `resolveInitialAdminPage()`.
5. **DB layer is additive only.** Migration `20260721120000` adds read-only
   `security_invoker` views `mcq_subjects` / `mcq_subject_topics` plus table
   comments. **No table renamed, no RLS policy touched, no FK altered** — a
   table rename would have required dropping/recreating 34 policies on live
   student data, which was explicitly rejected as too risky for a naming fix.
   The `security_invoker = true` setting is load-bearing: without it the views
   would bypass RLS. Rollback in `supabase/rollbacks/`.
6. **Verified** in preview: no console errors, `npm run lint` clean,
   `node --check main.js` passes, nav renders "MCQ Bank / Video Courses",
   admin sidebar renders "MCQ Subjects", and legacy `#courses` resolves rather
   than dead-ending.
7. **Static cache bust bumped.** `index.html` app-version is `2026-07-21.01`.

**Files touched:** `main.js`, `index.html`, `docs/NAMING.md`,
`supabase/migrations/20260721120000_add_mcq_subject_alias_views.sql`,
`supabase/rollbacks/20260721120000_add_mcq_subject_alias_views.sql`,
`CHANGELOG.md`, `AGENTS.md`.

### 2026-07-10 — MCQ section nav bar
Navigation/design only; no auth/access/sync/data behavior changed.

1. **`renderMcqSectionTabs(activeRoute)`** (`main.js`, next to
   `renderCoursePlatformTabs`) renders a `.courses-tabs .mcq-tabs` pill row —
   Dashboard / Create Test / Analytics — using `data-nav` so the existing
   body-level nav delegation handles it. Reuses `.courses-tabs` CSS for an exact
   style match (no new styles needed).
2. **Inserted** at the top of `renderDashboard()` (after the Back-to-Apps
   button), `renderCreateTest()`, and `renderAnalytics()` main panels.
3. **Verified** in preview: bar renders on all three MCQ routes, active pill
   moves on click. Completes the earlier "MCQ nav bar" TODO.
4. **Static cache bust bumped.** `index.html` app-version is `2026-07-10.04-local`.

**Files touched:** `main.js`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-07-10 — Mobile app polish batch (auth, courses, privacy, demo MCQs)
Mobile/native-focused. No auth/access/sync/data-model behavior changed.

1. **Compact OAuth row.** Login + signup wrap the Google/Apple buttons in
   `.auth-oauth-row`; new CSS makes them side-by-side, icon-only ≤640px (label
   in `.auth-oauth-label`, visually hidden on mobile). `styles.css`, `main.js`.
2. **Mobile Courses default = list.** `state.coursesLayout` initializer returns
   `list` when `matchMedia("(max-width: 640px)")` matches and no saved choice.
3. **Native privacy screen app-wide.** `setCoursePrivacyObscured()` eligibility
   now also true for `isNativeMobileAppShell() && getCurrentUser()`, so the
   `is-course-privacy-obscured` overlay covers all routes when backgrounded.
4. **Floating back button.** `.course-back-btn` mobile block: `position:relative;
   z-index:4; margin-bottom:-40px` so it overlaps the card below.
5. **Demo MCQs.** `DEMO_MCQ_QUESTIONS` (8 published, course
   "Introduction to Body Structure (BOS 101)" = Year 1 Sem 1) seeded in the
   demo-user init path when `isLocalDemoAuthEnabled()` and no local questions.
   Verified: create-test shows 8 usable questions + 4 topics for the demo student.
6. **Still TODO (not in this batch):** YouTube-style lesson layout (full-width
   video on top, then title/description/mark-complete, then course nav) and an
   MCQ section nav bar mirroring the courses tabs for create-test/analytics/MCQ.
7. **Static cache bust bumped.** `index.html` app-version is `2026-07-10.03-local`.

**Files touched:** `main.js`, `styles.css`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-07-10 — Native app opens on login (no marketing site)
Routing-only change for the Capacitor native shell. Web (GitHub Pages) is
unchanged — it still opens on `landing`. No auth/access/sync/data behavior changed.

1. **New helper `isNativeMobileAppShell()`** (`main.js`, right after
   `AUTH_ENTRY_ROUTE_SET`). Detects the native shell from window/location only
   (no `SUPABASE_CONFIG` dependency, since it runs before that const): true for
   `window.__MEDBANK_MOBILE_APP__`, `window.__SUPABASE_CONFIG.forceMobileAuthRedirect`,
   `Capacitor.isNativePlatform()`/`cordova`/`ReactNativeWebView`, or a
   `capacitor:`/`ionic:`/`file:` protocol.
2. **Initial route.** `resolveInitialRoute()` maps any `PUBLIC_MARKETING_ROUTE_SET`
   route to `login` and defaults to `login` (instead of `landing`) in the native shell.
3. **Runtime guard.** `render()` redirects any marketing route to `login`
   (signed out) or the app (`admin`/`app-launcher`, signed in) when native.
4. **Verified** in preview by toggling `window.__MEDBANK_MOBILE_APP__`: native →
   `/landing` no longer renders `.landing-simple`; web (flag off) still shows it.
5. **Static cache bust bumped.** `index.html` app-version is `2026-07-10.01-local`.

**Files touched:** `main.js`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-07-07 — Mobile native app shell (Capacitor prep), phase 1
Design/structure only; no auth, access, sync, or data behavior changed. The app is being wrapped with Capacitor, so the mobile view is moving toward native app-shell patterns. All changes are mobile-scoped (`@media (max-width: 640px)`); tablet/desktop are untouched.

1. **Courses redesign confined to mobile.** The earlier uncommitted Courses changes (flattened `.panel.courses-shell` + `.courses-toolbar-card`, single-row `.courses-stats-row`, and the Cards/List `renderCoursesLayoutToggle`) applied to all sizes; they are now wrapped in mobile media queries. `renderCoursePlatformRowsMarkup` gates the list layout behind `isCoursesMobileViewport()` (`matchMedia("(max-width: 640px)")`) so desktop/tablet always render the card grid; the toggle bar is `display:none` above 640px.
2. **Bottom tab bar.** Added `<nav id="mobile-tabbar">` in `index.html` (after `</main>`), populated by `syncMobileTabBar()` in `main.js` (called at the end of `syncTopbar()` + its restore-pending early return). Student-only, hidden on public/auth routes and `session`/`review`. Tabs: Apps (`data-nav="app-launcher"`), MCQ Bank (`data-action="open-mcq-bank"`, if `isUserMcqAccessEnabled`), Courses (`data-action="courses-home-tab"`), Profile. Uses the existing body-level click delegation (`main.js` ~L16541/16730) — no new listeners.
3. **Safe area + clearance.** `index.html` viewport gained `viewport-fit=cover`. CSS: `.mobile-tabbar` uses `env(safe-area-inset-bottom)`; `body.has-mobile-tabbar .app-shell` reserves bottom padding so the fixed bar never covers content (session route keeps its own padding).
4. **Touch/press.** 44px min-height floor for `.top-nav button`/`.btn`/`.user-menu-trigger` on mobile; tab press-scale + `prefers-reduced-motion` guard. Tab-bar styling is token-based (`--surface`/`--line`/`--brand`/`--muted`) so light/dark/comfort all work.
5. **Single navigation path (mobile).** With the bottom bar as the one primary path, the top `#private-nav` is hidden via `body.has-mobile-tabbar #private-nav { display:none }` (≤640px only). It was pure duplication: app-launcher tabs mirror the bottom bar, Courses section tabs also render in-page via `renderCoursePlatformTabs` → `.courses-tabs` (`main.js` ~L44284/44837), and MCQ Create/Analytics live in the dashboard `.dash-quick-actions` (`main.js` ~L23603). Admins have no bottom bar, so their top nav is untouched. Also: compact app-bar `env(safe-area-inset-top)` padding, `-webkit-overflow-scrolling`/`overscroll-behavior-y: contain`, tap-highlight removal — all mobile-scoped.
6. **Static cache bust bumped.** `index.html` app-version is `2026-07-07.24-local` (drop `-local` before production).

**Files touched:** `index.html`, `main.js`, `styles.css`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-07-06 — Landing first-paint fallback fix
Visual-only startup fix: the static `index.html` `#app` fallback still contained the old "Medical MCQ practice platform." hero, which could flash on refresh/first load before `main.js` replaced it with `renderLanding()`. Replaced the fallback with the current simplified landing hero so the first paint and hydrated render match.

1. **Static cache bust bumped.** `index.html` app-version is `2026-07-06.06-local` (preview/local; drop `-local` before production).

**Files touched:** `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-07-06 — Restore MCQ card green
Visual-only reversal after owner review: restored the light-theme `.exam-question-card` background to the prior soft green-blue (`#c4dde5`) and border (`#b9d3da`) from the older MCQ screen. Selected/correct/wrong answer colors and exam logic were not changed.

1. **Static cache bust bumped.** `index.html` app-version is `2026-07-06.05-local` (preview/local; drop `-local` before production).

**Files touched:** `styles.css`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-07-06 — Supabase sync overhaul (approval reverts, stale banks, admin speed, DB hardening)
Fixed the reported sync problems: approvals reverting to pending, slow admin dashboard sync, and students stuck on stale question banks. Touches `main.js`, `supabase/functions/admin-set-user-access` (deployed v6), and three new hosted migrations.

1. **Per-user timestamp merge replaces the 30s wall clock.** Admin user writes stamp `user.profileUpdatedAt` (centrally in `save()` when `userSyncScope` is ADMIN + `profileSyncIds`; the approval path stamps the server's `profiles.updated_at` from the update's `select`). `shouldPreferRecentLocalUserData(user, serverUpdatedAtIso)` now compares per-user timestamps (legacy clock only as fallback for unstamped rows); `hydrateRelationalProfiles` persists `profileUpdatedAt = max(local, server)` on merged rows. `overlayConcurrentAdminUserWrites` additionally overlays name/email/phone.
2. **Flush freshness guard.** `flushRelationalWrites` sends `getUsers()` (freshest local snapshot) for the users key instead of the queued snapshot, so a stale queued payload can't re-push old approval/access flags via `syncProfilesToRelational`. `scheduleRelationalWrite` with `force: true` now bypasses and unblocks `blockedStorageKeys`.
3. **Edge Function consistency.** `admin-set-user-access`: one retry w/ backoff on auth ban updates; on approve-flow auth failure the profile `approved` flag is reverted (consistent-deny) and returned in `revertedProfileIds`.
4. **`content_versions` signal (hosted migration `20260706140112`; originally authored locally as `20260706120000`).** One-row-per-scope table; statement triggers on `questions`/`question_choices` bump the `questions` version; SELECT-only RLS for `authenticated`; added to the realtime publication. `refreshStudentDataSnapshot` compares it against local `mcq_question_content_version` (STORAGE_KEYS.questionContentVersion) and forces question hydration when it moved; `ensureContentRealtimeSubscription` also listens to `content_versions` UPDATEs. `REQUIRED_QUESTION_CATALOG_REFRESH_VERSION` remains as legacy backstop. Rollback in `supabase/rollbacks/`.
5. **Admin poll fast path.** `hydrateRelationalProfiles(user, {skipIfUnchanged:true})` (used only by the 30s dashboard poll via `refreshAdminDataSnapshot({skipUnchangedProfiles:true})`) probes newest `profiles.updated_at` + exact count and skips full hydration when unchanged (cursor cleared in `resetRelationalSyncState`). `fetchRowsPaged` fetches pages in parallel waves of 4 after a full first page.
6. **DB hardening (user-confirmed).** Hosted migration `20260706141024` adds 19 FK indexes. Hosted migration `20260706141100` consolidates duplicate permissive policies on questions/question_choices/courses/course_topics/profiles/app_feature_flags/test_block_items (merged `items_write` ALL policy into per-command policies whose predicates are the exact OR of the originals) and initplan-wraps `auth.uid()`/helpers on those + `user_activity_sessions`; verified behavior-preserving by identical row counts under real student and admin JWTs before/after; rollback recreates originals verbatim. Hosted migration `20260706141320` revokes anon/authenticated EXECUTE on internal definer RPCs, anon on `get_admin_question_count_summary`, and pins search_path on `private.course_code_key`/`course_name_key`. These were originally authored locally under `20260706121000`, `20260706122000`, and `20260706123000`; the repo now uses the actual hosted migration timestamps so `supabase db push` stays in sync. Remaining advisor items deliberately deferred: `platform_*` duplicate SELECT policies (low traffic) and the Auth leaked-password-protection dashboard toggle (manual step).
7. **Housekeeping.** Deleted stray uncommitted `database/migrations/20260701_remove_forced_admin_promotion.sql`. Note: the multi-tab refresh-trigger "seen token" race suspected earlier does **not** exist — tokens are marked seen only after a successful refresh.
8. **Static cache bust bumped.** `index.html` app-version is `2026-07-06.04-local` (drop `-local` before production).

**Files touched:** `main.js`, `index.html`, `supabase/functions/admin-set-user-access/index.ts`, `supabase/migrations/20260706{120000,121000,122000,123000}_*.sql`, `supabase/rollbacks/20260706{120000,122000}_*.sql`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-07-06 — Landing contact routing, owner details, GSAP motion, mobile auth trim
Follow-up to the landing rebuild. Content/design + motion only; no auth/access/data behavior changed.

1. **Courses CTA → Contact.** The Courses section button is now `data-nav="contact"` ("Contact us about courses") instead of `signup`, so prospective course owners reach the platform rather than self-registering.
2. **Contact shows owner details, not a form.** `landingContactBodyHtml()` renders a contact card — Youssef Ayoub · MedBank owner, `tel:+201004532728` (displayed `+20 100 453 2728`), and `mailto:youssefayoub2525@gmail.com` — for contact and pricing. `landingContactSectionHtml()` (landing scroll `#landing-contact`) and the standalone `renderContact()` route both use it, so they stay consistent. The old `#support-form` was removed; `wireContact()` no-ops safely when the form is absent. (This is a deliberate public listing of the owner's phone/email at the user's request — not a secret, does not violate the frontend-secrets rule.)
3. **GSAP on the landing.** Extended `setupGsapMarketingPageMotion` (on-load hero/head + card stagger) and `getGsapRouteRevealTargets` (scroll reveals) with the new `.landing-simple` selectors: `.lp-eyebrow`/`.lp-hero-title`/`.lp-hero-lede`/`.lp-hero-actions`/`.lp-hero-note`/`.lp-kicker`/`.lp-product-title`/`.lp-product-lede` (intro) and `.lp-points li`/`.lp-contact-card`/`.lp-product-head` (reveal). Reuses the existing reduced-motion gating and ScrollTrigger batch. Verified: gsap loaded, ScrollTrigger active (6 triggers), `data-gsap-marketing-wired=1`.
4. **Mobile auth trim.** `.auth-public-copy` (the "Welcome back" marketing copy + benefit chips on login/signup) is set to `display:none` inside the existing `@media (max-width: 960px)` block — that's where the auth shell goes single-column, i.e. the stacked "mobile" presentation. Desktop (>960px) still shows it (`display:grid`, verified).
5. **Verified** at 1200px and 375px: Courses CTA resolves to `contact`, tel/mail hrefs correct, no console errors, GSAP active, mobile auth copy hidden / desktop shown.
6. **Static cache bust bumped.** `index.html` app-version is `2026-07-06.03-local` (preview/local; drop `-local` before production).

**Files touched:** `main.js`, `styles.css`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-07-06 — Simplified landing + split into MCQ Bank / Courses pages
Reworked the public landing from a loud single-scroll marketing page into a calm, simple site with two dedicated product pages. Content/IA + design only; no auth, access, or data behavior changed.

1. **`renderLanding` rebuilt.** Four sections now: a neutral centered Home hero (`MEDBANK` eyebrow, `Protected courses + a medical MCQ bank.` with a teal `+` signature, one-line lede, Log in / Sign up), an **MCQ Bank** section, a **Courses** section, and a trimmed Contact form. The old two-column `.mb-hero` + `.mcq-specimen`, the six `.feature-showcase-card`s, the four-tier `.pricing-tier` table, and the About timeline were removed from the landing.
2. **Two dedicated product pages.** Added marketing routes `mcqs` (MCQ Bank) and `courses-platform` (Courses) — chosen to avoid colliding with the existing student `courses` route. Each renders both as a scroll section on the landing (`#landing-mcqs`, `#landing-courses-platform`, so the scroll-spy in `wireLanding` keeps working) and as a standalone route via `renderMcqBankPage()` / `renderCoursesPlatformPage()`. Shared markup lives in `landingMcqBankSectionHtml()` / `landingCoursesSectionHtml()`. Both routes were added to `KNOWN_ROUTES` and `PUBLIC_MARKETING_ROUTE_SET`, with `switch(state.route)` cases.
3. **Nav trimmed.** `index.html` `#public-nav` is now Home / MCQ Bank / Courses / Contact. The `features` / `pricing` / `about` routes + `renderFeatures`/`renderPricing`/`renderAbout` are **retained** (still reachable by direct `#features` / `#pricing` / `#about` URL) but unlinked — nothing deleted, so this is reversible. Follow-up option: delete those three functions/routes if the simpler site is confirmed.
4. **CSS scoped.** New styles live under `.landing-simple` in `styles.css` (appended after `#landing-home`), using existing tokens (`--brand`, `--text`, `--muted`, `--line`, `--surface-strong`, `--radius-md`, `--font-display`). The older `.mb-hero` / `.mcq-specimen` / `.feature-showcase` / `.pricing-*` / `.about-*` classes are left in place, now unused by the landing.
5. **Verified** at 1200px and 375px (home, both product sections, contact, nav scroll + scroll-spy, standalone `#mcqs`) with no console errors. `node --check main.js` passed.
6. **Static cache bust bumped.** `index.html` app-version is `2026-07-06.02-local` (preview/local; drop `-local` before production).

**Files touched:** `main.js`, `styles.css`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-07-06 — Mobile exam-session visual refresh
Calmed the mobile MCQ exam screen after a visual review flagged it as loud and cramped. Design-only; no exam logic, scoring, sync, or access behavior changed.

1. **Eliminate ("strike") control redesigned.** The per-option eliminate button rendered a bordered box containing a struck-through "S" (`.exam-choice-strike`), top-aligned down the right edge of every option — it read as broken/mysterious. It is now a quiet ghost control: transparent border, `opacity: 0.45` at rest, vertically centered (`align-self: center`), with a subtle hover/focus background and a red active state only when a choice is eliminated. The ambiguous `<span>S</span>` glyph in `main.js` (choice render ~L25592) was replaced with an inline strikethrough SVG.
2. **Question card softened.** `.exam-question-card` changed from a saturated teal fill (`background: #c4dde5; border: #b9d3da`) to a white surface with a hairline border (`rgba(35,52,102,0.1)`) and a subtle shadow, so it no longer competes with the blue selected / green correct / red wrong states. Added faint per-row dividers, rounded padded option rows, and bumped the selected tint (`0.06 → 0.10`) so the chosen option reads as a clear blue pill. The `body.theme-dark`/`body.theme-comfort` `.exam-question-card` overrides (styles.css ~L8561/8583) were left intact.
3. **Quiz-nav cells rounded.** `.exam-nav-item` radius `6px → 9px` for cohesion with the refreshed card.
4. **Verification.** The exam session is behind auth + live Supabase data, so it was verified via a temporary standalone mock rendered against the real `styles.css` at 375px in the preview tooling (mock file removed after). `node --check main.js` passed.
5. **Static cache bust bumped.** `index.html` app-version is `2026-07-06.01-local` (preview/local; drop `-local` before production).

**Files touched:** `main.js`, `styles.css`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-07-05 — CSS custom-property alias fix
Fixed 7 orphan `var()` references in `styles.css`, found via a `/design-sync` re-sync.

1. **Root cause.** Rules used `var(--text)`, `var(--border)`, `var(--brand-dark)`, `var(--accent-strong)`, `var(--shadow-tiny)`, `var(--radius-xs)`, `var(--shadow-medium)` — none of which were ever defined. Only differently-named canonical tokens existed: `--ink`, `--line`, `--brand-strong`, `--accent`, `--shadow-soft`, `--radius-sm`, `--shadow`.
2. **Fix.** Added the 7 as `:root`-level aliases (`--text: var(--ink);`, etc., right after `--data-warn`). Because the canonical tokens are redefined per theme (`body.theme-dark`, `body.theme-comfort`), a single `:root` alias resolves through to the active theme's value automatically — no per-theme duplication needed.
3. **Design-sync config corrected too.** `.design-sync/config.json`'s `runtimeFontPrefixes` still listed the removed "Bricolage Grotesque"; updated to `["Source Sans 3", "Inter"]` to match what `index.html` actually loads. Removed a dead `.design-sync/missing-tokens.css` + `cfg.tokensGlob` from an earlier unfinished attempt at this same fix (that mechanism silently never wired in — `copyTokens` requires `cfg.tokensPkg`, not just `tokensGlob` — and its invented hex values didn't match the real palette anyway).
4. **Static cache bust bumped.** `index.html` app-version is `2026-07-05.01`.

**Files touched:** `styles.css`, `index.html`, `.design-sync/config.json`, `.design-sync/NOTES.md`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-07-01 — Approval no longer reverts to unapproved
Fixed a race where approving a user (or toggling access) could snap back to "pending" a moment later.

1. **Root cause: stale-snapshot clobber in `hydrateRelationalProfiles()`.** The hydration reads its local-users + server-`profiles` snapshot at function start, then does slow paged fetches. An admin approval landing mid-flight was overwritten when the hydration saved its stale snapshot. The pre-existing `shouldPreferRecentLocalUserData` guard made it worse by locking in the stale `existing.isApproved === false`.
2. **Fix: `overlayConcurrentAdminUserWrites(nextUsers, hydrationStartedAt)`.** Before the hydration's `saveLocalOnly(STORAGE_KEYS.users, ...)`, if `relationalSync.lastUserLocalWriteAt > hydrationStartedAt`, the current (fresh) local `isApproved`/`approvedAt`/`approvedBy`/`mcqAccessEnabled`/`coursesAccessEnabled`/`authAccessKnownActive`/assigned-courses/year/semester are overlaid onto the matching hydrated rows so the admin action wins.
3. **Safe signal.** Only `USER_RELATIONAL_SYNC_SCOPE_ADMIN` writes stamp `lastUserLocalWriteAt` (`shouldStampRecentLocalUserWrite`); the hydration's own `server_backfill` writes do not, so normal hydration is untouched and only genuine concurrent admin mutations trigger the overlay.
4. **Approve action sequence unchanged.** Enrollment sync → DB approval → auth-access sync ordering (required for RLS) is preserved; only the post-hydration reconciliation changed.
5. **Static cache bust bumped.** `index.html` app-version is `2026-07-01.05`.

**Files touched:** `main.js`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-07-01 — CSP connect-src sourcemap fix
Silenced repeated `Refused to connect to 'https://cdn.jsdelivr.net/sm/....map'` CSP console errors.

1. **Sourcemap fetches are now allowed.** With DevTools open, the browser fetches sourcemaps for the CDN libraries (Lucide/GSAP/supabase-js) from jsDelivr's `/sm/` service. The CSP `connect-src` only allowed `self` + Supabase, so every fetch was blocked and logged. Added `https://cdn.jsdelivr.net` and `https://unpkg.com` to `connect-src` in `index.html`.
2. **No new origin exposure.** Both hosts are already trusted in `script-src`; this only permits sourcemap/companion fetches from the same script CDNs.
3. **Static cache bust bumped.** `index.html` app-version is `2026-07-01.04`.

**Files touched:** `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-07-01 — Marketing "Answer Key" redesign
Gave the public landing/features/pricing routes a distinct, subject-true visual identity without changing the static-SPA deploy model. Design-only; no business/auth/access logic touched.

1. **Hero signature is an MCQ specimen.** `renderLanding` now leads with a two-column hero: thesis headline (highlighter-swiped differentiator phrase) + a live-looking clinical MCQ card with A–E options, the correct answer resolved, and a short explanation. This embodies the one thing pure-LMS competitors lack.
2. **Structural motif replaces decoration.** Feature cards use meaningful mono section codes (`MCQ / Video / Blocks / Review / Devices / Admin`) via a new `.feature-code` element instead of the old decorative `01–06` `.feature-card-icon`. Pricing is a 4-tier table (`.pricing-tier-grid`) with tabular figures and a quiet `.pricing-notes` billing bar (replacing the `.pricing-steps-grid` badges). Standalone `renderFeatures`/`renderPricing` mirror the landing sections.
3. **Theme-safe palette + one motion moment.** All new colours come from existing tokens (`--brand`, `--accent`, `--text`, surfaces) so light/dark/comfort stay coherent. New CSS is appended and scoped; a single `prefers-reduced-motion`-gated animation reveals the specimen's check + explanation on load. A `--mb-mono` system monospace stack drives the exam-metadata labels (zero font-load cost).
4. **Static cache bust bumped.** `index.html` app-version is `2026-07-01.03`.

**Files touched:** `main.js`, `styles.css`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-07-01 — Question sync 409 cleanup
Fixed a Supabase 409 during background `mcq_questions` relational sync.

1. **Server question IDs now win over local cache.** `syncQuestionsToRelationalUnsafe()` always refreshes the Supabase `external_id` → `id` mapping before question upserts instead of trusting cached `question.dbId` values.
2. **Primary keys are not rewritten from stale tabs.** Old browser caches can no longer make a question upsert try to update `questions.id`, which previously failed when `question_choices` already referenced the real row.
3. **Static cache bust bumped.** `index.html` app-version is `2026-07-01.02`.

**Files touched:** `main.js`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-07-01 — Production hardening and auth cleanup
Prepared the current update set for production push by documenting the security/auth changes and removing preview-only cache-bust state.

1. **Forced-admin email promotion was removed.** Frontend profile bootstrapping/admin role controls no longer special-case specific email addresses, and the canonical hosted-schema change lives in `supabase/migrations/20260701000000_remove_forced_admin_promotion.sql`.
2. **Edge Function CORS is stricter.** Admin, agent, and Cloudflare Stream functions strip wildcard allowed origins, fall back to the GitHub Pages origin, and return `Vary: Origin` when reflecting an allowed origin.
3. **The static shell has defense-in-depth CSP.** `index.html` now includes a GitHub Pages-compatible meta CSP with matching inline-script hashes, and Apple OAuth buttons reuse the existing Supabase OAuth redirect flow.
4. **Static cache bust bumped for production.** `index.html` app-version is `2026-07-01.01`.

**Files touched:** `main.js`, `styles.css`, `index.html`, `supabase/functions/*`, `supabase/migrations/20260701000000_remove_forced_admin_promotion.sql`, `CHANGELOG.md`, `AGENTS.md`, `CLAUDE.md`, `docs/ARCHITECTURE.md`.

### 2026-06-30 — Landing/pricing repositioning
Repositioned the public marketing copy toward the secure course-platform + MCQ story (inspired by competitor ukkera.com) and applied an active-student pricing model.

1. **Hero + Features now lead with the platform story.** `renderLanding` and `renderFeatures` present secure course-video streaming, cross-device study, and exam-style practice, with the integrated course-aligned MCQ bank called out as the unique differentiator no pure-LMS competitor offers.
2. **Pricing is now pay-per-active-student.** Both the landing `#landing-pricing` section and the standalone `renderPricing` route show tiered per-active-student pricing (15/5/4/3 EGP for 1–100 / 101–500 / 501–1,000 / 1,001+), plus storage (80 EGP/GB one-time, 5%/5GB discount up to 50%, free at 1,000+), wallet billing (1,000 EGP min), and a 14-day money-back note.
3. **Marketing copy only — no billing exists.** Access remains approval-based (`profiles.approved`/access flags). No Stripe/billing/wallet logic was added; these are display-only marketing values.
4. **Static cache bust bumped.** `index.html` app-version was `2026-06-30.05-local` for preview testing before the production hardening update moved it to `2026-07-01.01`.

**Files touched:** `main.js`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-06-30 — Admin create authorization validator fix
Fixed a typo in the new `admin-create-user` Edge Function auth gate.

1. **Valid Auth UUIDs now pass.** The function's UUID regex now includes the standard fourth UUID group, matching the older delete/access admin functions.
2. **Create-user no longer false-fails as unauthorized.** Real Supabase admin session user IDs now pass the initial acting-admin validation before the profile role check.
3. **Static cache bust bumped.** `index.html` app-version is `2026-06-30.04` for preview testing.

**Files touched:** `supabase/functions/admin-create-user/index.ts`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-06-30 — Admin-created user cloud login fix
Fixed admin-created email/password accounts that could be saved locally without a matching Supabase Auth identity.

1. **Admin create now uses Auth.** Added `supabase/functions/admin-create-user`, which verifies the acting admin, creates the Supabase Auth user with a confirmed email/password, writes the matching `profiles` row, and disables access for unapproved students.
2. **The dashboard no longer reports fake success.** `main.js` now calls the create-user Edge Function before adding a Supabase-managed user locally; if cloud creation fails, the user is not added locally.
3. **Local-only duplicates can be repaired.** Re-adding the same email while signed in as a Supabase admin converts a local-only user row into a real Supabase Auth/profile identity instead of blocking on "Email already exists."
4. **Enrollment sync remains after creation.** Once the Auth/profile IDs exist, the existing profile/enrollment relational sync handles assigned courses.
5. **Static cache bust bumped.** `index.html` app-version is `2026-06-30.02` for preview testing.

**Files touched:** `main.js`, `index.html`, `supabase/config.toml`, `supabase/functions/admin-create-user/index.ts`, `README.md`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-06-30 — Legal page content source and public privacy URL
Added canonical source copy for legal/trust pages and a store-listing Privacy Policy URL without changing the static SPA runtime.

1. **Legal Markdown now exists.** Added `docs/legal/privacy.md`, `terms.md`, `support.md`, and `deletion.md` with front matter for the sync/generation layer.
2. **Privacy is publicly hosted.** Added standalone `privacy.html` and listed it in `sitemap.xml`; store forms can use `https://youssef256d.github.io/o6u-medbank-app/privacy.html`.
3. **Copy matches MedBank architecture.** The pages mention the static GitHub Pages frontend, hosted Supabase source of truth, optional Google sign-in, Cloudflare Stream course-video path, admin/audit workflows, and 20-day previous-test retention.
4. **No SPA route wiring yet.** App routing, service worker precache, and generated legal pages were intentionally left untouched so the sync layer can wire these sources separately.

**Files touched:** `privacy.html`, `sitemap.xml`, `docs/legal/README.md`, `docs/legal/privacy.md`, `docs/legal/terms.md`, `docs/legal/support.md`, `docs/legal/deletion.md`, `README.md`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-06-29 — Previous tests 20-day retention
Added automatic cleanup for previous-test history.

1. **Hosted history is pruned.** Added `delete_old_test_history_entries(20)` and a Supabase Cron job that runs daily at 02:17 UTC, deleting `test_history_entries` older than 20 days.
2. **Stale writes are blocked.** Added a `test_history_entries` trigger that skips inserts/updates older than the 20-day window, so old open tabs cannot reinsert deleted history.
3. **Backups are pruned too.** The helper also removes old completed previous-test sessions from `mcq_sessions` app-state payloads so old deleted history cannot rehydrate later.
4. **Frontend matches retention.** Local session cache, relational hydration, session backup, and session-history sync all enforce the same 20-day window.
5. **Students are warned.** The Previous Tests panel now says previous tests are kept for 20 days and older history is automatically deleted.
6. **Static cache bust bumped.** `index.html` app-version is `2026-06-29.09-local` for preview testing.

**Files touched:** `main.js`, `index.html`, `supabase/migrations/20260629192817_retain_previous_tests_20_days.sql`, `supabase/migrations/20260629193447_enforce_previous_test_retention_on_write.sql`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-06-29 — Cloud status pending-count cleanup
Fixed a misleading dashboard cloud-status loop where session safety backups could appear as user-visible unsynced changes.

1. **Session backup still syncs.** The `mcq_sessions` app-state backup remains queued/flushed for recovery, but it is hidden from the user-facing pending-change count.
2. **Dirty session state is not double-counted.** When relational session history is already queued, `sessionSyncRuntime.dirty` no longer adds a second pending item to the status pill.
3. **Already-synced test history is not re-queued.** Completed sessions with Supabase `dbId`s are skipped when building the relational history payload; Aside confirmed the stuck live tab had 69 already-synced `mcq_sessions` pending.
4. **Static cache bust bumped.** `index.html` app-version is `2026-06-29.08-local` for preview testing.

**Files touched:** `main.js`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-06-29 — Student question catalog cache refresh
Fixed stale browser question banks after the full hosted question repair.

1. **Cloud signal sent.** Updated the global `mcq_student_refresh_trigger` payload in hosted Supabase with `mcq_questions`, `mcq_course_topics`, and `mcq_curriculum` so open student tabs force a content refresh.
2. **Local stale banks are bypassed.** Added `mcq_question_catalog_refresh_version`; students who have not seen the `2026-06-29-full-question-repair-v2` catalog force a relational question refresh before trusting old cached counts.
3. **Full course blocks are allowed.** Removed the old 500-question Create Test cap so the count can show and generate all 572 Gynecology questions.
4. **Static cache bust bumped.** `index.html` app-version is `2026-06-29.07-local` for preview testing.

**Files touched:** `main.js`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-06-29 — Full question usability repair and fade cleanup
Finished the hosted question-bank repair and fixed a stuck route-fade state.

1. **All questions are usable.** Added/applied a Supabase migration that repaired draft shell rows from the preserved `g:mcq_questions` backup, restored missing backup-backed Neurology rows, and published archived rows that already had valid answer data.
2. **No MCQ content was invented.** The repair only used backup payloads with at least two choices and at least one correct answer.
3. **Live database verified clean.** Hosted Supabase now reports 3,024 total questions, 3,024 published questions, 3,024 published usable questions, and 0 non-published or missing-answer rows. Gynecology is 572/572 usable.
4. **Interrupted fades recover.** `cleanupGsapPageMotion()` now clears route animation handles/classes and inline opacity/blur/transform props so refresh rerenders cannot leave the dashboard washed out.
5. **Static cache bust bumped.** `index.html` app-version is `2026-06-29.05-local` for preview testing.

**Files touched:** `main.js`, `index.html`, `supabase/migrations/20260628234242_repair_all_question_usability.sql`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-06-29 — Student refresh button reliability
Tightened student manual refresh wiring without changing the underlying Supabase sync model.

1. **Student refresh buttons are centralized.** `wireStudentRefreshButtons()` now owns the shared loading state and call to `refreshStudentAnalyticsNow()`.
2. **Create-test recovery buttons work.** Loading/error panels shown from create-test now bind their `Get Updates` button instead of rendering a dead control while content hydration recovers.
3. **Question-choice indexes support count checks.** The admin question-count migration now adds safe indexes on `question_choices(question_id)` and correct choices so the database summary and choice hydration use indexed lookups.
4. **Static cache bust bumped.** `index.html` app-version is `2026-06-29.04-local` for preview testing.

**Files touched:** `main.js`, `index.html`, `supabase/migrations/20260629003000_add_admin_question_count_summary.sql`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-06-29 — Admin/student Supabase sync count reliability
Improved data-sync correctness and speed for dashboard question counts without changing the static SPA deployment model.

1. **Admin question counts are database-backed.** Added `get_admin_question_count_summary()` so admin dashboard totals/course rows are computed in Supabase instead of from whichever question rows the browser has hydrated.
2. **Admin refresh stays lightweight.** Dashboard/user refresh now fetches users, courses/topics, notifications, site flags, and the count summary, while full question-row hydration remains scoped to Questions/Bulk Import or explicit heavy refresh paths.
3. **Question data quality is visible.** Admin dashboard now separates total, published, student-usable, published-but-blocked, draft, and archived counts by course.
4. **Static cache bust bumped.** `index.html` app-version is `2026-06-29.03-local` for preview testing.

**Files touched:** `main.js`, `index.html`, `supabase/migrations/20260629003000_add_admin_question_count_summary.sql`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-06-29 — Gynecology topic alias filter fix
Fixed a create-test zero-question state caused by stale cached Gynecology topic
aliases after the hosted Supabase topic merge.

1. **Topic aliases now canonicalize in filters.** `Gynecological endocrinology`
   matches `Gynecologic Endocrinology`, and `Female genital infection` matches
   `Female Genital Infections`.
2. **Create-test topic options dedupe by lookup key.** The topic picker now
   prefers topic names present on published usable questions when a configured
   stale alias and a live question topic share the same canonical key.
3. **Static cache bust bumped.** `index.html` app-version is
   `2026-06-29.02-local` for preview testing.

**Files touched:** `main.js`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-06-29 — Faster student Supabase sync
Reduced how long student routes wait on Supabase after login/page load without
weakening the existing profile, enrollment, or question-bank checks.

1. **Student refresh is split by priority.** The automatic login/page-load
   refresh now waits for the critical relational pass (courses/topics,
   profile/enrollment, and questions), then queues notifications, helper
   app-state keys, and session-history hydration in the background.
2. **Critical reads run in parallel.** Courses/topics, profile/enrollment, and
   question catalog hydration now start together because Supabase RLS enforces
   the access checks server-side.
3. **Question catalog hydration uses larger pages.** The question page size is
   now 1000 rows, matching the catalog RPC cap and reducing round trips for
   larger banks.
4. **Manual/full refresh remains thorough.** Explicit refresh paths still await
   the non-critical hydration work so admin/user flows that expect a full sync
   keep their behavior.
5. **Static cache bust bumped.** `index.html` app-version is
   `2026-06-29.01-local` for preview testing.

**Files touched:** `main.js`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-06-29 — MCQ question visibility data repair
Fixed a hosted Supabase data issue where some admin-visible MCQ rows could not
appear in student-generated tests because they were published without usable
answer choices or correct-answer flags.

1. **Invalid duplicate rows were removed.** Published question rows with missing
   usable answer data were deleted only when a usable same-stem question already
   existed in the same course and the invalid row had no test-block references.
2. **Remaining invalid rows were drafted.** Published rows without enough
   non-empty answer choices or without any correct choice were moved back to
   `draft` instead of being filled with placeholder answers.
3. **Gynecology topics were combined.** Duplicate/synonymous Gynecology topic
   labels were merged into one active topic per concept for Basic Gynecology,
   General Gynecology, Female Genital Infections, and Gynecologic Endocrinology.
4. **All-course verification passed.** Live SQL checks confirmed zero published
   questions across all courses with unusable choice/correct-answer data and
   zero case/spacing duplicate topic-name groups after applying the migration.

**Files touched:** `supabase/migrations/20260628212914_repair_mcq_question_visibility_and_gyne_topics.sql`,
`CHANGELOG.md`, `AGENTS.md`.

### 2026-06-28 — Student dashboard icon refresh
Improved the student dashboard stat/action icons using a static-SPA-safe icon library.

1. **Lucide loads through bootstrap.** `bootstrap.js` now loads Lucide from jsDelivr with unpkg fallback before `main.js`, without introducing a bundler dependency.
2. **Dashboard icons use Lucide.** `studentSvgIcon()` maps student stats/actions to Lucide icons (`target`, `timer-reset`, `list-checks`, `database-zap`, etc.) and still returns inline SVG fallbacks if Lucide is unavailable.
3. **Static cache bust bumped.** `index.html` app-version is `2026-06-28.12-local` for preview testing.

**Files touched:** `bootstrap.js`, `main.js`, `styles.css`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-06-28 — Public hero scale cleanup
Adjusted public page hero sizing and the landing CTA area after visual review.

1. **Outer hero titles are smaller.** Marketing hero headings now use a lower desktop/mobile clamp so public headers do not dominate the viewport.
2. **Landing CTA is no longer boxed.** The login/create-account controls remain in place, but the surrounding landing auth card border, background, blur, padding, and shadow were removed.
3. **Static cache bust bumped.** `index.html` app-version is `2026-06-28.10-local` for preview testing.

**Files touched:** `styles.css`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-06-28 — Public-only full-frame shell
Changed the outer marketing layout so public pages use the full browser frame while logged-in app pages keep the centered card shell.

1. **Full-frame is route-scoped.** `body.is-public-marketing-route` now controls the edge-to-edge `.app-shell` and applies only to `landing`, `features`, `pricing`, `about`, and `contact`.
2. **Private pages keep cards.** The default `.app-shell` is back to the centered `1200px` card layout, with the existing wider admin/session exceptions preserved.
3. **Scroll reveal is public-only.** GSAP item reveal/ScrollTrigger targets now exclude auth and logged-in routes, so inner app cards do not animate into view while scrolling.
4. **Static cache bust bumped.** `index.html` app-version is `2026-06-28.08-local` for preview testing.

**Files touched:** `main.js`, `styles.css`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-06-28 — Home and auth page simplification
Simplified the public landing screen and made authentication routes more prominent after visual review.

1. **Landing is calmer.** The home hero now uses a shorter headline, centered copy, compact proof chips, and a focused login/create-account card instead of the busier simulated MCQ preview.
2. **Auth routes have dedicated layouts.** Login, signup, Google onboarding completion, and forgot-password routes now use `auth-public-*` shell/card/form classes with stronger primary actions and clearer explanatory copy.
3. **Responsive and motion coverage was updated.** New auth/landing elements stack cleanly on mobile and participate in the existing GSAP route reveal target system.
4. **Static cache bust bumped.** `index.html` app-version is `2026-06-28.06-local` for preview testing.

**Files touched:** `main.js`, `styles.css`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-06-28 — Public page visual polish
Expanded the public marketing polish beyond About/Features while preserving the static GitHub Pages SPA model.

1. **About now has visual relief.** Added three static SVG illustrations under `Assets/branding/` for the study workspace, review flow, and analytics/progress story; these are local assets with no runtime API dependency.
2. **Landing, Pricing, and Contact were redesigned.** Landing now has a simulated MCQ/review preview and proof cards; Pricing uses plan/process cards; Contact uses support-routing cards, a signal card, form, and FAQ tiles.
3. **GSAP marketing motion was broadened.** The existing marketing-page motion now covers the new visual/card systems while preserving `prefers-reduced-motion` gating.
4. **Static cache bust bumped.** `index.html` app-version is `2026-06-28.05-local`; the new SVGs are included in `sw.js` precache.

**Files touched:** `main.js`, `styles.css`, `index.html`, `sw.js`, `CHANGELOG.md`, `AGENTS.md`, `Assets/branding/about-*.svg`.

### 2026-06-28 — Public About and Features refresh
Expanded the public marketing routes while preserving the static GitHub Pages SPA model.

1. **Features is now a polished marketing page.** The route uses a large hero, proof chips, and premium feature cards covering focused block creation, exam rhythm, review, analytics, and admin workflows.
2. **About now tells the MedBank story.** Added stronger positioning copy, an "Our start" vertical timeline with milestone/date labels, and principle cards for the product direction.
3. **GSAP page motion was extended.** Marketing pages now animate hero text, feature cards, and the About timeline rail/nodes through existing GSAP runtime hooks, with reduced-motion gating intact.
4. **Local cache bust bumped.** `index.html` app-version is `2026-06-28.04-local` for preview testing.

**Files touched:** `main.js`, `styles.css`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-06-28 — MedBank identity refresh
Renamed the public-facing product identity from the previous university-branded name to MedBank while preserving the static GitHub Pages deployment model.

1. **Visible identity is now MedBank.** Page title, meta descriptions, nav brand, landing hero, public route copy, admin/report labels, manifest name, docs, and package metadata now use MedBank naming.
2. **Brand assets were refreshed.** Added `Assets/branding/medbank-logo.png` and `.svg`, updated landing/social/precache references, and regenerated the hero brand asset without university-specific text.
3. **Deployment path remains unchanged.** Canonical URLs still point to `/o6u-medbank-app/` until the GitHub repository/pages path is renamed.
4. **Local cache bust bumped.** `index.html` app-version is `2026-06-28.03-local` for preview testing.

**Files touched:** `index.html`, `main.js`, `bootstrap.js`, `sw.js`, `manifest.webmanifest`, `package.json`, `package-lock.json`, `README.md`, `CHANGELOG.md`, `AGENTS.md`, `styles.css`, SQL/docs snapshots, and `Assets/branding/*`.

### 2026-06-28 — Typography refresh
Replaced the playful heading font with a cleaner, more premium medical-study
font pairing.

1. **Headings now use Geist.** The app loads Geist 400/500/600/700 from Google
   Fonts and routes `--font-heading`, `--font-display`, and admin display text
   through it.
2. **MCQ reading stays on Inter.** Body text, stems, options, explanations,
   buttons, and admin UI continue using Inter for high readability.
3. **Font weights are explicit.** Both Geist and Inter now load 400/500/600/700
   to avoid browser-synthesized semi-bold/bold text across dashboards and exam
   surfaces.
4. **Static cache bust bumped.** `index.html` app-version is `2026-06-28.01`.

**Files touched:** `index.html`, `styles.css`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-06-27 — Student content loading speed
Reduced how often approved students are held on the "Checking Your Course Bank"
loading panel while Supabase content sync is still running.

1. **The dashboard can render during sync.** The student dashboard no longer
   blocks on the full question-bank refresh after access checks pass; its
   question-bank stat shows a small syncing indicator until questions arrive.
2. **Usable cached question banks can render immediately.** Create-test and
   analytics readiness now checks whether the current student already has
   assigned courses and usable published questions locally before showing a
   blocking loading panel.
3. **First-load safety stays intact.** Students with no usable local content
   still wait for the first Supabase refresh instead of seeing a false empty
   state in create-test/analytics, and real query errors still surface when
   there is no local fallback.
4. **Background sync is preserved.** The refresh continues to run and the
   existing sync status/button show that updates are in progress.
5. **Static cache bust bumped.** `index.html` app-version is `2026-06-27.03`.

**Files touched:** `main.js`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-06-27 — Custom font system
Replaced the older Manrope/Sora CSS import with a static-SPA-friendly Google
Fonts setup in `index.html` and centralized font variables in `styles.css`.

1. **Fonts load from the document head.** The app now preconnects to Google
   Fonts and requests only Bricolage Grotesque 500/700 and Inter 400/500 with
   `display=swap`; no CSS `@import` is used.
2. **Typography is routed through variables.** `--font-heading` and
   `--font-body` drive the app, with the older UI/display/admin variables kept
   as aliases so existing selectors remain maintainable.
3. **Reading surfaces stay body-focused.** MCQ stems, answer options,
   explanations, and rationales explicitly use Inter even when an option is
   implemented as a button.
4. **Static cache bust bumped.** `index.html` app-version is `2026-06-27.02`.

**Files touched:** `index.html`, `styles.css`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-06-27 — GSAP animation runtime
Installed the official GSAP agent skills into `.agents/skills/` and wired GSAP
into the static SPA without changing the deploy model.

1. **GSAP loads through the existing bootstrap path.** `bootstrap.js` now loads
   GSAP 3.13 and ScrollTrigger from public CDNs in the background, registers
   ScrollTrigger when present, and leaves the CSS motion fallback active if the
   CDN is unavailable.
2. **Route and card motion now use GSAP when available.** `main.js` adds
   GSAP-powered route intro timelines, card hover movement, and ScrollTrigger
   reveal hooks for offscreen cards. Admin, exam session, and review surfaces
   stay conservative.
3. **Accessibility fallback is preserved.** `prefers-reduced-motion` skips GSAP
   motion, and the existing CSS route animation remains the fallback.
4. **Static cache bust bumped.** `index.html` app-version is `2026-06-27.01`.

**Files touched:** `bootstrap.js`, `main.js`, `styles.css`, `index.html`,
`CHANGELOG.md`, `AGENTS.md`, `skills-lock.json`, `.agents/skills/*`.

### 2026-06-22 — Admin user create refresh fix
Fixed the admin Users dashboard race where a newly added/edited local user could
briefly appear, then lose admin-entered fields after the next Supabase profile
refresh.

1. **Recent admin user data is protected during relational hydration.**
   `hydrateRelationalProfiles()` now actually applies the existing
   `shouldPreferRecentLocalUserData()` decision when resolving name, role,
   phone, approval/access flags, year/semester, and assigned courses. This keeps
   freshly entered admin form data from being overwritten by stale or incomplete
   profile rows while Supabase catches up.
2. **False student access issues are avoided during the same short window.**
   Missing-enrollment diagnostics are delayed while recent local enrollment data
   is intentionally preferred.
3. **Safe merge diagnostics were added.** The debug log reports only profile
   id/email/role and which field groups were protected; it does not log
   passwords, tokens, question data, or secrets.
4. **Static cache bust bumped.** `index.html` app-version is `2026-06-22.03`.

**Files touched:** `main.js`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-06-22 — Mobile responsiveness polish
Scoped CSS-only mobile refinements. No business logic, Supabase, auth,
enrollment, course, question, video, or desktop layout behavior was changed.

1. **MCQ answer controls are easier to tap on phones.** The existing mobile
   exam media query now gives radio controls, answer text, and submit actions
   larger touch targets while preserving the desktop exam layout.
2. **Admin side navigation has a mobile scroll affordance.** The admin sidebar
   horizontal tab rail now fades at the right edge on phones, making it clearer
   that additional admin sections can be swiped into view.
3. **Static cache bust bumped.** `index.html` app-version is `2026-06-22.02`
   so clients fetch the updated mobile stylesheet.
4. **Browser checks performed.** Verified public auth, student launcher/MCQ
   dashboard, Courses dashboard, lesson placeholder, MCQ session/review,
   student profile, and admin dashboard/users at phone widths with Playwright.

**Files touched:** `styles.css`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-06-22 — Student content access reliability
Fixed stale/early empty states for approved enrolled students.

1. **Auth/content warmup now waits for first student content refresh.** The
   post-auth path awaits the existing boot refresh that loads profile,
   enrollment, courses/topics, and questions before dashboard/create-test can
   claim content is empty.
2. **Question hydration has explicit read state.** `main.js` now tracks
   student question-read status as `idle`, `loading`, `success`, or `error`.
   Dashboard, create-test, and analytics use this to distinguish loading,
   access issues, true zero questions, and query/database errors.
3. **Safe diagnostics added.** Access-decision logs include route, status, and
   row counts only. They do not log question stems, answers, tokens, or secrets.
4. **Courses platform admin enrollment changes now signal students.** Admin
   approve/enroll/remove flows queue the existing student refresh signal with
   `platform_*` keys, and students reload Courses platform data when those keys
   arrive.
5. **Static cache bust bumped.** `index.html` app-version is `2026-06-22.01`.

**Files touched:** `main.js`, `index.html`, `CHANGELOG.md`, `AGENTS.md`.

### 2026-06-18 — Safety & tooling pass (no behavior change to live site)
Performed a multi-part hardening/cleanup pass. **The live site was not affected:
no served file changed behaviorally.** All changes are reversible.

1. **innerHTML / XSS escaping audit (VERIFIED CLEAN — no patches needed).**
   Enumerated all 60 `.innerHTML` assignments and every `${...}` interpolation
   in HTML/attribute/style context. Findings:
   - `escapeHtml()` (main.js ~L40314) is used 525×; discipline is strong.
   - The one field that appeared unescaped — `choice.id` at the session/review
     render sites (e.g. L23624–23635, L24863–24865) — is provably safe: every
     code path into rendering passes through `normalizeQuestionChoiceEntries` →
     `normalizeQuestionChoiceLabel`, which whitelists the label to exactly
     `["A","B","C","D","E"]`. Any other value is discarded. So `choice.id` can
     never carry markup.
   - All `href=`/`src=`/`style=`/`data-action=` interpolations resolve to static
     literals, numerics, or already-escaped values.
   - **No edits to `main.js` were required.** No fabricated patches were added.

2. **esbuild + ESLint tooling scaffolded (deploy NOT flipped).** Added
   `package.json`, `build/esbuild.config.js`, `eslint.config.cjs`. The committed
   `main.js` stays the served source of truth; `dist/` is gitignored.

3. **CI extended.** `.github/workflows/validate-changes.yml` now runs
   `npm run lint` and `npm run build` in addition to the existing `node --check`
   + file-existence checks. Live deploy model unchanged.

4. **`/api` Node admin layer deprecated in place.** Added `@deprecated` headers
   to `api/*.js` pointing to the canonical Edge Functions. Files retained for
   the optional Vercel/Netlify hosting path. README updated with a
   "Canonical admin endpoints" note.

5. **Schema snapshots marked non-authoritative.** Added banner comments to root
   `schema.sql` and `database/schema.sql` clarifying they are historical
   snapshots and that `supabase/migrations/` is canonical. No SQL content
   changed.

6. **Cross-tool docs added.** Created this `AGENTS.md` and `CHANGELOG.md`.

**Files touched:** `AGENTS.md`, `CHANGELOG.md`, `README.md`, `package.json`,
`build/esbuild.config.js`, `eslint.config.cjs`, `.gitignore`,
`.github/workflows/validate-changes.yml`, `api/_supabase.js`,
`api/admin-delete-user.js`, `api/admin-set-user-access.js`,
`api/admin-set-user-password.js`, `schema.sql`, `database/schema.sql`.
**Files NOT touched (behaviorally):** `index.html`, `main.js`, `bootstrap.js`,
`supabase.config.js`, `sw.js`, `styles.css`, all migrations, all Edge Functions.
