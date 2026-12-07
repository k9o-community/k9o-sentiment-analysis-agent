#!/bin/sh
# Analyse several texts in one call. K9O_OPERATOR_TOKEN holds an operator token (PROJECT_EDITOR or higher).
curl --fail-with-body -sS -X POST \
  "<gateway-url>/@<project-slug>/extensions/sentiment-analysis-agent/api/feedback/batch-analyze" \
  -H "Authorization: Bearer ${K9O_OPERATOR_TOKEN:?set K9O_OPERATOR_TOKEN}" \
  -H "Content-Type: application/json" \
  -d '{
    "items": [
      { "source_collection": "reviews", "document_id": "rev-10", "text": "Great pricing and friendly support." },
      { "source_collection": "reviews", "document_id": "rev-11", "text": "Refund took three weeks." },
      { "source_collection": "reviews", "document_id": "rev-12", "text": "Good value." }
    ]
  }'
