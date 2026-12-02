#!/bin/bash
# Create the load balancer, Auto Scaling group, RDS database, and secret.
# Run from anywhere: ./deploy/create-stack.sh
# Requires a started Learner Lab and current AWS CLI credentials.

set -euo pipefail

REGION=us-east-1
STACK=it-ticket-lb
ROOT=$(cd "$(dirname "$0")/.." && pwd)

VPC_ID=$(aws ec2 describe-vpcs \
  --region "$REGION" \
  --filters Name=is-default,Values=true \
  --query 'Vpcs[0].VpcId' \
  --output text)

SUBNET_A=$(aws ec2 describe-subnets \
  --region "$REGION" \
  --filters Name=default-for-az,Values=true Name=availability-zone,Values=us-east-1a \
  --query 'Subnets[0].SubnetId' \
  --output text)

SUBNET_B=$(aws ec2 describe-subnets \
  --region "$REGION" \
  --filters Name=default-for-az,Values=true Name=availability-zone,Values=us-east-1b \
  --query 'Subnets[0].SubnetId' \
  --output text)

for name in VPC_ID SUBNET_A SUBNET_B; do
  value=${!name}
  if [ -z "$value" ] || [ "$value" = "None" ]; then
    echo "Could not find ${name} in ${REGION}." >&2
    exit 1
  fi
done

echo "$VPC_ID $SUBNET_A $SUBNET_B"

aws cloudformation create-stack \
  --region "$REGION" \
  --stack-name "$STACK" \
  --template-body "file://${ROOT}/deploy/cloudformation.yaml" \
  --parameters \
    ParameterKey=VpcId,ParameterValue="$VPC_ID" \
    ParameterKey=SubnetIdA,ParameterValue="$SUBNET_A" \
    ParameterKey=SubnetIdB,ParameterValue="$SUBNET_B"

aws cloudformation wait stack-create-complete \
  --region "$REGION" \
  --stack-name "$STACK"

echo "Stack ${STACK} is CREATE_COMPLETE."
