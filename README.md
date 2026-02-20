# ibm-3270-emulator

Terraform + Ansible deployment for the [tnz](https://github.com/phnorwood/tnz) TN3270 terminal emulator on AWS EC2. Provisions a minimal `t3.micro` instance and installs `zti` so an administrator can SSH in and connect to IBM mainframe systems.

## How it works

- **Terraform** provisions an EC2 instance (Amazon Linux 2023) in the default VPC with a security group allowing SSH only
- **Ansible** installs `tnz[full]` directly from the `main` branch of `phnorwood/tnz` on GitHub (includes `ebcdic`)
- `zti` runs interactively over SSH — no web server or additional open ports needed
- TN3270 connections to the mainframe go outbound from the instance over port 23 (or a custom port)

## Prerequisites

- AWS CLI configured (`aws configure`)
- [Terraform](https://developer.hashicorp.com/terraform/install) 1.3+
- [Ansible](https://docs.ansible.com/ansible/latest/installation_guide/) 2.14+ (`pip3 install ansible`)
- An EC2 key pair in your AWS account

## Deploy

```bash
./deploy.sh --key-name <ec2-key-pair-name> --key-file ~/.ssh/<key>.pem
```

The script runs `terraform init/plan/apply`, writes the Ansible inventory, waits for SSH, then runs the playbook end-to-end.

```bash
# Re-run Ansible only (e.g. to update tnz to latest main)
./deploy.sh --key-name <name> --key-file ~/.ssh/<key>.pem --skip-tf

# Tear down all AWS resources
./deploy.sh --key-name <name> --key-file ~/.ssh/<key>.pem --destroy
```

See [DEPLOY.md](DEPLOY.md) for the full step-by-step guide and manual instructions.

## Usage

```bash
# SSH in
ssh -i ~/.ssh/<key>.pem ec2-user@<public-ip>

# Launch the emulator
zti

# Connect to a mainframe
goto mymainframe.example.com:23
```

## Repository layout

```
deploy.sh                  # one-command deploy script
DEPLOY.md                  # detailed deployment guide
terraform/
  main.tf                  # EC2 instance, security group, VPC data sources
  variables.tf             # aws_region, key_pair_name, admin_cidr, instance_type
  outputs.tf               # public_ip, ssh_connection_string, instance_id
  terraform.tfvars.example # copy to terraform.tfvars and fill in values
ansible/
  playbook.yml             # installs tnz[full] from GitHub, verifies zti
  inventory.ini.example    # copy to inventory.ini, set EC2 public IP
  ansible.cfg              # remote_user, key, host_key_checking
```
