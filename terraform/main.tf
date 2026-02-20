# main.tf — EC2 instance for TNZ TN3270 emulator
# Each apply produces a uniquely named, self-contained deployment:
#   • random_pet generates a unique ID (e.g. "noble-salmon")
#   • tls_private_key + aws_key_pair create a fresh SSH key pair per deployment
#   • local_sensitive_file writes the private key to .keys/<id>.pem
# Ansible reads all connection details from Terraform outputs — no manual
# configuration required between the two tools.

terraform {
  required_version = ">= 1.3.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.0"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.0"
    }
  }
}

# ---------------------------------------------------------------------------
# Provider
# ---------------------------------------------------------------------------

provider "aws" {
  region = var.aws_region
  # Credentials are read from ~/.aws/credentials (aws configure) — never
  # hardcoded here.
}

# ---------------------------------------------------------------------------
# Unique deployment identity
# ---------------------------------------------------------------------------

# Generates a stable, human-readable ID for this deployment (e.g. "noble-salmon").
# Stays constant across plan/apply cycles for the same state file.
resource "random_pet" "deployment_id" {
  length    = 2
  separator = "-"
}

locals {
  # Prefix applied to every named AWS resource and the local key file.
  name = "tnz-${random_pet.deployment_id.id}"
}

# ---------------------------------------------------------------------------
# SSH key pair — generated fresh for each deployment
# ---------------------------------------------------------------------------

# Generate a 4096-bit RSA private key.
# NOTE: The private key is stored in Terraform state. Treat the state file
# as a secret (use remote state with encryption for shared teams).
resource "tls_private_key" "ssh" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

# Register the public key in AWS under a deployment-scoped name.
resource "aws_key_pair" "ssh" {
  key_name   = local.name
  public_key = tls_private_key.ssh.public_key_openssh

  tags = {
    Name       = local.name
    Deployment = random_pet.deployment_id.id
  }
}

# Write the private key to disk so Ansible (and the operator) can use it.
# File permissions are set to 0600 (owner read/write only).
resource "local_sensitive_file" "private_key" {
  content         = tls_private_key.ssh.private_key_pem
  filename        = "${path.module}/.keys/${local.name}.pem"
  file_permission = "0600"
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
  name        = "${local.name}-sg"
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
  #   • pip3 installs (PyPI / GitHub)
  #   • TN3270 outbound connections (port 23 or custom) to the mainframe
  egress {
    description = "All outbound traffic"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name       = "${local.name}-sg"
    Deployment = random_pet.deployment_id.id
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

  # Use the key pair generated for this deployment
  key_name = aws_key_pair.ssh.key_name

  vpc_security_group_ids = [aws_security_group.tnz_sg.id]

  # Root volume — 8 GB is plenty for a lightweight Python tool
  root_block_device {
    volume_size           = 8
    volume_type           = "gp3"
    delete_on_termination = true
  }

  tags = {
    Name       = local.name
    Deployment = random_pet.deployment_id.id
  }
}
