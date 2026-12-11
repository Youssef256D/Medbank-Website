# CLAUDE.md — MedBank

Guidance for Claude Code in this repo. The shared cross-tool rulebook is
**@AGENTS.md** (read it — it holds the hard rules and the load-bearing traps; the full
refactor log is in [`docs/refactor-log.md`](docs/refactor-log.md), search it before
editing an area). The
architecture map, feature inventory, and risk analysis are in
[`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md). This file is the quick index; do
not duplicate those — point to them.

## Overview

MedBank is a medical-student MCQ study app: a **static SPA served as-is from
GitHub Pages** with **hosted Supabase** (Postgres + Auth + RLS + Edge Functions)
as the single source of truth. No build step runs in the deploy path. The
browser uses only the anon key; privileged work happens in Edge Functions.

## Stack

- Vanilla JS SPA — `main.js` (single flat scope, **not** a module or
  IIFE): one mutable `state` object, one `render()` router on `state.route`.
- `bootstrap.js` loads supabase-js + GSAP + Lucide from CDNs, then loads `main.js`.
- `styles.css`: light/dark/comfort themes.
- Supabase: migrations in `supabase/migrations/`, Edge Functions in
  `supabase/functions/` (not all deployed ones have source here — see status notes).
- Optional tooling: esbuild + ESLint (not deployed; see `package.json` scripts).
  GSAP (CDN) is the real animation runtime.

## Key commands

- **No local dev server.** It's a static site — open `index.html`, or use the
  preview tooling. Supabase is hosted, no local DB.
- **Schema changes:** add a timestamped migration in `supabase/migrations/` and
  `supabase db push --dns-resolver https` to the hosted project. Never edit the
  stale `schema.sql` snapshots.
- **Deploy:** push to `main` → `validate-changes.yml` runs → `deploy-pages.yml`
  ships the repo root to GitHub Pages.

## Conventions

- **Served files are shipped as-is:** `index.html`, `main.js`, `bootstrap.js`,
  `supabase.config.js`, `styles.css`, `sw.js`. Keep `main.js` runnable as a plain
  classic `<script>` — no bundler dependency in the runtime.
- **Cache-bust on every served-file change:** bump `app-version` in `index.html`.
  Use `YYYY-MM-DD.NN-local` for preview/local testing, `YYYY-MM-DD.NN` for
  production (drop `-local` when shipping).
- **Routing:** add a route = `renderXxx()` + `wireXxx()` reached via `render()`.
- **Escaping:** wrap every user-controlled string going into `innerHTML` with
  `escapeHtml()` (search `function escapeHtml`). Choice labels are whitelisted to `A`–`E` via
  `normalizeQuestionChoiceLabel`.
- **Design tokens:** colours, radii, spacing, type scale and font live in
  `design-tokens/tokens.json`; `npm run tokens` writes the marked regions of
  `styles.css` (and the app's Dart file — see `design-tokens/README.md`).
  Never hand-edit between the `design-tokens:*` markers; CI checks them.
- **Fonts:** Figtree for headings and body (`--font-heading`/`--font-body`),
  same as the Flutter app, loaded from Google Fonts in `index.html` head.
- **Sync keys:** relational tables are primary; `app_state` is legacy/offline only,
  namespaced `g:<key>` (global) / `u:<uid>:<key>` (user-scoped).
- **Log a refactor entry** at the top of `docs/refactor-log.md` + `CHANGELOG.md` for changes other tools
  should know about.

## Architecture pointers

- Full map, data flow, feature health, security, mismatches → `docs/ARCHITECTURE.md`.
- Directory layout & data model → `@AGENTS.md` §2–3.
- Admin endpoints (canonical Edge Functions vs. deprecated `api/`) → `@AGENTS.md` §6.
- Access is **approval-based, not payment-based** — no Stripe/billing exists;
  gating is `profiles.approved` / `mcq_access_enabled` / `courses_access_enabled`.

## Immutable rules (do NOT do without explicit confirmation)

1. **Never alter Supabase RLS policies, auth, or access-gating tables** (`profiles`
   approval/access flags, `app_state` RLS) without explicit user confirmation.
2. **Never put secrets in frontend files.** `main.js`, `bootstrap.js`,
   `supabase.config.js`, `index.html` may contain only the hosted URL + anon key.
   Service-role keys / agent tokens / LLM keys live only in Edge Functions.
3. **Schema changes go in migrations only**, applied to the hosted project. The
   root/`database` `schema.sql` files are stale snapshots — do not edit to change
   live schema.
4. **Don't flip the deploy to built/minified output** — that's a separate explicit
   decision that must also update `sw.js` precache + `bootstrap.js` script src.
5. **Don't extend the deprecated `api/*.js`** — extend the Edge Function instead.
6. Prefer additive, reversible changes; this repo is shared by multiple AI tools.

## Status notes

- **No admin here since 2026-12-11** (owner decision). Admin work happens at
  medbank-admin.pages.dev, the Medbank-App admin web build; add admin
  features there, never back here. `/admin` only points to it. Keep
  `supabase/functions` — medbank-admin calls them.

Migrations and Edge Functions verified against the hosted DB on 2026-09-20; the
rest of this section dates from 2026-06-30.

- **Hosted DB ↔ repo migrations: reconciled 2026-09-20** — 98 in the repo, 98 in
  the hosted ledger, with two known and deliberate exceptions:
  `20260910120000_app_popups` is applied here but lives in the sibling
  `Medbank-App` (Flutter) repo, and `20260909101500_add_student_auto_approval_feature_flag`
  is in this repo but never applied (the app upserts the flag row itself, so it
  is optional — see the 2026-09-09 refactor log entry).
  **Do not assume this stays true:** migrations have repeatedly been applied to
  the hosted project without being committed. Check with
  `supabase_migrations.schema_migrations` before trusting this line.
- **Admin layers (2026-09-30): pending.** Migrations `20260930030000` and
  `20260930030100` are in the repo but **not applied**, and five Edge
  Function changes are not deployed. Steps: `docs/admin-layers-runbook.md`.
  Once applied, every new admin table/page needs an area (AGENTS.md entry).
- **Edge Functions:** 12 are deployed (checked 2026-09-30), 9 have source in
  `supabase/functions/`. No source here: `dispatch-notification-pushes`,
  `delete-my-account`, `verify-play-integrity`, `sign-in-with-phone` — their
  source is in the Flutter repo (`Medbank-App/supabase/functions/`); the
  deployed `dispatch-notification-pushes` was checked byte-identical to it on
  2026-10-27. The deployed `send-push-notification` is newer than the copy
  here (Flutter repo has the current one). Deploy these from the Flutter repo,
  never from here.
- **Course Platform (LMS):** live — 9 platform tables, 1 published course.
- **Hermes AI agent:** removed 2026-10-19 (owner decision) — page, the
  `admin-agent-tool` Edge Function and the four `admin_agent*` tables
  (migration `20261019200000_drop_hermes_admin_agent`). Do not rebuild it.
- **Cloudflare Stream:** parked (`cloudflareStreamEnabled: false`, pending
  billing); Edge Functions deployed, app falls back to Supabase Storage video.
- `framer-motion` removed from `package.json` 2026-10-27. See
  `docs/ARCHITECTURE.md` §7 for the follow-up list.
- **Backups / restore:** `docs/backup-restore-runbook.md`.
- **CI** runs `npm test`, `npm run check:anon` (signed-out callers must not
  read paid content or user data on the hosted project) and
  `npm run check:migrations` (repo vs. hosted ledger) and `npm run check:rls`
  (`supabase/tests/rls_signed_in.sql`: acts as a real student, an unapproved
  student and an admin, always rolls back). The last two need the
  `SUPABASE_ACCESS_TOKEN` repo secret and are skipped without it. A migration
  applied from the Flutter repo goes in `supabase/migration-drift-allowlist.json`.
