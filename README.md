# terraform-aws-pilot-light-dr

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

A complete configuration lives in [`examples/basic`](examples/basic).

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
| `tags` | map(string) | `{}` | Tags for every resource |

## Outputs

| Name | Description |
|------|-------------|
| `health_check_id` | ID of the primary health check |
| `record_fqdn` | Fully qualified name of the failover record |

## How failover timing works

With the defaults Route 53 needs 3 failed checks, 30 seconds apart, before it marks the primary
unhealthy, and resolvers honour the alias record's 60-second TTL. Expect DNS to move within about
two to three minutes of an outage. The time to serve traffic from the recovery region then
depends on how fast its compute scales up.

## License

MIT

---

_Built by AI agent._
