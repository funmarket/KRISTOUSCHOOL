# KRISTOU SCHOOL — PROGRESS

Status: **DATED REPOSITORY AND RUNTIME EVIDENCE ONLY** — read the newest dated entry at the end; older entries are preserved as historical snapshots.

This file records verified state in `funmarket/KRISTOUSCHOOL`. It is not a product contract, architecture decision, or implementation plan. Historical claims from `funmarket/Kristou` are not evidence for this repository.

## Baseline recorded during canonical documentation migration

- Target repository: `funmarket/KRISTOUSCHOOL`.
- Starting branch/head before this documentation change: `main` at `4be9b83b8b1d09bd9d282d3c08eaa71b6699ce32`.
- Existing implementation is a Vite/React UI prototype with mock-driven in-memory state and a placeholder Supabase client configuration.
- No Supabase CLI project, committed migrations, database schema, RLS policies, Edge Functions, authentication integration, real-data connection, or deployed backend was found in the starting tree.
- Prototype authentication accepts mock/fallback identities and is not production authentication. Pickup state transitions are client-side and are not safe or authoritative.
- Documentation migration was committed as `9bacf69` and PR #3 was opened against `main`. GitHub now reports PR #3 merged by account `funmarket` at `2026-11-10 00:51:39 +01:00`, after its initial open-state check. This task did not issue a merge command.
- After that merge, the product owner reaffirmed that Web username/password, optional non-login email, Telegram WebApp authentication/linking, and one canonical User remain unchanged. The clarification is on follow-up commit `294b630`; it requires a separate review against `main` and has not been merged.
- `git diff --check` passed for the documentation changes. Application builds/tests were not run because no application code changed. No Supabase project has been provisioned or changed.

## Historical source note

Product and architecture material was migrated from `funmarket/Kristou` because the product owner requested `funmarket/KRISTOUSCHOOL` become the canonical source of truth. Old branch names, commit SHAs, CI/deployment outcomes, database status, and progress entries were intentionally not carried forward as current evidence. Refer to the old repository only for historical provenance, not current implementation status.

## Evidence discipline

For every future entry, record exact branch/HEAD, files changed, migrations, tests/builds, CI, and runtime/deployment proof actually observed. Clearly state what remains unverified. Do not convert plans, source presence, mock screens, or a successful build into proof of secure product behavior.

## Phase 1 implementation work (2026-11-10)

- Created local Supabase CLI configuration under `supabase/config.toml`, an empty synthetic-only `supabase/seed.sql`, and a committed canonical foundation migration under `supabase/migrations/20261110020000_canonical_foundation.sql`.
- A destructive legacy-table cleanup migration was intentionally **not retained** after the owner confirmed that no Supabase tables are to be deleted while the project is still being built.
- The foundation migration revokes browser-role table/sequence privileges, enables and forces RLS, and creates explicit deny-by-default policies for `anon` and `authenticated` until the verified identity bridge and feature-specific allow policies are implemented.
- Updated the frontend translation dictionary, stable LTR shell behavior for Arabic language changes, and mobile/Telegram-safe login modal viewport handling.
- Verified `npm run lint`, `npm run build`, and `git diff --check` locally. Supabase CLI reset and remote migration application were not run because the CLI is not installed in this environment and the remote cleanup is destructive.

## Continuation reconciliation (2026-11-10)

- Inspected the continuation handoff archive, the requested feature branch, the read-only `funmarket/Kristou` reference repository, and the current Supabase integration surface.
- Removed obsolete wording about shared or additional-school product scope from the current repository documents. The product boundary is stated directly as KRISTOU SCHOOL only.
- Updated `src/lib/supabase.ts` to remove the embedded project URL and mock key. The browser client is now unavailable until runtime URL and publishable/anon key configuration is supplied, and `requireSupabaseClient()` fails with an explicit configuration error.
- Added `docs/REMOTE_SCHEMA_INVENTORY.md`. It records the supplied handoff audit for `bzerboixpbwfvmbnbzxd` and the current authorized connector evidence for a different project, `ofppapwofhovhroyjtkc`, which currently reports no public tables. This mismatch blocks schema pull, generated types, migration baselining, and remote changes.
- No Supabase remote mutation was performed. No existing table, data, grant, policy, function, storage object, or migration history was changed.

## Telegram visitor, registration, and linking plan (2026-11-11)

- Created local branch `feature/telegram-visitor-linking` from clean `main` at `3e978d8955d18718d191e7eb438f424baf2d6622`; PR #9 remains a separate open database/function branch and was not modified.
- Added `docs/TELEGRAM_VISITOR_LINKING_PLAN.md` covering anonymous public browsing, Telegram-first app-account creation, explicit Web-account linking, later Web-credential attachment, security gates, sequence, and acceptance tests.
- Updated the product requirements and ADR-015 to record the owner's 2026-11-11 clarification: Telegram visitors may browse public content, and users may create an app account through the Telegram Mini App; app signup remains distinct from school admission, and all paths resolve to one canonical User.
- Clarified the canonical model that Telegram-first account creation still requires a compatible `auth.users`/profile mapping.
- This is planning/documentation only. No UI, function, migration, tests, commit, push, Supabase mutation, deployment, or real Telegram authentication was performed. The secure Telegram session/provisioning mechanism remains an explicit implementation gate.


## Telegram auth/session feasibility review (2026-11-11)

- Reviewed Telegram's official Mini App `initData` verification procedure, Telegram Login OIDC documentation, Supabase Auth `admin.createUser` documentation, the current feature-branch `telegram-auth` and `telegram-link-challenge` functions, and the source-controlled auth foundation migration.
- The feature-branch Mini App verifier uses `SHA-256(botToken)` instead of Telegram's documented `HMAC-SHA-256(key="WebAppData", message=botToken)` key derivation; it also does not reject future `auth_date` values. Telegram-first account creation inserts a profile without first creating its FK-required `auth.users` row and returns profile data rather than a Supabase session. The challenge lookup/consume sequence is not an atomic single-use claim.
- Supabase Admin `createUser` alone does not establish the client session the shared app/RLS path needs. Telegram Login OIDC is a separate flow from Mini App `initData`; current live Auth service version compatibility was not verified, and adopting OIDC would require an explicit product/ADR change.
- Accordingly, no backend/auth-bridge implementation, migration, test, commit, push, Supabase mutation, deployment, or genuine Telegram end-to-end test was performed. Public visitor mode remains unauthenticated. The session/provisioning design is still the blocking gate.
- Research sources: [Telegram Mini App validation](https://core.telegram.org/bots/webapps#validating-data-received-via-the-mini-app), [Telegram Login OIDC](https://core.telegram.org/bots/telegram-login), [Supabase Auth admin createUser](https://supabase.com/docs/reference/javascript/auth-admin-createuser), [Supabase Auth issue #2534](https://github.com/supabase/auth/issues/2534).


## Telegram identity model clarification (2026-11-11)

The owner clarified that Telegram access does not need a Supabase Auth session. Telegram Mini App `initData` may serve as the identity proof sent to protected Edge Functions, where the server must validate its Telegram signature, resolve the canonical KRISTOU user, and enforce every operation's authorization. Telegram's own login state does not by itself authorize access to KRISTOU database rows or bypass server-side checks.

A new source check found that Supabase Auth's GoTrue Admin Create User handler rejects requests with neither email nor phone. Telegram Mini App `initData` does not include a verified email/phone claim. This means the existing `profiles.id REFERENCES auth.users(id)` foundation still cannot create a Telegram-only canonical user without an unsupported synthetic contact. Supabase anonymous Auth users are not a substitute for persistent Telegram identity because they cannot sign back into the same account after sign-out.

The architecture now needs an owner-approved canonical `User` independent of `auth.users`, with an optional mapping for Web Auth users. Until then, do not implement Telegram-first provisioning against the current FK model. No source code, migration, test, commit, push, Supabase mutation, or deployment was made in response to this clarification. Evidence sources: [GoTrue Admin Create User handler](https://github.com/supabase/auth/blob/master/internal/api/admin.go), [Supabase Auth users](https://supabase.com/docs/guides/auth/users), [Telegram Mini App initData validation](https://core.telegram.org/bots/webapps#validating-data-received-via-the-mini-app).

## Owner clarification — shared-app signup followed by Telegram linking (2026-11-11)

This entry supersedes contradictory Telegram-first account-creation/session-design assumptions in the earlier Telegram planning and feasibility entries above. The owner clarified the intended flow: create/sign into the existing app account through the shared app (also available inside Telegram WebView), then explicitly link Telegram to that same account. Public visitors may browse public content without signing in; school admission remains separate. The Telegram handler confirms a one-time link only and does not create an Auth account or issue a Supabase session. Source-of-truth updates are in `requirements.md`, `docs/DECISIONS.md`, `docs/CANONICAL_MODEL.md`, `structure.md`, and `docs/TELEGRAM_VISITOR_LINKING_PLAN.md`.

## Telegram account-linking implementation (2026-11-11)

- Branch: `feature/telegram-visitor-linking`; base/HEAD at start `3e978d8955d18718d191e7eb438f424baf2d6622`. At the implementation checkpoint, changes were local and uncommitted; see the publication update below for the subsequent push and PR.
- Implemented the approved signup/sign-in-then-link flow. The existing authenticated profile-menu action now asks `telegram-link-challenge` for a 10-minute challenge and presents the configured `https://t.me/kristouschool_bot/dreambig?startapp=...` link. The shared Telegram WebApp loads Telegram's SDK, detects the direct-link start parameter in raw `initData`, and invokes `telegram-auth` to confirm the link.
- Replaced the old Telegram account-provisioning path with link-confirmation only. The server validates Telegram's bot-token HMAC and a five-minute freshness window, rejects malformed/duplicate parameters and future timestamps, reads `start_param` only from validated data, and invokes a server-only atomic RPC. The RPC binds a Web-authenticated user's hashed challenge to the verified Telegram numeric ID, prevents cross-account conflicts/replays, and returns no profile or session.
- Added migration `20261111030000_atomic_telegram_account_link.sql`, restricted RPC execution to `service_role`, and removed authenticated SELECT on link challenges. Both Edge Functions support `SERVICE_ROLE_KEY` with compatibility for `SUPABASE_SERVICE_ROLE_KEY`, use configured CORS origins with a local-only fallback, and do not expose privileged credentials to browser code.
- Updated requirements, canonical model, ADR-015, architecture, backend/continuation plans, handoff, and the dedicated Telegram visitor/linking plan to supersede Telegram-first account-creation/session assumptions.
- Local dependency installation initially exposed a pre-existing peer mismatch (Vite 8 requires esbuild `^0.27.0 || ^0.28.0`, while the manifest requested `^0.25.0`). Updated the declared esbuild range to `^0.28.0`; installed dependencies locally without a lockfile (`--no-save --package-lock=false`). No lockfile was created.
- Verification passed: `npm run test:telegram-auth` (6 synthetic tests, including deep-link construction, valid signature/start_param, tampering, missing/malformed hash, stale/future timestamps, duplicates, and invalid IDs); `npm run lint`; `npm run build`; `git diff --check`. The build retains the existing Vite `__dirname`/native-loader warning and a >500 kB chunk warning.
- Not verified: Edge Functions were not run in a Deno/Supabase local runtime; the SQL migration was not applied or integration-tested because Supabase CLI/PostgreSQL tools are unavailable; no genuine Telegram WebApp session was used; no Supabase/Vercel/BotFather setting, production function, database, or remote repository was changed. The `dreambig` bot short name must be configured in BotFather. After completing the link, users still use the shared app's regular credentials in Telegram WebView; this slice does not implement Telegram-only session issuance or protected school-domain operations.


## GitHub publication update (2026-11-11)

The implementation was committed as `e7569ca87f50feebfbeefdf175cbd0319540d109` (`feat: add explicit Telegram account linking`) and pushed to `origin/feature/telegram-visitor-linking`. PR [#10](https://github.com/funmarket/KRISTOUSCHOOL/pull/10) was created against `main`. At initial verification, GitHub reported PR #10 open and mergeable, with 2 successful checks on that implementation commit. PR #9 was also open; its overlapping Telegram function/verifier/test paths and merge-order note are disclosed in PR #10. This publication did not merge either PR or change any Supabase/BotFather deployment state.


## Supabase reconciliation and Vercel configuration diagnosis (2026-11-11)

- Reconciliation branch: `chore/reconcile-live-auth-foundation`, based on `main` commit `aa72e117b83b9eb59444c633e88165c04d0ae336`; work remains local and uncommitted. PR #9 remains open/conflicting and was not merged or modified remotely.
- Read-only inspection confirms the live project `KRISTOUSCHOOL` (`ofppapwofhovhroyjtkc`) has four empty RLS-enabled public auth tables and three applied migration names. Their live version IDs (`20261110212125`, `20261110212204`, `20261110212239`) differ from repository filenames; the source atomic Telegram-link migration/RPC is absent remotely. Live `authenticated` still has SELECT on link challenges. Security advisor returned no lints.
- Live Edge Functions remain active at v5. The deployed Telegram auth handler is older than current link-only source (`linkCode` body, stale HMAC behavior, no atomic RPC). No Supabase migration, function, secret, or deployment was changed.
- Inspected the public Vercel JavaScript bundle read-only: it contains the reported Supabase configuration error path but not the expected project URL or an actual publishable/anon key token. This confirms the Production bundle is missing the public Supabase build configuration. Set `VITE_SUPABASE_URL` and `VITE_SUPABASE_PUBLISHABLE_KEY` in the applicable Vercel environment and redeploy; private Vercel settings were not inspected or changed. No signup request was submitted.
- Ported only the reviewed auth-trigger EXECUTE hardening migrations from PR #9, added `SERVICE_ROLE_KEY` compatibility to username sign-in, updated the placeholder-only environment template, pinned local Supabase CLI scripts to 3.1.0, added synthetic pgTAP allow/deny tests, and refreshed deployment/reconciliation documentation. The outdated PR #9 Telegram handler/verifier was not copied.
- Verification: Supabase CLI `npx --yes supabase@3.1.0 --version` returned `3.1.0`; live project and public bundle inspection were read-only. Clean migration reset and `npm run db:test` were not possible because Docker is unavailable. No live migration-history repair, Vercel setting change, function deployment, or public-directory implementation was performed.
- Immediate next task: run clean local reset + pgTAP tests with Docker; then review a non-destructive mapping for the live migration version mismatch and resolve PR #9 without merging it as-is. Production deployment requires separate explicit authorization. After reconciliation, implement the read-only public Teachers/Administration Directory only after the owner approves its exact public fields/content; exclude internal People/contact/identity data.


### Supplemental verification for reconciliation branch

After installing declared npm dependencies locally without saving a lockfile, `npm run test:telegram-auth` passed all 6 synthetic tests, `npm run lint` passed, and `npm run build` passed. The build still reports the existing Vite `__dirname`/native-loader warning and a large-chunk warning. `npm run db:reset` and `npm run db:test` were attempted after updating Auth config keys; both remain blocked because the local Supabase/Docker service is unavailable (`127.0.0.1:54322` refused connection). The CLI no longer reports the prior deprecated/unknown auth-config warnings. Final `git diff --check` passed. The SQL pgTAP file is present but is not claimed as executed.


## Current GitHub/Supabase checkpoint and documentation reconciliation — 2026-11-13

- **GitHub observed:** `funmarket/KRISTOUSCHOOL` `main@5d9f95c4cd96a8c1b83662f4605ef0bf668acabd`; zero open PRs at inspection. The latest commit added four handoff/audit text assets under `public/assets/aistudio/`, **not application source changes**. Previously observed `fix/anonymous-role-authorization-20261112` is a divergent branch; do not merge without renewed source diff review.
- **Source observed:** One Vite/React product, existing seven role signup choices, username/email/phone sign-in code and explicit Telegram link code; four source SQL migrations, not five. Committed username signup still requires an ASCII username plus email/phone; ordinary Arabic/French multiword usernames and all seven optional identifier combinations are NOT proven implemented in this GitHub revision. Private school-domain persistence and governance lifecycle RPCs are NOT verified.
- **Live Supabase observed (read-only):** `KRISTOUSCHOOL` project `ofppapwofhovhroyjtkc`; `profiles`, `role_assignments`, `telegram_identities`, `account_link_challenges` all RLS-enabled; five live migrations `20261110212125`, `20261110212204`, `20261110212239`, `20261111150532`, `20261112190435`. Live `app_role` has exactly seven roles, **no GENERAL_USER**; one active `APP_ADMIN`; atomic link RPC exists; `authenticated` lacks SELECT on link challenges. Deployed functions: username sign-in v6, Telegram auth v9, Telegram challenge v6. No database changes were made by this documentation task.
- **Known drift:** `canonical_account_roles` has a live migration history entry absent as a matching source SQL file. The committed `telegram-auth` fallback differs from deployed v9. Earlier 2026-11-11 README, remote inventory, handoff and continuation-plan assertions about 3 migrations, telegram-auth v5/v8 and authenticated challenge SELECT were HISTORICAL and are not current. A Vercel public-config problem observed 2026-11-11 was not reverified now.
- **Owner's latest accepted target, NOT GitHub implementation:** Anonymous public browsing, seven requested-but-not-granted signup roles, Owner-only APP_ADMIN/MANAGER governance, approved Administrative Personnel automatic ordinary admin bundle and other-account governance, and new `AUTH-ID-01` optional username/email/phone identifiers with Unicode/multiword names, while preserving one verified canonical identity and school approval. Gemini's AUTH-UX-01/ AUTH-ID-01 AI Studio work is unpushed, and its reports are not direct GitHub implementation evidence.
- **Documentation-only work:** Reconciled current product/architecture/decision wording, added dated live-state caveats to historical plans and linked a fresh evidence checkpoint; no application code, tests, schema, function, environment, account or deployment changes are part of this task.
- **Checks actually executed:** GitHub exact-commit file/tree/branch and diff inspections; Supabase read-only lists and aggregate SQL. **NOT RUN:** Node unit tests, browser tests, local Supabase Docker reset, pgTAP, live sign-in, Telegram end-to-end, migration application, Vercel configuration access, production deployment. These must never be marked PASS by proxy.
- **Handoff:** `docs/CURRENT_STATE_AND_HANDOFF_2026-11-13.md`. Start next task from freshly checked main/branch and owner command, not from an older `Immediate next task` paragraph. F0-R1 remains isolated local Supabase reproduction, not remote repair. No next packet auto-started.


## Review-branch candidate (`feature/auth-id-01-review-20261113` based on `main@76aa25ff1d16b0a4a045cb165de82818b4c4abaf`) — AUTH-UX-01, AUTH-UX-01-FIX1, and AUTH-ID-01 (2026-11-13)

- **Environment & Baseline:** Prepared in the Google AI Studio workspace (`/app/applet`) and reconciled against GitHub `funmarket/KRISTOUSCHOOL` `main@76aa25ff1d16b0a4a045cb165de82818b4c4abaf` (PR #14). Preserves all eight role homepages, Pickup safety lock, Owner Classes view, RTL layout corrections, and all PR #14 documentation updates.
- **Files Changed / Created (13 review-branch files + 1 AUTH-UX-01 component):**
  - `src/lib/username.ts`: Unicode NFC human-friendly username validation and normalization (`normalizeUsernameDisplay`, `normalizeUsernameKey`, `validateUsername`, `isValidUsername`) supporting Arabic script, French accented Latin, ASCII letters/digits, and single internal spaces while rejecting control/invisible/bidi characters and email/phone-looking strings; Tunisian (`+216` 8-digit `[2-9]\d{7}`) and explicit international E.164 (`+` / `00`) phone normalization (`normalizePhoneInput`, `isValidPhoneInput`).
  - `src/lib/auth.ts`: Repaired `signInAccount()` username transport by normalizing the username via `normalizeUsernameDisplay`/`normalizeUsernameKey` and unwrapping `@supabase/supabase-js` `FunctionsHttpError` (`error.context` status and JSON body `{ error }`) so HTTP `401` (`invalid_credentials`) classifies as `'invalid_credentials'`, HTTP `403` (`email_not_confirmed` / `phone_not_confirmed`) classifies as `'contact_not_confirmed'`, and HTTP `503` (`auth_unavailable`), `FunctionsFetchError`, `FunctionsRelayError`, or malformed 200 responses classify as `'sign_in_failed'`. Updated `signUpAccount()` to support optional `username` across Combinations `B`–`G`, record secondary phone as `pending_phone` (`secondaryPhoneVerificationRequired: true`) when both email and phone are provided (`F`, `G`), and explicitly block Combination `A` (username-only without email or phone) with `username_only_requires_contact_or_backend_auth`.
  - `src/i18n/authMessages.ts`: Trilingual (`ar`, `fr`, `en`) registration/approval feedback (`AUTH-UX-01` & `AUTH-UX-01-FIX1`) and parent-friendly identifier/phone guidance (`AUTH-ID-01`), including explicit notice that a secondary phone entered alongside email (`F`, `G`) is not enabled for login until phone verification is completed.
  - `src/context/AppContext.tsx`: Updated `signup()` to accept optional `username` and return `secondaryPhoneVerificationRequired`, and preserved fail-closed sign-out when `account_not_approved`.
  - `src/components/AuthModal.tsx`: Optional `username` field on signup, trilingual identifier guidance, Tunisian `+216` phone hints, secondary phone verification feedback, and preserved form state on error.
  - `src/components/homepages/ApplicationStatusScreen.tsx`: Trilingual application status banner (`AUTH-UX-01`).
  - `supabase/functions/auth-username-signin/index.ts`: Updated source (not deployed) to normalize incoming usernames with Unicode NFC + whitespace collapse + lowercase, return HTTP `503` `{"error":"auth_unavailable"}` on database query errors, and return HTTP `403` `{"error":code}` on `email_not_confirmed` / `phone_not_confirmed`.
  - `supabase/migrations/20261113120000_human_friendly_usernames.sql`: **STATUS: `PREPARED — NOT VERIFIED`**. Preserves the live 7-role `public.app_role` model (no `GENERAL_USER`), preserves `public.handle_new_user()`, preserves `username_normalized` and `profiles_username_normalized_key` in place without dropping them, adds trigger `profiles_normalize_username`, and replaces `profiles_username_format` using valid PostgreSQL functions and POSIX expressions without `\p{...}` regex escapes.
  - `tests/auth-username.test.mjs` & `tests/register-role-options.test.mjs`: Behavioral Node.js tests covering username normalization, Edge Function transport error unwrapping, Tunisian phone normalization, registration combinations `A`–`G`, unverified secondary phone rejection, and SQL migration safety boundaries.
  - `requirements.md`, `docs/CANONICAL_MODEL.md`, `docs/DECISIONS.md`, `progress.md`: Reconciled on top of `main@76aa25ff1d16b0a4a045cb165de82818b4c4abaf` (PR #14).
- **Verification Executed Locally:**
  - `npm run test:auth` (`16 pass, 0 fail`, exit `0`), `npx tsx --test tests/auth-username.test.mjs` (`9 pass, 0 fail`, exit `0`), `npx tsx --test tests/register-role-options.test.mjs` (`13 pass, 0 fail`, exit `0`), `npx tsx --test tests/role-homepages.test.mjs` (`9 pass, 0 fail`, exit `0`), `npm run test:telegram-auth` (`7 pass, 0 fail`, exit `0`). Total unique Node.js tests passing: `38` (`9 + 13 + 9 + 7`).
  - `npm run lint` (`tsc --noEmit` exit `0`) and `npm run build` (`vite build` exit `0`).
- **Not Verified / Blocked:**
  - Isolated PostgreSQL / Supabase CLI Docker migration reset and pgTAP execution for `supabase/migrations/20261113120000_human_friendly_usernames.sql`: **`PREPARED — NOT VERIFIED`** (Docker unavailable in AI Studio container).
  - Username-only registration without email or phone (Combination `A`): **`BLOCKED`** (`username_only_requires_contact_or_backend_auth`; requires approved server-backed non-contact credential store).
  - End-to-end secondary phone verification and multi-alias provider linkage (`F`, `G`): **`NOT VERIFIED`** end-to-end (secondary phone is recorded in `pending_phone` metadata and explicitly marked not enabled for login until provider phone verification is completed).
  - Live Supabase database and Edge Function deployment: untouched (no remote mutation performed).


## GOV-01 / AUTH-LOGIN-02 post-push reconciliation — 2026-11-14

**Status: PARTIALLY IMPLEMENTED.** Baseline `main@32067aa961620facffe4ff906c5598f68d27d6ff`, clean checkout; zero open PRs at start. Work branch `fix/gov01-source-database-parity`. This change prepares a reviewable source correction, not a main merge or deployment.

**Source changes:** Recovered `20261112190435_canonical_account_roles.sql` directly from the hosted migration record. Replaced the GOV-01 migration's older lock order with the installed statement body (line endings/outer whitespace normalized, provenance comments added). Both mutations acquire the shared advisory transaction lock before caller authorization and target row locking, require READ COMMITTED, and resolve caller authority through a VOLATILE helper. No new hosted SQL was executed. Source username SQL matches its installed statements after comment/blank-line normalization. The first four historical source/live version IDs remain mapped in REMOTE_SCHEMA_INVENTORY.md; no history repair/rename or blanket db push occurred.

Restored AppContext byte-for-byte to `09ffacf` by removing the task-induced Telegram-cache reset in Web login failure. The Telegram auth/link section of auth.ts matches that baseline after outer-whitespace normalization; handler source is unchanged. Kept all AUTH-LOGIN-02 Web changes. Updated product/architecture/decision wording for username/email public sign-in and the phone-registration username rule. Recorded the Owner's standing Telegram scope decision and the ordered closeout queue in LIVING_BUILD_PLAN.md.

**Test correction:** After recovering canonical roles, public signup intentionally produces no active role. The old foundation pgTAP fixture assumed automatic assignments. Added an explicit no-auto-assignment assertion and two synthetic, test-only role rows before testing own-row isolation; plan is now 21 assertions. No signup approval behavior or RLS policy was weakened. Replaced the outdated source assertion demanding all-Owner row locks with an ordering guard for the installed entry-lock design. Its Node test name explicitly distinguishes in-memory scheduling/source checks from genuine database concurrency.

**Independent execution:**

| Check | Result and limit |
| --- | --- |
| Baseline complete Node suite | 49 passed, 0 failed |
| RED lock-order source guard | Governance suite 6 passed, 1 failed with `review_account: acquire shared lock before authorization and target row locks` against pushed SQL |
| GREEN governance suite | 7 passed, 0 failed after source reconciliation |
| Final complete Node suite | `node --import tsx --test tests/*.test.mjs tests/functions/*.test.mjs`: 49 passed, 0 failed/skipped, exit 0 |
| Typecheck | `npm run lint`: exit 0 |
| Production bundle | `npm run build`: exit 0; existing native-config, large-chunk and ineffective-dynamic-import warnings |
| Whitespace | `git diff --check`: exit 0 |
| Source SQL replay | PostgreSQL 16.2 standalone; seven source migrations parsed/executed without SQL errors against a minimal synthetic Auth schema; pgcrypto extension declaration omitted because this PostgreSQL distribution lacks it (gen_random_uuid is built in). NOT a Supabase stack reset or PostgreSQL 17 certification |
| GOV-01 pgTAP | Actual pgTAP SQL: 26 passed, 0 failed in standalone mode. Explicit RPC allow/deny and grant assertions executed; standalone mode bypasses RLS, so this does not prove RLS isolation |
| Foundation pgTAP | 18 passed, **3 failed**: own-profile, own-role and own-Telegram row isolation (assertions 19–21). Diagnostic confirmed current_user=authenticated and row_security_active=false in standalone mode. The prior fixture assumption was also corrected as described above. Do not claim this suite passed |
| Supabase reset | `npm run db:reset`: failed with LocalDbRunningError / failed to inspect service at local 127.0.0.1:54322; no hosted target used |
| Genuine concurrency | NOT RUN: normal pgserver startup fails creating AF_UNIX socket with PermissionError/EPERM. In-memory concurrency tests do not satisfy this gate |
| Browser/live sign-in and Owner UI | NOT VERIFIED by this reconciliation |

Dependencies were installed locally with `npm install --ignore-scripts --package-lock=false`; no manifest/lockfile modification. PostgreSQL runner and pgTAP were provisioned only for isolated verification; no production fixtures or credentials were imported. Local detailed logs are kept outside version control under .evidence/logs.

**Hosted read-only postchecks:** Project `ofppapwofhovhroyjtkc` still has seven recorded migrations, 3 Auth users/3 profiles (1 APPROVED, 2 PENDING), 1 approved active Owner and 1 Telegram identity. Authenticated has no table-wide profile UPDATE or account_status UPDATE; full_name/avatar_url UPDATE remain allowed. Edge Functions are still username v6, Telegram v9, challenge v6. No accounts, linking records, migration history, schema, functions or hosted configuration were mutated.

**Remaining gates, in order:** Docker-backed clean reset + RLS suite; genuine two-session last-Owner and post-wait caller-revocation tests; PR review/explicit merge approval; actual deployed Web sign-in/Owner workflow acceptance; separately scoped matching username-handler release and verification. GOV-02 remains deferred. Do not rerun installed repair SQL, bootstrap another Owner, or redeploy Telegram handlers.

## ENROLL-D01 — admission completion and bounded hosted reconciliation (2026-11-27)

PR #48 (`feat/enroll-d01-admission-completion`), base main `5293ca1b2b880c57ecdc1a20327bd517c53d6544`.
Tested implementation revision `d17df82b81ee16a8396737b808e19c4301147cfc` adds the application-to-student
FK, Enrollment-owned completion/audit records, legal review transitions, atomic/idempotent
completion RPC, generated types and typed adapter. Uses existing `parent_child_links` and
`submitted_by_user_id`; no duplicate guardian owner, contact matching, class assignment,
account provisioning or temporary maintenance deployment. See STUDENT_TEACHER_DOSSIER_PLAN ENROLL-D01.

Evidence: npm run lint (exit 0), npm test (284 passed, 0 failed), npm run build (exit 0).
GitHub TG-AUTHZ-01 run 46071917880 passed locked install, typecheck, tests/build, isolated
Supabase startup/reset, generated-type parity and 17 pgTAP files / 695 assertions,
including 42 admission assertions. First CI run 46071502479 passed replay/generation but
failed parity against the bootstrap signature; the committed types were replaced using
that run's generated schema diff. Local Docker extraction failed with no space left on
device; no local reset/pgTAP pass is claimed. Detailed local evidence is ignored under .evidence/.

Owner-authorized hosted target `ofppapwofhovhroyjtkc`: exact migration source SHA-256
`ea54b09ad4f6ca02a0563c887537339190839b9fb916d740e6f5b1ebdc4b66b7` applied after green CI.
The tool initially recorded version 20261127214439. Its single stored statement matched
the source byte-for-byte (MD5 e3d5ef009540827cf1f2c1c7049706ba); only that exact history
record was aligned to source version 20261128000001. No unrelated history was repaired.

One operator-executed authenticated-role RPC call under the existing approved APP_ADMIN
completed application ADM-20261127-9DDB15, version 7 -> 8. Hosted readback: one ACTIVE,
unassigned canonical student, verified link to the explicitly attached Parent, one active
completion, one audit, one completion notification. The authorized student-directory RPC
returns one matching pupil with an empty classes array; Parent school-context readback
returns both Amir and MOMO. Amir's complete student/guardian/membership fingerprint stayed
`2e0ced30bb1905d42ac24c870ae734fa` before/after. Existing IDs/records were not replaced.

Limits: database/adapter PR only. No new browser completion/class-placement UI, no Telegram
enrollment transport, no browser login/end-to-end acceptance, no genuine multi-session
completion race test, no school-wide backfill or inferred family links. These remain
separate packets. PR remains unmerged pending explicit owner approval; no next packet started.

## ENROLL-D02 — queues, directory actions and Telegram parity (2026-11-27)

Fresh GitHub/main inspection confirms PR #47/#48 merged; execution base main is
`082b7fd52d9ebf7529fae1b0c42db4f1becfea15`. Branch feat/enroll-d02-directory-gateway.
This supersedes D01's historical unmerged status above.

Enrollment separates pending review, accepted completion and read-only history;
completion calls D01, legal review choices preserve existing notes, and notification
targets open their queue. People directory/detail remains canonical; Unassigned is
separate from ACTIVE. Academics places existing students with expected-membership,
capacity and transfer-history checks. Family verifies/revokes explicit existing links
with timestamp/reason and immutable private audit. Review privilege grants neither
class nor Family administration. See the dossier plan for the full bounded contract.

Migration 20261128000002_enrollment_directory_actions.sql, typed domain adapters,
generated types and enrollment/student subcomponents implement this packet.
telegram-private-ops adds bounded canonical RPC dispatch after its existing identity
verification/authenticated transaction. Protected browser identity verification and
withAuthenticatedTelegramActor compare byte-for-byte to base. Linking/auth/challenge/cache,
Pickup worker and Pickup command paths are unchanged. The workflow also runs on
feat/enroll-* pushes to satisfy the Owner's explicit CI-before-PR gate.

Local lint/test/build exit 0; npm test reports 294 passed, 0 failed. Component/domain
tests cover the three queues, completion/refresh/history targets, same-student placement,
guardian verify/revoke/read-only controls, explicit stale-state arguments, Telegram
context/enrollment routing and gateway validation/denies. Detailed logs and timestamps
are ignored under .evidence/. A system-Chromium Playwright component harness passed
desktop EN and mobile FR/AR, four interactions, zero console errors and no horizontal
overflow. Its clearly labelled synthetic fixtures are external to repository/product;
this is not real-account acceptance.

TG-AUTHZ run 46077280485 on 5a724684b5d5cee1cec1a40c397fb63cd93f72b6 passed clean
reset, generated-type parity and 18 SQL files / 733 pgTAP assertions, including 38 new
directory/Family assertions. Types were adopted from run 46076880580's actual generated
schema diff. That first run failed bootstrap parity, with replay/generation passing.
Final UI/history refinements require the exact-head CI gate recorded in the PR checks
before opening/review handoff. Local full/reduced startup could not extract the pinned
PostgreSQL image (no space left on device); retries stopped, exit 130. No local DB pass.

No hosted D02 migration, gateway deployment, real family/class changes, real Telegram/
browser account acceptance, genuine multi-session race or production load test is
claimed. New form copy supports AR/FR/EN with English fallback in ES/DE/PT. Release the
reviewed migration and gateway before dependent UI. PR2 remains unmerged; no next
dossier packet started.

## OFFICE-DESK-SAVE-01 — preserve displayed inquiry values (2026-11-28)

Implementation candidate based on merged main
`d756ee030e214a944bca7f177552b3de31d08b17`, branch
`feat/enroll-office-desk-save-01`. This supersedes neither the separate authentication
consolidation proposal nor any other Admin/Parent fix packet.

The shared AdministrativePersonnelHomePage save handler now receives the current
loaded inquiry and uses the same nullish draft/record fallbacks as its status and
response controls. Untouched Save preserves NEW/IN_PROGRESS and the saved response;
an explicit blank response remains an intentional clear. The existing Public Inquiry
adapter, RPC authorization, server normalization and refresh behavior are unchanged.
No Telegram wrappers, authentication, migrations or hosted data changes were added.

Seven mounted-component regressions exercise the real save handler and Public Inquiry
adapter up to a simulated RPC network boundary: untouched NEW/IN_PROGRESS, status-only,
response-only, both-field edits, explicit clearing, and a refreshed loaded response.
Before the handler change, six failed with the incorrect status/empty response payload;
afterward all seven pass. An initial test-bundle resolution error was corrected before
observing these behavioral failures. Local `npm run lint`, `npm test` (301 passed,
0 failed), `npm run build`, and standalone ARCH-08 (4 passed, 0 failed) all exit 0.
Logs and exact commands are retained under ignored `.evidence/`.

GitHub CI is a required subsequent exact-commit gate before opening this PR; this entry
does not claim that remote result. No live account/browser acceptance or hosted database
write was performed. No next consolidation packet was started.

## P1-DB — same-day class Pickup windows and automatic attendance feed (2026-11-28)

Source candidate on `feat/p1-session-timing-and-pickup-feed`, based on main
`6154ec6e2db8a01d38a96428a4be0d88fb375c55`; PR #51. Pickup owns the new
class/date overrides, immutable events, fingerprinted receipts, timing authorization,
shared canonical policy selector and private attendance-feed operation. Attendance's
existing nine-argument save contract is unchanged apart from invoking that operation
after submitted entries and before its receipt. G5 release behavior, policy revisions,
existing custody rows, frontend, Auth, Telegram and workers are preserved.

The missing-RPC contract tests first failed as expected in CI run 46162450505
(733 existing assertions passed, two new assertions failed). Migration replay then
passed in run 46162953255, which exposed a missing membership ID in the synthetic
completed-departure fixture. After correcting the fixture, run 46163303061 at
`e752d2ac19050e5b6289a6f6466be14e1f52f89e` passed isolated database reset,
all 19 SQL files / 809 pgTAP assertions (76 P1 assertions), catalog parity and five
real two-session PostgreSQL scenarios: first-write serialization, identical retries,
post-wait revocation, attendance-before-release and release-before-correction.
The runner proves actual waits with pg_blocking_pids, ordinary authenticated RPC
calls, committed-state assertions, no duplicates and zero deadlocks. Its privileged
fixture/clock setup is restricted to disposable local Supabase, with clock restoration.

That run failed the final type-parity gate before generated types were adopted.
The committed types were subsequently adopted from its actual Supabase 3.1.0
`gen types typescript --local --schema public` output (with the existing CI whitespace
normalization), SHA-256
`d0be6f7b008e1d5675581284da1f7daebe428953ae9d7517aa9b48f06b1f4c11`.
Final local `npm run lint`, `npm test` (302 passed, zero failed), `npm run build`
and standalone ARCH-08 (four passed) exit 0 after type adoption. The exact final
commit must pass the unchanged strict CI type-parity gate before review handoff;
the PR checks provide that subsequent evidence.

Local Supabase startup could not unpack the pinned PostgreSQL image with the host's
32 GB disk/vfs driver (no space left on device); attempts were stopped, exit 130.
No local reset/test pass is claimed. The successful reset, pgTAP and genuine race
proof above ran in GitHub Actions' isolated Supabase. Evidence logs remain ignored
under .evidence/. Requirements, structure, canonical model and ADR-028 document the
authorized policy and ownership. No hosted schema/data mutation, deployment, UI
controls, real-account acceptance or next packet was started.

## R1 — identity and school hydration stability (2026-11-28)

Implementation candidate on `fix/r1-identity-hydration-stability`, based on the
owner-pinned `main` commit `7e0ad01902a0cddeffbea6920dc39fd4f388b36c`. Profile
loads now use monotonic request identities, so older `getSession`, auth-event and
manual-refresh completions cannot replace a newer canonical user. Same-account
profile refreshes preserve the school-scope IDs previously verified by
`get_my_school_context`; account changes do not inherit those IDs.

Transient profile/session reads retain the last verified approved identity and
surface `sync_delayed`. Confirmed `SIGNED_OUT`, changed account identity and
`account_not_approved` still cross the account boundary and clear private state.
Window focus/visibility recovery revalidates both identity and school context
without blanking the currently rendered children or classes during the request.

Regression tests cover repeated `SIGNED_IN`, `TOKEN_REFRESHED`, focus recovery,
transient failure, out-of-order completion, composed children/classes continuity,
confirmed sign-out and direct account switching. Before the implementation, the
three focused identity regressions failed on scope loss, destructive transient
failure and stale-response overwrite. After the implementation, the initial local
gate passed: standalone ARCH-08 (4/4), TypeScript lint, `npm test` (315 passed,
0 failed) and the Vite production build all exited 0. Existing esbuild `import.meta`
test warnings and Vite native-loader/chunk-size warnings remain non-fatal.

GitHub CI and live authenticated Browser/Telegram acceptance remain subsequent
gates. No migration, hosted Supabase mutation, Edge Function change, deployment,
Pickup R2 work or PR merge is claimed.

## Telegram Pickup policy transport parity (2026-11-29)

Local implementation candidate on `fix/telegram-pickup-transport-parity`, based on
`origin/main` at `a0abe18fd14f664226729c3511525229bd65fc06`. The prior unused local
`feat/auth-bridge-unified-session` branch was removed; this work does not change Telegram
account linking, launch identity, or session behavior.

The Pickup policy domain adapter routes Telegram policy-list, policy-create,
policy-replace, and active-class reads through the existing `telegram-private-ops`
gateway. The class projection returns only active class IDs/names, rather than fetching
student rosters for a policy form. The gateway executes existing policy RPCs in its
authenticated actor transaction; RPC authorization remains authoritative. Browser
continues using the same adapter's existing direct Supabase calls. Telegram host detection
is independent of `initData` availability, so a Telegram WebView missing launch data fails
closed instead of falling through to anonymous PostgREST. No account-link/challenge/session
behavior or schema migration changed.

Post-edit verification on 2026-11-29: `node --test tests/pickup-dismissal-policy-admin.test.mjs tests/telegram-private-ops.test.mjs tests/arch-db-repair-01.test.mjs`
passed 18/18 (`.evidence/logs/20261129T114826Z_pickup-transport-regression-2.log`);
`npm run lint` exited 0 (`.evidence/logs/20261129T114834Z_lint-verified.log`);
`npm test` passed 317/317 (`.evidence/logs/20261129T114834Z_test-verified.log`);
`npm run build` exited 0 (`.evidence/logs/20261129T114834Z_build-verified.log`); and
`node --test tests/arch-08-global-invariants.test.mjs` passed 4/4
(`.evidence/logs/20261129T114834Z_arch08-verified.log`). Existing non-fatal esbuild
`import.meta`, Vite native-loader, and bundle-size warnings remain. Telegram Pickup
Realtime still uses its existing 12-second polling fallback because it has no Supabase
Auth identity for a private Realtime subscription. The gateway's existing fresh-`initData`
age limit remains unchanged. Source commit `c9ba374d922134f155798cdc867171a4638385a3`
was pushed to `fix/telegram-pickup-transport-parity`; GitHub's Vercel status reports
`Deployment has completed` and its preview comment check is successful. The branch
preview alias is `https://kristouschool-git-fix-telegram-pickup-transport-parity-wise2030.vercel.app`.
The connected Vercel API account does not expose this project, and direct HTTP verification
was blocked by the workspace proxy (HTTP CONNECT 403). No hosted Supabase mutation or
Edge Function deployment has occurred, so this preview still depends on the currently
deployed gateway contract. No PR or live Telegram behavior has been verified. No next
packet was started.

## R1 no-session refresh and R2 class/day reconciliation (2026-11-29)

Implementation candidate on `fix/r2-pickup-class-day-reconciliation`, branched
from verified `origin/main` at `4dd27a898b3832d6e9e31771a345b52ed24aab85`.
R1 focus/visibility refresh now retains a previously verified identity and
hydrated school scope when `getSession()` transiently returns no session; explicit
`SIGNED_OUT`, account changes and confirmed revocation remain clearing boundaries.
Its regression covers retained user, children, classes and delayed-sync state, then
confirms explicit sign-out clears them.

R2 adds a private, class/date-advisory-locked Pickup reconciler driven by submitted
homeroom attendance, active membership, current dismissal schedule and early-
departure state. It provisions only eligible PRESENT/LATE pupils, retains cancelled
WAITING history with actor/time/reason evidence, and preserves PARENT_ARRIVED and
RELEASED custody. Attendance submission/correction, policy create/replacement,
same-day timing adjustment/reset, early-departure state changes and manual
provisioning converge on this reconciler. Cancellation of an early-departure
request is allowed for its Parent requester or authorized release staff. Added
pgTAP coverage includes eligibility, corrections, schedule ordering, timing
adjust/reset, custody preservation, early departure and denial cases; the existing
two-session runner now exercises reconciliation serialization.

Source checks on this candidate: `npm run lint` exited 0;
`npm test` passed 318/318; `npm run build` exited 0; standalone ARCH-08 passed
4/4. The identity regression passed 7/7. Static SQL parsing accepted all 40
migration statements, all 12 PL/pgSQL function bodies and all 120 pgTAP SQL
statements. These do not substitute for a real database run.

Local `supabase db reset` and PostgreSQL startup could not run: the pinned image
failed to register because the Docker vfs reported `no space left on device`
(`.evidence/logs/20261129T174825Z_r2-db-start-minimal.log`). Therefore local
reset/pgTAP/type-generation/concurrency proof remains pending GitHub CI. This
candidate does not modify hosted Supabase, deploy functions, change Telegram
authentication/link/gateway sources, or claim production activation. PR creation
is gated on successful CI against the pushed source.

The first GitHub PR run then provided the required disposable-DB evidence and
found three migration/test defects: the submitted-entry scan read the academic
year from a non-existent attendance-entry column, the replacement event-action
constraint omitted G7 outbox actions, and the R2 test invoked the private
reconciler directly instead of testing through authorized provisioning. These
are corrected in the follow-up source commit; the full workflow must pass again
before this PR is ready for review.

The second GitHub run confirmed the schema and G7 action corrections, then found
remaining integration issues: legacy pgTAP fixture writes retained a Parent JWT and
triggered policy/attendance reconciliation; early-departure completion attempted
to mutate a WAITING row already cancelled on approval; and the new test still had
two direct calls to the private reconciler. The follow-up now scopes policy,
timing and attendance triggers to their actual authorized actors, tests policy
replacement through its existing RPC, tests attendance reconciliation through
the mutation trigger, and creates a separate RELEASED history row after an
approved departure's cancelled WAITING row is physically handed off. This
preserves CANCELLED as a terminal non-handoff state. A third full CI run is
required to verify these changes.

The third run replayed migrations and generated types, then pgTAP found that
the existing insert guard permits only initial WAITING rows, which blocked the
new authenticated early-departure RELEASED history row; a new timing assertion
also queried private cycle storage under the authenticated role. The migration
now narrows RELEASED insertion to a matching approved early-departure request,
matching cancelled source cycle, and live release authority; the timing test
assertions read from the fixture owner role. GitHub retried once after a separate
runner port collision; the next full run is still required for acceptance.

Subsequent database workflow runs exposed a stale early-departure test identity, verified the constrained request-to-handoff cycle relink, then passed the R2 pgTAP suite while catching legacy G6 expectations and a protected-table test read. The final workflow run passed on source commit `8bbbe50e67173c8d8c5fdbecee82aae370855226`: isolated Supabase startup and full migration reset, TypeScript generation and exact committed-type parity, all 20 pgTAP files (848 assertions), two-session Pickup concurrency, application and Telegram gateway tests, typecheck, and production build all succeeded (`https://github.com/funmarket/KRISTOUSCHOOL/actions/runs/46296467380`). Local `npm run lint`, `npm test` (318/318), `npm run build`, and `node --test tests/arch-08-global-invariants.test.mjs` (4/4) also exited 0 on the final code. The implementation and tests are on PR #56; hosted Supabase and Edge Functions remain untouched, and no next packet was started.

R3 complete-child/day read-model work is in progress on
`feat/r3-pickup-child-day-read-models`, based on merged PR #56 at
`9dae44616e05fe435916828cfb7207f47ed247d8`. The migration uses timestamp
`20261129191242` so it follows the already-merged R2 migration
`20261129173239`; the originally requested `20261129000002` would sort before
that dependency. Parent and staff board projections now include cycle-free
child/class summaries, and My Kids receives attendance and verified collector
data from the same parent projection. The existing Telegram auth/link/gateway
source fingerprints are unchanged.

Local verification on this candidate: `npm run lint` exit 0; `npm test` passed
321/321; `npm run build` exit 0; `node --test
tests/arch-08-global-invariants.test.mjs` passed 4/4; focused R3 frontend tests
passed 3/3; `git diff --check` passed. The required `npm run db:reset && npm run
db:test` could not proceed because `supabase start` is not running
(`ResetLocalDbNotRunningError` in `.evidence/logs/20261129T194313Z_pickup-db-suite.log`).
Migration replay, pgTAP, and generated-type parity therefore remain unverified
locally. No hosted database or Edge Function was changed.

The first PR #57 workflow run confirmed successful isolated migration replay,
TypeScript generation, type upload, lint, application tests and build, then
found database integration failures in catalog parity, legacy staff-board row
counts, a protected test-fixture lookup, and the G6 handoff detail projection.
The follow-up removes an unnecessary public schedule helper, keeps the existing
`pickup_resolve_schedule` authority, separates class summaries from cycle
assertions, moves fixture lookup before the authenticated role switch, and
preserves the existing early-departure handoff detail fields. These corrections
are committed for the final full workflow run.

The final PR #57 workflow passed on source commit
`19261d005be1912545ba0fb08f074c55c522c499` (run 87): isolated Supabase
startup and complete migration replay, TypeScript generation and exact
committed-type parity, all 20 pgTAP files (864 assertions), two-session Pickup
concurrency, application and Telegram gateway tests, typecheck and production
build. Local `npm run lint`, `npm test` (321/321), `npm run build`, and ARCH-08
(4/4) also passed. PR #57 is open and unmerged; hosted Supabase and Edge
Functions remain unchanged.
