#!/usr/bin/env bash
set -euo pipefail

KUBECONFIG="${KUBECONFIG:-/shared/config}"
NS="secure-config"
DEPLOY="api"
SECRET="app-secret"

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

if kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" >/dev/null 2>&1; then
  add_check "deployment-exists" "true" "Deployment $DEPLOY exists in $NS"
else
  add_check "deployment-exists" "false" "Deployment $DEPLOY not found in $NS"
  printf '{"id":"immutable-secret-envfrom-precedence","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
  exit 0
fi

dep_json=$(kubectl --kubeconfig "$KUBECONFIG" get deployment "$DEPLOY" -n "$NS" -o json 2>/dev/null || echo '{}')

# Check: envFrom order fixed (app-config before app-config-override) and secretRef points at app-secret
envfrom_order_ok=$(echo "$dep_json" | jq -r '
  .spec.template.spec.containers[0].envFrom as $ef |
  ([$ef[] | .configMapRef.name?] | index("app-config")) as $i1 |
  ([$ef[] | .configMapRef.name?] | index("app-config-override")) as $i2 |
  ($i1 != null and $i2 != null and $i1 < $i2)
' 2>/dev/null || echo "false")

secretref_ok=$(echo "$dep_json" | jq -r '
  [.spec.template.spec.containers[0].envFrom[]? | select(.secretRef.name == "app-secret")] | length > 0
' 2>/dev/null || echo "false")

if [ "$envfrom_order_ok" = "true" ] && [ "$secretref_ok" = "true" ]; then
  add_check "envfrom-order-and-secretref" "true" "envFrom lists app-config before app-config-override, and secretRef targets app-secret"
else
  add_check "envfrom-order-and-secretref" "false" "envFrom is $(echo "$dep_json" | jq -c '.spec.template.spec.containers[0].envFrom' 2>/dev/null); expected app-config then app-config-override, plus secretRef app-secret"
fi

# Check: resources exact
resources=$(echo "$dep_json" | jq -c '.spec.template.spec.containers[0].resources // {}' 2>/dev/null || echo '{}')
resources_ok=$(echo "$resources" | jq -r '
  (.requests.cpu == "100m") and (.requests.memory == "128Mi") and
  (.limits.cpu == "200m") and (.limits.memory == "256Mi")
' 2>/dev/null || echo "false")

if [ "$resources_ok" = "true" ]; then
  add_check "resources-correct" "true" "requests=100m/128Mi, limits=200m/256Mi"
else
  add_check "resources-correct" "false" "resources are $resources, expected requests 100m/128Mi and limits 200m/256Mi"
fi

# Check: Secret is immutable and rotated
if kubectl --kubeconfig "$KUBECONFIG" get secret "$SECRET" -n "$NS" >/dev/null 2>&1; then
  immutable=$(kubectl --kubeconfig "$KUBECONFIG" get secret "$SECRET" -n "$NS" -o jsonpath='{.immutable}' 2>/dev/null || echo "")
  api_key=$(kubectl --kubeconfig "$KUBECONFIG" get secret "$SECRET" -n "$NS" -o jsonpath='{.data.API_KEY}' 2>/dev/null | base64 -d 2>/dev/null || echo "")
  if [ "$immutable" = "true" ] && [ "$api_key" = "prod-key-9f8a" ]; then
    add_check "secret-rotated-immutable" "true" "Secret $SECRET is immutable:true with API_KEY=prod-key-9f8a"
  else
    add_check "secret-rotated-immutable" "false" "immutable=${immutable:-<unset>}, API_KEY=${api_key:-<unset>}, expected true / prod-key-9f8a"
  fi
else
  add_check "secret-rotated-immutable" "false" "Secret $SECRET not found in $NS"
fi

# Check: Pod actually Running with the right values visible
pod=$(kubectl --kubeconfig "$KUBECONFIG" get pods -n "$NS" -l app=api -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
phase=$(kubectl --kubeconfig "$KUBECONFIG" get pod "$pod" -n "$NS" -o jsonpath='{.status.phase}' 2>/dev/null || echo "")

if [ -n "$pod" ] && [ "$phase" = "Running" ]; then
  mode=$(kubectl --kubeconfig "$KUBECONFIG" exec -n "$NS" "$pod" -- sh -c 'printf %s "$MODE"' 2>/dev/null || echo "")
  api_key_env=$(kubectl --kubeconfig "$KUBECONFIG" exec -n "$NS" "$pod" -- sh -c 'printf %s "$API_KEY"' 2>/dev/null || echo "")
  if [ "$mode" = "override" ] && [ "$api_key_env" = "prod-key-9f8a" ]; then
    add_check "runtime-env-correct" "true" "MODE=override and API_KEY=prod-key-9f8a inside the running container"
  else
    add_check "runtime-env-correct" "false" "MODE='${mode:-<unset>}', API_KEY='${api_key_env:-<unset>}', expected override / prod-key-9f8a"
  fi
else
  add_check "runtime-env-correct" "false" "No Running Pod found for app=api (phase=${phase:-<none>})"
fi

printf '{"id":"immutable-secret-envfrom-precedence","score":%d,"max":%d,"checks":%s}\n' "$score" "$max" "$checks"
