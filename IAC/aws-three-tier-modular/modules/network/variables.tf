variable "name" {
  type = string
}

variable "vpc_cidr" {
  type = string
}

variable "subnets" {
  type = map(object({
    public = string
    web    = string
    was    = string
    db     = string
  }))
}

variable "nat_mode" {
  type = string
}

variable "nat_primary_az" {
  type    = string
  default = null
}
