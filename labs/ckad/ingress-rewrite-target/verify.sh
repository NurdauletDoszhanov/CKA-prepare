#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="ingress-lab"
ING="web-ingress"

checks="[]"
score=0
max=0

add_check() {
  local name="$1" pass="$2" detail="$3"
  checks=$(printf '%s' "$checks" | sed "s/]$//")
  [ "$checks" = "[" ] || checks="${checks},"
  checks="${checks}{\"name\":\"${name}\",\"pass\":${pass},\"detail\":\"${detail}\"}]"
  max=$((max + 1))
  if [ "$pass" = "true" ]; then score=$((score + 1)); fi
}

# Check 1: Ingress exists
if kubectl --kubeconfig "$KUBECONFIG" get ingress "$ING" -n "$NS" >/dev/null 2>&1; then
  add_check "ingress-exists" "true" "Ingress $ING exists in $NS"
else
  add_check "ingress-exists" "false" "Ingress $ING not found in $NS"
  printf '{"id":"ingress-rewrite-target","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

ing_json=$(kubectl --kubeconfig "$KUBECONFIG" get ingress "$ING" -n "$NS" -o json 2>/dev/null || echo '{}')

# Check 2: rewrite-target annotation is set to /
rewrite_target=$(echo "$ing_json" | jq -r '.metadata.annotations["nginx.ingress.kubernetes.io/rewrite-target"] // empty' 2>/dev/null || echo "")

if [ "$rewrite_target" = "/" ]; then
  add_check "rewrite-annotation-set" "true" "rewrite-target annotation is /"
else
  add_check "rewrite-annotation-set" "false" "rewrite-target annotation is ${rewrite_target:-<missing>}, expected /"
fi

# Check 3: path rule for /app targets web-svc on port 80
path_match=$(echo "$ing_json" | jq -r '
  [.spec.rules[]?.http.paths[]? |
    select(.path == "/app") |
    select(.backend.service.name == "web-svc") |
    select(.backend.service.port.number == 80)
  ] | length > 0
' 2>/dev/null || echo "false")

if [ "$path_match" = "true" ]; then
  add_check "path-backend-correct" "true" "Path /app routes to web-svc:80"
else
  add_check "path-backend-correct" "false" "No rule found routing /app to web-svc:80; rules=$(echo "$ing_json" | jq -c '.spec.rules' 2>/dev/null)"
fi

# Check 4: pathType is Prefix
path_type=$(echo "$ing_json" | jq -r '[.spec.rules[]?.http.paths[]? | select(.path == "/app") | .pathType] | first // empty' 2>/dev/null || echo "")

if [ "$path_type" = "Prefix" ]; then
  add_check "path-type-prefix" "true" "pathType for /app is Prefix"
else
  add_check "path-type-prefix" "false" "pathType for /app is ${path_type:-<missing>}, expected Prefix"
fi

printf '{"id":"ingress-rewrite-target","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
