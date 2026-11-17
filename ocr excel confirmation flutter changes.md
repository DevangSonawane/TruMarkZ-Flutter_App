# OCR review in a spreadsheet-style table — Flutter changes (Organization app)

**Backend status: compatible as is. No backend change is needed.** Every call below already exists and is what the
web app uses for the same feature. The flow was checked end to end against the backend for Open and
Permission-based batches on 2026-11-16: the edited values reach the created holders exactly once, with no
duplicates.

> This replaces the earlier version of this note, which described downloading and uploading an `.xlsx` file. That
> is **not** the feature. The feature is an editable table **inside the app**. Don't use the
> `/verification/batches/{id}/ocr-review/excel*` endpoints for it.

Organization side only. All calls use the organization's normal `Authorization: Bearer <token>`.

---

## 1. What changes

On the OCR review step, add a second way to review, next to the existing per-holder form:

- **Form review** (existing): unchanged.
- **Table review** (new): all selected holders in one editable table, one row per holder and one column per field,
  prefilled from OCR.

Both edit the **same local draft**. Switching between them must show the same, latest values. Everything after
review (Costing, batch creation, verification, SDC) stays as it is.

```
Pick documents ─► POST /ocr/extract (per holder)            → local draft rows
      │
      ▼
Review:  [ Form (existing) ]  or  [ Table (new) ]   — same draft rows
      │
      ▼
Costing (unchanged) ─► approval
      │
      ▼
POST  /verification/bulk-upload/documents     → batch_id + holder ids   (once)
PATCH /verification/batch-users/{id}          → each row's reviewed values
POST  /verification/upload/ocr-photo          → each row's photo
      │
      ▼
Existing batch workflow (unchanged)
```

No batch exists while the table is open. Don't call any batch endpoint before Costing is approved.

---

## 2. The table

- **Rows and identity:** one row per holder (one per uploaded document). Give each row a stable local id (e.g.
  `holder-0`, `holder-1`, …) and keep it through edits. **Never identify a row by name or by its position on
  screen.**
- **Mobile layout:** scroll horizontally, and keep the header row (and ideally the Full Name column) fixed. Any grid
  package with per-cell editing and per-cell error styling works, e.g. `syncfusion_flutter_datagrid` (check its
  licence), `pluto_grid`, `two_dimensional_scrollables`, or a custom `Table`.
- **Editing:** tap a cell to edit, in place or in a small bottom sheet.
- **Photo column:** a thumbnail of the photo attached to that row. Tap to change it with the existing photo picker.

### Columns and rules (the backend's rules; don't add others)

| Column | Required | Input | Sent as |
|---|---|---|---|
| Full Name | **always** | text (Unicode) | `full_name` |
| Date of Birth | **always** | date picker; show `DD/MM/YYYY` | `dob` as **`YYYY-MM-DD`** (see §4.3) |
| Gender | **always** | dropdown: `Male`, `Female`, `Other` | `custom_fields.gender` + `assignments` |
| Nationality | **always** | searchable dropdown (backend list, §5) | `custom_fields.nationality` + `assignments` |
| Email | **Permission-based only** | email keyboard | `email` + `assignments` |
| Phone Number | **Permission-based only** | phone keyboard, kept as **text** | `phone_number` + `assignments` |
| Aadhar Number | no | text | `aadhar_number` |
| PAN Number | no | text | `pan_number` |
| DL Number | no | text (prefill from the OCR licence number) | `custom_fields.dl_number` |
| Address Line 1 / 2 / 3 | no | text | `address_line1` / `address_line2` / `address_line3` |
| Pincode, State, Country | no | text | `pincode`, `state`, `country` |
| *Schema fields* | as the schema says | text | `custom_fields["<field name or alias>"]` |
| Photo | no | image | `POST /verification/upload/ocr-photo` |

- **Permission-based** means the batch's access setting is "Permission Required" (the same rule the app already
  applies: email and phone required for every holder).
- **Schema fields:**
  - Read them from the selected schema via the existing
    `GET /auth/organizations/{org_id}/schema-configs?space_type=human&active=true`.
  - Each field is a `local_fields[]` entry with `name`, `path`, `type`, `required` and `aliases`.
  - Add a column for each scalar field (no array segment in `path`), and skip fields listed in `input_map`, because
    those are the built-in columns above.
- **Photo** is optional in both modes.

### Replacing an image (form and table) — app only

Wherever an image is shown, in the form review (photo and uploaded document) and in the table's photo cell, offer
**View** and **Replace** (and **Remove** for an optional photo). No backend change is needed.

**Before the batch exists (review / Costing):**
- **Replace photo:** swap the image in that row's draft only. No API call; it's sent after creation (§4.4).
- **Replace uploaded document:** swap the file in that row's draft, run `POST /ocr/extract` for that row again, and
  **ask before overwriting values the user already edited**. The new file is what batch creation sends (§4.1).
- **Requirements:**
  - Use the camera or gallery picker you already use, images only.
  - Keep the new image on the **same row** (row id, never position).
  - The change must show in both the form and the table.

**After the batch exists:**
- **Replace photo:** call `POST /verification/upload/ocr-photo` again with the same `batch_user_id` and the new
  `photo`. The backend keeps the old one as a previous version, makes the new one the holder's photo, and returns
  the new version. Refresh the thumbnail from the response.
- Never call batch creation again to replace an image.

**Prefill:** from each holder's `POST /ocr/extract` → `extracted`, as the form does today.
- Typical keys: `name` → Full Name, `dob` (`DD-MM-YYYY`) → Date of Birth, `gender` when present, and the licence
  number → DL Number.
- Leave missing values empty, and keep each row's original document file and photo.

---

## 3. Validation before Continue

Validate every row locally. **Continue stays disabled** until all rows are valid.
- **Highlight** each invalid cell, and show a list such as "Row 3 · Asha Rao · Nationality: Required" that scrolls
  to the cell when tapped.
- **Required:** the columns from §2 for the batch's mode, plus schema `required` fields.
- **Date of Birth:** a real date, not in the future.
- **Gender / Nationality:** exactly one of the backend values (§5); anything else is rejected with 400 at batch
  creation.
- **Email:** a valid address when filled.
- **Phone:** `^\+?[0-9]{10,15}$` after removing spaces, `-`, `.` and brackets, when filled.

Continue saves the table into the local draft and opens Costing, like the form's confirm button.

---

## 4. After Costing approval

### 4.1 Create the batch (existing call, once)

`POST /verification/bulk-upload/documents`, multipart:
- your usual form fields (`batch_name`, `credential_visibility`, `industry_type`, `verification_types`,
  `schema_name`, `doc_type`);
- `files`: one per row, **in row order**, each named uniquely after the row: `holder-0.jpg`, `holder-1.jpg`, …;
- `assignments` (JSON string), per row `i`, using `file_indices: [i]` for every key:

```json
[
  {"file_indices": [0], "gender": "Female"},
  {"file_indices": [0], "nationality": "Indian"},
  {"file_indices": [0], "email": "asha@example.com"},
  {"file_indices": [0], "phone_number": "9876543210"}
]
```

Send email and phone entries only when the row has them; each targets exactly one file. They're needed here because
this call runs OCR again and, in Permission-based batches, skips a document without a valid email and phone.

### 4.2 Map created holders back to rows

```json
{
  "batch_id": "…",
  "successful_users": [{"id": "<holder id>", "full_name": "ASHA RAO", "…": "…"}],
  "skipped_users": [{"file": "holder-1.jpg", "reason": "No name extracted"}],
  "errors": [{"file": "holder-4.jpg", "error": "…"}]
}
```

- `successful_users` is in upload order, minus failed files.
- **Mapping:** walk the rows in order, drop rows whose file name is in `skipped_users[].file` or `errors[].file`,
  and pair the rest with `successful_users` one to one. Store `rowId → holderId` in the draft.
- This only works with the unique `holder-<i>` file names. Never pair by name.
- **Show skipped/failed rows** with their reason. They were not created. Typical reasons:
  - "No name extracted" (the second OCR found no name);
  - Permission-based without a valid email or phone;
  - a schema field error.

### 4.3 Apply each row's values (existing review endpoint)

For every created holder: `PATCH /verification/batch-users/{holderId}` (JSON), the same endpoint the form uses.

```json
{
  "full_name": "Asha R. Rao",
  "dob": "1990-07-02",
  "email": "asha@example.com",
  "phone_number": "9876543210",
  "aadhar_number": "123412341234",
  "custom_fields": {"gender": "Female", "nationality": "Indian", "dl_number": "MH0120200000001"}
}
```

- `full_name`, `dob`, `custom_fields.gender` and `custom_fields.nationality` are required on every call (else 422).
- **`dob` must be `YYYY-MM-DD`.** Other formats are read month-first: `02/07/1990` would become 7 Feb.
- Send only fields that have values. Schema fields go in `custom_fields`; a schema problem returns 422
  `"Schema field error(s): …"`.
- `200 {"message": "Batch user updated", "user_id": "…", "ocr_review_status": "reviewed"}`.
- Re-sending the same values is safe.

### 4.4 Photos (existing call)

For each row with a photo: `POST /verification/upload/ocr-photo`, multipart `batch_user_id=<holderId>` + `photo`.
Use the per-holder call with the mapped id, not the positional bulk photo endpoint.

### 4.5 Failures and retries

| Step | On failure |
|---|---|
| Batch creation | Show the existing error; nothing was created. Retry as today. |
| A PATCH | Keep the batch. Show the holder and `detail`, and retry that holder only. |
| A photo | Retry that holder's photo only. |

- Save each row's progress (`created → reviewed → photo uploaded`) in the draft, so retries or an app restart never
  repeat a step that succeeded.
- **Never** call batch creation again to retry a PATCH or photo.
- Disable the Costing confirm button while the batch is being created.

---

## 5. Allowed values (`api/constants.py`)

- **Gender:** `Male`, `Female`, `Other`.
- **Nationality:** 195 demonyms, e.g. `Indian`, `Nepali`, `American`, `British`. Use the same list as the existing
  form's dropdown; any other value is rejected (400) at batch creation.

---

## 6. If the app creates the OCR batch before review

If the Flutter app calls `POST /verification/bulk-upload/documents` straight after picking documents (no
`/ocr/extract` draft), the table works the same way:
1. Fill it from `successful_users` (ids are already known, so no file-name mapping is needed).
2. On Continue, send one `PATCH /verification/batch-users/{id}` per row (§4.3) and upload photos (§4.4).

No batch is created by the table.

---

## 7. Checklist

- [ ] Review step offers **Form** (unchanged) and **Table** (new); both edit the same draft.
- [ ] Table: one row per holder, horizontal scroll, fixed header, required cells highlighted, dropdowns, text phone,
      `DD/MM/YYYY` display, photo per row.
- [ ] Every image view (form and table) has **Replace** (and **Remove** for an optional photo); it stays on the
      same row.
- [ ] Continue is blocked until all rows are valid; errors name the row, holder and field.
- [ ] Costing unchanged; batch created **once** with `holder-<i>` file names and `assignments`.
- [ ] Rows mapped to holders by file name; skipped and failed rows shown.
- [ ] One PATCH per created holder (`dob` as `YYYY-MM-DD`); photos per holder id.
- [ ] Retries never repeat batch creation.

## 8. Unchanged

The existing form review, Costing, batch creation, photo uploads, verification, approvals, Open and Permission-based
behaviour, and SDC generation.
