# Kubernetes Exam Simulator

Self-hosted practice environment for original CKA, CKAD, and CKS-style tasks.
Spin up a disposable K3D cluster, work from a browser terminal (or remote
desktop), seed lab state, and grade results automatically.

This is an independent tool. It is not affiliated with, endorsed by, or
sponsored by CNCF, The Linux Foundation, PSI, killer.sh, or any commercial exam
simulator provider. All labs in this repository are original and written for
this project's schema.

## Status

| Phase | Description | Status |
|-------|-------------|--------|
| 0 | Compose skeleton, Nginx routing, SPA shell | Complete |
| 1 | Disposable K3D cluster + browser terminal | Complete |
| 2 | Task end-to-end (setup → solve → verify) | Complete |
| 3 | Grading engine (per-lab + overall) | Complete |
| 4 | UI, exam timer, grade report | Complete |
| 5 | Optional remote desktop (noVNC) | Complete |
| 6 | Original task bank (CKA / CKAD / CKS) | Complete |
| 7 | Packaging (Docker Compose + Helm chart) | Complete |

Runtime path is **K3D on Docker-in-Docker** (fast local disposable cluster).
A full multi-node kubeadm control-plane path is intentionally out of scope for
the local simulator; the Helm chart packages the same DinD/K3D architecture for
in-cluster deployment.

## Stack

- Reverse proxy: Nginx on host port `30080`
- App/API: Node.js + Express (SPA + API proxy)
- Facilitator: Node.js service that provisions K3D and runs lab scripts
- Cluster runtime: K3D `v5.9.0` on Docker-in-Docker
- Kubernetes: K3s `v1.35.5-k3s1`
- Terminal: `ttyd` into a jumphost with `kubectl`
- Desktop: TigerVNC + XFCE + noVNC
- Packaging: Docker Compose (local) and Helm chart under `helm/`

## Architecture

```text
nginx (:30080)
  |-- /              -> app UI + API
  |-- /api/*         -> app -> facilitator
  |-- /terminal/     -> ttyd browser terminal
  |-- /desktop/      -> noVNC remote desktop
  `-- /healthz       -> app health

facilitator (:8081 internal)
  |-- creates/resets 3 K3D clusters (cluster-1/2/3) through DinD
  |-- merges their kubeconfigs into one file with 3 contexts
  |-- discovers labs under labs/<cert>/<id>/
  |-- runs setup.sh / verify.sh against each lab's target context
  `-- aggregates overall grading

cluster
  `-- Docker-in-Docker daemon hosting the 3 disposable K3D clusters
```

Like the real CKA/CKAD/CKS exam, tasks are spread across multiple clusters
(`cluster-1`, `cluster-2`, `cluster-3`). Each lab's `task.yaml` declares which
one it targets via `context:`, shown as a badge in the UI — candidates must
`kubectl config use-context <name>` in the terminal to reach the right
cluster before working on a task.

## Quickstart

Prerequisites:

- Docker with the Compose plugin
- Free host port `30080`
- Enough RAM/CPU for DinD + 3 small K3s clusters (≈ 8-10 GB free recommended)

Start:

```sh
make up
```

Open the UI:

```text
http://localhost:30080
```

Browser terminal only:

```text
http://localhost:30080/terminal/
```

Inside the terminal:

```sh
kubectl config get-contexts
kubectl config use-context cluster-2
kubectl get nodes
```

Reset all 3 disposable clusters:

```sh
make reset
```

Stop:

```sh
make down
```

## Exam Workflow

1. Wait until the UI shows **Cluster: ready**.
2. Select a task from the sidebar.
3. Click **Seed State** to apply the broken/incomplete lab state.
4. Solve the task in Terminal or Remote Desktop.
5. Click **Verify Task** for instant per-lab feedback.
6. When finished (or when the 120-minute timer ends), run **End Exam & Run Grading**.

CLI equivalents:

```sh
make labs
make seed CERT=cka ID=svc-selector
make verify CERT=cka ID=svc-selector
make grade
```

## Make Targets

| Target | Description |
|--------|-------------|
| `make up` | Build and start the stack |
| `make down` | Stop the stack |
| `make status` | Show facilitator cluster status |
| `make logs` | Show recent facilitator logs |
| `make reset` | Recreate the K3D cluster |
| `make labs` | List labs via API |
| `make seed CERT=… ID=…` | Run lab setup |
| `make verify CERT=… ID=…` | Run lab verify |
| `make grade` | Overall exam grade report |
| `make new-lab CERT=… ID=…` | Scaffold a new lab directory |
| `make package` | Build local images |

## Lab Authoring

Labs live under:

```text
labs/<cert>/<id>/
  task.yaml   # metadata + prompt + solution
  setup.sh    # idempotent seed of initial state
  verify.sh   # side-effect-free checks; last stdout line is JSON
```

`task.yaml` fields:

- `id`, `cert`, `domain`, `weight`, `context`, `title`
- `prompt` — shown to the candidate (solution is never returned by the API)
- `setup` / `verify` — script filenames
- `solution` — author notes only

Verify scripts must print a single JSON object as the **last line**:

```json
{"id":"svc-selector","score":2,"max":3,"checks":[{"name":"…","pass":true,"detail":"…"}]}
```

Scaffold:

```sh
make new-lab CERT=cka ID=example-task
```

## Included Labs

### CKA

| ID | Domain | Summary |
|----|--------|---------|
| `svc-selector` | services-networking | Fix a Service selector so endpoints appear |
| `network-policy` | services-networking | Allow frontend → backend TCP/80 only |
| `pod-resources` | scheduling-eviction | Raise memory limit to stop OOMKills |
| `pv-claim` | storage | Resize PVC request so it binds |
| `rbac-sa` | security | SA + Role + RoleBinding for pod read |
| `configmap-env` | configuration | Pod envFrom a ConfigMap |

### CKAD

| ID | Domain | Summary |
|----|--------|---------|
| `sidecar-log` | multi-container-pods | Add a log-shipping sidecar |
| `job-batch` | batch-jobs | Create a completing Job |

### CKS

| ID | Domain | Summary |
|----|--------|---------|
| `readonly-rootfs` | system-hardening | readOnlyRootFilesystem + emptyDir mounts |

## Helm Packaging

Chart path: `helm/kube-exam-simulator`.

Build images locally, load them into your target cluster registry (or use a
private registry), then install:

```sh
make package
helm upgrade --install kube-exam ./helm/kube-exam-simulator \
  --namespace kube-exam --create-namespace
```

Default Service is `NodePort` on `30080`. Override image repositories/tags in
`values.yaml` for your environment.

**Note:** the DinD pod is privileged and runs a nested Kubernetes cluster. Use
only in isolated lab clusters.

## Project Layout

```text
app/                 SPA + Express API proxy
facilitator/         Cluster provisioner + lab runner API
remote-terminal/     ttyd jumphost
remote-desktop/      noVNC / XFCE jumphost
nginx/               Reverse proxy config
labs/                Original task bank
helm/                Kubernetes packaging chart
scripts/             Host helpers (reset, grade, new-lab)
```

## License

See [LICENSE](LICENSE).
