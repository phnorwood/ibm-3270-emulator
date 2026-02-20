# main.tf — EC2 instance for TNZ TN3270 emulator
# Provisions a minimal EC2 instance in the default VPC with SSH access only.

terraform {
  required_version = ">= 1.3.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

# ---------------------------------------------------------------------------
# Provider
# ---------------------------------------------------------------------------

provider "aws" {
  region = var.aws_region
  # Credentials are read from the environment or ~/.aws/credentials — never
  # hardcoded here.
}

# ---------------------------------------------------------------------------
# Data sources — resolve AMI and default VPC/subnet dynamically
# ---------------------------------------------------------------------------

# Latest Amazon Linux 2023 AMI (x86_64)
data "aws_ami" "amazon_linux_2023" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-*-x86_64"]
  }

  filter {
    name   = "architecture"
    values = ["x86_64"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# Default VPC — no custom VPC needed for a single-admin tool
data "aws_vpc" "default" {
  default = true
}

# Pick the first available public subnet in the default VPC
data "aws_subnets" "default_public" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }

  filter {
    name   = "default-for-az"
    values = ["true"]
  }
}

# ---------------------------------------------------------------------------
# Security Group — SSH in, everything out
# ---------------------------------------------------------------------------

resource "aws_security_group" "tnz_sg" {
  name        = "tnz-emulator-sg"
  description = "Allow SSH from admin CIDR; allow all outbound for package installs and TN3270 connections"
  vpc_id      = data.aws_vpc.default.id

  # Inbound: SSH only, restricted to admin_cidr
  ingress {
    description = "SSH from administrator"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.admin_cidr]
  }

  # Outbound: unrestricted — needed for:
  #   • dnf package updates
  #   • pip3 installs (PyPI)
  #   • TN3270 outbound connections (port 23 or custom) to the mainframe
  egress {
    description = "All outbound traffic"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "tnz-emulator-sg"
  }
}

# ---------------------------------------------------------------------------
# EC2 Instance
# ---------------------------------------------------------------------------

resource "aws_instance" "tnz_host" {
  ami           = data.aws_ami.amazon_linux_2023.id
  instance_type = var.instance_type

  # Place instance in the first default public subnet
  subnet_id = tolist(data.aws_subnets.default_public.ids)[0]

  # Assign a public IP so the admin can SSH in directly
  associate_public_ip_address = true

  # SSH key pair — must already exist in AWS; created outside Terraform
  key_name = var.key_pair_name

  vpc_security_group_ids = [aws_security_group.tnz_sg.id]

  # Root volume — 8 GB is plenty for a lightweight Python tool
  root_block_device {
    volume_size           = 8
    volume_type           = "gp3"
    delete_on_termination = true
  }

  tags = {
    Name = "tnz-emulator"
  }
}
