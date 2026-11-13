# TruMarkZ — New Flutter Changes (organization app only; backend contracts verified 2026-11-13)

**Scope.** This covers the organization app's individual SDC sharing only. The public QR visitor and holder approval pages
are **web-only** and are not Flutter work.

**Status.** The backend is implemented and tested, but not deployed. **No Flutter project was available, so none of this
is implemented in Flutter yet.**

## A. Individual SDC sharing in the organization app

- **Where.** Put it in the existing **Batch Status → batch details** screen, as a new section titled
  "Share SDCs with individual holders", below the batch summary.
- **Prerequisite (enforced by the backend in `holder_sdc_email_service.assert_can_share`).** An organization can share
  only after a SuperAdmin has successfully run **Send to Organization**
  (`POST /verification/batches/{id}/share-with-organization`), which sets `batches.shared_with_org = true`. SDC
  generation alone never authorizes organization sharing; the backend answers 403 until the share.
- **When it appears.** Only when both of these are true:
  - the batch detail (`GET /verification/batches/{id}`) has `shared_with_org: true` (the SuperAdmin ran "Send to
    Organization");
  - SDCs have been generated (`verification_progress.sdc.status` is set).

  Before the share, `GET …/holder-shares` answers **403**: hide the section; don't show an error.
- **Holder list.** Show `GET /sdc/batches/{id}/holder-shares` → `holders[]`: name, email (or "No valid email"), SDC status
  and individual sharing status.
- **Selection.** Allow multi-selection only where `can_send == true`. "Select all" selects eligible holders only. Allow at
  most 25 per send (chunk larger selections, or block them).
- **Sending.** Call `POST /sdc/batches/{id}/holder-shares` with `{user_ids, resend}`. The server sends each holder's own SDC
  PDF to that holder's registered email.
- **Status labels** (map from `sdc_status` and `sharing_status`):

  | Backend | Label |
  |---|---|
  | `sdc_status = not_generated` | **Not Generated** |
  | `sdc_status = mapping_unavailable` | Not Available (cannot be identified) |
  | `sdc_status = mapping_ambiguous` | Not Available (ambiguous record) |
  | `sdc_status = generated`, `sharing_status = not_shared` | **Generated — Not Shared** |
  | `sharing_status = in_progress` | **Sending** |
  | `sharing_status = shared` | **Shared — Email Accepted** (never "Delivered") |
  | `sharing_status = failed` | **Failed** (show `last_error`) |
- **Partial results.** Show one row per entry in `results`. Show the summary "X of Y emails accepted" from `email_accepted` /
  `requested`. A failure for one holder must not mark others as failed. Reload the list after every send.
- **Resend.** Provide a deliberate "Resend to holders already shared with" toggle, which sends `resend: true`.
  - `recently_sent`: within the cooldown, 10 minutes by default. Show "Sent recently — try later".
  - `daily_limit_reached`: 5 accepted emails per holder per 24 hours, by default.
  - Without `resend`, an already-shared holder returns `already_shared`.

## B. Backend API contracts (final)

Both endpoints need an organization login (`Authorization: Bearer <JWT>`).

### `GET /sdc/batches/{batch_id}/holder-shares`

- **Response 200:**
```json
{"batch_id":"…","shared_with_org":true,"holders":[{"user_id":"…","full_name":"User 1","email":"u1@x.com",
 "has_valid_email":true,"sdc_status":"generated","certificate_id":"…","sharing_status":"not_shared","can_send":true,
 "last_attempt_at":null,"last_shared_at":null,"last_error":null,"share_count":0,"previous_certificate_shared":false}]}
```
- **Errors:**
  - 401 not logged in;
  - 403 the batch is not shared with the organization yet;
  - 404 another organization's batch, or an unknown batch.

### `POST /sdc/batches/{batch_id}/holder-shares`

- **Request:** `{"user_ids": ["<batch user id>", …], "resend": false}` (1–25 ids).
- **Response 200:**
```json
{"batch_id":"…","requested":2,"email_accepted":1,"results":[
 {"user_id":"…","full_name":"User 1","status":"email_accepted","certificate_id":"…","recipient_email":"u1@x.com",
  "delivery_id":"…","error_code":null,"error":null,"sent_at":"2026-11-12T10:00:00Z"},
 {"user_id":"…","full_name":"User 2","status":"failed","certificate_id":"…","recipient_email":"u2@x.com",
  "delivery_id":"…","error_code":"pdf_unavailable","error":"…","sent_at":null}]}
```
- **`status` values:** `email_accepted`, `failed`, `already_shared`, `recently_sent`, `in_progress`, `not_generated`,
  `mapping_unavailable`, `mapping_ambiguous`, `no_email` or `daily_limit_reached`. Only `email_accepted` sent an email.
- **Errors:**
  - 400 an id that is not in this batch, or a malformed id. Nothing is sent to anyone.
  - 401.
  - 403 the batch is not shared yet.
  - 404 another organization's batch.
  - 422 an empty list.
  - 429 more than 30 send calls per hour per account (honour `Retry-After`).

## C. Security (why the app must work this way)

- **Organization ownership.** The backend checks that the batch belongs to the logged-in organization (404 otherwise), and
  that every `user_id` is in that batch (400 otherwise).
- **Batch-sharing prerequisite.** The backend enforces it (403). Hiding the section is only a UI convenience.
- **Exact credential mapping.** The certificate for a holder is the one recorded for that exact batch user at generation
  (`pid_by_user_id`).
  - The backend re-checks that it is issued and that it names that holder.
  - If it is missing, ambiguous or mismatched, nothing is sent.
- **Never identify certificates by name, email or list position.** Names and emails repeat and lists reorder. Matching on
  them could send one person's certificate to another. Always send `user_id` values taken from the holder-shares response.
- **Never build public SDC download links.** The backend attaches the PDF itself and puts no storage, Dhiway or GCS URL in
  the email. Links the app built could expose certificates without authorization.
- **The backend owns the sharing status.** It is computed from a per-attempt audit table, with one in-flight send per
  holder, the cooldown and the daily cap. Don't cache a "shared" flag locally; reload `GET …/holder-shares`.

## D. Existing organization app compatibility

- **Unchanged:** Batch Status, the batch list, record details, certificate lists, the PDF and verify views, and their
  endpoints.
- **Batch-level sharing** ("Send to Organization") is a **SuperAdmin** action and stays out of the organization app. The
  organization only sees its result (`shared_with_org` and access to the SDCs).
- **Independent of it.** Individual sharing never changes `shared_with_org` or the organization email.
- **Flutter-specific:**
  - Disable the send button while a request is in flight, to avoid double submits (the backend also deduplicates).
  - Handle 429 gracefully.
  - Times are ISO-8601 UTC strings; show them in local time.

## E. Implementation checklist

1. Add API client methods `getHolderShares(batchId)` and `sendHolderShares(batchId, userIds, {resend})`.
2. Add models for `HolderSdcShareRow`, `HolderSdcSharesResponse`, `HolderSdcShareResult` and `HolderSdcShareResponse`,
   matching the fields in section B exactly.
3. In batch details, read `shared_with_org` and `verification_progress.sdc.status`. Show the section only when both are set,
   and hide it on a 403.
4. Build the holder list with checkboxes enabled only for `can_send`, plus select-all for eligible holders and the status
   chips from section A.
5. Add the "Resend to holders already shared with" toggle.
6. Add the send action. Chunk to 25 per call, disable while sending, and show per-holder results and the summary from
   `email_accepted` / `requested`.
7. Handle the errors 400, 401, 403, 404, 422 and 429 (`Retry-After`) as described in section B.
8. Reload the list after each send and on pull-to-refresh.
9. Test the cases against a non-production backend:
   - Holders with no email, not generated, or failed.
   - Repeat clicks return `already_shared`; resend within 10 minutes returns `recently_sent`.
   - Before the share, the section is hidden.
   - Another organization's batch returns 404.

## F. Backend verification (evidence)

- **Backend:** the full test suite ran against a disposable local PostgreSQL. See the final report for the exact counts.
  - Individual-sharing tests are in `tests/test_batch_sharing.py`. They cover:
    - SuperAdmin send;
    - organization send only after the share, and another organization denied;
    - the exact PDF reaching each holder;
    - missing, ambiguous and mismatched credentials;
    - one failure isolated from the others;
    - concurrent clicks sending once;
    - the resend cooldown, the daily cap and the per-account limit.
  - Send to Organization behaviour has its own tests.
- **Production:** nothing is verified there. Nothing is deployed, and the migration
  `sql/create_sdc_holder_email_deliveries.sql` must run first.
- **Flutter:** not implemented. No project was available. Everything in sections A to E is pending.
