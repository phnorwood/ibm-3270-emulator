# Deploying TNZ TN3270 Emulator on AWS EC2

This guide walks through provisioning an EC2 instance with Terraform and
configuring it with Ansible so an administrator can SSH in and run `zti`.

> **Source:** tnz is installed directly from the `main` branch of
> `https://github.com/phnorwood/tnz` — not from PyPI. The repo has no
> published releases or tags, so pip's VCS install (`git+https://...`) is
> used. The `[full]` extra automatically includes `ebcdic`.

> **Architecture note:** `zti` is an interactive terminal application — it
> runs inside your SSH session. The EC2 instance only needs port 22 open.
> TN3270 connections to the mainframe (port 23 or custom) go **outbound**
> from the instance; no inbound port for TN3270 is needed.

---

## Prerequisites

| Tool | Minimum version | Install |
|------|----------------|---------|
| AWS CLI | v2 | https://docs.aws.amazon.com/cli/latest/userguide/install-cliv2.html |
| Terraform | 1.3+ | https://developer.hashicorp.com/terraform/install |
| Ansible | 2.14+ | `pip3 install ansible` |

**AWS credentials** must be configured before running Terraform:

```bash
aws configure        # interactive setup
# or export environment variables:
export AWS_ACCESS_KEY_ID=...
export AWS_SECRET_ACCESS_KEY=...
export AWS_DEFAULT_REGION=us-east-1
```

You also need an **EC2 key pair** already created in your AWS account. If
you don't have one:

```bash
aws ec2 create-key-pair \
  --key-name tnz-key \
  --query 'KeyMaterial' \
  --output text > ~/.ssh/tnz-key.pem
chmod 400 ~/.ssh/tnz-key.pem
```

---

## Step 1 — Configure Terraform variables

```bash
cd terraform/
cp terraform.tfvars.example terraform.tfvars
```

Edit `terraform.tfvars`:

```hcl
aws_region    = "us-east-1"
key_pair_name = "tnz-key"          # name of your key pair in AWS
admin_cidr    = "203.0.113.5/32"   # YOUR IP — restrict this!
instance_type = "t3.micro"
```

> **Security:** Replace `admin_cidr` with your actual IP (`curl ifconfig.me`).
> Using `0.0.0.0/0` leaves SSH open to the entire internet.

---

## Step 2 — Provision with Terraform

```bash
# From the terraform/ directory:

terraform init       # download AWS provider plugin

terraform plan       # preview what will be created (no changes made)

terraform apply      # provision the infrastructure
                     # type 'yes' when prompted
```

When `apply` completes you will see:

```
Outputs:

instance_id           = "i-0abc123..."
public_ip             = "54.123.45.67"
ssh_connection_string = "ssh -i <key>.pem ec2-user@54.123.45.67"
```

---

## Step 3 — Populate the Ansible inventory

```bash
# From the terraform/ directory, run this one-liner:
echo "[tnz_host]" > ../ansible/inventory.ini
terraform output -raw public_ip >> ../ansible/inventory.ini
```

Verify the file looks correct:

```ini
[tnz_host]
54.123.45.67
```

---

## Step 4 — Configure Ansible

Edit [ansible/ansible.cfg](ansible/ansible.cfg) and set the correct key path:

```ini
private_key_file = ~/.ssh/tnz-key.pem
```

Or skip editing the file and pass the key at runtime (Step 5).

---

## Step 5 — Run the Ansible playbook

```bash
cd ../ansible/

# Wait ~60 seconds after terraform apply for the instance to finish booting,
# then run:
ansible-playbook playbook.yml

# If you prefer not to edit ansible.cfg, pass the key explicitly:
ansible-playbook playbook.yml --private-key ~/.ssh/tnz-key.pem
```

The playbook will:
1. Update all system packages
2. Install Python 3, pip3, git, and gcc (git is required for pip VCS installs)
3. Install `tnz[full]` from `https://github.com/phnorwood/tnz@main` via pip — the `[full]` extra pulls in `ebcdic` automatically
4. Verify `zti` is on PATH
5. Print the installed version and usage instructions

The pip task uses `state: forcereinstall`, so every playbook run fetches the
latest commit from `main`. Change it to `state: present` in
[ansible/playbook.yml](ansible/playbook.yml) if you want a one-time install
that skips reinstallation on subsequent runs.

---

## Step 6 — SSH in and launch zti

```bash
ssh -i ~/.ssh/tnz-key.pem ec2-user@$(cd ../terraform && terraform output -raw public_ip)
```

Once on the instance:

```bash
zti
```

---

## Step 7 — Connect to a mainframe from within zti

Inside the `zti` prompt, use the `goto` command:

```
goto mymainframe.example.com:23
```

Replace `mymainframe.example.com` with your mainframe hostname or IP, and
`23` with the correct TN3270 port (default is 23; some sites use 992 for
TLS or a custom port).

The outbound connection travels from the EC2 instance to the mainframe — no
additional firewall rules are needed on the EC2 side because the security
group allows all outbound traffic.

---

## Teardown

To destroy all AWS resources created by Terraform:

```bash
cd terraform/
terraform destroy
```

Type `yes` when prompted. This deletes the EC2 instance and security group.
The key pair in AWS is **not** managed by Terraform and must be deleted
manually if desired:

```bash
aws ec2 delete-key-pair --key-name tnz-key
```
