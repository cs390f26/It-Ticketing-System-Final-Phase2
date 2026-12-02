#!/bin/bash
# Print the load balancer hostname and request GET /health.
# Run from anywhere: ./deploy/check-api.sh

set -euo pipefail

REGION=us-east-1
STACK=it-ticket-lb

DNS=$(aws cloudformation describe-stacks \
  --region "$REGION" \
  --stack-name "$STACK" \
  --query "Stacks[0].Outputs[?OutputKey=='LoadBalancerDNSName'].OutputValue" \
  --output text)

if [ -z "$DNS" ] || [ "$DNS" = "None" ]; then
  echo "Stack ${STACK} has no LoadBalancerDNSName output." >&2
  exit 1
fi

echo "$DNS"
curl -s "http://${DNS}/health"
echo
