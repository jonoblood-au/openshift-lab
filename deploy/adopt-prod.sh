#!/usr/bin/env bash
# One-time transition from Fleet v7. Without --apply this only previews.
set -euo pipefail
umask 077
export HELM_DRIVER=configmap
app=fleet-api-prod
ns=jono-blood-dev
revision=2811e9689f8d3ebfeb87d462fd0904a4350c00f5
chart=${CHART_DIR:?}
work=$(mktemp -d)
trap 'rm -f "$work"/{before.json,after.json,values.json,preview}; rmdir "$work"' EXIT
export KUBECONFIG=${KUBECONFIG:?}
[[ "$APP" == "$app" && "$NS" == "$ns" && "$URL" == https://fleet-api-prod-jono-blood-dev.apps.rm1.0a51.p1.openshiftapps.com ]]
[[ "$(kubectl config view --minify -o jsonpath='{.clusters[0].cluster.server}')" == https://api.rm1.0a51.p1.openshiftapps.com:6443 ]]
k() { kubectl -n "$ns" --request-timeout=20s "$@"; }
snapshot() {
  k get deployment/$app service/$app route.route.openshift.io/$app -o json > "$1"
  # Exact UIDs and complete specs reviewed during the Fleet v7 preflight.
  fingerprint=$(jq -cS '[.items[]|{kind,uid:.metadata.uid,spec}] | sort_by(.kind)' "$1" | sha256sum)
  [[ "${fingerprint%% *}" == f730e9bbcd7e18c22ea4594fbf26ea53c8c6d4a63a33945d325409150f16e93f ]] ||
    { echo "Unexpected resource identity or spec. Review live state."; exit 1; }
  jq -e 'all(.items[]; .metadata.deletionTimestamp == null and ((.metadata.ownerReferences // [])|length)==0)
    and any(.items[]; .kind=="Deployment" and .status.readyReplicas==1 and .status.updatedReplicas==1
    and .status.observedGeneration>=.metadata.generation)' "$1" >/dev/null
}
smoke() {
  curl -fsS --max-time 10 "$URL/healthz" | jq -e '.status=="ok"' >/dev/null
  curl -fsS --max-time 10 "$URL/" | jq -e --arg rev "$revision" '.revision==$rev and .message=="Hello from Fleet v7 (Prod)"'
}
helm list -n "$ns" --filter '^fleet-api-prod$' -o json | jq -e 'length==0'
snapshot "$work/before.json"
jq -e 'all(.items[]; .metadata.annotations["meta.helm.sh/release-name"]==null
  and .metadata.annotations["meta.helm.sh/release-namespace"]==null
  and .metadata.labels["app.kubernetes.io/managed-by"]==null)' "$work/before.json"
jq '(.items[]|select(.kind=="Deployment")) as $d |
    ($d.spec.template.spec.containers[0].image|split("@")) as $image |
    {image:{repository:$image[0],digest:$image[1]},route:{host:(.items[]|select(.kind=="Route")|.spec.host)},
     changeCause:$d.metadata.annotations["kubernetes.io/change-cause"]}' "$work/before.json" > "$work/values.json"
values=(-f deploy/values-prod.yaml -f "$work/values.json")
helm lint --strict "$chart" "${values[@]}"
args=("$app" "$chart" -n "$ns" "${values[@]}" --take-ownership --server-side=false)
helm install "${args[@]}" --dry-run=server > "$work/preview"
smoke
echo "Fleet v7 adoption preview passed"
[[ ${1:-} == --apply ]] || exit 0
[[ ${GITHUB_ACTIONS:-} == true && ${GITHUB_REF:-} == refs/heads/main && ${GITHUB_EVENT_NAME:-} == workflow_dispatch ]]
# No automatic cleanup: an uninstall would delete the adopted resources.
helm install "${args[@]}" --wait=hookOnly --timeout 180s
snapshot "$work/after.json"
jq -e --arg app "$app" --arg ns "$ns" 'all(.items[];
  .metadata.labels["app.kubernetes.io/managed-by"]=="Helm" and
  .metadata.annotations["meta.helm.sh/release-name"]==$app and
  .metadata.annotations["meta.helm.sh/release-namespace"]==$ns)' "$work/after.json"
helm history "$app" -n "$ns" -o json | jq -e 'length==1 and .[0].status=="deployed" and (.[0].revision|tonumber)==1'
smoke
echo "Fleet v7 PROD adopted at revision 1. All three UIDs and specs preserved." >> "$GITHUB_STEP_SUMMARY"
