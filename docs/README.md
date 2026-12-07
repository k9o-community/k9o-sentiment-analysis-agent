# Sentiment Analysis Agent

Sentiment Analysis Agent takes one piece of text (a review, a survey answer, a support reply) in a request, asks a language model to label its sentiment, score it from -1 to +1 and tag the aspects it mentions, checks the answer, and stores the label and score in your project's `sentiment_scores` collection. It calls no external system. Version 1.4.0 added an optional daily trend run over the scores it has stored; it is off until an administrator turns it on, and it calls no model. Version 1.5.0 adds install settings for the model every analysis uses, an optional audit of each model call, and the number of days of scores the daily trend counts.

For evaluators (sections 2 and 3), integrators (sections 1, 4 and 8) and operators (sections 5 to 7). Task walkthroughs are in the [usage guide](usage-guide.md); every route, field and error is in the [API reference](api-reference.md).

## Contents

1. [Quick start](#1-quick-start)
2. [What it does and does not do](#2-what-it-does-and-does-not-do)
3. [Requirements](#3-requirements)
4. [Install and configure](#4-install-and-configure)
5. [Troubleshooting](#5-troubleshooting)
6. [What it stores and where it sends data](#6-what-it-stores-and-where-it-sends-data)
7. [Limits](#7-limits)
8. [Placeholders](#8-placeholders)
9. [Where to go next](#9-where-to-go-next)

## 1. Quick start

You need these in place before you call the agent:

- The extension is installed and enabled in the project.
- An operator token with `PROJECT_EDITOR` or higher, held in `K9O_OPERATOR_TOKEN`. Reading needs `PROJECT_VIEWER`; erasing needs `PROJECT_ADMIN`.
- The `sentiment_scores` collection exists in the project. The agent writes to it, reads from it and deletes from it; the extension does not create it.
- Your values for `<gateway-url>` and `<project-slug>` (section 8).

The first route to call is `POST /feedback/analyze`. It requires three fields: `source_collection`, `document_id` and `text`; `subject_id` and `metadata` are optional. See [`POST /feedback/analyze`](api-reference.md#post-feedbackanalyze) in the API reference for the types, ranges and errors. The call answers `200` with `status: "stored"` (or `202` with `status: "queued"` and a `pending_change_id` when an approval policy holds the write) and a `classification_id` of the form `<source_collection>__<document_id>`. `GET /classifications/<classification-id>` then returns the stored record. An id that has no record answers `404` with `SENTIMENT_ANALYSIS_AGENT_CLASSIFICATION_NOT_FOUND`.

Set `K9O_GATEWAY_URL`, `K9O_PROJECT_SLUG` and `K9O_OPERATOR_TOKEN` ([Placeholders](#8-placeholders)), then make the first call:

Illustrative: shows the shape of the call. Replace the placeholders for your project.

```sh
#!/bin/sh
# Analyse one text. K9O_OPERATOR_TOKEN holds an operator token (PROJECT_EDITOR or higher).
curl --fail-with-body -sS -X POST \
  "<gateway-url>/@<project-slug>/extensions/sentiment-analysis-agent/api/feedback/analyze" \
  -H "Authorization: Bearer ${K9O_OPERATOR_TOKEN:?set K9O_OPERATOR_TOKEN}" \
  -H "Content-Type: application/json" \
  -d '{
    "source_collection": "reviews",
    "document_id": "rev-1",
    "text": "Great pricing and friendly support.",
    "metadata": { "stars": 5 }
  }'
```

Next: the [usage guide](usage-guide.md) and the [snippets](snippets/).

## 2. What it does and does not do

**Does**

- Analyses one text per call (`POST /feedback/analyze`) or up to 25 per call (`POST /feedback/batch-analyze`).
- Returns a sentiment (`positive`, `negative`, `neutral` or `mixed`), a score from -1.0 (most negative) to +1.0 (most positive), up to 8 aspect tags such as `pricing` or `support`, and a reasoning of at most 280 characters.
- Checks the model's answer before it stores anything. The sentiment must be one of the four labels, the score must be a number from -1 to 1, the aspect tags must be an array, the reasoning must not be empty, a `positive` sentiment must have a score of 0 or more, and a `negative` sentiment a score of 0 or less. `neutral` and `mixed` accept any score. An answer that fails a check returns `422` and stores nothing.
- Writes each classification directly to `sentiment_scores`, the agent's own collection, which holds only its label and score. The agent asks for no approval of its own. Analysing the same source document again updates its record.
- Runs once a day (06:15 UTC) when an administrator turns on the `scheduled_trend_enabled` install setting. The run reads the stored scores from the last `aggregation_window` days (30 unless changed) and writes one row per source collection to `sentiment_trends`: the number of scores, the mean score, the percentage that are negative, whether the run read fewer scores than are stored (`truncated`) and whether the negative percentage is at or above the alert level (`alert`). It calls no model and writes no other collection. See section 4.
- Reads a stored classification back by id (`GET /classifications/:classification_id`).
- Ranks aspect tags across stored classifications (`GET /themes`), with a mention count, a dominant sentiment and example ids for each tag.
- Erases the stored classifications of one source document on request (`DELETE /records/:record_id/classifications`, `PROJECT_ADMIN`).
- Answers the platform's subject-erasure hook (`POST /erasure`): it deletes the records whose `subject_id` equals the subject's platform id and reports the rows it could not match, so an erasure receipt never shows a silent zero.

**Does not**

- Does not decide or act on a classification. It writes only to `sentiment_scores` and nothing back to the source document or to any other collection. Anything your project does with a label or score, such as routing a record, is your project's own workflow.
- Does not make proposals and does not need approval for its label or score. A project approval policy on `sentiment_scores` can hold a write; the agent then answers `202` with `status: "queued"` and the pending change id, and reports nothing as stored until that change is applied.
- Takes the text in the request body. It does not read your source collection, and `source_collection` is a label it records, never a collection it reads or writes.
- Does not use a topic list you define. The model chooses the aspect tags freely on each call.
- Does not detect escalations, assign priorities or route anything to a queue.
- Does not give a confidence value and does not write an insight summary.
- Does not compute an overall sentiment index. `GET /themes` counts aspect tags; it does not group similar tags and has no time window.
- Does not score on a schedule or watch a collection. You call it for each text. The one scheduled run, the daily trend, only counts scores already stored.
- Does not send a message when a trend row is marked as an alert. The alert is a field on the row.
- Does not promise an audit record. The daily run tries to emit one event with counts only, in a try/catch; whether the platform records it is not claimed here.
- Does not add Console pages.
- Does not choose its model from the request. The model comes from the `default_inference_model` install setting, `phi-3-mini` unless an administrator changes it.

## 3. Requirements

| Need | Detail |
|---|---|
| Operator token | A token for a project operator. `PROJECT_EDITOR` to analyse, `PROJECT_VIEWER` to read, `PROJECT_ADMIN` to erase. Routes accept no other credential. |
| Grants | The manifest requests `documents write`, `documents read` and `documents delete` on `sentiment_scores`, `documents write` and `documents read` on `sentiment_trends`, and `ai generate`. The write grants are on those two collections of the agent's own: never every collection, and never the collection a text came from. The daily run uses no model and has no delete grant. It requests no file, user or webhook access. |
| Model | `phi-3-mini` unless the install setting `default_inference_model` names `mistral-7b`; served by the gateway. `llm.compatibility` lists both. |
| Network | None. The agent calls no host of its own. |
| To run the snippets | `curl`. |

## 4. Install and configure

Installing needs no input and nothing runs on a schedule until an administrator turns it on. The agent has eight install settings: five for the daily trend run and three for analysis. Each one is protected: changing it needs a fresh step-up. The agent reads them on every request or run and never writes them; a request body never supplies one.

| Setting | Type | Default | Meaning |
|---|---|---|---|
| `scheduled_trend_enabled` | boolean | off | Turns the daily trend run on. While it is off, or while the setting cannot be read, the run reads nothing and writes nothing. |
| `max_records_scanned` | integer, 1 to 1,000 | 500 | The most stored scores one run reads. With more stored, the run uses the first this many it is given and marks each trend row `truncated`. |
| `min_records` | integer, 5 to 1,000 | 20 | A trend row is an alert only when its collection has at least this many scores in the run. |
| `negative_share_alert_percent` | integer, 1 to 100 | 50 | A trend row is an alert when this percentage or more of its scores are negative. |
| `aggregation_window` | integer, 1 to 365 (days) | 30 | The trend counts only the scores scored within the last this many days. A score older than that, or with no readable time, is left out and counted in `outside_window`. |
| `inference_models_allowlist` | list of `phi-3-mini`, `mistral-7b` | `["phi-3-mini"]` | The models analysis may call. |
| `default_inference_model` | `phi-3-mini` or `mistral-7b` | `phi-3-mini` | The model every analysis uses. It must be on the allowed models list. |
| `audit_inference_execution_enabled` | boolean | off | When on, each model call tries to emit one audit event with the model, the outcome and the tokens used, and no text. The platform stores no extension audit events yet, so a refused emit is expected; it never changes the analysis and the answer then carries `audit: "failed"`. |

The four trend numbers are read only while the run is on. A missing number is its default; a number outside its range stops the run until it is corrected. The run reads at most `max_records_scanned` scores, the first the store returns, and then applies the window, so with more scores stored than that the trend may cover only part of the window; `truncated` says so.

**Model.** Every analysis asks for the model `default_inference_model` names (`phi-3-mini` unless changed) with temperature 0.1 and at most 256 output tokens, and only when `inference_models_allowlist` lists it. The settings are read on every analyze and batch request. If they cannot be read, or a value is not one of the allowed forms, the route answers `503` and nothing is sent to the model; if the default model is not on the allowed list the route answers `409` and nothing is sent. No request field changes the model.

## 5. Troubleshooting

| You see | Cause | Fix |
|---|---|---|
| Analyse answered `202` with `status: "queued"`, and the read answers `404` | A project that reviews writes to the collection holds the record. The response carries the change id in `pending_change_id`; the record is stored when the change is applied. | Apply the pending change, then read. Do not send the analysis again: that queues a second change. |
| Analyse answered `200` with `status: "stored"`, but the read answers `404` | The `classification_id` in the read is not the one from the analyze answer. | Read with the `classification_id` from the analyze answer. |
| `GET /themes` returns `items: []` and `scanned: 0` | No classification is stored, or `source_collection` matches none. | Analyse some texts; check the `source_collection` value. |
| `GET /themes` returns `truncated: true` | The collection holds 1000 or more matching records and only 1000 were counted. | Filter with `source_collection`. |
| `422` `SENTIMENT_ANALYSIS_AGENT_MODEL_OUTPUT_INVALID` | The model's answer failed one of the checks in section 2. Nothing was stored. | Send the call again. The model's answer varies per call. |
| `502` `SENTIMENT_ANALYSIS_AGENT_INFERENCE_FAILED` | The model call failed. | Send the call again. |
| `502` `SENTIMENT_ANALYSIS_AGENT_WRITE_FAILED` | The record could not be stored: the write failed. | Send the call again. If it repeats, check the extension's `documents write` grant on `sentiment_scores`. |
| `409` `SENTIMENT_ANALYSIS_AGENT_ERASE_QUEUED` | A project approval policy queued the deletion. Nothing was deleted by that step. | Approve the queued deletion or change the policy, then call again. |
| `502` `SENTIMENT_ANALYSIS_AGENT_ERASE_FAILED` | The removal stopped part-way. | Call again. Deleted records stay deleted. |
| Batch has `not_started` above 0 | The batch ran out of its 25 s budget. | Send those texts again. |
| `400` `K9O_VALIDATION_ERROR` | A field is missing or out of range. The `error` text names the field. | Fix the field. |
| The gateway refuses the call before the agent runs | The token's role is below the route's role. | Use a token with the role in section 3. |

## 6. What it stores and where it sends data

The agent keeps two collections of its own: `sentiment_scores` (each classification) and `sentiment_trends` (the daily aggregates). Neither has a retention period set here: retention is declared when the platform field for it exists.

**Stored.** A classification is a document in the project's `sentiment_scores` collection. The extension declares no table and no migration of its own. The agent writes to this collection directly, because it holds only the agent's own label and score, and it reads and deletes from it. Fields:

| Field | Type |
|---|---|
| `id` | string, assigned by the platform |
| `classification_id` | string, `<source_collection>__<source_document_id>` |
| `source_collection` | string, 1 to 128 characters |
| `source_document_id` | string, 1 to 128 characters |
| `subject_id` | string, 1 to 128 characters; present only when the request carried `subject_id` |
| `sentiment` | string, `positive`, `negative`, `neutral` or `mixed` |
| `sentiment_score` | number, -1 to 1 |
| `sentiment_aspect_tags` | array of string, at most 8 |
| `sentiment_reasoning` | string, at most 280 characters |
| `sentiment_model` | string, the model that analysed it (`phi-3-mini` unless the setting names `mistral-7b`) |
| `sentiment_at` | ISO 8601 timestamp |

The agent does not store the text or the metadata; it stores the model's reasoning and aspect tags, and the `subject_id` when the request carries one. Because the id comes from the source document, a second analysis of the same source document updates the record that has the same `classification_id` and does not add a second one. The agent sets no retention period: a record stays until the erase route or a project admin removes it.

**Daily trend rows.** When the daily run is on, it writes one document per source collection per UTC day to `sentiment_trends`, directly, because the row is an aggregate of the agent's own data. The row id is `sched-<UTC date>-<source collection>`, so a second run on the same day updates the row and adds none.

| Field | Type |
|---|---|
| `trend_id` | string, `sched-<UTC date>-<source collection>` |
| `source_collection` | string |
| `window_end` | string, the UTC date, `YYYY-MM-DD` |
| `record_count` | integer, the scores the run read for this collection |
| `mean_score` | number, -1 to 1 |
| `negative_percent` | number, 0 to 100, one decimal |
| `truncated` | boolean, true when more scores are stored than the run read |
| `alert` | boolean |

The figures are over the scores the run reads that fall within the last `aggregation_window` days. A trend row holds no subject id, document id, reasoning, aspect tag or text, so it holds no personal data and has nothing to match or erase; rows already written stay when a subject is erased. At most 20 source collections are written per run, and the starting point moves on each day, so the next days reach the rest.

**Erasure.** `subject_id` is the id the caller sends, which the agent does not check against the platform's users, so the platform declares the collection `external` and calls the agent's erasure hook when a subject is erased. The hook deletes the records whose `subject_id` equals the subject's platform id and answers `deleted` with the count it removed, or `not_found: 1` when nothing matched the subject. Other rows are erased by source document with the erase route.

**Sent.** Each analysis sends one prompt to the gateway's model call (`ai generate`): the source collection name, the first 4000 characters of the text and every `metadata` entry. The agent contacts no other host.

## 7. Limits

| Limit | Value |
|---|---|
| Texts per batch | 25 |
| Model calls at once in a batch | 5 |
| Time budget for one batch | 25 s. No new text starts once less than 8 s of the 25 s remain; texts not started return `not_started`. |
| `source_collection`, `document_id` | 1 to 128 characters each |
| `text` | 1 to 20,000 characters, not only whitespace (the model sees the first 4000) |
| `metadata` | An object. The agent sets no size cap. |
| Aspect tags per classification | 8 |
| Reasoning | 280 characters, cut if longer |
| `GET /themes` `limit` | 1 to 200, default 20 |
| Records `GET /themes` reads | up to 1000; `truncated` is `true` when it reached 1000 |
| Example ids per theme | up to 5 |
| `classification_id` in a read | 1 to 260 characters |
| Erase per call | up to 5,000 records (50 pages of 100); a larger set needs a second call |
| Daily trend run: page size, pages, time | 200 scores a page, at most 5 pages, 20 s. The run also stops at `max_records_scanned`. |
| Daily trend run: collections written | at most 20 per run |
| Call rate | The agent sets none. |

## 8. Placeholders

Placeholders used in the docs:

| Placeholder | Meaning |
|---|---|
| `<gateway-url>` | The base address of your gateway. |
| `<project-slug>` | The slug of the project the extension is installed in. |
| `<operator-token>` | Your operator token. Put it in the `K9O_OPERATOR_TOKEN` environment variable; the snippets read it from there. It is the access token from a Console sign-in or from CLI device login. A personal access token is refused. |

Every route is under `<gateway-url>/@<project-slug>/extensions/sentiment-analysis-agent/api`.

The snippets read these environment variables:

| Variable | Value |
|---|---|
| `K9O_GATEWAY_URL` | The value of `<gateway-url>`. |
| `K9O_PROJECT_SLUG` | The value of `<project-slug>`. |
| `K9O_OPERATOR_TOKEN` | An operator token for the project. |

## 9. Where to go next

- [Usage guide](usage-guide.md): analyse the first text, read it back, read themes, run a batch, erase a record.
- [API reference](api-reference.md): every route, field, setting and error.
