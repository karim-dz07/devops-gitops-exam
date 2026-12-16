#!/bin/bash
set -euo pipefail
export KUBECONFIG="$RUNNER_TEMP/devops15.yaml"
echo "KUBECONFIG=$KUBECONFIG" >> "$GITHUB_ENV"
cd "$RUNNER_TEMP"
curl -fsSL --retry 3 https://github.com/k3d-io/k3d/releases/download/v5.8.3/k3d-linux-amd64 -o k3d
echo 'dbaa79a76ace7f4ca230a1ff41dc7d8a5036a8ad0309e9c54f9bf3836dbe853e  k3d' | sha256sum -c
chmod +x k3d
curl -fsSL --retry 3 https://dl.k8s.io/release/v1.35.9/bin/linux/amd64/kubectl -o kubectl
echo "$(curl -fsSL --retry 3 https://dl.k8s.io/release/v1.35.9/bin/linux/amd64/kubectl.sha256)  kubectl" | sha256sum -c
chmod +x kubectl
export PATH="$RUNNER_TEMP:$PATH"
echo "$RUNNER_TEMP" >> "$GITHUB_PATH"
k3d cluster create devops15 --servers 1 --agents 0 --image rancher/k3s:v1.35.9-k3s1 --api-port 127.0.0.1:6550 --k3s-arg '--disable=traefik@server:0' --k3s-arg '--disable=servicelb@server:0' --wait --timeout 180s
k3d kubeconfig get devops15 > "$KUBECONFIG.new"
mv "$KUBECONFIG.new" "$KUBECONFIG"
kubectl config current-context
kubectl get nodes
docker pull nginx:1.31.10-alpine
k3d image import nginx:1.31.10-alpine -c devops15
curl -fsSL --retry 3 https://raw.githubusercontent.com/argoproj/argo-cd/v3.6.1/manifests/install.yaml -o argocd.yaml
kubectl create namespace argocd
kubectl apply -n argocd --server-side --force-conflicts -f argocd.yaml
kubectl wait --for=condition=Established crd/applications.argoproj.io --timeout=120s
# Shorten automatic reconciliation on the disposable runner.
kubectl -n argocd patch configmap argocd-cm --type merge -p '{"data":{"timeout.reconciliation":"25s","timeout.reconciliation.jitter":"5s"}}'
kubectl -n argocd rollout restart statefulset/argocd-application-controller deployment/argocd-repo-server
for obj in deployment/argocd-server deployment/argocd-repo-server statefulset/argocd-application-controller; do
 kubectl -n argocd rollout status "$obj" --timeout=300s
done
kubectl -n argocd get pods
