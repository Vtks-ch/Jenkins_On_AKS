#!/usr/bin/env bash
# ══════════════════════════════════════════════════════════════════════════════
# setup-aks.sh — Provision AKS + ACR and deploy the full DevOps stack
# Usage: bash infra/setup-aks.sh
# ══════════════════════════════════════════════════════════════════════════════
set -euo pipefail

# ── Configuration — edit these before running ─────────────────────────────────
RESOURCE_GROUP="rg-jenkins-prod-central"
LOCATION="centralus"
CLUSTER_NAME="aks-jenkins-prod"
NODE_COUNT=2
NODE_VM_SIZE="Standard_D2s_v3"
ACR_NAME="acrjenkinsctl7856"   # using existing registry in centralus

echo "═══════════════════════════════════════════════════════════"
echo " AKS Jenkins Stack Setup"
echo " RG: $RESOURCE_GROUP | Cluster: $CLUSTER_NAME | ACR: $ACR_NAME"
echo "═══════════════════════════════════════════════════════════"

# ── 1. Login check ────────────────────────────────────────────────────────────
echo ""
echo "▶ [1/9] Checking Azure login..."
az account show --query "user.name" -o tsv || { echo "Run: az login"; exit 1; }

# ── 2. Resource Group ─────────────────────────────────────────────────────────
echo "▶ [2/9] Creating resource group..."
az group create --name "$RESOURCE_GROUP" --location "$LOCATION" --output table

# ── 3. ACR ────────────────────────────────────────────────────────────────────
echo "▶ [3/9] Creating/Checking Azure Container Registry: $ACR_NAME..."
az acr create \
  --resource-group "$RESOURCE_GROUP" \
  --name "$ACR_NAME" \
  --sku Standard \
  --admin-enabled true \
  --output table

ACR_LOGIN_SERVER=$(az acr show --name "$ACR_NAME" --query "loginServer" -o tsv | tr -d '\r')
echo "   ACR: $ACR_LOGIN_SERVER"

# ── 4. AKS Cluster ───────────────────────────────────────────────────────────
echo "▶ [4/9] Ensuring AKS cluster exists..."
if az aks show --resource-group "$RESOURCE_GROUP" --name "$CLUSTER_NAME" &>/dev/null; then
  echo "   Cluster '$CLUSTER_NAME' already exists. Skipping creation."
else
  echo "▶ [4/9] Creating AKS cluster (this takes ~5 min)..."
  az aks create \
    --resource-group "$RESOURCE_GROUP" \
    --name "$CLUSTER_NAME" \
    --node-count "$NODE_COUNT" \
    --node-vm-size "$NODE_VM_SIZE" \
    --enable-cluster-autoscaler \
    --min-count 2 \
    --max-count 6 \
    --attach-acr "$ACR_NAME" \
    --network-plugin azure \
    --enable-managed-identity \
    --generate-ssh-keys \
    --output table
fi

echo "▶ [4/9] Getting kubeconfig..."
az aks get-credentials \
  --resource-group "$RESOURCE_GROUP" \
  --name "$CLUSTER_NAME" \
  --overwrite-existing

kubectl get nodes

# ── 5. Namespaces ─────────────────────────────────────────────────────────────
echo "▶ [5/9] Creating namespaces..."
kubectl create namespace jenkins    --dry-run=client -o yaml | kubectl apply -f -
kubectl create namespace monitoring --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f python-app/k8s/namespace.yaml

# ── 6. Monitoring stack ───────────────────────────────────────────────────────
echo "▶ [6/9] Installing Prometheus + Grafana (CRDs needed for Jenkins)..."
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update

helm upgrade --install kube-prometheus-stack \
  prometheus-community/kube-prometheus-stack \
  --namespace monitoring \
  --values monitoring/monitoring-values.yaml \
  --wait \
  --timeout 15m

GRAFANA_IP=$(kubectl get svc kube-prometheus-stack-grafana -n monitoring \
  -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
echo "   Grafana URL: http://$GRAFANA_IP"

# ── 7. Jenkins ────────────────────────────────────────────────────────────────
echo "▶ [7/9] Installing Jenkins..."
kubectl apply -f jenkins/jenkins-pvc.yaml

# Generate dynamic values for ACR
cat <<EOF > jenkins/acr-values.yaml
controller:
  JCasC:
    configScripts:
      acr-config: |
        jenkins:
          globalNodeProperties:
            - envVars:
                env:
                  - key: ACR_LOGIN_SERVER
                    value: "$ACR_LOGIN_SERVER"
EOF

helm repo add jenkins https://charts.jenkins.io
helm repo update

echo "   Upgrading Jenkins..."
helm upgrade --install jenkins jenkins/jenkins \
  --namespace jenkins \
  --values jenkins/jenkins-values.yaml \
  --values jenkins/acr-values.yaml \
  --wait \
  --timeout 12m

# Now get the IP (it definitely exists now)
JENKINS_IP=$(kubectl get svc jenkins -n jenkins -o jsonpath='{.status.loadBalancer.ingress[0].ip}' | tr -d '\r')
echo "   Jenkins URL: http://$JENKINS_IP:8080"

# Update acr-values.yaml with the Jenkins URL to resolve reverse proxy warning
cat <<EOF > jenkins/acr-values.yaml
controller:
  jenkinsUrl: "http://$JENKINS_IP:8080"
  JCasC:
    configScripts:
      acr-config: |
        jenkins:
          globalNodeProperties:
            - envVars:
                env:
                  - key: ACR_LOGIN_SERVER
                    value: "$ACR_LOGIN_SERVER"
EOF

echo "   Applying Jenkins URL configuration..."
helm upgrade --install jenkins jenkins/jenkins \
  --namespace jenkins \
  --values jenkins/jenkins-values.yaml \
  --values jenkins/acr-values.yaml

# ── 8. ServiceMonitors + Alerts ───────────────────────────────────────────────
echo "▶ [8/9] Applying ServiceMonitors and Alert rules..."
kubectl apply -f jenkins/jenkins-servicemonitor.yaml
kubectl apply -f infra/jenkins-rbac.yaml
kubectl apply -f monitoring/alerts.yaml
kubectl apply -f monitoring/grafana-dashboard-configmap.yaml

# ── 9. Store ACR credentials in Jenkins (manual step reminder) ────────────────
echo ""
echo "▶ [9/9] ACR Credentials (add to Jenkins manually):"
ACR_PASS=$(az acr credential show --name "$ACR_NAME" --query "passwords[0].value" -o tsv | tr -d '\r')
echo "   Server  : $ACR_LOGIN_SERVER"
echo "   Username: $ACR_NAME"
echo "   Password: $ACR_PASS"
echo ""
echo "   → Jenkins → Manage Credentials → Global → Add:"
echo "     Kind: Username with password"
echo "     ID:   acr-credentials"
echo ""
echo "   → Also add a 'Secret text' credential:"
echo "     ID:    acr-login-server"
echo "     Value: $ACR_LOGIN_SERVER"

# ── Summary ───────────────────────────────────────────────────────────────────
echo ""
echo "═══════════════════════════════════════════════════════════"
echo " ✅ Stack deployed successfully!"
echo ""
echo "  Jenkins  : http://$JENKINS_IP:8080"
echo "  Grafana  : http://$GRAFANA_IP   (admin / Grafana@Prod2024!)"
echo "  ACR      : $ACR_LOGIN_SERVER"
echo ""
echo "  Next: Push your code to Git and create a Jenkins pipeline"
echo "        pointing to the Jenkinsfile in this repo."
echo "═══════════════════════════════════════════════════════════"
