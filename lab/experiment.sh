#!/bin/bash
set -euo pipefail
n=${1:-15}
ns=devops-demo
app=demo-web
if [[ $n == 16 ]]; then ns=devops16; app=exam-web; fi
cd main
git config user.name 'github-actions[bot]'
git config user.email '41898282+github-actions[bot]@users.noreply.github.com'
k() { kubectl -n "$ns" "$@"; }
state() {
 kubectl -n argocd get application "$app" -o custom-columns=NAME:.metadata.name,SYNC:.status.sync.status,HEALTH:.status.health.status,SHA:.status.sync.revision
}
wait_git() {
 local sha s
 sha=$(git rev-parse HEAD)
 for step in {1..64}; do
  s=$(state | tail -1)
  if [[ $s == *"$sha"* && $s == *Synced* && ( ${1:-ok} == bad || $s == *Healthy* ) ]]; then
   state
   return
  fi
  sleep 5
 done
 state
 kubectl -n argocd get application "$app" -o jsonpath='{.status.conditions}'
 return 1
}
publish() {
 git add k8s argocd
 git commit -m "$1"
 git push origin HEAD:main
 git rev-parse HEAD
}
verify() {
 k rollout status deployment/demo-web --timeout=150s
 k get deploy,rs,pods,svc
 k get endpointslice -l kubernetes.io/service-name=demo-web
 k exec deployment/demo-web -- wget -qO- http://demo-web/
 sleep 8
 target=$(k get pods -l app=demo-web --field-selector=status.phase=Running --sort-by=.metadata.creationTimestamp -o name | tail -1)
 k port-forward --address 127.0.0.1 "$target" 18081:80 &
 pid=$!
 sleep 2
 curl --retry 4 --retry-all-errors -fsS http://127.0.0.1:18081/
 kill "$pid" || true
}
if [[ ! -d k8s ]]; then
 cp -r "../tools/lab/git$n/." .
fi
if [[ $n == 16 && -z $(git ls-files k8s) ]]; then publish 'feat: define exam web and automated sync'; fi
kubectl create namespace "$ns"
k apply --dry-run=server -f k8s/
if [[ $n == 15 ]]; then
 k apply -f k8s/
 verify
 if [[ -z $(git ls-files k8s) ]]; then publish 'feat: define demo deployment, service and GitOps application'; fi
fi
echo "INITIAL $(git rev-parse HEAD)"
kubectl apply -f argocd/application.yml
wait_git
verify
kubectl -n argocd get application "$app" -o 'jsonpath={range .status.resources[*]}{.kind}{" "}{.name}{" "}{.status}{"\n"}{end}'
if [[ $n == 16 ]]; then
 sleep 88
 python ../tools/lab/dashboard.py before
 sed -i 's/replicas: 1/replicas: 2/;s/"1.0.0"/"1.2.0-Dzhumagulov"/' k8s/deployment.yml
else
 sed -i 's/"1.0.0"/"1.1.0"/' k8s/deployment.yml
fi
if ! git diff --quiet; then publish 'feat: release the new web version';fi
echo "RELEASE $(git rev-parse HEAD)"
wait_git
verify
if [[ $n == 16 ]]; then
 sleep 95
 python ../tools/lab/dashboard.py after
fi
echo SELF-HEAL
k scale deployment/demo-web --replicas=1
for step in {1..30}; do
 ready=$(k get deployment demo-web --no-headers)
 echo "$ready"
 if [[ $ready == *2/2* ]]; then break; fi
 sleep 2
done
[[ $ready == *2/2* ]]
wait_git
git rev-parse HEAD
verify
if [[ $n == 15 ]]; then
 sed -i 's/nginx:1.31.10-alpine/nginx:devops-nonexistent-15/' k8s/deployment.yml
 publish 'test: reproduce an unavailable image during rolling update'
 echo "INCIDENT $(git rev-parse HEAD)"
 wait_git bad
 sleep 30
 state
 k get pods
 k get events --sort-by=.lastTimestamp | grep -E 'Failed|Pull|BackOff' |tail -8 || true
 k exec deployment/demo-web -- wget -qO- http://demo-web/ || true
 git revert --no-edit HEAD
 git push origin HEAD:main
 echo "REVERT $(git rev-parse HEAD)"
 wait_git
 verify
fi
