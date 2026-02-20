# Deploying TNZ TN3270 Emulator on AWS EC2

This guide walks through provisioning an EC2 instance with Terraform and
configuring it with Ansible so an administrator can SSH in and run `zti`.

> **Source:** tnz is installed directly from the `main` branch of
> `https://github.com/IBM/tnz`. The `[full]` extra includes `ebcdic`.

> **Architecture note:** `zti` is an interactive terminal application — it
> runs inside your SSH session. The EC2 instance only needs port 22 open.
> TN3270 connections to the mainframe go **outbound** from the instance;
> no inbound TN3270 port is needed.

---

## How deployments work

Each `terraform apply` produces a **unique, self-contained deployment**:

- `random_pet` generates a stable ID (e.g. `noble-salmon`) scoped to the Terraform state
- All AWS resources (instance, key pair, security group) are named with this ID
- A fresh RSA key pair is generated and written to `terraform/.keys/<id>.pem`
- `deploy.sh` reads public IP and key file path from Terraform outputs and passes them directly to Ansible — no manual wiring required

To run multiple independent deployments, use Terraform workspaces:

```bash
terraform workspace new staging
./deploy.sh          # deploys as a separate state with its own random ID
```

---

## Prerequisites

| Tool | Minimum version | Install |
|------|----------------|---------|
| AWS CLI | v2 | https://docs.aws.amazon.com/cli/latest/userguide/install-cliv2.html |
| Terraform | 1.3+ | https://developer.hashicorp.com/terraform/install |
| Ansible | 2.14+ | `pip3 install ansible` |

---

## Step 1 — Configure AWS credentials

```bash
aws configure
# prompts for: AWS Access Key ID, Secret Access Key, region, output format
```

To use a named profile:

```bash
aws configure --profile my-profile
export AWS_PROFILE=my-profile
```

---

## Step 2 — Deploy

```bash
./deploy.sh
```

The script will:

1. Verify AWS credentials via `aws sts get-caller-identity`
2. Run `terraform init → plan → apply`
   - Generates a unique deployment ID and SSH key pair
   - Provisions the EC2 instance and security group
   - Writes the private key to `terraform/.keys/<id>.pem`
3. Write `ansible/inventory.ini` from `terraform output public_ip`
4. Set `ANSIBLE_PRIVATE_KEY_FILE` from `terraform output key_file_path`
5. Wait for SSH to become available
6. Run the Ansible playbook

```bash
# Re-run Ansible only (e.g. to pull the latest tnz commit)
./deploy.sh --skip-tf

# Destroy all AWS resources for the current state
./deploy.sh --destroy
```

### Optional overrides

```bash
export TF_VAR_admin_cidr="203.0.113.5/32"   # defaults to your current public IP
export TF_VAR_instance_type="t3.micro"       # default
export TF_VAR_aws_region="us-east-1"         # defaults to CLI profile region
```

---

## What Terraform provisions

| Resource | Name pattern |
|----------|-------------|
| EC2 instance | `tnz-<id>` |
| Key pair | `tnz-<id>` |
| Security group | `tnz-<id>-sg` |
| Private key file | `terraform/.keys/tnz-<id>.pem` |

Outputs after apply:

```
deployment_id         = "noble-salmon"
public_ip             = "54.123.45.67"
key_file_path         = "/path/to/terraform/.keys/tnz-noble-salmon.pem"
ssh_connection_string = "ssh -i /path/to/... ec2-user@54.123.45.67"
instance_id           = "i-0abc123..."
```

---

## What the Ansible playbook installs

1. System package update (`dnf update`)
2. `python3`, `pip3`, `git`, `gcc`
3. `tnz[full]` from `https://github.com/IBM/tnz@main` — includes `ebcdic`
4. Verifies `zti` is on PATH and prints the installed version

The playbook uses `state: forcereinstall` so every run fetches the latest
`main` commit. Change it to `state: present` in
[ansible/playbook.yml](ansible/playbook.yml) for a one-time install.

---

## SSH and zti usage

The SSH command is printed at the end of `deploy.sh`. To retrieve it later:

```bash
cd terraform && terraform output ssh_connection_string
```

Once connected:

```bash
zti
```

Connect to a mainframe inside `zti`:

```
goto mymainframe.example.com:23
```

---

## Teardown

```bash
./deploy.sh --destroy
```

Deletes the EC2 instance, key pair, and security group. The local private key
file in `terraform/.keys/` is also removed by Terraform.

---

## Security notes

- The Terraform state file contains the private key — treat it as a secret. For shared teams, use remote state with encryption (e.g. S3 + DynamoDB).
- `admin_cidr` is automatically set to your current public IP by `deploy.sh`. Override with `TF_VAR_admin_cidr` if needed.
- Generated key files in `terraform/.keys/` and `terraform/*.tfstate` are excluded from git via `.gitignore`.
