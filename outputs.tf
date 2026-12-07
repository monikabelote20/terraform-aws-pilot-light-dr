output "health_check_id" {
  description = "ID of the Route 53 health check on the primary endpoint."
  value       = aws_route53_health_check.primary.id
}

output "record_fqdn" {
  description = "Fully qualified name of the failover record."
  value       = aws_route53_record.primary.fqdn
}
