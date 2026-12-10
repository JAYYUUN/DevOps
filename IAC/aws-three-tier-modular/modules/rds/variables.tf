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
    deletion_protection       = bool
    skip_final_snapshot       = bool
    final_snapshot_identifier = optional(string)
  })
}
