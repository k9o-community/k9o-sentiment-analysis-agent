# Sentiment Analysis Agent: API reference

For operators and integrators. Every route, table, setting and error the extension exposes. Start with the [README](README.md); task walkthroughs are in the [usage guide](usage-guide.md).

## Contents

1. [Calling the routes](#calling-the-routes)
2. [Routes and webhooks](#routes-and-webhooks) (including the scheduler's route)
3. [Tables](#tables)
4. [Settings](#settings)
5. [Errors](#errors)

The extension has one schedule, `sentiment-trend`, which calls `POST /schedules/sentiment-trend` once a day. It has no webhooks. It tries to emit one event with counts only per daily run, and, when `audit_inference_execution_enabled` is on, one event per model call (model, outcome, tokens used, no text). Both are in a try/catch and claim no record of them, so there is no events heading.

## Calling the routes

Base address: `<gateway-url>/@<project-slug>/extensions/sentiment-analysis-agent/api`.

Send `Authorization: Bearer <operator-token>` on every call. Every route takes an operator token and no other credential. A token whose role is below the route's role is refused by the gateway before the agent runs. A request body is JSON with `Content-Type: application/json`. Every error body has the shape `{ "ok": false, "error": string, "code": string }`; the `error` text is a constant sentence that does not repeat your data.

A failure also carries `message` (the same text as `error`) and `context` (the other fields of the failure).

A single sandbox function, `bff`, serves the five routes. It is not called by name.

## Routes and webhooks

### `POST /feedback/analyze`

Analyse one text and store the result.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_EDITOR`; acts in the project in the URL |
| Idempotent | no. Each call runs the model again; a call for the same source document replaces the stored record, which keeps the same `classification_id`. |
| Limits | `text` 20,000 characters; see the README, section 7 |

**Input** (JSON body)

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `source_collection` | string | yes | none | 1 to 128 characters. A label that is recorded; the agent does not read or write this collection. |
| `document_id` | string | yes | none | 1 to 128 characters. Identifies the source document. |
| `text` | string | yes | none | 1 to 20,000 characters, not only whitespace. The model sees the first 4000. |
| `metadata` | object | no | none | Any JSON object. Every entry goes into the prompt, for example a star rating. |
| `subject_id` | string | no | 1 to 128 characters | An id for the person the text is about or from, chosen by the caller. Stored with the record as `subject_id`. The erasure hook deletes records whose `subject_id` equals the platform's subject id. Not sent to the model. |

The model is not read from the body.

**Output** (status 200 when stored, 202 when queued)

| Field | Type | Notes |
|---|---|---|
| `classification_id` | string | `<source_collection>__<document_id>`. |
| `status` | string | `stored` (status 200): the record is written to `sentiment_scores`. `queued` (status 202): a project approval policy holds the write; nothing is stored until the change is applied. |
| `pending_change_id` | string or null | Only when `status` is `queued`: the id of the pending change the gateway returned. |
| `sentiment` | string | `positive`, `negative`, `neutral` or `mixed`. |
| `score` | number | -1 to 1. |
| `aspect_tags` | array of string | 0 to 8 tags, trimmed, as the model wrote them. |
| `reasoning` | string | At most 280 characters. |
| `audit` | string | `failed`, present only when `audit_inference_execution_enabled` is on and the audit event for the model call was refused. The analysis is not affected. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A body field is missing or out of range. | Fix the field named in `error`. |
| `SENTIMENT_ANALYSIS_AGENT_SETTINGS_UNAVAILABLE` | 503 | The install settings could not be read, or one is not valid. Nothing was sent to the model. | Yes, once the settings are readable and valid. |
| `SENTIMENT_ANALYSIS_AGENT_SETTING_REFUSES_ANALYSIS` | 409 | The default inference model is not on the allowed models list. Nothing was sent to the model. | Yes, after an administrator changes the setting. |
| `SENTIMENT_ANALYSIS_AGENT_INFERENCE_FAILED` | 502 | The model call failed. | Call again. |
| `SENTIMENT_ANALYSIS_AGENT_MODEL_OUTPUT_INVALID` | 422 | The model's answer failed a check. | Call again. |
| `SENTIMENT_ANALYSIS_AGENT_WRITE_FAILED` | 502 | The record could not be stored: the write failed. A write held by an approval policy is not this error; it answers 202 `queued`. | Call again; if it repeats, check the extension's `documents write` grant on `sentiment_scores`. |

**Call shape**: `snippets/illustrative/analyze-a-text.sh` (curl: `snippets/illustrative/analyze-a-text.sh`)

### `GET /classifications/:classification_id`

Read one stored classification.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_VIEWER`; acts in the project in the URL |
| Idempotent | yes (read only) |
| Limits | `classification_id` 1 to 260 characters |

**Input** (path)

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `classification_id` | string | yes | none | 1 to 260 characters. `<source_collection>__<document_id>`. |

**Output** (status 200): the stored record. A field the stored document lacks comes back as `""`, `0` or `[]`.

| Field | Type | Notes |
|---|---|---|
| `classification_id` | string | |
| `source_collection` | string | |
| `document_id` | string | The source document's id. |
| `sentiment` | string | `positive`, `negative`, `neutral` or `mixed`. |
| `score` | number | -1 to 1. |
| `aspect_tags` | array of string | |
| `reasoning` | string | |
| `model` | string | The model that analysed it: `phi-3-mini` unless the install setting `default_inference_model` names `mistral-7b`. |
| `analyzed_at` | ISO 8601 timestamp | When the agent made the classification. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `classification_id` is empty or longer than 260 characters. | Fix the id. |
| `SENTIMENT_ANALYSIS_AGENT_CLASSIFICATION_NOT_FOUND` | 404 | No stored classification has this id. | Use the `classification_id` from the analyze answer. |
| `SENTIMENT_ANALYSIS_AGENT_READ_FAILED` | 502 | The read failed. | Call again. |

**Call shape**: `snippets/illustrative/read-a-classification.sh` (curl: `snippets/illustrative/read-a-classification.sh`)

### `POST /feedback/batch-analyze`

Analyse up to 25 texts in one call, at most 5 at a time.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_EDITOR`; acts in the project in the URL |
| Idempotent | no. Each text runs the model again and replaces the stored record of its source document. |
| Limits | 25 texts; 25 s budget for the call (README, section 7) |

**Input** (JSON body)

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `items` | array of object | yes | none | 1 to 25 entries. Each entry has the fields of `POST /feedback/analyze`. |

All entries are checked before any is analysed. One invalid entry returns `400` and analyses none.

**Output** (status 200)

| Field | Type | Notes |
|---|---|---|
| `batch_id` | string | A UUID made for this call. |
| `item_count` | integer | Entries sent. |
| `succeeded` | integer | Entries analysed and stored. |
| `queued` | integer | Entries whose write a project approval policy holds; each is stored when its change is applied. Not a failure. |
| `failed` | integer | Entries that ran and failed. |
| `not_started` | integer | Entries the call ran out of time for. Send them again. |
| `results` | array of object | One per entry, in request order. |
| `audit` | string | `failed`, present only when `audit_inference_execution_enabled` is on and the platform refused an audit event for a model call. The analyses are not affected. |

Each `results` entry:

| Field | Type | Notes |
|---|---|---|
| `classification_id` | string | `<source_collection>__<document_id>`. |
| `ok` | boolean | |
| `status` | string | `stored` or `queued` when `ok` is `true` (`queued`: a project approval policy holds the write, and the record is stored when the change is applied); `failed` for an entry that ran and failed; `not_started` for an entry that did not run. |
| `pending_change_id` | string or null | Only when `status` is `queued`. |
| `sentiment` | string | Only when `ok` is `true`. |
| `score` | number | Only when `ok` is `true`. |
| `code` | string | Only for `failed`. One of the 502 or 422 codes of `POST /feedback/analyze`. |

A queued entry does not make the batch fail. A failed entry does not stop the others, and the call still answers `200`. Check every entry.

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `items` is missing, is not an array, holds 0 or more than 25 entries, or an entry is invalid. The `error` text starts with `items[<index>]:` for an invalid entry. | Fix the body. |
| `SENTIMENT_ANALYSIS_AGENT_SETTINGS_UNAVAILABLE` | 503 | The install settings could not be read, or one is not valid. Nothing was sent to the model. | Yes, once the settings are readable and valid. |
| `SENTIMENT_ANALYSIS_AGENT_SETTING_REFUSES_ANALYSIS` | 409 | The default inference model is not on the allowed models list. Nothing was sent to the model. | Yes, after an administrator changes the setting. |

**Call shape**: `snippets/illustrative/batch-analyze.sh` (curl: `snippets/illustrative/batch-analyze.sh`)

### `GET /themes`

Aspect tags across stored classifications, most mentioned first.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_VIEWER`; acts in the project in the URL |
| Idempotent | yes (read only) |
| Limits | `limit` 1 to 200; reads at most 1000 stored classifications |

**Input** (query)

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `limit` | integer | no | 20 | 1 to 200. Themes returned. |
| `source_collection` | string | no | all | 1 to 128 characters. Counts only classifications of this source collection. |

A tag is counted once per classification and compared in lower case, so `Pricing` and `pricing` are one theme. Themes sort by `mention_count`, then alphabetically.

**Output** (status 200)

| Field | Type | Notes |
|---|---|---|
| `items` | array of object | Up to `limit` themes. |
| `scanned` | integer | Stored classifications counted. |
| `truncated` | boolean | `true` when `scanned` reached 1000, so more may exist. |

Each theme:

| Field | Type | Notes |
|---|---|---|
| `theme` | string | The aspect tag, lower case. |
| `mention_count` | integer | Classifications that carry the tag. |
| `dominant_sentiment` | string | The sentiment most often paired with the tag. A tie goes to the label that sorts first alphabetically. |
| `representative_classification_ids` | array of string | Up to 5 ids of classifications that carry the tag, in the order read. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `limit` is not an integer from 1 to 200, or `source_collection` is empty or longer than 128 characters. | Fix the value. |
| `SENTIMENT_ANALYSIS_AGENT_READ_FAILED` | 502 | The read failed. | Call again. |

**Call shape**: `snippets/illustrative/list-themes.sh` (curl: `snippets/illustrative/list-themes.sh`)

### `DELETE /records/:record_id/classifications`

Remove every stored classification of one source document, for answering an erasure request.

| | |
|---|---|
| Called by | operator |
| Needs | `PROJECT_ADMIN`; acts in the project in the URL |
| Idempotent | yes. A repeat call deletes what is left and returns `deleted: 0` when nothing is. |
| Limits | up to 5,000 records per call (50 pages of 100) |

This deletes stored records directly and cannot be undone.

**Input**

| Field | Type | Required | Default | Notes |
|---|---|---|---|---|
| `record_id` | string (path) | yes | none | 1 to 128 characters. Matches `document_id`. |
| `source_collection` | string (query) | no | all | 1 to 128 characters. Without it, the call removes the classifications of every source collection that has a document with this id. |

**Output** (status 200)

| Field | Type | Notes |
|---|---|---|
| `record_id` | string | Echo of the input. |
| `deleted` | integer | Records removed by this call. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | `record_id` or `source_collection` is empty or longer than 128 characters. | Fix the value. |
| `COLLECTION_MISSING` | 409 | The `sentiment_scores` collection does not exist in the project. The body adds `collection` with its name. Any route can answer it. | Yes, once an operator creates the collection in the Console (Data > Collections). |
| `SENTIMENT_ANALYSIS_AGENT_CALLER_NOT_ALLOWED` | 403 | A caller other than the scheduler's `sentiment-trend` schedule called `POST /schedules/sentiment-trend`. Nothing was read. | No. |
| `SENTIMENT_ANALYSIS_AGENT_SETTINGS_UNAVAILABLE` | 503 | `POST /feedback/analyze` or `/feedback/batch-analyze`: the install settings could not be read, or one is not valid. Nothing was sent to the model. | Yes, once the settings are readable and valid. |
| `SENTIMENT_ANALYSIS_AGENT_SETTING_REFUSES_ANALYSIS` | 409 | The default inference model is not on the allowed models list. Nothing was sent to the model. | Yes, after an administrator adds it to the list or changes the default. |
| `SENTIMENT_ANALYSIS_AGENT_ERASE_QUEUED` | 409 | A project approval policy queued a deletion. Nothing was deleted by that step and the erasure is not complete. | Approve the queued deletion or lift the policy, then call again. |
| `SENTIMENT_ANALYSIS_AGENT_ERASE_FAILED` | 502 | The removal stopped part-way, or the set has more than 5,000 records. | Call again. Deleted records stay deleted. |

**Call shape**: `snippets/illustrative/erase-a-record.sh` (curl: `snippets/illustrative/erase-a-record.sh`)

### `POST /erasure`

The subject-erasure hook. The platform calls it when a subject is erased; an operator cannot call it, and it has no operator role. The manifest declares it as the extension's `erasure_hook`, and the `sentiment_scores` entry in `personal_data` is `external`: `subject_id` holds the id the caller sent in `subjectId`, which the agent does not check against the platform's users, so the platform cannot match it to a subject on its own.

| | |
|---|---|
| Called by | the platform's erasure process |
| Needs | no operator role |
| Idempotent | yes. A second call deletes 0 and answers `not_found: 1`. |

**Input** (JSON body)

| Field | Type | Required | Notes |
|---|---|---|---|
| `deliveryId` | string | yes | 1 to 128 characters. Stable across retries of one call. |
| `erasureId` | string | yes | 1 to 128 characters. |
| `subjectId` | string | yes | 1 to 128 characters. The platform's opaque id for the subject. |

**What it does.** It deletes every record whose `subject_id` equals `subjectId`. That matches when the caller sent the platform's subject id as `subject_id` on the analyze call. Rows that carry another caller id, or none, are not touched; `not_found: 1` means no record matched. Erase those by source document with `DELETE /records/{record_id}/classifications`.

**Output** (HTTP 200)

| Field | Type | Notes |
|---|---|---|
| `status` | string | `done`, or `retry` when a project approval policy queued a delete. |
| `outcome.deleted` | integer | Records deleted. |
| `outcome.not_found` | integer | `1` only when no record matched the subject. |
| `retry_after` | integer | With `retry`: 3600 seconds. |

**Errors**

| Code | Status | When | What to do |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A body field is missing or out of range. | The platform sends a valid body; check the call. |
| `SENTIMENT_ANALYSIS_AGENT_ERASE_FAILED` | 502 | A read or delete failed. | The platform calls again. |

### `POST /schedules/sentiment-trend`

Called by the platform's scheduler for the `sentiment-trend` schedule, once a day at 06:15 UTC. `auth: "schedule"`: no operator role applies and an operator cannot call it. Any other caller gets `403` `SENTIMENT_ANALYSIS_AGENT_CALLER_NOT_ALLOWED` before anything is read. The body is empty and any body is ignored. It calls no model.

**Off by default.** The install setting `scheduled_trend_enabled` is read first on every run. Off answers `200` `{ "skipped": "disabled" }`; unreadable answers `200` `{ "skipped": "settings_unavailable" }`. Neither reads a score or writes a row, and an unreadable setting never counts as on. The settings `max_records_scanned`, `min_records`, `negative_share_alert_percent` and `aggregation_window` are read only while the run is on; one that is present and out of range answers `settings_unavailable`.

**A run** reads `sentiment_scores` in pages of 200, at most 5 pages, at most `max_records_scanned` scores and within 20 seconds. It keeps the scores scored within the last `aggregation_window` days (a score older than that, or with no readable time, is left out and counted in `outside_window`). It groups the kept scores by source collection and writes one row per collection to `sentiment_trends` (see Tables). It writes at most 20 rows. It writes nothing else and sends no message.

| Response field | Meaning |
|---|---|
| `ran` | `true` when the run was on |
| `records_read` | scores read |
| `outside_window` | scores read that were left out of the window |
| `trends_written` | rows stored |
| `queued` | rows a project approval policy held; nothing is stored for them until the change is applied |
| `alerts_raised` | stored rows with `alert: true` |
| `truncated` | more scores are stored than the run read |
| `stopped` | `null`, or the bound that stopped the run: `record_cap`, `page_cap`, `time_budget` or `collection_cap` |
| `audit` | `emitted` or `failed`: whether the attempt to emit the event worked. A failed attempt changes nothing else. |

Errors: `403` as above; `409` `COLLECTION_MISSING` when `sentiment_scores` or `sentiment_trends` does not exist; `502` `SENTIMENT_ANALYSIS_AGENT_READ_FAILED` or `SENTIMENT_ANALYSIS_AGENT_WRITE_FAILED`.

## Tables

### `sentiment_scores` (documents collection)

The agent's own classifications: its label and score for each source document. The extension declares no table or migration; it writes to, reads from and deletes from this collection.

| Field | Type | Nullable | Meaning |
|---|---|---|---|
| `id` | string | no | The platform's document id, assigned when the record is created. The erase route deletes by it; reads match on `classification_id`. |
| `classification_id` | string | no | `<source_collection>__<source_document_id>`. |
| `source_collection` | string | no | 1 to 128 characters. |
| `source_document_id` | string | no | 1 to 128 characters. |
| `subject_id` | string | yes | The `subject_id` of the request, the caller's id for the person the text is about or from. Absent when the request carried none. |
| `sentiment` | string | no | `positive`, `negative`, `neutral` or `mixed`. |
| `sentiment_score` | number | no | -1 to 1. |
| `sentiment_aspect_tags` | array of string | no | At most 8. |
| `sentiment_reasoning` | string | no | At most 280 characters. |
| `sentiment_model` | string | no | The model that analysed it: `phi-3-mini` unless the install setting `default_inference_model` names `mistral-7b`. |
| `sentiment_at` | ISO 8601 timestamp | no | Set by the agent when it stores the record. |

| | |
|---|---|
| Indexes | none declared by the extension |
| Who writes | the agent's analyze and batch routes, directly (`documents write` grant on this collection; the agent's only other write grant is on `sentiment_trends`). The agent asks for no approval of its own for these records. |
| Who reads | the agent's get and themes routes (`documents read` grant) |
| Who deletes | the agent's erase route (`documents delete` grant, `PROJECT_ADMIN`) and its erasure hook, `POST /erasure` |
| Retention | not declared here; the retention period is declared when the platform field for it exists. Records stay until deleted |
| Largest page a read returns | 1000 records (themes); 100 (erase); 1 (get) |

### `sentiment_trends` (documents collection)

The agent's daily aggregates, one row per source collection and UTC day. Written only by `POST /schedules/sentiment-trend`.

| Field | Type | Nullable | Meaning |
|---|---|---|---|
| `id` | string | no | The platform's document id. |
| `trend_id` | string | no | `sched-<UTC date>-<source collection>`. The run looks the row up by it, so a second run on the day updates the row. |
| `source_collection` | string | no | The collection name the scores were labelled with. |
| `window_end` | string | no | The UTC date, `YYYY-MM-DD`. |
| `record_count` | integer | no | Scores read for this collection in the run. |
| `mean_score` | number | no | Mean of `sentiment_score`, to 3 decimals. |
| `negative_percent` | number | no | Percentage with sentiment `negative`, to 1 decimal. |
| `truncated` | boolean | no | More scores are stored than the run read. |
| `alert` | boolean | no | `record_count` is at least `min_records` and `negative_percent` is at least `negative_share_alert_percent`. |

| | |
|---|---|
| Who writes | the scheduled trend run, directly (`documents write` grant on this collection). It copies no subject id, document id, reasoning, tag or text into it. |
| Who reads | the scheduled run (`documents read` grant), to find the row of the same id |
| Who deletes | nobody in the agent: it holds no delete grant here. A project admin can remove rows in the Console. |
| Personal data | none declared (`no_personal_data`). Rows already written stay when a subject is erased. |
| Retention | not declared here; the retention period is declared when the platform field for it exists |

## Settings

All eight are install settings, set by an administrator, and protected: changing one needs a fresh step-up. The agent reads them with its own token on every request or run and never writes them; a request body never supplies one. An unreadable or invalid value is never replaced by a default: analysis answers `503` and the daily run does nothing.

| Key | Type | Default | Range | Meaning |
|---|---|---|---|---|
| `scheduled_trend_enabled` | boolean | `false` | | Turns the daily trend run on. |
| `max_records_scanned` | integer | 500 | 1 to 1,000 | The most stored scores one run reads. |
| `min_records` | integer | 20 | 5 to 1,000 | Fewest scores for a trend row to be an alert. |
| `negative_share_alert_percent` | integer | 50 | 1 to 100 | Negative percentage at or above which a trend row is an alert. |
| `aggregation_window` | integer | 30 | 1 to 365 | Days of scores the daily trend counts. |
| `inference_models_allowlist` | list | `["phi-3-mini"]` | `phi-3-mini`, `mistral-7b`, no repeats | The models analysis may call. |
| `default_inference_model` | enum | `phi-3-mini` | `phi-3-mini` or `mistral-7b` | The model every analysis uses; it must be on the allowed list. |
| `audit_inference_execution_enabled` | boolean | `false` | | Each model call tries to emit one audit event; a refused emit changes nothing and the answer carries `audit: "failed"`. |

The agent has no feature flags.

The manifest's `llm` block names `phi-3-mini` as the default and lists `phi-3-mini` and `mistral-7b` as compatible. The agent requests the model `default_inference_model` names, `phi-3-mini` unless changed, and only when `inference_models_allowlist` lists it.

## Errors

Every error has the body `{ "ok": false, "error": string, "code": string }`; `COLLECTION_MISSING` adds `"collection": string`. None of the agent's errors carries a `reason` field.

| Code | Status | Meaning | Retry can succeed |
|---|---|---|---|
| `K9O_VALIDATION_ERROR` | 400 | A request field is missing or out of range. `error` names the field and never the value. | No, until the request is fixed. |
| `SENTIMENT_ANALYSIS_AGENT_CLASSIFICATION_NOT_FOUND` | 404 | No stored classification has the id. | No, until the id is one the agent stored. |
| `SENTIMENT_ANALYSIS_AGENT_MODEL_OUTPUT_INVALID` | 422 | The model's answer failed a check (below). Nothing was stored. | Yes. |
| `SENTIMENT_ANALYSIS_AGENT_INFERENCE_FAILED` | 502 | The model call failed. | Yes. |
| `SENTIMENT_ANALYSIS_AGENT_WRITE_FAILED` | 502 | The record could not be stored: the write failed, or a project approval policy queued it instead of applying it. | Yes. |
| `SENTIMENT_ANALYSIS_AGENT_READ_FAILED` | 502 | A get or themes read failed. | Yes. |
| `SENTIMENT_ANALYSIS_AGENT_ERASE_FAILED` | 502 | The erase stopped part-way or the set has more than 5,000 records. | Yes. Call again to continue. |
| `SENTIMENT_ANALYSIS_AGENT_ERASE_QUEUED` | 409 | A project approval policy queued a deletion; the erasure is not complete. | Yes, once the queued deletion is approved or the policy lifted. |

The checks behind `SENTIMENT_ANALYSIS_AGENT_MODEL_OUTPUT_INVALID`. The response does not say which check failed.

- The answer is a JSON object.
- `sentiment` is `positive`, `negative`, `neutral` or `mixed`.
- `score` is a number from -1 to 1.
- `aspect_tags` (or `aspect_tags`) is an array. Its first 8 entries are kept, trimmed, and blank ones dropped.
- `reasoning` is not empty.
- A `positive` sentiment has a score of 0 or more. A `negative` sentiment has a score of 0 or less.

Errors the gateway raises before the agent runs (a missing or invalid token, a role below the route's role) are the gateway's and are not listed here.
