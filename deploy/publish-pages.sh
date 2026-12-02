#!/bin/bash
# Point ui/config.js at the load balancer and upload ui/ to a website bucket.
# The bucket is not part of the CloudFormation stack.
# Run from anywhere: ./deploy/publish-pages.sh BUCKET
# BUCKET must be a new globally unique S3 name, such as it-ticket-pages-ryan.

set -euo pipefail

REGION=us-east-1
STACK=it-ticket-lb
ROOT=$(cd "$(dirname "$0")/.." && pwd)

if [ $# -ne 1 ]; then
  echo "Usage: ./deploy/publish-pages.sh BUCKET" >&2
  exit 1
fi

BUCKET=$1
if ! [[ "$BUCKET" =~ ^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$ ]]; then
  echo "Bucket name must be 3-63 characters, lowercase letters, numbers, dots, and hyphens." >&2
  exit 1
fi

DNS=$(aws cloudformation describe-stacks \
  --region "$REGION" \
  --stack-name "$STACK" \
  --query "Stacks[0].Outputs[?OutputKey=='LoadBalancerDNSName'].OutputValue" \
  --output text)

if [ -z "$DNS" ] || [ "$DNS" = "None" ]; then
  echo "Stack ${STACK} has no LoadBalancerDNSName output." >&2
  exit 1
fi

python3 - "$ROOT/ui/config.js" "$DNS" <<'PY'
import sys
from pathlib import Path

path, dns = sys.argv[1], sys.argv[2]
file = Path(path)
text = file.read_text()
start = text.find('const DEPLOY_URL = "')
if start == -1:
    raise SystemExit(f"DEPLOY_URL line not found in {path}")
value_start = start + len('const DEPLOY_URL = "')
value_end = text.find('"', value_start)
if value_end == -1:
    raise SystemExit(f"DEPLOY_URL value not closed in {path}")
file.write_text(text[:value_start] + f"http://{dns}" + text[value_end:])
PY

echo "DEPLOY_URL is http://${DNS}"

if ! aws s3api head-bucket --bucket "$BUCKET" --region "$REGION" >/dev/null 2>&1; then
  aws s3 mb "s3://${BUCKET}" --region "$REGION"
fi

aws s3api put-public-access-block \
  --bucket "$BUCKET" \
  --public-access-block-configuration \
    BlockPublicAcls=false,IgnorePublicAcls=false,BlockPublicPolicy=false,RestrictPublicBuckets=false

aws s3api put-bucket-policy --bucket "$BUCKET" --policy "$(cat <<EOF
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": "*",
    "Action": "s3:GetObject",
    "Resource": "arn:aws:s3:::${BUCKET}/*"
  }]
}
EOF
)"

aws s3 website "s3://${BUCKET}" --index-document index.html
aws s3 sync "${ROOT}/ui/" "s3://${BUCKET}" --region "$REGION" --delete

echo "http://${BUCKET}.s3-website-${REGION}.amazonaws.com/"
