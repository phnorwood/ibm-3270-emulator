# variables.tf — Input variables for the TNZ emulator deployment

variable "aws_region" {
  description = "AWS region to deploy the EC2 instance into"
  type        = string
  default     = "us-east-1"
}

variable "key_pair_name" {
  description = "Name of an existing EC2 key pair to use for SSH access. The corresponding .pem file must be available locally."
  type        = string
  # No default — this is required and must be supplied by the operator.
}

variable "admin_cidr" {
  description = <<-EOT
    CIDR block allowed to SSH into the instance (port 22).
    Default is 0.0.0.0/0 (open to the internet) for convenience, but you
    SHOULD restrict this to your own IP in production, e.g. "203.0.113.5/32".
  EOT
  type        = string
  default     = "0.0.0.0/0"
}

variable "instance_type" {
  description = "EC2 instance type. t3.micro is free-tier eligible and sufficient for a terminal emulator."
  type        = string
  default     = "t3.micro"
}
