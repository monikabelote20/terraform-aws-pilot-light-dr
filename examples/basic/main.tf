terraform {
  required_version = ">= 1.5"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

provider "aws" {
  alias  = "primary"
  region = "eu-west-1"
}

provider "aws" {
  alias  = "secondary"
  region = "eu-central-1"
}

module "dr" {
  source = "../.."

  providers = {
    aws.primary   = aws.primary
    aws.secondary = aws.secondary
  }

  name           = "shop"
  hosted_zone_id = "Z0123456789ABCDEFGHIJ"
  record_name    = "app.example.com"

  # Canonical hosted zone IDs of Application Load Balancers in each region.
  primary_endpoint = {
    dns_name = "shop-primary-1234567890.eu-west-1.elb.amazonaws.com"
    zone_id  = "Z32O12XQLNTSW2"
  }

  secondary_endpoint = {
    dns_name = "shop-dr-1234567890.eu-central-1.elb.amazonaws.com"
    zone_id  = "Z215JYRZR1TBD5"
  }

  pilot_light = {
    ami_id             = "ami-0123456789abcdef0"
    subnet_ids         = ["subnet-0aaa1111bbbb2222c", "subnet-0ddd3333eeee4444f"]
    security_group_ids = ["sg-0123456789abcdef0"]
    target_group_arns  = ["arn:aws:elasticloadbalancing:eu-central-1:123456789012:targetgroup/shop-dr/0123456789abcdef"]
    instance_type      = "m7i.large"
    max_size           = 6
  }

  tags = {
    Project = "shop"
    Owner   = "platform"
  }
}

output "record_fqdn" {
  value = module.dr.record_fqdn
}

output "secondary_asg_name" {
  value = module.dr.secondary_asg_name
}
