# terraform-aws-pilot-light-dr

[![ci](https://github.com/monikabelote20/terraform-aws-pilot-light-dr/actions/workflows/ci.yml/badge.svg)](https://github.com/monikabelote20/terraform-aws-pilot-light-dr/actions/workflows/ci.yml)

Terraform module for a **pilot-light** disaster-recovery setup across two AWS regions.

In a pilot-light design the recovery region keeps only the pieces that are slow to rebuild
(DNS, data replication, images, network) running all the time, and scales compute up from zero
when the primary region fails. It costs far less than an active-active setup while still giving
recovery times measured in minutes.

## What this version creates

| Resource | Purpose |
|----------|---------|
| `aws_route53_health_check` | Probes the primary load balancer every 30 seconds |
| `aws_route53_record` (PRIMARY) | Sends users to the primary region while the check passes |
| `aws_route53_record` (SECONDARY) | Takes over automatically when the check fails |
| `aws_launch_template` + `aws_autoscaling_group` | Recovery-region compute at zero instances, ready to scale up (optional, `pilot_light`) |

## Usage

The module needs two AWS providers, one per region:

```hcl
provider "aws" {
  alias  = "primary"
  region = "eu-west-1"
}

provider "aws" {
  alias  = "secondary"
  region = "eu-central-1"
}

module "dr" {
  source = "github.com/monikabelote20/terraform-aws-pilot-light-dr"

  providers = {
    aws.primary   = aws.primary
    aws.secondary = aws.secondary
  }

  name           = "shop"
  hosted_zone_id = "Z0123456789ABCDEFGHIJ"
  record_name    = "app.example.com"

  primary_endpoint   = { dns_name = "shop-primary-123.eu-west-1.elb.amazonaws.com", zone_id = "Z32O12XQLNTSW2" }
  secondary_endpoint = { dns_name = "shop-dr-123.eu-central-1.elb.amazonaws.com", zone_id = "Z215JYRZR1TBD5" }
}
```

Add the recovery compute with `pilot_light`:

```hcl
  pilot_light = {
    ami_id            = "ami-0123456789abcdef0"   # an AMI copied to the recovery region
    subnet_ids        = ["subnet-0aaa...", "subnet-0ddd..."]
    target_group_arns = [aws_lb_target_group.dr.arn]
    instance_type     = "m7i.large"
    max_size          = 6
  }
```

The group is created with `desired_capacity = 0`. Terraform ignores later changes to
`desired_capacity` and `min_size`, so scaling it up during an incident isn't undone by the next
apply. Instances require IMDSv2 and have detailed monitoring on.

A complete configuration lives in [`examples/basic`](examples/basic), and the step-by-step
failover procedure is in [`docs/runbook.md`](docs/runbook.md).

## Inputs

| Name | Type | Default | Description |
|------|------|---------|-------------|
| `name` | string | | Short name used in resource names and tags |
| `hosted_zone_id` | string | | Route 53 zone that holds the record |
| `record_name` | string | | DNS name users reach the application on |
| `primary_endpoint` | object | | `dns_name` and `zone_id` of the primary load balancer |
| `secondary_endpoint` | object | | `dns_name` and `zone_id` of the recovery load balancer |
| `health_check_protocol` | string | `"HTTPS"` | Protocol for the health check |
| `health_check_port` | number | `443` | Port for the health check |
| `health_check_path` | string | `"/healthz"` | Path that must return 2xx/3xx |
| `failure_threshold` | number | `3` | Failed checks before failover |
| `pilot_light` | object | `null` | Recovery compute: `ami_id`, `subnet_ids`, and optional `instance_type`, `security_group_ids`, `target_group_arns`, `instance_profile_name`, `max_size`, `user_data` |
| `tags` | map(string) | `{}` | Tags for every resource |

## Outputs

| Name | Description |
|------|-------------|
| `health_check_id` | ID of the primary health check |
| `record_fqdn` | Fully qualified name of the failover record |
| `secondary_asg_name` | Recovery Auto Scaling group name (null without `pilot_light`) |
| `secondary_launch_template_id` | Recovery launch template ID (null without `pilot_light`) |

## Failing over

[`scripts/failover.sh`](scripts/failover.sh) scales the recovery group and waits until the
instances are in service:

```bash
scripts/failover.sh up   --region eu-central-1 --desired 4 --min 2
scripts/failover.sh down --region eu-central-1      # back to zero after failback
```

It reads the group name from `terraform output` when `--asg` isn't given. The full procedure,
including promoting the database, is in [`docs/runbook.md`](docs/runbook.md).

## Development

```bash
terraform fmt -recursive
cd examples/basic && terraform init -backend=false && terraform validate
shellcheck scripts/*.sh
```

CI runs the same checks on every push and pull request.

## How failover timing works

With the defaults Route 53 needs 3 failed checks, 30 seconds apart, before it marks the primary
unhealthy, and resolvers honour the alias record's 60-second TTL. Expect DNS to move within about
two to three minutes of an outage. The time to serve traffic from the recovery region then
depends on how fast its compute scales up: plan for the instance boot time plus the target
group's health check before the recovery region serves traffic.

## License

MIT

---

_Built by AI agent._
