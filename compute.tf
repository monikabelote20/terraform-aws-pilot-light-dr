# Pilot-light compute: a launch template and an Auto Scaling group in the
# recovery region that sit at zero instances until a failover scales them up.
# Desired capacity is ignored after creation so a manual or automated scale-up
# during an incident is not reverted by the next terraform apply.

locals {
  pilot_light_enabled = var.pilot_light != null
  pilot_light_tags    = merge(var.tags, { Name = "${var.name}-dr", Role = "pilot-light" })
}

resource "aws_launch_template" "secondary" {
  count    = local.pilot_light_enabled ? 1 : 0
  provider = aws.secondary

  name_prefix            = "${var.name}-dr-"
  description            = "Recovery-region instances for ${var.name}"
  image_id               = var.pilot_light.ami_id
  instance_type          = var.pilot_light.instance_type
  vpc_security_group_ids = var.pilot_light.security_group_ids
  user_data              = var.pilot_light.user_data == "" ? null : base64encode(var.pilot_light.user_data)
  update_default_version = true

  dynamic "iam_instance_profile" {
    for_each = var.pilot_light.instance_profile_name == null ? [] : [var.pilot_light.instance_profile_name]

    content {
      name = iam_instance_profile.value
    }
  }

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  monitoring {
    enabled = true
  }

  tag_specifications {
    resource_type = "instance"
    tags          = local.pilot_light_tags
  }

  tag_specifications {
    resource_type = "volume"
    tags          = local.pilot_light_tags
  }

  tags = local.pilot_light_tags
}

resource "aws_autoscaling_group" "secondary" {
  count    = local.pilot_light_enabled ? 1 : 0
  provider = aws.secondary

  name_prefix               = "${var.name}-dr-"
  min_size                  = 0
  max_size                  = var.pilot_light.max_size
  desired_capacity          = 0
  vpc_zone_identifier       = var.pilot_light.subnet_ids
  target_group_arns         = var.pilot_light.target_group_arns
  health_check_type         = length(var.pilot_light.target_group_arns) > 0 ? "ELB" : "EC2"
  health_check_grace_period = 120
  capacity_rebalance        = true

  launch_template {
    id      = aws_launch_template.secondary[0].id
    version = aws_launch_template.secondary[0].latest_version
  }

  instance_refresh {
    strategy = "Rolling"

    preferences {
      min_healthy_percentage = 50
    }
  }

  dynamic "tag" {
    for_each = local.pilot_light_tags

    content {
      key                 = tag.key
      value               = tag.value
      propagate_at_launch = true
    }
  }

  lifecycle {
    ignore_changes = [desired_capacity, min_size]
  }
}
