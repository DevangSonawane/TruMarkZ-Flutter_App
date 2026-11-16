# Share SDC via Email — Flutter changes (Organization app only)

Backend status: implemented in code and covered by automated tests on 2026-11-16. **Not deployed.** The migration
`sql/create_sdc_email_share_deliveries.sql` must run before the backend deploys.

The organization can email **already-generated Human SDC PDFs** from one Human batch to any email addresses. The
app sends no PDFs, links or certificate ids: the server attaches each holder's own existing PDF. Nothing about the
SDC or its report permissions changes.

All calls use the organization's normal `Authorization: Bearer <token>`.

---

## 1. Where and when

- Add a **"Share SDC via Email"** section on the **Human batch detail screen** (the one opened from Batch Status).
  Take the batch id from that screen; there is no batch picker.
- Show it only when:
  - the batch is Human, **and**
  - the batch was already sent to the organization (`shared_with_org: true`).

  Otherwise the API returns `400` (not Human) or `403` (not sent to the organization yet).
- It is separate from the existing individual holder sharing (`/sdc/batches/{id}/holder-shares`). Leave that
  feature unchanged.

---

## 2. Load

`GET /sdc/batches/{batch_id}/sdc-email-shares`

```json
{
  "batch_id": "7b2e01d0-1111-4c5e-9a00-3f0a2b9c0001",
  "entity_type": "human",
  "certificate_access_mode": "public",
  "permission_based": false,
  "holders": [
    {"user_id": "a1f0…01", "full_name": "Asha Rao", "sdc_status": "generated", "certificate_id": "0xab12…", "can_share": true, "reason": null},
    {"user_id": "a1f0…03", "full_name": "Meera S", "sdc_status": "not_generated", "certificate_id": null, "can_share": false,
     "reason": "No SDC has been generated for this holder."}
  ],
  "limits": {"max_sdcs_per_request": 50, "max_recipients_per_request": 100, "max_emails_per_request": 200,
             "max_attachments_per_email": 10, "daily_email_limit": 1000}
}
```

- Only `can_share: true` holders can be selected or filled in. Show the others disabled, with `reason`.
- If `permission_based` is true, show a note: "Reports linked from these certificates still require the holder's
  approval."

---

## 3. Bulk: the same selected SDCs to every recipient

UI: holder checkboxes with **Select all**, a multi-email chip input, and a **Send SDC by Email** button.

`POST /sdc/batches/{batch_id}/sdc-email-shares/bulk`

```json
{"user_ids": ["a1f0…01", "a1f0…02"], "emails": ["hr@client.com", "audit@client.com"]}
```

or

```json
{"select_all": true, "emails": ["hr@client.com"]}
```

- Send exactly one of `select_all: true` or `user_ids`; otherwise you get 400.
- Any other field gets 422.
- Each `emails` entry may hold several addresses separated by commas, semicolons or spaces.

Response `200` (abridged; the full shape is in the web document §3):

```json
{
  "share_id": "5d3c…", "batch_id": "7b2e…", "mode": "bulk",
  "message": "SDC email sent successfully.",
  "summary": {"holders_requested": 2, "holders_sent": 2, "holders_unavailable": 0, "holders_skipped": 0,
              "recipients_requested": 2, "recipients_accepted": 2, "recipients_partially_accepted": 0,
              "recipients_failed": 0, "recipients_not_sent": 0, "invalid_emails": 0,
              "duplicate_emails_removed": 0, "emails_accepted": 2, "emails_failed": 0},
  "holders": [{"user_id": "a1f0…01", "full_name": "Asha Rao", "certificate_id": "0xab12…", "status": "email_accepted",
               "error_code": null, "error": null, "recipients": [], "invalid_emails": [], "duplicate_emails": []}],
  "recipients": [{"email": "hr@client.com", "status": "email_accepted", "error_code": null, "error": null,
                  "user_ids": ["a1f0…01", "a1f0…02"], "certificate_ids": ["0xab12…", "0xcd34…"],
                  "delivery_ids": ["9e1…"], "sent_at": "2026-11-16T10:12:03Z"}],
  "invalid_emails": [],
  "duplicate_emails": []
}
```

---

## 4. Holder-wise: each holder's own SDC to that row's recipients

UI: one row per holder, showing the name and a multi-email chip input.

`POST /sdc/batches/{batch_id}/sdc-email-shares/holder-wise`

```json
{"rows": [
  {"user_id": "a1f0…01", "emails": ["email1@x.com", "email2@x.com"]},
  {"user_id": "a1f0…02", "emails": []}
]}
```

- Rows with no emails come back `skipped`. A request where every row is empty gets 400.
- Each recipient gets one email with only that row's holder's PDF attached.
- Results are in `holders[]`. Each holder has its own `recipients[]`, `invalid_emails[]` and `duplicate_emails[]`.

```json
{
  "share_id": "61aa…", "batch_id": "7b2e…", "mode": "holder_wise", "message": "SDC email sent successfully.",
  "summary": {"holders_requested": 2, "holders_sent": 1, "holders_skipped": 1, "emails_accepted": 2, "…": "…"},
  "holders": [
    {"user_id": "a1f0…01", "full_name": "Asha Rao", "certificate_id": "0xab12…", "status": "email_accepted",
     "error_code": null, "error": null, "invalid_emails": [], "duplicate_emails": [],
     "recipients": [{"email": "email1@x.com", "status": "email_accepted", "error_code": null, "error": null,
                     "user_ids": ["a1f0…01"], "certificate_ids": ["0xab12…"], "delivery_ids": ["…"],
                     "sent_at": "2026-11-16T10:20:00Z"},
                    {"email": "email2@x.com", "status": "email_accepted", "…": "…"}]},
    {"user_id": "a1f0…02", "full_name": "Vikram N", "certificate_id": "0xcd34…", "status": "skipped",
     "error_code": "no_recipients", "error": "No recipient email address was entered for this holder.",
     "recipients": [], "invalid_emails": [], "duplicate_emails": []}
  ],
  "recipients": ["…flattened…"], "invalid_emails": [], "duplicate_emails": []
}
```

---

## 5. Statuses and validation

- **Recipient status:**

  | Value | Meaning | After send |
  |---|---|---|
  | `email_accepted` | The mail server accepted the email. Say "Sent", never "Delivered". | Clear the chip. |
  | `partially_accepted` | Bulk only: some parts of a split email failed. | Keep the chip. |
  | `failed` | `error_code`: `smtp_rejected` / `smtp_error` / `unexpected_error`. | Keep the chip, and show `error`. |
  | `not_sent` | The holder's SDC is unavailable. | Keep the chip, and show `error`. |

- **Holder status:** `email_accepted` | `partially_accepted` | `failed` | `not_sent` | `skipped` | `unavailable`.
  - `unavailable` codes: `not_generated`, `mapping_unavailable`, `mapping_ambiguous`, `sdc_unavailable`,
    `sdc_not_issued`, `mapping_mismatch`, `pdf_unavailable`, `pdf_too_large`, `sdc_revoked` (Dhiway lists the
    credential as revoked), `pdf_changed` (rare, large bulk sends only: a re-fetched PDF grew and no longer fit its email).
  - Before sending, the server checks every PDF and computes the exact email count. Over the per-request limit
    gives 400; over the daily budget gives 429. In both cases nothing is sent.
  - Show `error`. Another holder's PDF is never sent in its place.
- **Invalid addresses** come back in `invalid_emails` with `reason` `invalid_format` | `too_long`. Mark those chips
  red and keep them.
- **Duplicate addresses** within one request (or one row) are sent once and listed in `duplicate_emails`.
- **Client-side checks** (the server re-checks):
  - basic email format;
  - at most `limits.max_recipients_per_request` addresses per request (bulk) or per row (holder-wise);
  - at most `limits.max_sdcs_per_request` selected holders.

---

## 6. Loading, results and repeat use

- While sending, disable the button and inputs and show progress. The call is synchronous and can take a while.
  Never send twice in parallel.
- On 200:
  - show `message` as a snackbar;
  - show a result list (per holder, per recipient);
  - clear the `email_accepted` chips;
  - keep failed, `not_sent`, partial and invalid ones so the user can fix them and resend.
- **Repeat use:** the user can enter new addresses and send again whenever needed.
  - Send only what is in the form now. Never resend earlier recipients automatically.
  - Sending the same SDC to the same address again is allowed. Earlier sends never block a new one.
- **Errors:**
  - `400`: show `detail`. Causes: not Human, a holder not in this batch, bad selection, all rows empty, or over a
    limit.
  - `403`: the batch is not sent to the organization yet.
  - `404`: not your batch.
  - `422`: bad payload.
  - `429`: hourly call limit or daily email budget; show `detail`.
  - `503`: try again later.

Optional history: `GET /sdc/batches/{batch_id}/sdc-email-shares/history?limit=50&offset=0` returns only the
emails this organization sent. The shape is in web document §7.

---

## 7. Permission behaviour (unchanged)

- The email carries the existing generated PDF only.
- **Open** SDCs: unchanged.
- **Permission-based** SDCs: unchanged.
  - Their QR report links still need the holder's approval through the existing certificate-access flow.
  - Email recipients get no access grant.
