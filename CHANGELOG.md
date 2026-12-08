# Changelog

All notable changes to this module are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project
aims to follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html) once it is released.

## [Unreleased]

### Added

- Input validation for `name`, `health_check_protocol`, `health_check_path`, `failure_threshold`
  and `pilot_light`.
- `scripts/failover.sh` to scale the recovery Auto Scaling group up or down and wait until the
  instances are in service, with a timeout.
- CI: `terraform fmt -check`, `terraform validate` on the example and `shellcheck`.
- Pilot-light compute in the recovery region (`pilot_light` input): a launch template with IMDSv2
  required and detailed monitoring, and an Auto Scaling group created at zero instances whose
  desired capacity and minimum size are ignored after creation.
- Failover runbook in `docs/runbook.md`.
- Route 53 health check on the primary load balancer and PRIMARY/SECONDARY alias records with
  failover routing.
- Two-region example in `examples/basic`.
- Detailed README, contributing guide and this changelog.

[Unreleased]: https://github.com/monikabelote20/terraform-aws-pilot-light-dr/commits/main
