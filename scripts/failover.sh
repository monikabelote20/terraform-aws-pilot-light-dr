#!/usr/bin/env bash
# Scale the pilot-light Auto Scaling group up (failover) or back down to zero (failback).
#
#   scripts/failover.sh up   --region eu-central-1 [--desired 4] [--min 2] [--asg NAME]
#   scripts/failover.sh down --region eu-central-1 [--asg NAME]
#
# Without --asg the group name is read from `terraform output -raw secondary_asg_name`
# in the current directory.
set -euo pipefail

usage() {
  sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'
  exit 2
}

[[ $# -ge 1 ]] || usage
action="$1"
shift
region=""
asg=""
desired=4
min=2
timeout=900

while [[ $# -gt 0 ]]; do
  case "$1" in
    --region) region="$2"; shift 2 ;;
    --asg) asg="$2"; shift 2 ;;
    --desired) desired="$2"; shift 2 ;;
    --min) min="$2"; shift 2 ;;
    --timeout) timeout="$2"; shift 2 ;;
    -h|--help) usage ;;
    *) echo "unknown option: $1" >&2; usage ;;
  esac
done

[[ -n "$region" ]] || { echo "--region is required" >&2; exit 2; }
if [[ -z "$asg" ]]; then
  asg="$(terraform output -raw secondary_asg_name)"
fi

case "$action" in
  up) ;;
  down) desired=0; min=0 ;;
  *) usage ;;
esac

echo "Setting $asg in $region to min=$min desired=$desired"
aws autoscaling update-auto-scaling-group \
  --region "$region" \
  --auto-scaling-group-name "$asg" \
  --min-size "$min" \
  --desired-capacity "$desired"

deadline=$(( $(date +%s) + timeout ))
while true; do
  # Backticks are a JMESPath literal, not shell substitution.
  # shellcheck disable=SC2016
  in_service="$(aws autoscaling describe-auto-scaling-groups \
    --region "$region" \
    --auto-scaling-group-names "$asg" \
    --query 'length(AutoScalingGroups[0].Instances[?LifecycleState==`InService`])' \
    --output text)"
  echo "$(date +%H:%M:%S) in service: $in_service / $desired"
  if [[ "$action" == "up" && "$in_service" -ge "$desired" ]] || [[ "$action" == "down" && "$in_service" -eq 0 ]]; then
    echo "done"
    exit 0
  fi
  if (( $(date +%s) > deadline )); then
    echo "timed out after ${timeout}s; check the group's activity history" >&2
    exit 1
  fi
  sleep 15
done
