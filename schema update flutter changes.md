# Schema Update — Flutter (Organization App) Handoff (2026-11-14)

**Scope:** organization users only. No SuperAdmin screens and no public pages.

**Backend:** implemented and covered by automated tests, **not deployed**. A database migration must run first.
**Flutter:** **not implemented.** Everything under "Flutter must implement" is pending.

**Authentication:** every call needs the organization's login token (`Authorization: Bearer <JWT>`). `{org_id}` must be the logged-in organization's own id, otherwise the API answers **403**.

---

## 1. What changed for organizations

- **One JSON input.** Registering a schema needs **one** pasted sample JSON record (`sample_record`), plus Schema ID, Space ID, a name (`label`) and the type. The backend discovers the fields itself. The organization no longer needs the Dhiway schema JSON.
- **Edit loads what was saved.** Editing a schema now loads the **previously saved sample JSON**. Before, the editor opened empty because the sample was never stored.
- **The sample is not a Dhiway schema.** Fields inferred from the sample are **not registered on Dhiway**; the app and backend never create or change a Dhiway schema. If a SuperAdmin stored the actual Dhiway schema JSON for a configuration, **that schema decides** which fields reach the certificate.
- **Existing batches are unaffected.** Every batch keeps the configuration frozen onto it when it was created; editing only affects new batches.

---

## 2. Register a schema

`POST /auth/organizations/{org_id}/schema-configs`

**Request**
```json
{
  "space_type": "product",
  "schema_id": "8eb5de23-02e7-4ca2-85c1-580288e8072b",
  "space_id": "f8d02d7a1-ff3e-4529-8b47-f31603fd4682",
  "label": "Product Schema",
  "sample_record": {
    "product_id": "", "product_name": "", "model_no": "", "brand": "", "sku_no": "",
    "created_time": "Nov 14, 2026", "colour": "", "product_image": "", "blow_up_image": ""
  }
}
```
- **Required:** `space_type` (`human` | `product` | `warranty`), `schema_id`, `space_id` (both must already exist on Dhiway; never derived from the sample), and `label`.
- **Optional:** `sample_record`, but it is the single JSON input the form should always send.

**What the backend discovers from the sample**
- **Every field, with its exact name,** including characters like `+` and spaces.
- **Types:** `string`, `number`, `boolean`, `null`, `object`, `array`; nested fields too (for example `specs.size`, `items[].sku`).
- **Built-in fields are recognised:** Product `product_name`, `model_no`, `brand`, `sku_no`; Human `email`, `phone_number`, `dob`, etc.
- **Fields TruMarkZ fills itself are never asked from the organization:** `product_id`, `created_time`, `product_image`, `blow_up_image`, and the other backend-generated fields.
- **Other top-level fields** (for example `colour`) are sent to Dhiway under exactly their sample name. Because the backend can't check them against Dhiway, the save returns a `SAMPLE_FIELDS_SENT_UNVERIFIED` warning.

**Response 200**
```json
{
  "config": {
    "id": "…", "label": "Product Schema", "version": 1, "space_type": "product",
    "schema_id": "8eb5de23-…", "space_id": "f8d02d7a1-…",
    "sample_record": { "...": "exactly as sent" }, "sample_record_stored": true,
    "local_fields": [{"name": "colour", "type": "string", "required": false, "description": null,
                      "aliases": [], "path": ["colour"]}],
    "input_map": {"product_name": "product_name", "model_no": "model_no", "brand": "brand", "sku_no": "sku_no"},
    "output_map": {"colour": "colour"}, "is_active": true
  },
  "warnings": ["No Dhiway schema JSON is stored for this configuration, so these sample fields will be sent …"],
  "warning_details": [{"code": "SAMPLE_FIELDS_SENT_UNVERIFIED", "severity": "warning",
                       "fields": ["colour"], "message": "…"}]
}
```
Warnings **never block** the save.

**Errors**

| Status | Meaning / what to show |
|---|---|
| 400 | `{"detail": {"message": "Invalid schema configuration", "errors": ["…"]}}`. Show each error. The usual ones: <br>• the sample isn't a JSON object ("…not an array" / "…not a string"); <br>• it looks like a configuration object; <br>• it's too deep or too large; <br>• Schema ID, Space ID or name is missing. |
| 409 | A schema with this name already exists for this type, or this Dhiway schema is already registered (edit the existing one) |
| 403 | Wrong organization |
| 422 | The body isn't valid JSON |

An empty sample `{}` is accepted, with no fields and a `SAMPLE_EMPTY` note.

### Flutter must implement
1. **A register screen:** a type selector, Name, Schema ID, Space ID, and **one** multi-line JSON field for the sample.
2. **Before sending,** check the text parses as a JSON **object**.
3. **On success,** list the discovered fields (`config.local_fields`: name and type) and show `warning_details[].message`, styled by `severity` (`info` or `warning`).
4. **On 400 or 409,** show the backend messages.

---

## 3. Edit a schema (loads the saved JSON)

**Load:** `GET /auth/organizations/{org_id}/schema-configs/{config_id}` (new)

**Response**
```json
{
  "id": "…", "label": "Product Schema", "version": 2, "space_type": "product",
  "schema_id": "8eb5de23-…", "space_id": "f8d02d7a1-…",
  "sample_record": {"product_id": "", "colour": ""},
  "sample_record_stored": true,
  "dhiway_schema": null,
  "local_fields": [{"name": "colour", "type": "string", "required": true, "description": "Main colour",
                    "aliases": ["Color"], "path": ["colour"]}],
  "input_map": {"product_name": "product_name"}, "output_map": {"colour": "colour"},
  "newer_version_id": null
}
```
- **`sample_record`** is the JSON to show in the editor.
- **`sample_record: null` with `sample_record_stored: false`** means the schema was saved before samples were kept. The user must paste the sample again.
- **`dhiway_schema`**, if set, is the actual Dhiway schema a SuperAdmin stored. Show it read-only (for example "Verified against the Dhiway schema"). Don't put it in the sample editor.
- **`newer_version_id`** set means this version was replaced. Load that id instead, because only the newest version can be saved.
- **Errors:** 404 when the schema is not found or belongs to another organization; 403 for the wrong organization.

**Save:** `POST /auth/organizations/{org_id}/schema-configs/{config_id}/versions`. The body is the same as register. It creates a new version, and the returned `config.id` is the new id.

| Send | Result |
|---|---|
| `sample_record` (edited) | Fields are re-derived; existing fields keep their aliases, required flag and description; the new sample is stored |
| no `sample_record` | The saved sample and fields are kept |
| `"clear_sample_record": true` | The stored sample is removed |
| no `input_map` / `output_map` | The saved ones are kept |

**Save errors**
- 409: "not the newest version" (reload `newer_version_id`), or a duplicate name.
- 403: the schema was created by a SuperAdmin; organizations can't edit those.
- 400: the same validation as register, plus a changed type (not allowed).

### Flutter must implement
1. **Open Edit:**
   - call `GET …/schema-configs/{id}`; if `newer_version_id` is set, call it again with that id;
   - prefill Name, Schema ID, Space ID and the JSON editor (`sample_record`, pretty-printed);
   - if `sample_record_stored` is false, show an empty editor with "The original sample JSON wasn't saved — paste it again".
2. **Save:**
   - `POST …/{id}/versions` with the edited sample;
   - don't send `local_fields` unless the user edited advanced settings (section 4), because the backend keeps them;
   - then reload with `GET` using the new `config.id`.
3. **If the user taps Edit on a SuperAdmin-created schema,** handle the 403 ("Only a SuperAdmin can change this schema").

---

## 4. Advanced settings (optional screen)

**Backend (implemented):**
- **`local_fields[]`:** `{name, type, required, description, aliases[], path}`.
  - `aliases` are extra column names that also match the field when products are uploaded.
  - `required: true` makes the field mandatory in uploads.
- **`input_map`:** `{built-in field: your column name}`.
  - Product built-in fields: `product_name`, `model_no`, `brand`, `sku_no`.
  - Human: `full_name`, `email`, `phone_number`, `dob`, `dl_number`, `nationality`.
  - Warranty: `product_name`, `model_no`, `brand`, `manufactured_by`, `manufactured_date`, `warrenty_period`, `coverage`, `product_details`.
- **`output_map`:** `{field name: Dhiway field name}`.
  - Mapping onto a field TruMarkZ fills itself (product_id, created_time, images and other backend-generated fields) returns **400** "a Dhiway field TruMarkZ fills itself".

**Flutter must implement (optional):**
- edit aliases, the required flag and the description per field;
- prefill from `GET`, and send `local_fields` (and maps) only when changed.

---

## 5. Using a schema: templates and batches

**Backend (implemented):**
- **Excel templates** add the schema's own fields as extra columns, never the fields TruMarkZ fills itself:
  - Product: `GET /verification/products/template?schema_name=<label>`;
  - Human: `POST /verification/generate-human-template` (form field `schema_name`).
- **Batch creation** (single, Excel and OCR uploads) accepts `schema_name` = the schema's `label`.
  - Without it, the organization's default for that type is used.
  - An unknown name returns 400.
  - The chosen configuration is **frozen onto the batch**; later edits don't change it.

**Flutter must implement:** a schema picker (from `GET …/schema-configs?space_type=product`) on template download and batch creation, sending the selected `label` as `schema_name`.

---

## 6. Limitations

- **Field names aren't verified against Dhiway** (unless a SuperAdmin stored the actual Dhiway schema). If certificates fail on Dhiway, ask SuperAdmin to store the schema JSON.
- **Schemas saved before this change** return `sample_record: null`; the user pastes the sample again.
- **Existing batches** keep their frozen configuration.
- **Not deployed:** none of this works on production until the backend is deployed.
