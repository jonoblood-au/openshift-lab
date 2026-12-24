# Fleet API · OpenShift delivery lab

Practise onboarding and releasing a single application in a Red Hat Developer Sandbox project. The app returns a greeting and the Git commit it was built from. No external model or database is required. Use disposable demo code only. The example repository, image and HTTPS endpoint will be public.

## 1. Start a sandbox

Sign in at https://developers.redhat.com/developer-sandbox and launch Red Hat OpenShift. Choose your assigned development project. Click the >_ terminal icon and start a terminal in that project. Alternatively install oc from the console's Help → Command line tools, then use your profile → Copy login command → Display token and run the supplied login command privately. Never put this login command in GitHub.

Run the following in your OpenShift terminal. Check the server and project before making changes. If the terminal started in a tools project use oc project YOUR-ASSIGNED-PROJECT first.

    oc whoami
    oc whoami --show-server
    oc project -q
    oc auth can-i create deployments.apps
    oc auth can-i create routes.route.openshift.io
    oc get deployment,service,route

Use an unused fleet-api name. This demo assumes your project does not already have one. Sandbox workloads may need restarting after 12 hours. Save changes in Git before the 30-day trial ends.

## 2. Publish the sample

On your computer extract the zip and enter openshift-lab. Use a personal GitHub account with GitHub CLI and Git installed. Pick a new repo name if needed. Include the hidden .github directory.

    gh auth login
    git init -b main
    git add .
    git commit -m "Start Fleet API lab"
    gh repo create openshift-lab --public --source=. --remote=origin --push

Alternatively make an empty public repository at https://github.com/new and use git remote add origin https://github.com/YOUR-USER/openshift-lab.git followed by git push -u origin main after the commit.

Open Actions → Fleet delivery → latest run. Test and publish should pass. Deploy is skipped by design. Copy the complete ghcr.io/...@sha256:... reference from the run summary. The workflow uses GitHub's built-in token. No personal access token is needed.

Open your GitHub profile → Packages → openshift-lab → Package settings → Danger Zone → Change visibility → Public. Confirm only for this disposable image. Repository visibility and package visibility are separate. Making a package public can be irreversible. A private package needs separate registry credentials, outside this lab.

## 3. Onboard the app once

In the OpenShift terminal, clone your published repo, changing YOUR-USER. If you are using oc locally, use the original project directory instead. If the web terminal lacks git, use local oc.

    git clone https://github.com/YOUR-USER/openshift-lab.git
    cd openshift-lab
    NS=$(oc project -q)
    echo "$NS"
    read -r -p 'Paste image including @sha256 digest: ' IMAGE
    sed "s|IMAGE_PLACEHOLDER|$IMAGE|" platform/app.yaml | oc apply -n "$NS" -f -
    oc rollout status deployment/fleet-api --timeout=180s
    URL="https://$(oc get route fleet-api -o jsonpath='{.spec.host}')"
    echo "$URL"
    curl -fsS "$URL/"

Expect Hello from Fleet v1 and your commit SHA. The app runs with an arbitrary non-root UID and uses port 8080. The route terminates TLS and redirects plain HTTP. No authentication is configured. The image is deployed by digest. Do not reapply this first manifest on every release as it resets the image.

## 4. Allow automated delivery

In the same terminal, check available permissions. If denied, skip to manual delivery below. Do not grant admin or use your personal session token in Actions.

    oc auth can-i create serviceaccounts
    oc auth can-i create roles.rbac.authorization.k8s.io
    oc auth can-i create rolebindings.rbac.authorization.k8s.io
    oc auth can-i create serviceaccounts --subresource=token
    NS=$(oc project -q)
    sed "s/NAMESPACE_PLACEHOLDER/$NS/" platform/access.yaml | oc apply -n "$NS" -f -
    oc whoami --show-server
    oc project -q
    oc create token fleet-deployer --duration=2h

Confirm there were no errors. In GitHub → repository Settings → Secrets and variables → Actions create the following repository settings. Do not use environment-level settings for this example.

| Type | Name | Value |
|---|---|---|
| Secret | OCP_TOKEN | Last command's token only |
| Variable | OCP_SERVER | HTTPS server URL, including port |
| Variable | OCP_NAMESPACE | Assigned project name |

The cluster decides the actual token lifetime. Regenerate a token for each lab session and update the secret. Keep it private. The service account can get and patch the named Deployment only. Patch can change any part of its pod template, so keep this an isolated lab. Restrict who can merge to main, review workflow changes, and use no sensitive data. A production design needs stronger policy and identity controls.

## 5. Release, verify and undo

On your computer change Hello from Fleet v1 to Hello from Fleet v2 in app/server.py. Commit and push to main. Alternatively use GitHub's file editor. Pull requests only syntax-check the Python source. On main the workflow also builds the image, checks both endpoints as an arbitrary UID, publishes the image and, if configured, deploys it with kubectl. The runner checks Deployment status for up to about three minutes.

    git add app/server.py
    git commit -m "Release Fleet v2"
    git push

Each automated release records the commit subject and seven-character SHA in rollout history, for example `Release Fleet v2 - 10796b7`. In the OpenShift terminal check the release and exercise rollback after the new rollout finishes.

    oc rollout history deployment/fleet-api
    oc get pods -l app=fleet-api
    curl -fsS "https://$(oc get route fleet-api -o jsonpath='{.spec.host}')/"
    oc rollout undo deployment/fleet-api
    oc rollout status deployment/fleet-api --timeout=180s
    oc annotate deployment/fleet-api kubernetes.io/change-cause="Rollback to Fleet v1" --overwrite
    oc rollout history deployment/fleet-api
    curl -fsS "https://$(oc get route fleet-api -o jsonpath='{.spec.host}')/"

Expect v2 then v1. Undo changes live state only. Revert the source change in Git to keep v1 on the next release. For a promotion exercise, redeploy an existing digest without rebuilding.

## Manual delivery if access is restricted

Leave the two variables unset or remove them to skip the deploy job. Use the digest in each successful publish summary to run these commands in the OpenShift terminal. This demonstrates CI with a manual release step.

    read -r -p 'Paste the new image digest reference: ' IMAGE
    oc set image deployment/fleet-api api="$IMAGE"
    oc rollout status deployment/fleet-api --timeout=180s

## Troubleshooting and retirement

- ImagePullBackOff often means the package is still private or the digest was copied incorrectly. Check oc describe pods -l app=fleet-api and oc get events --sort-by=.lastTimestamp.
- Unauthorized usually means an expired token. Forbidden indicates permissions or a namespace mismatch. A timeout can mean the API is unreachable from the runner. Use manual delivery if access is blocked.
- After sandbox idle shutdown try oc scale deployment/fleet-api --replicas=1. If the project has expired, bootstrap a fresh project.
- This project simulates one product team. Separate apps in the same namespace do not establish a secure multi-tenant boundary.

Remove the GitHub secret and variables, then remove only these lab objects in the original project.

    oc project
    oc delete rolebinding/fleet-release role/fleet-release serviceaccount/fleet-deployer --ignore-not-found
    oc delete route/fleet-api service/fleet-api deployment/fleet-api --ignore-not-found

The GitHub repo and package remain until you remove them separately.
