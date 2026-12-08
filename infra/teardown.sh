#!/usr/bin/env bash
# ══════════════════════════════════════════════════════════════════════════════
# teardown.sh — Remove all Azure resources for this stack
# Usage: bash infra/teardown.sh
# WARNING: This permanently deletes all resources and data!
# ══════════════════════════════════════════════════════════════════════════════
set -euo pipefail

RESOURCE_GROUP="rg-jenkins-prod-central"

echo "⚠️  WARNING: This will delete resource group: $RESOURCE_GROUP"
echo "   All AKS, ACR, disks, and data will be permanently destroyed."
read -r -p "   Type 'yes' to confirm: " CONFIRM

if [[ "$CONFIRM" != "yes" ]]; then
  echo "Aborted."
  exit 0
fi

echo "▶ Deleting resource group $RESOURCE_GROUP..."
az group delete --name "$RESOURCE_GROUP" --yes --no-wait
echo "✅ Deletion initiated (runs in background — takes ~5 min)"
