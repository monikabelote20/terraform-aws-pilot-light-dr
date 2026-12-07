output "health_check_id" {
  description = "ID of the Route 53 health check on the primary endpoint."
  value       = aws_route53_health_check.primary.id
}

output "record_fqdn" {
  description = "Fully qualified name of the failover record."
  value       = aws_route53_record.primary.fqdn
}

output "secondary_asg_name" {
  description = "Name of the recovery-region Auto Scaling group (null when pilot_light is not set)."
  value       = one(aws_autoscaling_group.secondary[*].name)
}

output "secondary_launch_template_id" {
  description = "ID of the recovery-region launch template (null when pilot_light is not set)."
  value       = one(aws_launch_template.secondary[*].id)
}
