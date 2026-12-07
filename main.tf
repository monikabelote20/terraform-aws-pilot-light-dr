# DNS failover: users resolve the primary load balancer while its health check
# passes, and the secondary one as soon as it fails. Route 53 is a global
# service, so these resources use the primary provider.

resource "aws_route53_health_check" "primary" {
  provider = aws.primary

  fqdn              = var.primary_endpoint.dns_name
  type              = var.health_check_protocol
  port              = var.health_check_port
  resource_path     = var.health_check_path
  failure_threshold = var.failure_threshold
  request_interval  = 30
  measure_latency   = true

  tags = merge(var.tags, { Name = "${var.name}-primary" })
}

resource "aws_route53_record" "primary" {
  provider = aws.primary

  zone_id         = var.hosted_zone_id
  name            = var.record_name
  type            = "A"
  set_identifier  = "${var.name}-primary"
  health_check_id = aws_route53_health_check.primary.id

  failover_routing_policy {
    type = "PRIMARY"
  }

  alias {
    name                   = var.primary_endpoint.dns_name
    zone_id                = var.primary_endpoint.zone_id
    evaluate_target_health = true
  }
}

resource "aws_route53_record" "secondary" {
  provider = aws.primary

  zone_id        = var.hosted_zone_id
  name           = var.record_name
  type           = "A"
  set_identifier = "${var.name}-secondary"

  failover_routing_policy {
    type = "SECONDARY"
  }

  alias {
    name                   = var.secondary_endpoint.dns_name
    zone_id                = var.secondary_endpoint.zone_id
    evaluate_target_health = true
  }
}
