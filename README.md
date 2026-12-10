# k8s-image-allowlist

A Helm chart that pins each Kubernetes namespace to the image repositories it may run.

It renders one `ValidatingAdmissionPolicy` and its bindings, so the API server does the
checking itself. There is no controller to run, no webhook to keep available and no
CRDs to install.

```yaml
mode: deny

namespaces:
  backend:
    repositories:
      - ghcr.io/example/backend
      - index.docker.io/library/redis
  frontend:
    repositories:
      - ghcr.io/example/frontend
```

```console
$ kubectl -n backend create deployment shell --image=alpine
error: failed to create deployment: deployments.apps "shell" is forbidden:
ValidatingAdmissionPolicy 'image-allowlist' with binding 'image-allowlist-deny' denied
request: image not allowed in namespace backend: index.docker.io/library/alpine
```

## Why

A namespace that CI deploys to usually runs two or three images. If a deploy
credential leaks, or a manifest is tampered with, an allowlist stops that namespace
from running anything else.

Kyverno, Gatekeeper and Kubescape can all restrict image registries, and are the
better choice if you already run one of them. This chart is for clusters that don't,
or that want this one rule without depending on another component:

- **Per namespace, per repository.** Each namespace has its own list, down to the
  repository, not one cluster-wide list of registries.
- **Image names are normalised.** `redis`, `docker.io/redis` and
  `index.docker.io/library/redis` are the same repository, so an image can't get past
  or trip the list by how it is spelled.
- **Fails early.** Workload templates are checked as well as Pods, so a bad image is
  rejected at the Deployment, not as pods that never appear.
- **Updates check only new images.** Images an object already had are not checked
  again, so turning on `deny` doesn't block scaling, relabelling or deleting what
  already runs.
- **Warn first.** Each namespace is in `warn` or `deny` mode.

## Requirements

Kubernetes 1.30 or later, where `ValidatingAdmissionPolicy` is generally available.

## Install

```sh
helm upgrade --install image-allowlist \
  oci://ghcr.io/wille/charts/image-allowlist --version 0.1.0 \
  -f values.yaml
```

Install one release per cluster. Everything it creates is cluster-scoped, and the
release name becomes the policy name. With no namespaces in the values it creates
nothing.

## Values

| Key | Default | |
|---|---|---|
| `mode` | `warn` | `warn` or `deny`, for namespaces that don't set their own |
| `namespaces.<name>.repositories` | | Repositories the namespace may run; at least one |
| `namespaces.<name>.mode` | `mode` | `warn` or `deny` for this namespace |
| `commonRepositories` | none | Repositories every listed namespace may run, on top of its own |
| `ephemeralRepositories` | none | Repositories every listed namespace may use for ephemeral containers only, e.g. a debugging image for `kubectl debug` |

See [examples/values.yaml](https://github.com/wille/k8s-image-allowlist/blob/master/examples/values.yaml).

Namespaces that aren't listed aren't checked at all.

### Writing an entry

An entry is a repository in its fully qualified form:

| Image | Entry that allows it |
|---|---|
| `ghcr.io/example/backend:v1` | `ghcr.io/example/backend` |
| `redis:7`, `docker.io/redis:7` | `index.docker.io/library/redis` |
| `nicolaka/netshoot` | `index.docker.io/nicolaka/netshoot` |
| anything under `ghcr.io/example/` | `ghcr.io/example/` |

- An entry allows that repository at any tag or digest.
- An entry ending in `/` allows every repository under that path.
- Docker Hub entries must be written as `index.docker.io/...`, with `library/` for
  official images. `redis` or `docker.io/redis` as an entry matches nothing.

## What is checked

Containers, init containers and ephemeral containers, on create and update of:

- Pods, including `pods/ephemeralcontainers`
- Deployments, StatefulSets, DaemonSets, ReplicaSets
- Jobs, CronJobs

Other workload kinds aren't checked themselves, but the Pods they create are.

On an update, only images that weren't in the object before are checked. A workload
that ran an off-list image before its namespace was listed keeps working, but can't
move to another off-list image, and can't be rolled back to one it no longer has.

## Rolling it out

1. List a namespace in `warn` mode. Violations are allowed, the client gets a warning,
   and the request gets the audit annotation
   `validation.policy.admission.k8s.io/validation_failure`.
2. Watch for violations. The API server counts them in
   `apiserver_validating_admission_policy_check_total{policy="image-allowlist"}`,
   labelled with `enforcement_action`; the audit log says which namespace and image.
3. When it stays clean through a few deploys, switch the namespace to `deny`.

To turn enforcement off in a hurry, delete the binding:

```sh
kubectl delete validatingadmissionpolicybinding image-allowlist-deny
```

The next `helm upgrade` puts it back.

## What it doesn't do

- It doesn't verify signatures or provenance. It limits where an image comes from, not
  what is in it; pair it with something like sigstore's policy-controller for that.
- It doesn't pin tags or digests. Any tag of an allowed repository is allowed.
- It doesn't look at namespaces you haven't listed.

## License

MIT
