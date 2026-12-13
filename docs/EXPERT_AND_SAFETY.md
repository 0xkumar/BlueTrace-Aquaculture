# Ask Expert community and Farm Guide

## What changed

- Farmer navigation replaces Activity with **Ask Expert** and Market with **Farm Guide**. Old links redirect to the new sections.
- Farm Guide opens with a simple searchable article list. Four short, sourced articles cover pond preparation, daily water checks, feeding trays and early health signs; they are bundled with the app and available offline. Admin-published event checklists follow the articles. The article source links open the relevant FAO guidance.
- Ask Expert is a public community Q&A feed. Active members can post questions with up to three photographs, answer questions, reply directly to answers or replies, like a question, search by text/category, and report other members' content. Names, relative times and counts appear in the feed. Pull down to refresh.
- Version 1.7.56 removes private Q&A from the mobile app and admin source: entry points, routes, screens, client calls and private-answer actions. Historical private records are retained in the database and are never copied into the public community.
- Active technicians get a dedicated Q&A inbox in the mobile app and at `/expert` in the staff web app. They can read questions and add answers. Their workspace never loads Admin statistics, farms, prices or user lists.
- Admin has **Ask Expert**, **Events & Safety**, and **Technicians** sections.

The approved Discussion design uses one **Question** input and one continuous post,
with regular 16px question text, open reply branches and a recipient-aware composer.
Search, category filters, photos, likes, draft recovery and author controls remain.
No new database migration is required for the 1.7.56 visual redesign and client removal.
The existing migration sequence remains necessary for community access and author controls.

## Enable in a Supabase environment

Apply these migrations in order before deploying the updated clients:

1. `202609260001_technician_role.sql` — introduces the role in a separate transaction.
2. `202609260002_expert_and_safety.sql` — adds private threads, event drafts and Admin operations.
3. `202609260003_technician_permissions.sql` — excludes technicians from existing shared catalogs and participant records, and enforces the role boundary in farm-access helpers and farm invitation claims.
4. `202609270001_community_qa.sql` — adds public community threads, photo storage, likes, reports, and audited Admin moderation.
5. `202611250001_community_owner_actions.sql` — adds guarded author edits/deletions, direct reply locks, revisions and self-report prevention.

The repository changes do not apply migrations to a hosted project automatically. Mobile and web must use the same Supabase project. No service-role key belongs in either client.

## Add a technician

1. Have the person sign in once using a dedicated account. They should leave farm and business onboarding unfinished.
2. In Admin, open **Technicians**, search by name, mobile or user ID, and grant technician access.
3. On their next sign-in, the app opens **Ask Expert** with community discussions. For web access, use the same account with the staff sign-in method configured for the project (the existing web form uses email and password).
4. Admin can remove technician access on the same page. The account returns to the ordinary farmer role. Suspension also removes Q&A access.

Technician access is never available through production self-registration, role selection or auth metadata. Existing farm owners, active team members and business applicants cannot be converted; use a dedicated account. Role changes are audited.

## Publish an event

Open **Events & Safety** in Admin. Select the **Pond Preparation** draft or create an event. Add a name, introduction and separate Do’s and Don’ts, with one point per line. Each list supports up to 40 points, including conditional guidance, units and dosage ranges supplied by the owner. Set the display order and check **Published** when ready.

Published events require at least one point in each list. Uncheck **Published** to remove an event from the app while retaining its draft. Changes are audited. No chemical dose or disease-treatment instruction is seeded as approved guidance.

## Privacy boundary

- Community questions, photos and answers are visible to active signed-in members. Historical private records retain their original database access rules and have no interface in the current clients.
- Technicians and Admin read the Q&A queue. No farm record, financial data or contact directory is joined into the queue. Only the details the user writes are shared.
- Any active member without a posting block can answer in the community. Authors, role labels and timestamps come from the server; clients cannot claim to be a technician.
- Server-owned authors and timestamps cannot be supplied by clients. Direct table edits/deletions remain forbidden. Author actions use dedicated RPCs: questions can be edited/deleted only before their first answer, and replies only before their first direct reply. A reply elsewhere in the thread does not lock other branches. Locks persist if a response is later removed. Self-reporting is rejected by the server.
- Only active Admin accounts can publish events or assign technician access.
- Any future table with a broad authenticated read policy, or new business RPC, must preserve the technician exclusion. Existing transaction RPCs keep their participant/admin authorization. Farm access helpers and the active RPCs that use direct ownership checks also reject technicians, even if stale business records exist.

## Demo and verification

In the unconfigured mobile demo, use an approved demo phone and choose **Technician demo** to try the reply workflow. Community discussions persist on that device and are shared between its demo accounts. The current demo has no private-conversation interface. Use a different approved demo phone for the farmer. Production assignment always requires Admin.

The web demo previews the screens; publishing and access changes require Supabase. The mobile article list works offline. The demo has no event checklist until real guidance is published.

Verification commands:

```sh
cd apps/mobile_flutter
flutter analyze
flutter test
flutter build web
```

```sh
cd apps/admin_nextjs
npm run lint
npm test
npm run build
```

Run `supabase/tests/expert_safety_smoke.sql` against a disposable database with all migrations applied. It checks thread privacy, author spoofing, technician isolation, expert replies, suspended access, role escalation, draft publication and unpublishing. It rolls back its fixtures.

## Community moderation

In Admin → Ask Expert, use **Discussions**, **Reports**, and **Blocked from posting**.

- Open a question to see its photos, answers and nested replies. A report links directly to the reported answer.
- **Remove post** hides that question (including its replies and photos) or the selected answer. Replies to a removed answer remain visible with an explanatory label. A reason is required; removal resolves reports for that content. Removed content remains available to Admin for review.
- **Block … from posting** prevents new questions, answers, likes and photo uploads, including private-message writes from older app versions. It does not suspend the account or change farm access. The member can still read and report content.
- Use **Blocked from posting** to restore access. Moderation actions are written to the audit log. Technicians cannot moderate or read other members’ reports.
- Questions support three JPEG/PNG/WebP photos, each at most 5 MB. Images are uploaded to a private bucket and attached transactionally. Read links expire in 60 seconds; existing links may work until expiry after removal. Attached photos cannot be overwritten or deleted through the client API. Unattached uploads are cleaned up after failed requests when the connection allows it.
- Mobile gallery/camera picks are resized to at most 1600px wide. If Android restarts the app during selection, reopen **Ask your question** to restore the text draft and recover the picker result. Draft text is isolated by account.
- Question and answer submissions use request IDs so a network retry does not create duplicates.

Run `supabase/tests/community_qa_smoke.sql` in an isolated database after applying all migrations. It checks public replies, cross-thread protection, idempotency, photo ownership, removed content, report privacy, member/technician moderation denial, chat blocks, restoration, farm access, and unauthenticated/suspended access.

## Deployment status for 1.5.23

The migration and Admin changes are supplied in this repository. The available local configuration contains the public Supabase client keys only; it cannot apply migrations or deploy the staff website. Deploy the migration sequence above and the updated Admin app before distributing the APK. The APK preserves the previous LIVE project, package ID and signing certificate.

## Author controls in discussions

Feed cards open the discussion and have no post-specific menu. Inside a discussion,
the author sees **Edit question / Delete question** while it is unanswered, or
**Edit reply / Delete reply** on a reply that has not received a direct response.
Other members see reporting. Owners never see a report action for their own content.
Edits preserve existing question photographs; text and category can be corrected.
Deletions require confirmation and remove the post from community views while
retaining moderation history. Saved revisions prevent old drafts from overwriting
newer edits. Incoming answers, direct replies and author mutations lock the same
question row, so a stale UI cannot bypass eligibility checks. Duplicate successful
edit/delete retries do not create further changes. Posting restrictions also apply
to author mutations.

Run `bash scripts/test-community-owner-actions.sh` for legacy backfill, rerunnable
installation, ownership/revision/report tests, original community regression,
and four simultaneous reply/edit/delete scenarios against isolated PostgreSQL.
