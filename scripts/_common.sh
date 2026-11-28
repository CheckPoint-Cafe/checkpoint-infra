#!/usr/bin/env bash
# Funciones compartidas. SSH_KEY apunta a la llave del Learner Lab (labsuser.pem).
set -euo pipefail
SSH_KEY="${SSH_KEY:-$HOME/.ssh/labsuser.pem}"
SSH_USER="${SSH_USER:-ec2-user}"
AWS_REGION="${AWS_REGION:-us-east-1}"
STACK_NAME="${STACK_NAME:-checkpoint-base}"
SSH_OPTS=(-i "$SSH_KEY" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=10)

remote() { local host="$1"; shift; ssh "${SSH_OPTS[@]}" "$SSH_USER@$host" "$@"; }
log() { echo -e "\033[1;36m==> $*\033[0m"; }

stack_output() {
  aws cloudformation describe-stacks --region "$AWS_REGION" --stack-name "$STACK_NAME" \
    --query "Stacks[0].Outputs[?OutputKey=='$1'].OutputValue" --output text
}

# IPs publicas actuales (las de los workers cambian cada vez que el Learner Lab reinicia)
node_ips() {
  aws ec2 describe-instances --region "$AWS_REGION" \
    --filters "Name=tag:checkpoint-role,Values=$1" "Name=instance-state-name,Values=running" \
    --query "Reservations[].Instances[].PublicIpAddress" --output text
}
