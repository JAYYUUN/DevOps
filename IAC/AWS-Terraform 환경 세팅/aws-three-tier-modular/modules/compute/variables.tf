variable "name" {
  type = string
}

variable "subnets_by_az" {
  type = map(string)
}

variable "security_group_id" {
  type = string
}

variable "ami_id" {
  type = string
}

variable "instance_type" {
  type = string
}

variable "instances_per_az" {
  type = number

  validation {
    condition     = var.instances_per_az >= 1 && var.instances_per_az <= 1024 && floor(var.instances_per_az) == var.instances_per_az
    error_message = "instances_per_az must be an integer between 1 and 1024."
  }
}

variable "root_volume_size_gib" {
  type = number
}

variable "iam_instance_profile" {
  type    = string
  default = null
}

variable "user_data" {
  type = string
}
