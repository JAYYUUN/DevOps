variable "name" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "public_alb_client_cidrs" {
  type = set(string)
}

variable "ports" {
  type = object({
    public_alb   = number
    web          = number
    internal_alb = number
    was          = number
    db           = number
  })

  validation {
    condition     = alltrue([for port in values(var.ports) : port != null && try(port == floor(port) && port >= 1 && port <= 65535, false)])
    error_message = "Every listener and service port must be an integer between 1 and 65535."
  }
}
