variable "name" {
  type = string
}

variable "subnet_ids" {
  type = list(string)
}

variable "security_group_id" {
  type = string
}

variable "settings" {
  type = object({
    engine_version            = string
    instance_class            = string
    allocated_storage_gib     = number
    db_name                   = string
    username                  = string
    port                      = number
    multi_az                  = bool
    backup_retention_days     = number
    cloudwatch_log_exports    = optional(set(string), [])
    deletion_protection       = bool
    skip_final_snapshot       = bool
    final_snapshot_identifier = optional(string)
  })

  validation {
    condition     = length(setsubtract(var.settings.cloudwatch_log_exports, ["error", "general", "audit"])) == 0
    error_message = "cloudwatch_log_exports accepts error, general, and audit."
  }

  validation {
    condition = (
      length(setintersection(var.settings.cloudwatch_log_exports, ["general", "audit"])) == 0 ||
      can(regex("^[0-9]+\\.[0-9]+", var.settings.engine_version))
    )
    error_message = "Set engine_version to a MySQL major.minor version such as 8.4 to enable general or audit logging."
  }
}
