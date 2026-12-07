variable "name" {
  description = "Short name used in resource names and tags, e.g. \"shop\"."
  type        = string
}

variable "hosted_zone_id" {
  description = "Route 53 hosted zone that holds the application record."
  type        = string
}

variable "record_name" {
  description = "DNS name users reach the application on, e.g. \"app.example.com\"."
  type        = string
}

variable "primary_endpoint" {
  description = "Load balancer in the primary region: its DNS name and canonical hosted zone ID."
  type = object({
    dns_name = string
    zone_id  = string
  })
}

variable "secondary_endpoint" {
  description = "Load balancer in the secondary (recovery) region: its DNS name and canonical hosted zone ID."
  type = object({
    dns_name = string
    zone_id  = string
  })
}

variable "health_check_protocol" {
  description = "Protocol Route 53 uses to probe the primary endpoint."
  type        = string
  default     = "HTTPS"
}

variable "health_check_port" {
  description = "Port Route 53 probes on the primary endpoint."
  type        = number
  default     = 443
}

variable "health_check_path" {
  description = "Path that returns 2xx/3xx when the primary region is healthy."
  type        = string
  default     = "/healthz"
}

variable "failure_threshold" {
  description = "Consecutive failed checks before Route 53 fails over (each check is 30 seconds apart)."
  type        = number
  default     = 3
}

variable "tags" {
  description = "Tags added to every resource the module creates."
  type        = map(string)
  default     = {}
}
