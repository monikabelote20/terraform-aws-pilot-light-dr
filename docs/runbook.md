# Failover runbook

What to do when the primary region is down and traffic has to be served from the recovery region.
Keep a copy of this page somewhere that doesn't depend on the primary region.

## 0. Confirm it is a regional problem

- Check the AWS Health Dashboard for the primary region.
- Check the Route 53 health check created by this module (`health_check_id` output). If it is
  failing, DNS has already started pointing users at the recovery region.
- Rule out a bad deploy: if the last release broke the health endpoint, roll it back instead of
  failing over.

## 1. Scale up the pilot light

The recovery Auto Scaling group sits at zero instances. Bring it to production size:

```bash
aws autoscaling update-auto-scaling-group \
  --region eu-central-1 \
  --auto-scaling-group-name "$(terraform output -raw secondary_asg_name)" \
  --min-size 2 --desired-capacity 4
```

Terraform ignores `desired_capacity` and `min_size` on this group after creation, so this change
survives the next `terraform apply`.

Watch the target group until the new instances are healthy:

```bash
aws elbv2 describe-target-health --region eu-central-1 --target-group-arn <recovery-tg-arn>
```

## 2. Promote the data tier

Follow the procedure for your database:

- **Aurora Global Database:** use a managed failover (`aws rds failover-global-cluster`) when the
  primary region still answers, or detach and promote the secondary cluster when it doesn't.
  Point the application at the new writer endpoint.
- **RDS cross-region read replica:** `aws rds promote-read-replica` on the replica in the recovery
  region.

Record the time of promotion: writes after the last replicated transaction are lost, and that gap
is your actual RPO for the incident.

## 3. Verify

- `dig +short app.example.com` returns the recovery load balancer's addresses.
- Smoke-test sign-in, a read path and a write path.
- Error rate and latency dashboards for the recovery region look normal.

## 4. Fail back (after the primary recovers)

1. Re-establish replication from the recovery region back to the primary.
2. Wait until replication lag is near zero, schedule a short write freeze, and promote the
   primary again.
3. Route 53 sends traffic back automatically once the primary health check passes.
4. Scale the recovery group back down to zero:

   ```bash
   aws autoscaling update-auto-scaling-group --region eu-central-1 \
     --auto-scaling-group-name "$(terraform output -raw secondary_asg_name)" \
     --min-size 0 --desired-capacity 0
   ```

## Rehearse it

Run this runbook at least twice a year in a non-production account. A failover nobody has
practised is the one that takes hours instead of minutes.
