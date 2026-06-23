# Kubernetes Exam Simulator

Self-hosted Kubernetes certification practice environment for original CKA,
CKAD, and CKS-style tasks. The project is built incrementally by phase.

This is an independent tool. It is not affiliated with, endorsed by, or
sponsored by CNCF, The Linux Foundation, PSI, killer.sh, or any commercial exam
simulator provider. All labs in this repository should be original or
open-licensed and rewritten into this project's schema.

## Phase Status

- Phase 0: Compose skeleton, Nginx routing stub, placeholder UI. Complete.
- Phase 1: Disposable K3D cluster and web terminal. In progress.
- Phase 2: One task end-to-end.
- Phase 3: Grading engine.
- Phase 4: UI, timer, and report.
- Phase 5: Optional remote desktop.
- Phase 6: Original task bank.
- Phase 7: kubeadm path and packaging.

## Stack Choices

- Reverse proxy: Nginx, exposed on host port `30080`.
- App/API: Node.js with Express, serving the placeholder SPA and health checks.
- Frontend: Plain HTML, CSS, and JavaScript for a minimal SPA shell.
- Local orchestration: Docker Compose.
- Cluster runtime: K3D `v5.9.0` on Docker-in-Docker.
- Kubernetes runtime: K3s `v1.35.5-k3s1`.
- Terminal: `ttyd` `1.7.7` into a jumphost with `kubectl`.
- Later packaging: Helm chart scaffold under `helm/`.

## Architecture

```text
nginx (:30080)
  |-- /              -> app UI + API
  |-- /api/reset     -> facilitator cluster reset
  |-- /terminal/     -> ttyd browser terminal
  |-- /desktop/      -> Phase 5 noVNC route placeholder
  `-- /healthz       -> app health

facilitator (:8081 internal)
  |-- creates/resets K3D cluster through DinD
  `-- writes kubeconfig to the shared jumphost volume

cluster
  `-- Docker-in-Docker daemon used only for disposable K3D resources
```

## Quickstart

Prerequisites:

- Docker with the Compose plugin.
- A free host port at `30080`.

Start the local stack:

```sh
make up
```

Open:

```text
http://localhost:30080
```

Open the browser terminal:

```text
http://localhost:30080/terminal/
```

Inside the terminal:

```sh
kubectl get nodes
```

Reset the disposable K3D cluster:

```sh
make reset
```

Stop the stack:

```sh
make down
```

## Make Targets

- `make up`: build and start the local stack.
- `make down`: stop and remove the local stack.
- `make reset`: call the running simulator API to recreate the K3D cluster.
- `make grade`: placeholder for the Phase 3 grading workflow.
- `make new-lab CERT=cka ID=my-lab`: scaffold a lab directory.

## Lab Authoring

Labs live under:

```text
labs/<cert>/<id>/
```

Each lab should contain:

- `task.yaml`: metadata, prompt, setup script name, verify script name, and solution.
- `setup.sh`: idempotent setup that prepares the initial state.
- `verify.sh`: side-effect-free verification that prints one JSON object.

Use:

```sh
make new-lab CERT=cka ID=example-task
```
