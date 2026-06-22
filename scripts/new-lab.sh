#!/usr/bin/env sh
set -eu

cert="${1:-cka}"
id="${2:-}"

if [ -z "$id" ]; then
  echo "Usage: make new-lab CERT=cka ID=my-lab" >&2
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
context: cluster-1
title: "TBD"
prompt: |
  Describe the task.
setup: setup.sh
verify: verify.sh
solution: |
  Describe the expected solution.
EOF

cat > "$lab_dir/setup.sh" <<'EOF'
#!/usr/bin/env sh
set -eu

echo "TODO: prepare lab state"
EOF

cat > "$lab_dir/verify.sh" <<'EOF'
#!/usr/bin/env sh
set -eu

printf '{"id":"TODO","score":0,"max":1,"checks":[]}\n'
EOF

chmod +x "$lab_dir/setup.sh" "$lab_dir/verify.sh"
echo "Created $lab_dir"
