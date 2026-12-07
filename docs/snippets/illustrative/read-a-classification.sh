#!/bin/sh
# Read one stored classification. K9O_OPERATOR_TOKEN holds an operator token (PROJECT_VIEWER or higher).
curl --fail-with-body -sS \
  "<gateway-url>/@<project-slug>/extensions/sentiment-analysis-agent/api/classifications/reviews__rev-1" \
  -H "Authorization: Bearer ${K9O_OPERATOR_TOKEN:?set K9O_OPERATOR_TOKEN}"
