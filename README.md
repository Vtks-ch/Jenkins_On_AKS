# Jenkins AKS DevOps Stack — Production Setup

> **Full production CI/CD stack**: Jenkins on AKS + Python Flask App + Prometheus + Grafana
>
> 📖 **[View Deployment Guide](DEPLOYMENT.md)** for detailed setup instructions and prerequisites.


---

## Project Structure

```
jenkins-aks-devops/
├── python-app/
│   ├── app.py                    # Flask app with Prometheus metrics & health checks
│   ├── requirements.txt
│   ├── Dockerfile                # Multi-stage, non-root, Gunicorn
│   ├── tests/
│   │   └── test_app.py           # pytest suite
│   └── k8s/
│       ├── namespace.yaml
│       ├── deployment.yaml       # Rolling update, HA spread, all probes
│       ├── service.yaml          # ClusterIP
│       ├── ingress.yaml          # Nginx Ingress + rate limiting
│       ├── hpa.yaml              # Auto-scale 2–10 pods on CPU/mem
│       ├── pdb.yaml              # PodDisruptionBudget (min 1 always up)
│       └── servicemonitor.yaml   # Prometheus scrape config
├── vapi/
│   ├── app.py                    # Vapi webhook handler
│   ├── requirements.txt
│   ├── Dockerfile
│   ├── tests/
│   │   └── test_vapi.py
│   └── k8s/
│       ├── namespace.yaml
│       ├── deployment.yaml
│       ├── service.yaml
│       └── ingress.yaml
├── jenkins/
│   ├── jenkins-pvc.yaml          # Azure Premium SSD 50Gi
│   ├── jenkins-values.yaml       # Helm values (plugins, JVM tuning, JCasC)
│   └── jenkins-servicemonitor.yaml
├── monitoring/
│   ├── monitoring-values.yaml    # kube-prometheus-stack Helm values
│   ├── alerts.yaml               # PrometheusRule — error rate, latency, restarts
│   └── grafana-dashboard-configmap.yaml  # 8-panel auto-provisioned dashboard
├── infra/
│   ├── setup-aks.sh              # One-shot: provision everything
│   ├── teardown.sh               # Destroy all Azure resources
│   └── update-image.sh           # Manual image rollout
├── Jenkinsfile                   # Multi-app CI/CD pipeline
└── README.md
```

---

## Prerequisites

| Tool | Version | Install |
|---|---|---|
| Azure CLI | ≥ 2.55 | [docs.microsoft.com](https://learn.microsoft.com/en-us/cli/azure/install-azure-cli) |
| kubectl | ≥ 1.29 | `az aks install-cli` |
| Helm | ≥ 3.14 | [helm.sh](https://helm.sh/docs/intro/install/) |
| Docker | ≥ 25 | [docker.com](https://docs.docker.com/get-docker/) |

---

## 🚀 One-Command Deploy

```bash
# 1. Login to Azure
az login

# 2. Run the setup script (provisions AKS + ACR + Jenkins + Prometheus + Grafana)
bash infra/setup-aks.sh
```

The script prints all URLs and credentials at the end.

---

## Step-by-Step (Manual)

### 1. Provision AKS + ACR

```bash
RESOURCE_GROUP="rg-jenkins-prod-central"
ACR_NAME="acrjenkinsctl7856"

az group create --name $RESOURCE_GROUP --location centralus
az acr create --name $ACR_NAME --resource-group $RESOURCE_GROUP --sku Standard --admin-enabled true
az aks create \
  --name aks-jenkins-prod \
  --resource-group $RESOURCE_GROUP \
  --node-count 2 --node-vm-size Standard_D2s_v3 \
  --enable-cluster-autoscaler --min-count 2 --max-count 6 \
  --attach-acr $ACR_NAME --generate-ssh-keys

az aks get-credentials --resource-group $RESOURCE_GROUP --name aks-jenkins-prod
```

### 2. Deploy Jenkins

```bash
kubectl create namespace jenkins
kubectl apply -f jenkins/jenkins-pvc.yaml

helm repo add jenkins https://charts.jenkins.io && helm repo update
helm upgrade --install jenkins jenkins/jenkins \
  -n jenkins -f jenkins/jenkins-values.yaml --wait --timeout 12m

# Get Jenkins URL
kubectl get svc jenkins -n jenkins
```

### 3. Deploy Prometheus + Grafana

```bash
kubectl create namespace monitoring

helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update

helm upgrade --install kube-prometheus-stack \
  prometheus-community/kube-prometheus-stack \
  -n monitoring -f monitoring/monitoring-values.yaml --wait --timeout 15m

# Get Grafana URL
kubectl get svc kube-prometheus-stack-grafana -n monitoring
```

### 4. Apply Monitoring Rules

```bash
kubectl apply -f jenkins/jenkins-servicemonitor.yaml
kubectl apply -f monitoring/alerts.yaml
kubectl apply -f monitoring/grafana-dashboard-configmap.yaml
```

### 5. Connect Jenkins to Git & ACR

In Jenkins UI (`http://<JENKINS-IP>:8080`):

1. **Credentials** → Add `acr-credentials` (Username + Password from ACR)
2. **Credentials** → Add `acr-login-server` (Secret text = `yourname.azurecr.io`)
3. **New Item** → Pipeline → SCM: Git → Script Path: `Jenkinsfile`

---

## CI/CD Pipeline Stages

```
Checkout → Lint (flake8) → Unit Tests (pytest + coverage) →
Build Docker Image → Trivy Security Scan →
Push to ACR → Deploy to AKS (main branch) → Smoke Test
```

Deployments to AKS are **zero-downtime rolling updates** with `maxUnavailable: 0`.

---

## Grafana Dashboards

| Dashboard | Import ID | Contents |
|---|---|---|
| Python App (custom) | auto-provisioned | Request rate, error rate, latency p50/p95/p99, CPU/mem |
| Kubernetes Cluster | 315 | Node/pod resource overview |
| Jenkins | 9964 | Build queue, executor usage |
| Node Exporter | 1860 | Host-level metrics |
| Pod Resources | 6417 | Per-pod CPU/memory |

Login: `admin / Grafana@Prod2024!`

---

## Alert Rules

| Alert | Threshold | Severity |
|---|---|---|
| HighHTTPErrorRate | > 5% 5xx for 2 min | critical |
| HighRequestLatency | p95 > 1s for 5 min | warning |
| AppDown | 0 available replicas | critical |
| PodRestarting | > 3 restarts/min | warning |
| HighCPUUsage | > 85% for 10 min | warning |
| HighMemoryUsage | > 85% for 10 min | warning |
| JenkinsBuildQueueHigh | > 10 queued jobs | warning |
| JenkinsDown | unreachable 2 min | critical |

---

## Useful Commands

```bash
# Watch all pods
kubectl get pods -A

# Tail Jenkins logs
kubectl logs -n jenkins -l app.kubernetes.io/component=jenkins-controller -f

# Tail Python app logs
kubectl logs -n python-app -l app=python-app -f

# Manual image rollout
bash infra/update-image.sh <BUILD_NUMBER>

# Check Prometheus targets
kubectl port-forward -n monitoring svc/kube-prometheus-stack-prometheus 9090:9090
# open http://localhost:9090/targets

# Destroy everything
bash infra/teardown.sh
```

---

## Security Notes

- Jenkins runs with a **non-root** security context
- Docker image built from **non-root user** (UID 1001)
- ACR password stored in **Jenkins credentials** (never in code)
- Production: replace admin passwords with **Azure Key Vault** references
- Trivy security scan runs on every image before push
