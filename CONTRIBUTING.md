# Contributing to terraform-aws-pilot-light-dr

Thanks for helping improve this module. Disaster-recovery code is only run when things are already
going wrong, so the bar for clarity and safety is high. This guide explains how to work on the
module and what a change needs before it is merged.

## Principles

- **Safe by default.** New features are opt-in (`null` or `false` by default) and never change the
  behaviour of an existing configuration on upgrade.
- **Never fight the operator.** Anything an engineer may change by hand during an incident (desired
  capacity, minimum size, routing controls) must be in `ignore_changes` or otherwise not reverted
  by the next `terraform apply`.
- **Two providers, explicit regions.** Every resource sets `provider = aws.primary` or
  `provider = aws.secondary`. Global services (Route 53, IAM) use the primary provider.
- **Validate early.** Inputs that can be wrong get a `validation` block with an error message that
  says how to fix it.

## Tooling

- Terraform 1.5 or newer
- [shellcheck](https://www.shellcheck.net/) for scripts
- Optional: [tflint](https://github.com/terraform-linters/tflint) and
  [terraform-docs](https://terraform-docs.io/)

## Local checks

Run what CI runs before pushing:

```bash
terraform fmt -recursive
cd examples/basic
terraform init -backend=false -input=false
terraform validate
cd ../..
shellcheck scripts/*.sh
```

`terraform validate` on the example doesn't need AWS credentials. If you change behaviour that
only shows up at plan time, also run `terraform plan` against a sandbox account and paste the
relevant part of the plan into the pull request.

## Adding a variable

1. Add it to `variables.tf` with a `description`, a precise `type` and, where it fits, a
   `validation` block.
2. Prefer `optional()` attributes inside an existing object (like `pilot_light`) over many
   top-level variables for one feature.
3. Give it a default that keeps current behaviour.
4. Use it in the example if it is something most users will set.
5. Add it to the inputs table in `README.md`.

## Adding a feature (for example, Aurora global database)

1. Put it in its own file (`database.tf`) with a comment at the top explaining what it does and
   why it is shaped that way.
2. Gate it behind a variable that defaults to off, using `count` or `for_each` so nothing is
   created when it is disabled.
3. Add outputs with `one(resource[*].attr)` so they are `null` when the feature is off.
4. Update `docs/runbook.md` if the feature changes what an engineer does during a failover.
5. Update the README (what it creates, inputs, outputs) and `CHANGELOG.md`.

## Scripts

- Bash with `set -euo pipefail`, usage text at the top of the file, and `--help`.
- Must pass `shellcheck` with no warnings. If a warning is a false positive, disable it on that
  line with a comment explaining why.
- Exit non-zero on failure or timeout so the script can be used from automation.

## Commit messages

- Imperative mood, capitalised, no trailing full stop: `Add Aurora global database option`.
- Subject under about 72 characters; explain the reasoning in the body.
- Mention breaking changes clearly in the body.

## Pull request checklist

- [ ] `terraform fmt -check -recursive` passes
- [ ] `terraform validate` passes for the example
- [ ] `shellcheck scripts/*.sh` passes
- [ ] new inputs have descriptions, types and validation where useful
- [ ] README, runbook (if behaviour changed) and CHANGELOG are updated

## License

By contributing you agree that your contributions are licensed under the [MIT License](LICENSE).
