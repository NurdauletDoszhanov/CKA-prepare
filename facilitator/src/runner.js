#!/usr/bin/env node

// ── Lab Runner ─────────────────────────────────────────────────────
// CLI tool to seed and verify labs by parsing task.yaml with a proper
// YAML parser.  Designed to be called from the facilitator container
// where kubectl + kubeconfig are already available.
//
// Usage:
//   node runner.js setup  <lab-dir>   – run setup.sh for a lab
//   node runner.js verify <lab-dir>   – run verify.sh, parse result
//   node runner.js info   <lab-dir>   – print parsed task.yaml
//   node runner.js list   [base-dir]  – list all available labs
// ────────────────────────────────────────────────────────────────────

import { readFile, readdir, access, stat } from "node:fs/promises";
import { spawn } from "node:child_process";
import { resolve, join } from "node:path";
import { parse as parseYAML } from "yaml";

const LABS_ROOT = process.env.LABS_ROOT ?? "/usr/src/facilitator/labs";
const KUBECONFIG = process.env.KUBECONFIG ?? "/shared/config";

// ── helpers ────────────────────────────────────────────────────────

/** Read and parse a task.yaml, returning the structured lab metadata. */
async function loadTask(labDir) {
  const taskPath = join(labDir, "task.yaml");
  const raw = await readFile(taskPath, "utf8");
  const task = parseYAML(raw);

  // Validate required fields
  const required = ["id", "cert", "title", "prompt", "setup", "verify"];
  const missing = required.filter((key) => task[key] === undefined);

  if (missing.length > 0) {
    throw new Error(
      `task.yaml in ${labDir} is missing required fields: ${missing.join(", ")}`
    );
  }

  task._dir = labDir;
  return task;
}

/** Run a shell script, streaming output, and return { code, stdout, stderr }. */
function runScript(scriptPath, options = {}) {
  const { env = {}, quiet = false } = options;
  return new Promise((resolvePromise, reject) => {
    const child = spawn("bash", [scriptPath], {
      env: { ...process.env, KUBECONFIG, ...env },
      stdio: ["ignore", "pipe", "pipe"],
    });

    let stdout = "";
    let stderr = "";

    child.stdout.on("data", (chunk) => {
      const text = chunk.toString();
      stdout += text;
      if (!quiet) process.stdout.write(text);
    });

    child.stderr.on("data", (chunk) => {
      const text = chunk.toString();
      stderr += text;
      if (!quiet) process.stderr.write(text);
    });

    child.on("error", reject);
    child.on("close", (code) => {
      resolvePromise({ code, stdout, stderr });
    });
  });
}

// ── commands ───────────────────────────────────────────────────────

async function cmdInfo(labDir) {
  const task = await loadTask(labDir);
  // Redact solution for candidate-facing output
  const { solution, ...safe } = task;
  console.log(JSON.stringify(safe, null, 2));
}

async function cmdSetup(labDir) {
  const task = await loadTask(labDir);
  const scriptPath = join(labDir, task.setup);

  console.log(`\n▶ Setting up lab: ${task.title}`);
  console.log(`  id:     ${task.id}`);
  console.log(`  cert:   ${task.cert}`);
  console.log(`  domain: ${task.domain}`);
  console.log("");

  const result = await runScript(scriptPath);

  if (result.code !== 0) {
    console.error(`\n✗ Setup failed with exit code ${result.code}`);
    process.exit(1);
  }

  console.log(`\n✓ Lab "${task.id}" is ready.`);
  console.log("─".repeat(60));
  console.log(task.prompt.trim());
  console.log("─".repeat(60));
}

async function cmdVerify(labDir) {
  const task = await loadTask(labDir);
  const scriptPath = join(labDir, task.verify);

  console.log(`\n▶ Verifying lab: ${task.title}`);
  console.log("");

  const result = await runScript(scriptPath);

  if (result.code !== 0) {
    console.error(`\n✗ Verify script exited with code ${result.code}`);
    process.exit(1);
  }

  // The last line of stdout should be the JSON grading result
  const lines = result.stdout.trim().split("\n");
  const lastLine = lines[lines.length - 1];

  let grade;
  try {
    grade = JSON.parse(lastLine);
  } catch {
    console.error(`\n✗ Could not parse grading JSON from verify output.`);
    console.error(`  Last line was: ${lastLine}`);
    process.exit(1);
  }

  console.log("");

  // Pretty-print check results
  for (const check of grade.checks ?? []) {
    const icon = check.pass ? "✓" : "✗";
    console.log(`  ${icon} ${check.name}: ${check.detail}`);
  }

  console.log("");
  console.log(
    `  Score: ${grade.score}/${grade.max} ${grade.score === grade.max ? "— PASS ✓" : "— FAIL ✗"}`
  );

  return grade;
}

async function cmdList(baseDir) {
  const certs = await readdir(baseDir);
  const labs = [];

  for (const cert of certs) {
    const certDir = join(baseDir, cert);
    const certStat = await stat(certDir);

    if (!certStat.isDirectory()) {
      continue;
    }

    const entries = await readdir(certDir);

    for (const entry of entries) {
      const labDir = join(certDir, entry);
      const taskFile = join(labDir, "task.yaml");

      try {
        await access(taskFile);
        const task = await loadTask(labDir);
        labs.push({
          id: task.id,
          cert: task.cert,
          domain: task.domain,
          title: task.title,
          weight: task.weight,
          dir: labDir,
        });
      } catch {
        // Not a lab directory, skip
      }
    }
  }

  if (labs.length === 0) {
    console.log("No labs found.");
    return labs;
  }

  console.log(`Found ${labs.length} lab(s):\n`);

  for (const lab of labs) {
    console.log(`  [${lab.cert}] ${lab.id} — ${lab.title} (weight: ${lab.weight})`);
  }

  return labs;
}

async function cmdGrade(baseDir) {
  const labs = await cmdList(baseDir ?? LABS_ROOT);
  let totalScore = 0;
  let totalMax = 0;

  console.log("\n▶ Grading all labs...");

  for (const lab of labs) {
    const weight = Number(lab.weight) > 0 ? Number(lab.weight) : 1;
    const scriptPath = join(lab.dir, "verify.sh");
    const result = await runScript(scriptPath, { quiet: true });

    if (result.code !== 0) {
      console.log(`  ✗ [${lab.cert.toUpperCase()}] ${lab.id}: ERROR (exited with code ${result.code})`);
      totalMax += weight;
      continue;
    }

    const lines = result.stdout.trim().split("\n");
    const lastLine = lines[lines.length - 1];
    try {
      const grade = JSON.parse(lastLine);
      const checkMax = Number(grade.max) > 0 ? Number(grade.max) : 1;
      const checkScore = Math.max(0, Number(grade.score) || 0);
      const weightedScore = Math.round((checkScore / checkMax) * weight * 100) / 100;
      totalScore += weightedScore;
      totalMax += weight;
      console.log(
        `  ${checkScore === checkMax ? "✓" : "✗"} [${lab.cert.toUpperCase()}] ${lab.id}: ${weightedScore}/${weight} (checks ${checkScore}/${checkMax})`
      );
    } catch {
      console.log(`  ✗ [${lab.cert.toUpperCase()}] ${lab.id}: ERROR (invalid JSON output)`);
      totalMax += weight;
    }
  }

  totalScore = Math.round(totalScore * 100) / 100;
  const pct = totalMax > 0 ? Math.round((totalScore / totalMax) * 100) : 0;
  console.log(`\n========================================`);
  console.log(`Overall Score: ${totalScore}/${totalMax} (${pct}%)`);
  console.log(`========================================\n`);
}

// ── main ───────────────────────────────────────────────────────────

const [command, target] = process.argv.slice(2);

if (!command) {
  console.error("Usage: runner.js <setup|verify|info|list|grade> [lab-dir|base-dir]");
  process.exit(2);
}

try {
  switch (command) {
    case "info":
      if (!target) throw new Error("info requires a lab directory argument");
      await cmdInfo(resolve(target));
      break;

    case "setup":
      if (!target) throw new Error("setup requires a lab directory argument");
      await cmdSetup(resolve(target));
      break;

    case "verify":
      if (!target) throw new Error("verify requires a lab directory argument");
      await cmdVerify(resolve(target));
      break;

    case "list":
      await cmdList(resolve(target ?? LABS_ROOT));
      break;

    case "grade":
      await cmdGrade(target ? resolve(target) : LABS_ROOT);
      break;

    default:
      console.error(`Unknown command: ${command}`);
      console.error("Valid commands: setup, verify, info, list, grade");
      process.exit(2);
  }
} catch (error) {
  console.error(`\n✗ ${error.message}`);
  process.exit(1);
}
