#!/usr/bin/env bash
# deploy.sh — End-to-end deployment of the TNZ TN3270 emulator on AWS EC2.
#
# Usage:
#   ./deploy.sh --key-name <ec2-key-pair-name> --key-file <path/to/key.pem>
#
# Optional flags:
#   --region    <region>        AWS region (default: us-east-1)
#   --cidr      <cidr>          Inbound SSH CIDR (default: your current public IP/32)
#   --type      <instance-type> EC2 instance type (default: t3.micro)
#   --skip-tf                   Skip Terraform (re-run Ansible only)
#   --destroy                   Destroy all AWS resources instead of deploying
#
# Prerequisites: aws, terraform, ansible-playbook must be on PATH.
# AWS credentials must be configured (aws configure or env vars).

set -euo pipefail

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TF_DIR="$SCRIPT_DIR/terraform"
ANSIBLE_DIR="$SCRIPT_DIR/ansible"

info()  { echo "[INFO]  $*"; }
warn()  { echo "[WARN]  $*" >&2; }
error() { echo "[ERROR] $*" >&2; exit 1; }

usage() {
  grep '^#' "$0" | grep -v '#!/' | sed 's/^# \?//'
  exit 0
}

check_deps() {
  local missing=()
  for cmd in aws terraform ansible-playbook; do
    command -v "$cmd" &>/dev/null || missing+=("$cmd")
  done
  if [[ ${#missing[@]} -gt 0 ]]; then
    error "Missing required tools: ${missing[*]}"
  fi
}

wait_for_ssh() {
  local ip="$1" key="$2"
  local attempts=0 max=30
  info "Waiting for SSH to become available on $ip ..."
  until ssh -o StrictHostKeyChecking=no \
            -o ConnectTimeout=5 \
            -o BatchMode=yes \
            -i "$key" \
            "ec2-user@$ip" true 2>/dev/null; do
    attempts=$((attempts + 1))
    if [[ $attempts -ge $max ]]; then
      error "SSH never became available after $((max * 10)) seconds. Check the instance and security group."
    fi
    echo -n "."
    sleep 10
  done
  echo  # newline after dots
  info "SSH is ready."
}

# ---------------------------------------------------------------------------
# Defaults
# ---------------------------------------------------------------------------

KEY_NAME=""
KEY_FILE=""
REGION="us-east-1"
INSTANCE_TYPE="t3.micro"
ADMIN_CIDR=""   # resolved to caller's IP below if not set
SKIP_TF=false
DESTROY=false

# ---------------------------------------------------------------------------
# Parse arguments
# ---------------------------------------------------------------------------

while [[ $# -gt 0 ]]; do
  case "$1" in
    --key-name)  KEY_NAME="$2";      shift 2 ;;
    --key-file)  KEY_FILE="$2";      shift 2 ;;
    --region)    REGION="$2";        shift 2 ;;
    --cidr)      ADMIN_CIDR="$2";    shift 2 ;;
    --type)      INSTANCE_TYPE="$2"; shift 2 ;;
    --skip-tf)   SKIP_TF=true;       shift   ;;
    --destroy)   DESTROY=true;       shift   ;;
    -h|--help)   usage ;;
    *) error "Unknown argument: $1 (run with --help for usage)" ;;
  esac
done

# ---------------------------------------------------------------------------
# Validate required args
# ---------------------------------------------------------------------------

[[ -n "$KEY_NAME" ]] || error "--key-name is required (name of the EC2 key pair in AWS)"
[[ -n "$KEY_FILE" ]] || error "--key-file is required (local path to the .pem private key)"
[[ -f "$KEY_FILE" ]] || error "Key file not found: $KEY_FILE"

# Default admin CIDR to the caller's current public IP
if [[ -z "$ADMIN_CIDR" ]]; then
  MY_IP=$(curl -sf https://checkip.amazonaws.com || curl -sf https://ifconfig.me || true)
  if [[ -z "$MY_IP" ]]; then
    warn "Could not determine your public IP — defaulting admin_cidr to 0.0.0.0/0"
    warn "Consider passing --cidr <your-ip>/32 for better security."
    ADMIN_CIDR="0.0.0.0/0"
  else
    ADMIN_CIDR="${MY_IP}/32"
    info "Restricting SSH access to your current IP: $ADMIN_CIDR"
  fi
fi

check_deps

# ---------------------------------------------------------------------------
# Destroy path
# ---------------------------------------------------------------------------

if [[ "$DESTROY" == true ]]; then
  info "Destroying all Terraform-managed resources..."
  cd "$TF_DIR"
  terraform init -input=false -reconfigure
  terraform destroy \
    -var "key_pair_name=$KEY_NAME" \
    -var "aws_region=$REGION" \
    -var "admin_cidr=$ADMIN_CIDR" \
    -var "instance_type=$INSTANCE_TYPE" \
    -auto-approve
  info "Destroy complete."
  exit 0
fi

# ---------------------------------------------------------------------------
# Step 1 — Terraform: provision the EC2 instance
# ---------------------------------------------------------------------------

if [[ "$SKIP_TF" == false ]]; then
  info "=== Step 1: Terraform init ==="
  cd "$TF_DIR"
  terraform init -input=false -reconfigure

  info "=== Step 2: Terraform plan ==="
  terraform plan \
    -var "key_pair_name=$KEY_NAME" \
    -var "aws_region=$REGION" \
    -var "admin_cidr=$ADMIN_CIDR" \
    -var "instance_type=$INSTANCE_TYPE" \
    -out=tfplan

  info "=== Step 3: Terraform apply ==="
  terraform apply -input=false tfplan
  rm -f tfplan

  info "Terraform apply complete."
else
  info "=== Skipping Terraform (--skip-tf) ==="
  cd "$TF_DIR"
  # Still need to init so outputs are queryable
  terraform init -input=false -reconfigure &>/dev/null
fi

# ---------------------------------------------------------------------------
# Step 2 — Extract public IP from Terraform output
# ---------------------------------------------------------------------------

PUBLIC_IP=$(terraform output -raw public_ip 2>/dev/null)
[[ -n "$PUBLIC_IP" ]] || error "Could not read public_ip from Terraform output. Was 'terraform apply' successful?"

info "EC2 public IP: $PUBLIC_IP"

# ---------------------------------------------------------------------------
# Step 3 — Write Ansible inventory
# ---------------------------------------------------------------------------

info "=== Step 4: Writing Ansible inventory ==="
INVENTORY_FILE="$ANSIBLE_DIR/inventory.ini"
printf '[tnz_host]\n%s\n' "$PUBLIC_IP" > "$INVENTORY_FILE"
info "Inventory written: $INVENTORY_FILE"

# ---------------------------------------------------------------------------
# Step 4 — Wait for the instance to accept SSH connections
# ---------------------------------------------------------------------------

wait_for_ssh "$PUBLIC_IP" "$KEY_FILE"

# ---------------------------------------------------------------------------
# Step 5 — Run Ansible playbook
# ---------------------------------------------------------------------------

info "=== Step 5: Running Ansible playbook ==="
cd "$ANSIBLE_DIR"
ansible-playbook playbook.yml \
  -i inventory.ini \
  --private-key "$KEY_FILE"

# ---------------------------------------------------------------------------
# Done
# ---------------------------------------------------------------------------

info ""
info "=== Deployment complete! ==="
info ""
info "  Public IP : $PUBLIC_IP"
info "  SSH       : ssh -i $KEY_FILE ec2-user@$PUBLIC_IP"
info ""
info "  Once connected, launch the TN3270 emulator:"
info "    zti"
info ""
info "  Connect to a mainframe inside zti:"
info "    goto <mainframe-host>:<port>"
info ""
info "  To tear down all AWS resources:"
info "    $0 --key-name $KEY_NAME --key-file $KEY_FILE --destroy"
