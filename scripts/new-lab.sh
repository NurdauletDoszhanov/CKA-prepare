#!/usr/bin/env sh
set -eu

cert="${1:-cka}"
id="${2:-}"
context="${3:-cluster-1}"

if [ -z "$id" ]; then
  echo "Usage: make new-lab CERT=cka ID=my-lab [CONTEXT=cluster-1]" >&2
  exit 2
fi

lab_dir="labs/${cert}/${id}"

if [ -e "$lab_dir" ]; then
  echo "Lab already exists: $lab_dir" >&2
  exit 1
fi

mkdir -p "$lab_dir"

cat > "$lab_dir/task.yaml" <<EOF
id: ${id}
cert: ${cert}
domain: TBD
weight: 1
context: ${context}
title: "TBD"
prompt: |
  Describe the task.
setup: setup.sh
verify: verify.sh
solution: |
  Describe the expected solution.
EOF

cat > "$lab_dir/setup.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="\${KUBECONFIG:-/shared/config}"

echo "[setup] Preparing lab ${id} …"
# kubectl --kubeconfig "\$KUBECONFIG" apply -f - <<'YAML'
# apiVersion: v1
# kind: Namespace
# metadata:
#   name: example
# YAML

echo "[setup] Lab ready."
EOF

cat > "$lab_dir/verify.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="\${KUBECONFIG:-/shared/config}"

checks="[]"
score=0
max=0

add_check() {
  local name="\$1" pass="\$2" detail="\$3"
  checks=\$(printf '%s' "\$checks" | sed "s/]$//")
  [ "\$checks" = "[" ] || checks="\${checks},"
  checks="\${checks}{\\"name\\":\\"\${name}\\",\\"pass\\":\${pass},\\"detail\\":\\"\${detail}\\"}]"
  max=\$((max + 1))
  [ "\$pass" = "true" ] && score=\$((score + 1))
}

add_check "placeholder" "false" "Implement real checks for ${id}"

printf '{"id":"${id}","score":%d,"max":%d,"checks":%s}\\n' "\$score" "\$max" "\$checks"
EOF

chmod +x "$lab_dir/setup.sh" "$lab_dir/verify.sh"
echo "Created $lab_dir"
