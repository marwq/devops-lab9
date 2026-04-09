#!/bin/bash
set -euo pipefail

REPO_URL="${REPO_URL:-https://github.com/marwq/devops-lab9.git}"
REPO_BRANCH="${REPO_BRANCH:-main}"

echo "================================================"
echo "  Lab9 GitOps Setup - Single Button Deployment"
echo "================================================"

# ---- 1. Check prerequisites ----
echo ""
echo "[1/7] Checking prerequisites..."
for cmd in kubectl helm kubeseal; do
  if ! command -v "$cmd" &> /dev/null; then
    echo "WARNING: $cmd not found. Install it if needed."
  else
    echo "  OK: $cmd"
  fi
done

# ---- 2. Verify cluster is running ----
echo ""
echo "[2/7] Verifying cluster..."
kubectl cluster-info || { echo "ERROR: Cluster not reachable. Run minikube start first."; exit 1; }

# ---- 3. Build Flask app image in minikube ----
echo ""
echo "[3/7] Building Flask app image and loading into minikube..."
docker build -t flask-app:latest ./app/
minikube image load flask-app:latest
echo "  Image loaded into minikube successfully."

# ---- 4. Install ArgoCD ----
echo ""
echo "[4/7] Installing ArgoCD..."
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -n argocd --server-side=true --force-conflicts -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml
echo "  Waiting for ArgoCD server to be ready..."
kubectl rollout status deployment argocd-server -n argocd --timeout=300s

# ---- 5. Apply ArgoCD project ----
echo ""
echo "[5/7] Creating ArgoCD project..."
kubectl apply -f argocd/projects/lab9-project.yaml

# ---- 6. Seal secrets ----
echo ""
echo "[6/7] Creating sealed secrets..."

# Wait for sealed-secrets controller before sealing
# First apply sealed-secrets app manually so controller is available
sed "s|https://github.com/OWNER/devops2-lab9.git|${REPO_URL}|g" argocd/apps/sealed-secrets.yaml | kubectl apply -f -
echo "  Waiting for sealed-secrets controller..."
sleep 30
kubectl rollout status deployment sealed-secrets -n kube-system --timeout=300s 2>/dev/null || \
kubectl rollout status deployment sealed-secrets-controller -n kube-system --timeout=300s 2>/dev/null || true
sleep 10

# Create and seal the actual secrets
for NS in lab8 helm-app; do
  kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -

  kubectl create secret generic db-secret \
    --namespace="$NS" \
    --from-literal=DB_NAME=appdb \
    --from-literal=DB_USER=appuser \
    --from-literal=DB_PASSWORD=apppass \
    --from-literal=POSTGRES_DB=appdb \
    --from-literal=POSTGRES_USER=appuser \
    --from-literal=POSTGRES_PASSWORD=apppass \
    --dry-run=client -o yaml | \
    kubeseal --format yaml --controller-name=sealed-secrets --controller-namespace=kube-system \
    > "sealed-secrets/db-secret-${NS}.yaml" 2>/dev/null || {
      echo "  kubeseal not available, applying plain secrets as fallback..."
      kubectl create secret generic db-secret \
        --namespace="$NS" \
        --from-literal=DB_NAME=appdb \
        --from-literal=DB_USER=appuser \
        --from-literal=DB_PASSWORD=apppass \
        --from-literal=POSTGRES_DB=appdb \
        --from-literal=POSTGRES_USER=appuser \
        --from-literal=POSTGRES_PASSWORD=apppass \
        --dry-run=client -o yaml | kubectl apply -f -
    }
done

# Apply sealed secrets if they were generated
if command -v kubeseal &> /dev/null; then
  kubectl apply -f sealed-secrets/
fi

# ---- 7. Deploy App-of-Apps ----
echo ""
echo "[7/7] Deploying App-of-Apps (root application)..."

# Update repo URL in all ArgoCD app manifests
for f in argocd/root-app.yaml argocd/apps/kustomize-app.yaml argocd/apps/helm-app.yaml argocd/apps/sealed-secrets-resources.yaml; do
  sed -i.bak "s|https://github.com/OWNER/devops2-lab9.git|${REPO_URL}|g" "$f"
  rm -f "${f}.bak"
done

kubectl apply -f argocd/root-app.yaml

# ---- Done ----
echo ""
echo "================================================"
echo "  Setup complete!"
echo "================================================"
echo ""
echo "ArgoCD UI:"
echo "  kubectl port-forward svc/argocd-server -n argocd 8080:443"
echo ""
echo "ArgoCD admin password:"
echo "  kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d && echo"
echo ""
echo "Apps deployed via App-of-Apps:"
echo "  - ingress-nginx    (ingress controller)"
echo "  - sealed-secrets   (secrets management)"
echo "  - kustomize-app    (kustomize overlay)"
echo "  - helm-app         (helm chart)"
echo ""
echo "Check status: kubectl get applications -n argocd"
