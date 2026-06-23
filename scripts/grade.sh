#!/usr/bin/env sh
set -eu

endpoint="${SIMULATOR_URL:-http://127.0.0.1:30080}"

echo "Grading the exam simulator..."
response=$(curl -fsS -X POST "${endpoint}/api/grade")

# Use node to format the output nicely without needing any external JSON parser CLI tools
node -e '
const data = '"$response"';
console.log("\n========================================");
console.log("             EXAM GRADE REPORT          ");
console.log("========================================");
console.log(`Overall Score: ${data.score} / ${data.max} (${data.percentage}%)`);
console.log("----------------------------------------");

for (const lab of data.labs ?? []) {
  const status = lab.ok ? `${lab.score}/${lab.max}` : "ERROR";
  console.log(`[${lab.cert.toUpperCase()}] ${lab.title}: ${status}`);
  if (lab.checks) {
    for (const check of lab.checks) {
      console.log(`  ${check.pass ? "✓" : "✗"} ${check.name}: ${check.detail}`);
    }
  } else if (lab.error) {
    console.log(`  ✗ Error: ${lab.error}`);
  }
}
console.log("========================================\n");
'
