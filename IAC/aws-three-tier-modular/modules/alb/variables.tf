variable "name" {
  type = string
}

variable "internal" {
  type = bool
}

variable "vpc_id" {
  type = string
}

variable "subnet_ids" {
  type = list(string)
}

variable "security_group_id" {
  type = string
}

variable "listener_port" {
  type = number
}

variable "listener_protocol" {
  type    = string
  default = "HTTP"
}

variable "certificate_arn" {
  type    = string
  default = null
}

variable "target_port" {
  type = number
}

variable "health_check_path" {
  type = string
}

variable "target_ids" {
  type = map(string)
}
