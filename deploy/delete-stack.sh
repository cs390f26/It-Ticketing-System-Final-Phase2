#!/bin/bash
# Delete the API stack. Pass the pages bucket name to delete that too.
# The database is the slow part of the stack delete.
# Run from anywhere: ./deploy/delete-stack.sh [BUCKET]

set -euo pipefail

REGION=us-east-1
STACK=it-ticket-lb

if [ $# -gt 1 ]; then
  echo "Usage: ./deploy/delete-stack.sh [BUCKET]" >&2
  exit 1
fi

aws cloudformation delete-stack \
  --region "$REGION" \
  --stack-name "$STACK"

aws cloudformation wait stack-delete-complete \
  --region "$REGION" \
  --stack-name "$STACK"

echo "Stack ${STACK} is deleted."

if [ $# -eq 1 ]; then
  aws s3 rb "s3://$1" --force --region "$REGION"
  echo "Bucket $1 is deleted."
fi
