#!/usr/bin/env bash
# ══════════════════════════════════════════════════════════════════════════════
# update-image.sh — Manually roll out a new image tag to AKS without Jenkins
# Usage: bash infra/update-image.sh <image-tag>
# Example: bash infra/update-image.sh 42
# ══════════════════════════════════════════════════════════════════════════════
set -euo pipefail

IMAGE_TAG="${1:-latest}"
ACR_NAME="acrdevopsprod"      # Replace with your ACR name
ACR_SERVER="${ACR_NAME}.azurecr.io"
APP_NAME="python-app"
NAMESPACE="python-app"
FULL_IMAGE="${ACR_SERVER}/${APP_NAME}:${IMAGE_TAG}"

echo "▶ Rolling out image: $FULL_IMAGE"
kubectl set image deployment/"$APP_NAME" \
  "$APP_NAME"="$FULL_IMAGE" \
  -n "$NAMESPACE"

echo "▶ Waiting for rollout..."
kubectl rollout status deployment/"$APP_NAME" -n "$NAMESPACE" --timeout=300s

echo "✅ Rollout complete"
kubectl get pods -n "$NAMESPACE" -l app="$APP_NAME"
