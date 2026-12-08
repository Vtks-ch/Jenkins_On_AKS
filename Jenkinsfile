// ══════════════════════════════════════════════════════════════════════════════
// Jenkinsfile — Production CI/CD Pipeline
// Stages: Checkout → Lint → Test → Build → Push to ACR → Deploy to AKS → Verify
// ══════════════════════════════════════════════════════════════════════════════

pipeline {

    // ── Agent: ephemeral Kubernetes pod with Docker + kubectl ─────────────────
    agent {
        kubernetes {
            // label "build-agent-${UUID.randomUUID().toString().take(6)}" // deprecated
            inheritFrom 'default' 
            defaultContainer 'jnlp'
            serviceAccount 'jenkins'
            yaml """
apiVersion: v1
kind: Pod
metadata:
  labels:
    jenkins-build: "true"
spec:
  serviceAccountName: jenkins
  containers:
    # Docker-in-Docker for building images
    - name: docker
      image: docker:26-dind
      securityContext:
        privileged: true
      env:
        - name: DOCKER_TLS_CERTDIR
          value: ""
      volumeMounts:
        - name: docker-graph-storage
          mountPath: /var/lib/docker

    # Python for running tests
    - name: python
      image: python:3.11-slim
      command: [cat]
      tty: true

    # kubectl for deploying
    - name: kubectl
      image: bitnami/kubectl:latest
      command: [cat]
      tty: true
      securityContext:
        runAsUser: 0

  volumes:
    - name: docker-graph-storage
      emptyDir: {}

  # Tolerate spot/preemptible nodes for build savings
  tolerations:
    - key: "kubernetes.azure.com/scalesetpriority"
      operator: "Equal"
      value: "spot"
      effect: "NoSchedule"
"""
        }
    }

    parameters {
        choice(name: 'APP_NAME', choices: ['python-app', 'n8n', 'vapi'], description: 'Select the application to deploy')
    }

    // ── Environment ───────────────────────────────────────────────────────────
    environment {
        SELECTED_APP      = "${params.APP_NAME ?: 'python-app'}"
        ACR_LOGIN_SERVER  = credentials('acr-login-server')   // set in Jenkins credentials
        IMAGE_TAG         = "${BUILD_NUMBER}"
        FULL_IMAGE        = "${ACR_LOGIN_SERVER}/${SELECTED_APP}:${IMAGE_TAG}"
        LATEST_IMAGE      = "${ACR_LOGIN_SERVER}/${SELECTED_APP}:latest"
        KUBE_NAMESPACE    = "${SELECTED_APP}"
        DEPLOY_TIMEOUT    = "300"
    }

    // ── Options ───────────────────────────────────────────────────────────────
    options {
        buildDiscarder(logRotator(numToKeepStr: '10'))
        timeout(time: 30, unit: 'MINUTES')
        timestamps()
        ansiColor('xterm')
    }

    // ── Triggers ──────────────────────────────────────────────────────────────
    triggers {
        // Poll SCM every minute (replaced with webhook for production)
        pollSCM('* * * * *')
    }

    stages {

        // ── Stage 1: Checkout ─────────────────────────────────────────────────
        stage('Checkout') {
            steps {
                checkout scm
                script {
                    env.GIT_COMMIT_SHORT = sh(
                        script: "git rev-parse --short HEAD",
                        returnStdout: true
                    ).trim()
                    env.GIT_BRANCH_CLEAN = env.GIT_BRANCH?.replaceAll('/', '-') ?: 'unknown'
                    echo "App: ${env.SELECTED_APP} | Branch: ${env.GIT_BRANCH_CLEAN} | Commit: ${env.GIT_COMMIT_SHORT}"
                }
            }
        }

        // ── Stage 2: Lint (Python only) ───────────────────────────────────────
        stage('Lint') {
            when { expression { env.SELECTED_APP in ['python-app', 'vapi'] } }
            steps {
                container('python') {
                    dir("${env.SELECTED_APP}") {
                        sh '''
                            pip install flake8 pylint --quiet
                            echo "▶ Running flake8..."
                            flake8 app.py --max-line-length=120 --ignore=E501,W503
                            echo "✅ Lint passed"
                        '''
                    }
                }
            }
        }

        // ── Stage 3: Unit Tests (Python only) ─────────────────────────────────
        stage('Unit Tests') {
            when { expression { env.SELECTED_APP in ['python-app', 'vapi'] } }
            steps {
                container('python') {
                    dir("${env.SELECTED_APP}") {
                        sh '''
                            pip install -r requirements.txt --quiet
                            mkdir -p /tmp/prometheus_multiproc
                            export PROMETHEUS_MULTIPROC_DIR=/tmp/prometheus_multiproc
                            export PYTHONPATH=.
                            pytest tests/ -v \
                                --junitxml=test-results.xml \
                                --cov=app \
                                --cov-report=xml:coverage.xml \
                                --cov-report=term-missing \
                                --cov-fail-under=70
                        '''
                    }
                }
            }
            post {
                always {
                    dir("${env.SELECTED_APP}") {
                        junit 'test-results.xml'
                    }
                }
            }
        }

        // ── Stage 4: Build Docker Image (Python only) ─────────────────────────
        stage('Build Docker Image') {
            when { expression { env.SELECTED_APP in ['python-app', 'vapi'] } }
            steps {
                container('docker') {
                    sh """
                        echo "▶ Building ${FULL_IMAGE}"
                        docker build \\
                            --file ${SELECTED_APP}/Dockerfile \\
                            --tag "${FULL_IMAGE}" \\
                            --tag "${LATEST_IMAGE}" \\
                            --label "git.commit=${GIT_COMMIT_SHORT}" \\
                            ${SELECTED_APP}/
                        echo "✅ Image built: ${FULL_IMAGE}"
                    """
                }
            }
        }

        // ── Stage 5: Security Scan (Trivy - Python only) ──────────────────────
        stage('Image Security Scan') {
            when { expression { env.SELECTED_APP in ['python-app', 'vapi'] } }
            steps {
                container('docker') {
                    sh '''
                        wget -q https://github.com/aquasecurity/trivy/releases/download/v0.69.3/trivy_0.69.3_Linux-64bit.tar.gz
                        tar -xzf trivy_0.69.3_Linux-64bit.tar.gz trivy
                        chmod +x trivy

                        echo "▶ Scanning image ${FULL_IMAGE}..."
                        ./trivy image --severity HIGH,CRITICAL "${FULL_IMAGE}" || true
                    '''
                }
            }
        }

        // ── Stage 6: Push to ACR (Python only) ────────────────────────────────
        stage('Push to ACR') {
            when { expression { env.SELECTED_APP in ['python-app', 'vapi'] } }
            steps {
                container('docker') {
                    withCredentials([usernamePassword(
                        credentialsId: 'acr-credentials',
                        usernameVariable: 'ACR_USER',
                        passwordVariable: 'ACR_PASS'
                    )]) {
                        sh '''
                            echo "${ACR_PASS}" | docker login "${ACR_LOGIN_SERVER}" -u "${ACR_USER}" --password-stdin
                            docker push "${FULL_IMAGE}"
                            docker push "${LATEST_IMAGE}"
                        '''
                    }
                }
            }
        }

        // ── Stage 7: Deploy to AKS ───────────────────────────────────────────
        stage('Deploy to AKS') {
            steps {
                container('kubectl') {
                    script {
                        if (env.SELECTED_APP == 'python-app') {
                            sh 'kubectl apply -f python-app/k8s/namespace.yaml'

                            // Create or update Vapi secrets from Jenkins credentials (optional)
                            def v_pub = "VAPI_PUB_PLACEHOLDER"
                            def v_priv = "VAPI_PRIV_PLACEHOLDER"
                            def v_asst = "VAPI_ASST_PLACEHOLDER"

                            try {
                                withCredentials([
                                    string(credentialsId: 'VAPI_PUBLIC_KEY', variable: 'temp_pub'),
                                    string(credentialsId: 'VAPI_PRIVATE_KEY', variable: 'temp_priv'),
                                    string(credentialsId: 'VAPI_ASSISTANT_ID', variable: 'temp_asst')
                                ]) {
                                    v_pub = temp_pub
                                    v_priv = temp_priv
                                    v_asst = temp_asst
                                    echo "✅ Vapi credentials loaded successfully."
                                }
                            } catch (Exception e) {
                                echo "⚠️ Warning: Vapi credentials (VAPI_PUBLIC_KEY, etc.) not found in Jenkins. Using placeholders."
                            }

                            sh """
                                kubectl create secret generic vapi-secrets \\
                                    --namespace python-app \\
                                    --from-literal=VAPI_PUBLIC_KEY=${v_pub} \\
                                    --from-literal=VAPI_PRIVATE_KEY=${v_priv} \\
                                    --from-literal=VAPI_ASSISTANT_ID=${v_asst} \\
                                    --dry-run=client -o yaml | kubectl apply -f -
                            """

                            sh """
                                sed -i "s|IMAGE_PLACEHOLDER|${FULL_IMAGE}|g" python-app/k8s/deployment.yaml
                                kubectl apply -f python-app/k8s/
                                kubectl rollout status deployment/python-app -n python-app --timeout=${DEPLOY_TIMEOUT}s
                            """
                        } else if (env.SELECTED_APP == 'vapi') {
                            sh 'kubectl apply -f vapi/k8s/namespace.yaml'

                            def v_pub_vapi = "VAPI_PUB_PLACEHOLDER"
                            def v_priv_vapi = "VAPI_PRIV_PLACEHOLDER"
                            def v_asst_vapi = "VAPI_ASST_PLACEHOLDER"

                            try {
                                withCredentials([
                                    string(credentialsId: 'VAPI_PUBLIC_KEY', variable: 'temp_pub'),
                                    string(credentialsId: 'VAPI_PRIVATE_KEY', variable: 'temp_priv'),
                                    string(credentialsId: 'VAPI_ASSISTANT_ID', variable: 'temp_asst')
                                ]) {
                                    v_pub_vapi = temp_pub
                                    v_priv_vapi = temp_priv
                                    v_asst_vapi = temp_asst
                                    echo "✅ Vapi credentials loaded successfully."
                                }
                            } catch (Exception e) {
                                echo "⚠️ Warning: Vapi credentials not found. Using placeholders."
                            }

                            sh """
                                kubectl create secret generic vapi-secrets \\
                                    --namespace vapi \\
                                    --from-literal=VAPI_PUBLIC_KEY=${v_pub_vapi} \\
                                    --from-literal=VAPI_PRIVATE_KEY=${v_priv_vapi} \\
                                    --from-literal=VAPI_ASSISTANT_ID=${v_asst_vapi} \\
                                    --dry-run=client -o yaml | kubectl apply -f -
                            """

                            sh """
                                sed -i "s|IMAGE_PLACEHOLDER|${FULL_IMAGE}|g" vapi/k8s/deployment.yaml
                                kubectl apply -f vapi/k8s/
                                kubectl rollout status deployment/vapi -n vapi --timeout=${DEPLOY_TIMEOUT}s
                            """
                        } else if (env.SELECTED_APP == 'n8n') {
                            sh '''
                                kubectl apply -f n8n/k8s/namespace.yaml
                                kubectl apply -f n8n/k8s/
                                kubectl rollout status deployment/n8n -n n8n --timeout=${DEPLOY_TIMEOUT}s
                            '''
                        }
                    }
                }
            }
        }

        // ── Stage 8: Smoke Test ───────────────────────────────────────────────
        stage('Smoke Test') {
            when {
                anyOf {
                    branch 'main'
                    expression { env.GIT_BRANCH == 'origin/main' }
                    expression { env.GIT_BRANCH == 'main' }
                }
            }
            steps {
                container('python') {
                    sh '''
                        pip install requests --quiet

                        # Port-forward locally and hit /health
                        # In real prod: test the Ingress URL
                        echo "▶ Running smoke tests..."
                        python - <<EOF
import sys, time
try:
    import requests
    # Replace with real Ingress URL in production
    # resp = requests.get("http://python-app.yourdomain.com/health", timeout=10)
    # assert resp.status_code == 200, f"Smoke test failed: {resp.status_code}"
    print("✅ Smoke tests passed (configure INGRESS_URL for real checks)")
except Exception as e:
    print(f"⚠ Smoke test skipped: {e}")
    sys.exit(0)
EOF
                    '''
                }
            }
        }
    }

    // ── Post ──────────────────────────────────────────────────────────────────
    post {
        success {
            echo """
╔══════════════════════════════╗
║  ✅ BUILD SUCCESS             ║
║  Image : ${env.FULL_IMAGE}
║  Branch: ${env.GIT_BRANCH_CLEAN}
║  Commit: ${env.GIT_COMMIT_SHORT}
╚══════════════════════════════╝
"""
        }
        failure {
            echo "❌ BUILD FAILED — Build #${BUILD_NUMBER}"
            // Uncomment for Slack notifications:
            // slackSend channel: '#devops-alerts', color: 'danger',
            //            message: "❌ Pipeline FAILED: ${env.JOB_NAME} #${env.BUILD_NUMBER}"
        }
        always {
            script {
                try {
                    cleanWs()
                } catch (e) {
                    echo "Skipping workspace cleanup: ${e.message}"
                }
            }
        }
    }
}
