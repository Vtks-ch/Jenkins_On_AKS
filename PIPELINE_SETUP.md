---

## 🛠️ Step 1.5: Configure GitHub Access (Private Repos)
If your repository is **private**, you cannot use your normal GitHub password. You must use a **Personal Access Token (PAT)**.

### A. Generate GitHub PAT
1.  In GitHub, go to **Settings** (click your profile photo).
2.  Click **Developer settings** (bottom of left sidebar).
3.  Click **Personal access tokens** → **Tokens (classic)**.
4.  Click **Generate new token** → **Generate new token (classic)**.
5.  **Note**: Enter `Jenkins-AKS-Token`.
6.  **Scopes**: Select `repo` (this gives access to private repositories).
7.  **Generate**: Click **Generate token** at the bottom.
8.  ⚠️ **Copy the token now!** You won't see it again.

### B. Add to Jenkins
1.  In the "Add Credentials" modal you see in Jenkins:
    - **Kind**: `Username with password`
    - **Username**: Enter your GitHub username.
    - **Password**: Paste the **GitHub PAT** (Token) you just generated.
    - **ID**: `github-credentials`
    - **Description**: `GitHub Access Token`
2.  Click **Create** (or **Next**).

---

## 🚀 Step 2: Create the Pipeline

1.  **New Item**: On the Jenkins dashboard, click **New Item** in the left sidebar.
2.  **Name & Type**:
    - Enter `python-app-pipeline` as the name.
    - Select **Pipeline**.
    - Click **OK**.
3.  **General Tab**: (Optional) Add a description like `CI/CD for Python App on AKS`.
4.  **Pipeline Definition**: Scroll down to the **Pipeline** section.
    - **Definition**: Select `Pipeline script from SCM`.
    - **SCM**: Select `Git`.
    - **Repository URL**: Paste the URL of your Git repository.
    - **Credentials**: If your repository is private, click **Add** to add your Git platform credentials (SSH key or PAT).
    - **Branch Specifier**: Set this to `*/main` (or whichever branch contains your `Jenkinsfile`).
    - **Script Path**: Ensure this is set to `Jenkinsfile` (this points to the file in your repo's root).
5.  **Save**: Click the **Save** button at the bottom.

---

## 🏃 Step 3: Run the Build

1.  **Build Now**: On the pipeline page, click **Build Now** in the left sidebar.
2.  **Monitor Progress**:
    - You will see a new build appear in the **Build History**.
    - Click on the build number (e.g., `#1`) → **Console Output** to watch the logs in real-time.
3.  **Stages to Watch**:
    - **Checkout**: Pulls your latest code.
    - **Lint & Unit Tests**: Validates the Python code.
    - **Build Image**: Creates the Docker image using DinD.
    - **Push to ACR**: Uploads the image to Azure.
    - **Deploy to AKS**: Applies Kubernetes manifests to the `python-app` namespace.

---

## ✅ Step 4: Verify Deployment

Once the build is successful:

1.  **Check Pods**:
    ```bash
    kubectl get pods -n python-app
    ```
2.  **Check Service**:
    ```bash
    kubectl get svc -n python-app
    ```
3.  **Access the App**: Use the `EXTERNAL-IP` from the service output to view your running application in the browser.

---

### 💡 Pro-Tips
- **Auto-Trigger**: In the pipeline configuration, enable **GitHub hook trigger for GITScm polling** to automatically build whenever you push code.
- **Failures**: If any stage fails, check the **Console Output**. Common issues include incorrect credential IDs or lack of permissions on the AKS cluster.
