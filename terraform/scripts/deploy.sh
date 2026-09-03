#!/usr/bin/env bash
set -euo pipefail

ENV="${1:-}"
if [[ -z "$ENV" ]]; then
  echo "Usage: $0 <dev|staging|prod>"
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_DIR="$SCRIPT_DIR/../environments/$ENV"

if [[ ! -d "$ENV_DIR" ]]; then
  echo "Error: environment '$ENV' not found at $ENV_DIR"
  exit 1
fi

cd "$ENV_DIR"

echo "==> Initializing Terraform for [$ENV]"
terraform init -input=false

echo "==> Planning..."
terraform plan -out=tfplan -input=false

echo ""
read -rp "Apply the plan to [$ENV]? [y/N] " confirm
if [[ "$confirm" != "y" && "$confirm" != "Y" ]]; then
  echo "Aborted."
  exit 0
fi

echo "==> Applying..."
terraform apply tfplan
rm -f tfplan
echo "==> Done."
