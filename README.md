# Fleet API · OpenShift Helm lab

Fleet runs in two existing Helm releases in the Red Hat Developer Sandbox project `jono-blood-dev`. The [v8 delivery run](https://github.com/jonoblood-au/openshift-lab/actions/runs/51519628480) promoted one image through DEV and simulated PROD. Both releases moved from Fleet v7 at Helm revision 1 to v8 at revision 2.

| GitHub environment | Helm release and Route | Values | Service account |
|---|---|---|---|
| dev | fleet-api | [DEV](deploy/values-dev.yaml) | fleet-deployer |
| prod | fleet-api-prod | [PROD](deploy/values-prod.yaml) | fleet-deployer-prod |

## What triggers delivery?

[The caller](.github/workflows/delivery.yml) pins [platform workflow v2.0.0](https://github.com/jonoblood-au/platform-workflows/blob/9ebfa916413b07fe1fe3381165b37aed382f2a8a/.github/workflows/helm-delivery.yml). The platform owns the chart, build, rollout and verification steps. Fleet supplies the application and environment values.

| Event | Result |
|---|---|
| Pull request targeting main | Compile Python, lint and render both environments. No publication. |
| Push to main touching `app/**`, `deploy/values-*.yaml` or `.github/workflows/delivery.yml` | Validate, build and smoke-test once, publish to GHCR, upgrade DEV and wait for PROD approval. |
| Push changing only documentation, archived files or RBAC | No delivery. RBAC changes require separate provisioning. |
| Manual dispatch on main | Starts the full release sequence even without a matching path change. |

Review the commit and DEV result before approving **prod** in GitHub Actions. PROD receives the same digest. A documentation commit may move the tip of main ahead of the Git revision reported by the running app.

## Inspect the lab in Fish

Use a private OpenShift login. Check the project and server before running commands. Select ConfigMap storage in each new shell so Helm can find the release history.

```fish
oc whoami
oc whoami --show-server
oc project -q
set -gx HELM_DRIVER configmap
set ns jono-blood-dev
helm list -n $ns
for app in fleet-api fleet-api-prod
    helm history $app -n $ns
    helm get values $app -n $ns -o json | jq -r .image.digest
    oc rollout status deployment/$app -n $ns --timeout=60s
    set host (oc get route/$app -n $ns -o jsonpath='{.spec.host}')
    curl -fsS --max-time 10 "https://$host/healthz" | jq .
    curl -fsS --max-time 10 "https://$host/" | jq .
end
```

Expect a healthy response, the correct `(Dev)` or `(Prod)` suffix and the Git SHA of the deployed build. During promotion the two releases can legitimately differ.

## Credentials and permissions

Each GitHub environment owns its own short-lived `OCP_TOKEN` secret and four variables, `OCP_SERVER`, `OCP_NAMESPACE`, `OCP_DEPLOYMENT` and `OCP_URL`. Keep the required reviewer and main branch restriction on prod. Never commit tokens or put credentials in Helm values.

- [DEV bootstrap](platform/access.yaml) and [PROD bootstrap](platform/access-prod.yaml) define service accounts and named Deployment permissions. The namespace placeholder is for initial provisioning.
- [DEV Helm permissions](platform/helm-access-dev.yaml) and [PROD Helm permissions](platform/helm-access-prod.yaml) cover the named Service, Route and release records. Review access before revision 6. Rollbacks also consume revisions.
- Both identities can list and create ConfigMaps throughout the shared namespace. Each can see the other release's data and create future record names. Use separate namespaces for isolation.

## DEV rollback and recovery · 24 December 2026

Both environments finished on Fleet v8 at Git commit `40b7889` with the same image digest. Helm tracks history separately for each release, so the revision numbers differ.

| Checkpoint | DEV (`fleet-api`) | PROD (`fleet-api-prod`) |
|---|---|---|
| Before the exercise | v8 · revision 2 | v8 · revision 2 |
| Restore DEV from revision 1 | v7 · revision 3 | v8 · revision 2 |
| Recover DEV from revision 2 | v8 · revision 4 | v8 · revision 2 |

Each rollback copied a saved release into a new revision. The original images were reused without a rebuild. Both routes passed health, environment and Git revision checks at each step. For v7 the expected commit was `2811e96`. For v8 it was `40b7889`.

### Inspect saved versions without changing the cluster

```fish
set -gx HELM_DRIVER configmap
set ns jono-blood-dev
helm history fleet-api -n $ns
for rev in 1 2 3 4
    helm get values fleet-api -n $ns --revision $rev -o json | jq -r --arg rev "$rev" '[$rev, .image.digest, .changeCause] | @tsv'
end
```

### Commands used for this exercise

These are historical DEV commands. **Do not replay the pair with the current permissions.** DEV is at revision 4 and the lab deployer can update records only through revision 5. Review the RBAC rules and the workflow revision guard before another two-step exercise.

We checked for active deliveries and reviewed the saved values before each change. The first two commands previewed and restored v7.

```fish
helm rollback fleet-api 1 -n $ns --server-side=false --dry-run=server --timeout 180s
helm rollback fleet-api 1 -n $ns --server-side=false --wait --timeout 180s
```

After verifying DEV served v7 and PROD still served v8, we used the saved v8 revision to recover DEV.

```fish
helm rollback fleet-api 2 -n $ns --server-side=false --dry-run=server --timeout 180s
helm rollback fleet-api 2 -n $ns --server-side=false --wait --timeout 180s
```

The number after `fleet-api` selects a saved revision. The server preview leaves history unchanged. The live command waits up to three minutes for readiness. Use the inspection commands above to verify the live Route, image digest and revision after each change. Keep PROD changes behind GitHub approval.

## Recovery and historical files

Use Helm history to investigate a failed release. Check the target revision and digest before a controlled rollback. Keep PROD changes behind reviewer approval. Direct image patches or `oc rollout undo` leave Helm history out of sync.

[Pre-Helm manifests](archive/pre-helm/) are historical examples only. Do not apply them to the managed resources. The [one-time adoption run](https://github.com/jonoblood-au/openshift-lab/actions/runs/51519120493) is complete. Its [workflow and script](https://github.com/jonoblood-au/openshift-lab/tree/e4f2a9c2862812d8d291973484ce51e5f761771b) remain in Git history. A fresh sandbox needs a separately provisioned release before the upgrade workflow can run. Uninstalling an adopted release can delete the application.
