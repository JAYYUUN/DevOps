variable "project_name" {
  type = string
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,20}[a-z0-9]$", var.project_name))
    error_message = "Use 3–22 lowercase letters, digits or hyphens. Start with a letter and end with a letter or digit."
  }
}

variable "aws_account_id" {
  type = string
  validation {
    condition     = can(regex("^[0-9]{12}$", var.aws_account_id))
    error_message = "Enter the 12-digit AWS account ID."
  }
}

variable "aws_region" {
  type    = string
  default = "ap-northeast-2"
}

variable "tags" {
  type    = map(string)
  default = {}
}

variable "network" {
  type = object({
    vpc_cidr = string
    subnets = map(object({
      public = string
      web    = string
      was    = string
      db     = string
    }))
    nat_mode       = optional(string, "single")
    nat_primary_az = optional(string)
  })

  validation {
    condition     = length(var.network.subnets) >= 2 && contains(["single", "per_az"], var.network.nat_mode)
    error_message = "Specify at least two AZs and use single or per_az for nat_mode."
  }

  validation {
    condition     = var.network.nat_primary_az == null ? true : contains(keys(var.network.subnets), var.network.nat_primary_az)
    error_message = "nat_primary_az must match one of the subnet AZ keys."
  }
}

variable "security" {
  type = object({
    public_alb_ingress_cidrs = set(string)
  })

  validation {
    condition = (
      length(var.security.public_alb_ingress_cidrs) > 0 &&
      alltrue([for cidr in var.security.public_alb_ingress_cidrs : can(cidrnetmask(cidr)) && try(tonumber(split("/", cidr)[1]) > 0, false)])
    )
    error_message = "Provide one or more restricted IPv4 CIDRs, for example your public IPv4 address with /32."
  }
}

variable "public_alb" {
  type = object({
    listener_port     = number
    listener_protocol = string
    health_check_path = string
    certificate_arn   = optional(string)
  })
}

  validation {
    condition = (
      can(regex("^/[a-zA-Z0-9/_-]+$", var.public_alb.health_check_path)) &&
      var.public_alb.health_check_path != "/api" &&
      (var.public_alb.listener_protocol == "HTTP" || (var.public_alb.listener_protocol == "HTTPS" && var.public_alb.certificate_arn != null))
    )
    error_message = "Use a health path other than /api and use HTTP or HTTPS with an ACM certificate ARN."
  }
}

variable "internal_alb" {
  type = object({
    listener_port     = number
    health_check_path = optional(string, "/health")
  })

  validation {
    condition     = can(regex("^/[a-zA-Z0-9/_-]+$", var.internal_alb.health_check_path)) && var.internal_alb.health_check_path != "/api"
    error_message = "Use a health path such as /health or /ready, distinct from /api."
  }
}

variable "web" {
  type = object({
    instances_per_az     = optional(number, 1)
    instance_type        = string
    root_volume_size_gib = optional(number, 20)
    service_port         = number
    ami_id               = optional(string)
  })
}

variable "was" {
  type = object({
    instances_per_az     = optional(number, 1)
    instance_type        = string
    root_volume_size_gib = optional(number, 20)
    service_port         = number
    ami_id               = optional(string)
  })

  validation {
    condition     = var.was.service_port >= 1024
    error_message = "The WAS runs as an unprivileged user. Set service_port to 1024 or higher."
  }
}

variable "rds" {
  type = object({
    engine_version            = string
    instance_class            = string
    allocated_storage_gib     = number
    db_name                   = optional(string, "lab")
    username                  = optional(string, "labadmin")
    port                      = optional(number, 3306)
    multi_az                  = optional(bool, false)
    backup_retention_days     = optional(number, 1)
    deletion_protection       = optional(bool, false)
    skip_final_snapshot       = optional(bool, true)
    final_snapshot_identifier = optional(string)
  })

  validation {
    condition     = var.rds.skip_final_snapshot || var.rds.final_snapshot_identifier != null
    error_message = "Provide final_snapshot_identifier if skip_final_snapshot is false."
  }

  validation {
    condition     = can(regex("^[A-Za-z][A-Za-z0-9]{0,63}$", var.rds.db_name))
    error_message = "Use an alphanumeric database name starting with a letter."
  }
}

variable "waf" {
  type = object({
    enabled = optional(bool, false)
  })

  default = {}
}

# 기존 Route 53 Hosted Zone의 도메인 이름
variable "domain_name" {
  type = string
}

# 외부 ALB에 연결할 서비스 도메인 이름
variable "record_name" {
  type = string
}


