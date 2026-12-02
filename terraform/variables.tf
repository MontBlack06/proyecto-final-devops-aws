variable "region" {
  description = "Región de AWS donde se crea todo"
  type        = string
  default     = "us-east-1"
}

variable "proyecto" {
  description = "Prefijo para nombrar los recursos (minúsculas y guiones, máximo 18 caracteres)"
  type        = string
  default     = "devops-final"

  validation {
    condition     = can(regex("^[a-z0-9-]{3,18}$", var.proyecto))
    error_message = "Use solo minúsculas, números y guiones (3 a 18 caracteres)."
  }
}

variable "vpc_cidr" {
  description = "Rango de direcciones de la VPC"
  type        = string
  default     = "10.20.0.0/16"
}

variable "cpu" {
  description = "CPU de cada tarea Fargate (256 = 0.25 vCPU)"
  type        = number
  default     = 256
}

variable "memoria" {
  description = "Memoria de cada tarea Fargate en MiB"
  type        = number
  default     = 512
}
