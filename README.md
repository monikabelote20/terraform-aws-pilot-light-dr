# terraform-aws-pilot-light-dr

[![ci](https://github.com/monikabelote20/terraform-aws-pilot-light-dr/actions/workflows/ci.yml/badge.svg)](https://github.com/monikabelote20/terraform-aws-pilot-light-dr/actions/workflows/ci.yml)
![Terraform](https://img.shields.io/badge/terraform-%3E%3D1.5-7B42BC?logo=terraform&logoColor=white)
![AWS provider](https://img.shields.io/badge/aws%20provider-%3E%3D5.0-FF9900?logo=amazonaws&logoColor=white)
![License](https://img.shields.io/badge/license-MIT-blue)

**Terraform module for a pilot-light disaster-recovery setup across two AWS regions: automatic
DNS failover plus recovery compute that costs nothing until you need it.**

In a pilot-light design the recovery region keeps only the pieces that are slow to rebuild
(DNS, data replication, machine images, networking) running all the time, and scales compute up
from zero when the primary region fails. It costs a fraction of an active-active setup while still
giving recovery times measured in minutes rather than hours.

This module wires up the two parts every pilot-light setup needs:

1. **Route 53 failover**: a health check on the primary load balancer and a PRIMARY/SECONDARY
   alias record pair, so DNS moves users to the recovery region on its own when the primary stops
   answering.
2. **Pilot-light compute**: a hardened launch template and an Auto Scaling group in the recovery
   region that sits at zero instances and is safe to scale up during an incident.

---

## Contents

- [Architecture](#architecture)
- [Choosing a DR strategy](#choosing-a-dr-strategy)
- [What the module creates](#what-the-module-creates)
- [Requirements](#requirements)
- [Quick start](#quick-start)
- [Usage](#usage)
- [Inputs](#inputs)
- [Outputs](#outputs)
- [Failover and failback](#failover-and-failback)
- [Failover timing](#failover-timing)
- [What you still need to provide](#what-you-still-need-to-provide)
- [Security](#security)
- [Cost](#cost)
- [Testing a failover](#testing-a-failover)
- [Development](#development)
- [Roadmap](#roadmap)
- [Contributing](#contributing)
- [License](#license)

## Architecture

```mermaid
flowchart TB
    U["Users"] --> R53["Route 53<br/>app.example.com<br/>failover routing"]
    HC["Health check<br/>HTTPS /healthz<br/>every 30 s"] -. probes .-> ALB1
    R53 -->|"PRIMARY<br/>while healthy"| ALB1
    R53 -->|"SECONDARY<br/>on failure"| ALB2

    subgraph P["Primary region (e.g. eu-west-1)"]
        ALB1["Load balancer"] --> APP1["Application<br/>full capacity"]
        APP1 --> DB1[("Primary database")]
    end

    subgraph S["Recovery region (e.g. eu-central-1)"]
        ALB2["Load balancer"] --> ASG["Auto Scaling group<br/>desired = 0<br/>launch template, IMDSv2"]
        ASG --> DB2[("Replica database")]
    end

    DB1 -. "replication<br/>(you provide)" .-> DB2
```

In normal operation all traffic goes to the primary region and the recovery Auto Scaling group has
no instances. When the health check fails, Route 53 starts answering with the recovery load
balancer, you (or automation) scale the group up and promote the database replica, and the
recovery region takes over.

## Choosing a DR strategy

| Strategy | Recovery region in normal operation | Typical RTO | Relative cost |
|----------|------------------------------------|-------------|---------------|
| Backup and restore | Backups only | Hours | Lowest |
| **Pilot light** | **Data replicated, compute off** | **Tens of minutes** | **Low** |
| Warm standby | Scaled-down copy, always running | Minutes | Medium |
| Multi-site active/active | Full copy, serving traffic | Near zero | Highest |

Pilot light is a good fit when a few tens of minutes of downtime is acceptable during a regional
outage but restoring from backups would take too long. If you need faster recovery, keep a small
`min_size` in the recovery group and you have a warm standby with the same module.

## What the module creates

| Resource | Region | Purpose |
|----------|--------|---------|
| `aws_route53_health_check.primary` | global | Probes the primary load balancer every 30 seconds over HTTP(S), with latency measurement |
| `aws_route53_record.primary` | global | Alias record with the `PRIMARY` failover policy, tied to the health check |
| `aws_route53_record.secondary` | global | Alias record with the `SECONDARY` failover policy, used when the primary is unhealthy |
| `aws_launch_template.secondary` | recovery | Launch template with IMDSv2 required, detailed monitoring and tagged instances and volumes (only when `pilot_light` is set) |
| `aws_autoscaling_group.secondary` | recovery | Group at `desired_capacity = 0`, ELB health checks when target groups are given, capacity rebalancing and rolling instance refresh (only when `pilot_light` is set) |

Both alias records use `evaluate_target_health = true`, so Route 53 also takes the load balancers'
own target health into account.

## Requirements

| Name | Version |
|------|---------|
| Terraform | >= 1.5 |
| AWS provider | >= 5.0 |

You also need, before using the module:

- a Route 53 hosted zone for the application's domain;
- a load balancer in each region (the module points DNS at them, it does not create them);
- for pilot-light compute: an AMI available in the recovery region, private subnets there, and
  usually a target group on the recovery load balancer.

## Quick start

```bash
git clone https://github.com/monikabelote20/terraform-aws-pilot-light-dr.git
cd terraform-aws-pilot-light-dr/examples/basic
# edit main.tf: hosted zone, record name, load balancers, AMI, subnets
terraform init
terraform plan
```

## Usage

The module needs two AWS providers, one per region, passed in with aliases:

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

  primary_endpoint = {
    dns_name = aws_lb.primary.dns_name
    zone_id  = aws_lb.primary.zone_id
  }

  secondary_endpoint = {
    dns_name = aws_lb.recovery.dns_name
    zone_id  = aws_lb.recovery.zone_id
  }

  tags = {
    Project = "shop"
    Owner   = "platform"
  }
}
```

### Adding recovery compute

```hcl
module "dr" {
  # ...everything above...

  pilot_light = {
    ami_id                = "ami-0123456789abcdef0"   # copied to the recovery region
    subnet_ids            = ["subnet-0aaa1111bbbb2222c", "subnet-0ddd3333eeee4444f"]
    security_group_ids    = [aws_security_group.app_recovery.id]
    target_group_arns     = [aws_lb_target_group.recovery.arn]
    instance_profile_name = aws_iam_instance_profile.app.name
    instance_type         = "m7i.large"
    max_size              = 6
    user_data             = file("${path.module}/cloud-init.yaml")
  }
}
```

The group is created at `desired_capacity = 0` and `min_size = 0`. Terraform **ignores later
changes** to both, so scaling it up during an incident is not undone by the next `terraform apply`.
Every other setting (instance type, AMI, subnets, `max_size`) stays under Terraform's control, and
a launch template change rolls out through an instance refresh that keeps at least half the
instances healthy.

### Health check tuning

```hcl
  health_check_protocol = "HTTPS"
  health_check_port     = 443
  health_check_path     = "/healthz"
  failure_threshold     = 3
```

Point the health check at an endpoint that reflects whether the region can really serve users,
for example one that checks the database connection, not just that the web server is up. Keep it
cheap: Route 53 calls it from many locations around the world every 30 seconds.

A complete configuration is in [`examples/basic`](examples/basic).

## Inputs

| Name | Type | Default | Required | Description |
|------|------|---------|:--------:|-------------|
| `name` | `string` | | yes | Short name for resource names and tags. Lowercase letters, digits and hyphens, starting with a letter, up to 32 characters. |
| `hosted_zone_id` | `string` | | yes | Route 53 hosted zone that holds the application record |
| `record_name` | `string` | | yes | DNS name users reach the application on, e.g. `app.example.com` |
| `primary_endpoint` | `object({ dns_name = string, zone_id = string })` | | yes | Primary load balancer's DNS name and canonical hosted zone ID |
| `secondary_endpoint` | `object({ dns_name = string, zone_id = string })` | | yes | Recovery load balancer's DNS name and canonical hosted zone ID |
| `health_check_protocol` | `string` | `"HTTPS"` | no | `HTTP` or `HTTPS` |
| `health_check_port` | `number` | `443` | no | Port the health check probes |
| `health_check_path` | `string` | `"/healthz"` | no | Path that returns 2xx or 3xx when healthy; must start with `/` |
| `failure_threshold` | `number` | `3` | no | Consecutive failed checks before failover, 1 to 10 |
| `pilot_light` | `object` (see below) | `null` | no | Recovery compute; `null` to manage compute elsewhere |
| `tags` | `map(string)` | `{}` | no | Tags for every resource |

`pilot_light` fields:

| Field | Type | Default | Description |
|-------|------|---------|-------------|
| `ami_id` | `string` | | AMI in the recovery region |
| `subnet_ids` | `list(string)` | | Private subnets in the recovery region (at least one) |
| `instance_type` | `string` | `"t3.medium"` | Instance type |
| `security_group_ids` | `list(string)` | `[]` | Security groups for the instances |
| `target_group_arns` | `list(string)` | `[]` | Target groups to register with; switches the group to ELB health checks |
| `instance_profile_name` | `string` | `null` | IAM instance profile |
| `max_size` | `number` | `4` | Upper bound for the group (at least 1) |
| `user_data` | `string` | `""` | Plain-text user data; the module base64-encodes it |

Invalid values (a bad `name`, a path without a leading slash, an out-of-range threshold, a
`pilot_light` with no subnets) fail at `terraform plan` with a message saying what to fix.

## Outputs

| Name | Description |
|------|-------------|
| `health_check_id` | ID of the Route 53 health check on the primary endpoint |
| `record_fqdn` | Fully qualified name of the failover record |
| `secondary_asg_name` | Recovery Auto Scaling group name (`null` without `pilot_light`) |
| `secondary_launch_template_id` | Recovery launch template ID (`null` without `pilot_light`) |

## Failover and failback

DNS fails over on its own. Compute and data need a person or automation. The included script
scales the recovery group and waits until the instances are in service:

```bash
# fail over: bring the recovery region to production size
scripts/failover.sh up --region eu-central-1 --desired 4 --min 2

# fail back: return the recovery region to zero after the primary is healthy again
scripts/failover.sh down --region eu-central-1
```

| Option | Default | Description |
|--------|---------|-------------|
| `--region` | | Recovery region (required) |
| `--asg` | `terraform output -raw secondary_asg_name` | Group name, if not running from the Terraform directory |
| `--desired` | `4` | Desired capacity for `up` |
| `--min` | `2` | Minimum size for `up` |
| `--timeout` | `900` | Seconds to wait for instances to be in service |

The script exits non-zero if the instances don't reach `InService` before the timeout, so it can
be used from automation.

The full procedure, including confirming that it really is a regional problem, promoting the
database and failing back without losing writes, is in [`docs/runbook.md`](docs/runbook.md).
Keep a copy of the runbook somewhere that doesn't depend on the primary region.

```mermaid
sequenceDiagram
    participant HC as Route 53 health check
    participant DNS as Route 53 DNS
    participant Ops as On-call engineer
    participant ASG as Recovery ASG
    participant DB as Replica database
    HC->>HC: 3 failed checks (about 90 s)
    HC->>DNS: primary unhealthy
    DNS->>DNS: answer with SECONDARY record
    Ops->>ASG: failover.sh up --desired 4
    ASG-->>Ops: instances InService
    Ops->>DB: promote replica
    Ops->>Ops: smoke-test sign-in, reads, writes
```

## Failover timing

| Phase | With defaults | What controls it |
|-------|---------------|------------------|
| Detect the failure | about 90 seconds | `failure_threshold` (3) × 30-second interval |
| DNS change reaches users | about 60 seconds more | Alias record TTL (60 s for load balancers) and resolver caching |
| Recovery compute ready | instance boot + application start + target group health checks | AMI size, `user_data`, health check grace period (120 s) |
| Data tier promoted | depends on the database | Aurora global database or RDS replica promotion |

DNS usually points at the recovery region within two to three minutes. The overall RTO is
dominated by compute start-up and database promotion, so bake as much as possible into the AMI and
rehearse the promotion step. Some clients cache DNS longer than the TTL; plan for a tail of
traffic that takes longer to move.

## What you still need to provide

This module covers DNS failover and recovery compute. A complete pilot-light setup also needs:

- **Data replication**: Aurora global database, an RDS cross-region read replica or DynamoDB
  global tables.
- **Object storage replication**: S3 cross-region replication for user uploads and assets.
- **Images**: AMIs (and container images, if used) copied to the recovery region whenever they
  change in the primary.
- **Secrets and keys**: Secrets Manager replica secrets and KMS multi-region keys.
- **Networking**: a VPC, subnets, load balancer and security groups in the recovery region.

Several of these are on the [roadmap](#roadmap) as optional parts of the module.

## Security

- Instances require **IMDSv2** (`http_tokens = "required"`), which blocks the SSRF-to-credentials
  path that IMDSv1 allows. The hop limit is 2 so containers on the instance can still reach the
  metadata service.
- No IAM roles are created. Pass an instance profile with the least privilege the application
  needs; the same profile usually works in both regions because IAM is global.
- The launch template doesn't ask for public IP addresses. Use private subnets (with automatic
  public IP assignment off) behind the load balancer.
- All resources are tagged, and the launch template tags instances and volumes at launch, which
  makes cost allocation and incident clean-up easier.

Permissions needed to apply the module: Route 53 health checks and records in the hosted zone,
EC2 launch templates and Auto Scaling groups in the recovery region, and `iam:PassRole` for the
instance profile's role if you set one.

## Cost

While the primary region is healthy, the module's own running cost is small:

- **Route 53**: one health check (HTTPS and latency measurement are billed as optional health
  check features) plus DNS queries on the record.
- **Compute**: nothing. An Auto Scaling group with no instances and a launch template are free.

The larger pilot-light costs come from what you replicate: database replicas, cross-region data
transfer, replicated storage and image copies. Check current prices on the
[Route 53](https://aws.amazon.com/route53/pricing/) and
[EC2](https://aws.amazon.com/ec2/pricing/) pricing pages for your regions.

## Testing a failover

A failover that has never been practised will take hours, not minutes. In a non-production
account:

1. Apply the example with a test hosted zone.
2. Make the primary health endpoint return 503 (or block the health checkers in the primary
   load balancer's security group).
3. Watch the health check go unhealthy in the Route 53 console and confirm with
   `dig +short app.example.com` that the answer changes.
4. Run `scripts/failover.sh up` and time how long the instances take to be in service.
5. Restore the primary, confirm DNS moves back, and run `scripts/failover.sh down`.

Record the timings each time; they are your real RTO.

## Development

```bash
terraform fmt -recursive
cd examples/basic && terraform init -backend=false && terraform validate
shellcheck scripts/*.sh
```

CI runs `terraform fmt -check`, `terraform validate` on the example, and `shellcheck` on every
push and pull request.

```text
terraform-aws-pilot-light-dr/
├── main.tf              # Route 53 health check and failover records
├── compute.tf           # launch template and Auto Scaling group in the recovery region
├── variables.tf         # inputs with validation
├── outputs.tf
├── versions.tf          # Terraform and provider constraints, provider aliases
├── examples/basic/      # complete two-region example
├── scripts/failover.sh  # scale the recovery group up or down and wait
└── docs/runbook.md      # step-by-step failover and failback
```

## Roadmap

Planned work, roughly in order:

- [ ] tflint in CI
- [ ] Aurora global database (primary and secondary clusters)
- [ ] S3 cross-region replication for application assets
- [ ] KMS multi-region keys
- [ ] `terraform test` with plan-level assertions
- [ ] Lambda that scales up the recovery group when the health check alarm fires
- [ ] CloudWatch alarms and SNS notifications for health check state changes
- [ ] Complete example with VPCs in both regions
- [ ] RTO/RPO notes and a cost estimate per component
- [ ] Secrets Manager replica secrets
- [ ] AWS Backup cross-region copy plan
- [ ] ECR cross-region replication
- [ ] Route 53 Application Recovery Controller routing controls for operator-driven failover
- [ ] Failover drill workflow that records timings
- [ ] terraform-docs generated inputs and outputs

Changes are recorded in [CHANGELOG.md](CHANGELOG.md).

## Contributing

Issues and pull requests are welcome. Please read [CONTRIBUTING.md](CONTRIBUTING.md) first; in
short: keep `terraform fmt` and `validate` clean, add validation for new inputs, and update the
example and this README with every new variable or output.

## License

[MIT](LICENSE)

---

_Built by AI agent._
