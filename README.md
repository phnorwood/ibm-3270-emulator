# ibm-3270-emulator

Terraform + Ansible deployment for the [tnz](https://github.com/IBM/tnz) TN3270 terminal emulator on AWS EC2. Provisions a minimal `t3.micro` instance and installs `zti` so an administrator can SSH in and connect to IBM mainframe systems.

## How it works

- **Terraform** generates a unique deployment ID (e.g. `noble-salmon`), creates a fresh SSH key pair, and provisions a named EC2 instance (Amazon Linux 2023) in the default VPC with SSH-only access
- **Ansible** is configured entirely from Terraform outputs — public IP and key file path flow in automatically, no manual wiring needed
- `tnz[full]` is installed from the `main` branch of `IBM/tnz` on GitHub (includes `ebcdic`)
- `zti` runs interactively over SSH — no web server or extra open ports needed
- TN3270 connections to the mainframe go outbound over port 23 (or a custom port)

## Prerequisites

- AWS CLI configured via `aws configure`
- Terraform 1.3+, Ansible 2.14+

## Deploy

```bash
aws configure   # one-time setup

./deploy.sh
```

The script provisions infrastructure, writes the Ansible inventory from Terraform outputs, waits for SSH, and runs the playbook — end to end.

```bash
# Re-run Ansible only (e.g. to update tnz to latest main)
./deploy.sh --skip-tf

# Tear down all AWS resources for the current state
./deploy.sh --destroy
```

See [DEPLOY.md](DEPLOY.md) for the full guide.

## Usage

```bash
# SSH command is printed at the end of deploy.sh, or retrieve it any time:
cd terraform && terraform output ssh_connection_string

# Launch the emulator
zti

# Connect to a mainframe
goto mymainframe.example.com:23
```

## Repository layout

```
deploy.sh                    # one-command deploy; reads all config from Terraform outputs
DEPLOY.md                    # detailed deployment guide
terraform/
  main.tf                    # random_pet ID, tls key pair, EC2 instance, security group
  variables.tf               # aws_region, admin_cidr, instance_type
  outputs.tf                 # deployment_id, public_ip, key_file_path, ssh_connection_string
  terraform.tfvars.example   # optional overrides; TF_VAR_* env vars are preferred
ansible/
  playbook.yml               # installs tnz[full] from GitHub, verifies zti
  inventory.ini.example      # template; deploy.sh writes inventory.ini from TF output
  ansible.cfg                # remote_user, host_key_checking; key via ANSIBLE_PRIVATE_KEY_FILE
```
