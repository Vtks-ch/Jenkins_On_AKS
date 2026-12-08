# Azure AKS Jenkins Deployment Guide

This guide provides step-by-step instructions to deploy a full DevOps stack (Jenkins, Prometheus, Grafana) on Azure Kubernetes Service (AKS).

## 📋 Prerequisites

- **Azure CLI**: [Install here](https://docs.microsoft.com/en-us/cli/azure/install-azure-cli)
- **Kubectl**: `az aks install-cli`
- **Helm**: [Install here](https://helm.sh/docs/intro/install/)
- **Azure Subscription**: Ensure you have owner or contributor access.

---

## 🚀 Deployment Steps

### 1. Infrastructure Provisioning
Run the setup script to provision the Resource Group, ACR, and AKS cluster.

```bash
# Login to Azure
az login

# Execute setup script
bash infra/setup-aks.sh
```

> [!IMPORTANT]
> The script uses `Standard_D2s_v3` for nodes in `centralus`. If you change the region, verify VM size availability.

### 2. Post-Deployment Configuration
After the script completes, it will output the LoadBalancer IPs for Jenkins and Grafana.

📖 **[Full Pipeline Setup Guide](PIPELINE_SETUP.md)** — Follow this for step-by-step Jenkins configuration.

#### Jenkins Setup:
1.  Access Jenkins at the provided URL (default port 8080).
2.  Login with: `admin` / `JenkinsAdmin@Prod2024!`
3.  **Add ACR Credentials**:
    - Go to **Manage Jenkins** → **Credentials** → **Global** → **Add Credentials**.
    - Kind: **Username with password**.
    - ID: `acr-credentials`.
    - Username: (Your ACR Name).
    - Password: (The ACR password printed by the script).
4.  **Add ACR Login Server**:
    - Add another credential.
    - Kind: **Secret text**.
    - ID: `acr-login-server`.
    - Secret: `youracr.azurecr.io`.

#### Monitoring (Grafana):
1.  Access Grafana at the provided URL (port 80).
2.  Login with: `admin` / `Grafana@Prod2024!`
3.  Explore the "Production" folder for pre-configured dashboards (Jenkins Performance, K8s Cluster).

---

## 🛠️ Components

| Component | Port | Description |
| :--- | :--- | :--- |
| **Jenkins** | 8080 | CI/CD Controller with K8s cloud auto-scaling agents. |
| **ACR** | 443 | Private Docker registry for application images. |
| **Prometheus** | 9090 | Metrics collection for Jenkins and App. |
| **Grafana** | 80 | Visualization dashboard with pre-loaded templates. |

---

## ❓ Troubleshooting

- **Namespace not found**: Ensure namespaces `jenkins`, `monitoring`, and `python-app` exist (`kubectl get ns`).
- **Pending LoadBalancer**: It can take 2-3 minutes for Azure to assign public IPs. Run `kubectl get svc -A`.
- **Jenkins Plugins**: If plugins fail to install, check internet connectivity from the cluster or restart the Jenkins pod.

---

## 🧹 Cleanup
To tear down all resources and avoid costs:

```bash
bash infra/teardown.sh
```
