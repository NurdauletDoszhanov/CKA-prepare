import express from "express";
import { spawn } from "node:child_process";
import { access, mkdtemp, readFile, readdir, rm, stat, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { parse as parseYAML } from "yaml";

const app = express();
const port = Number(process.env.PORT ?? 8081);
const kubeconfig = process.env.KUBECONFIG ?? "/shared/config";
const resetScript = "/usr/src/facilitator/scripts/reset-cluster.sh";
const ensureScript = "/usr/src/facilitator/scripts/ensure-cluster.sh";
const labsRoot = process.env.LABS_ROOT ?? "/usr/src/facilitator/labs";
const clusterContexts = ["cluster-1", "cluster-2", "cluster-3"];

let provisionInFlight = null;
let startupError = null;
const recentLogs = [];

function appendLog(stream, chunk) {
  const text = chunk.toString();
  process[stream].write(text);

  for (const line of text.split(/\r?\n/)) {
    if (!line) {
      continue;
    }

    recentLogs.push({
      time: new Date().toISOString(),
      stream,
      line
    });
  }

  while (recentLogs.length > 200) {
    recentLogs.shift();
  }
}

app.disable("x-powered-by");
app.use(express.json());

function run(command, args, options = {}) {
  const { quiet, ...spawnOpts } = options;
  return new Promise((resolve, reject) => {
    const child = spawn(command, args, {
      env: process.env,
      stdio: ["ignore", "pipe", "pipe"],
      ...spawnOpts
    });

    let stdout = "";
    let stderr = "";

    child.stdout.on("data", (chunk) => {
      stdout += chunk.toString();
      if (!quiet) appendLog("stdout", chunk);
    });

    child.stderr.on("data", (chunk) => {
      stderr += chunk.toString();
      if (!quiet) appendLog("stderr", chunk);
    });

    child.on("error", reject);
    child.on("close", (code) => {
      if (code === 0) {
        resolve({ stdout, stderr });
        return;
      }

      const error = new Error(`${command} ${args.join(" ")} exited with ${code}`);
      error.code = code;
      error.stdout = stdout;
      error.stderr = stderr;
      reject(error);
    });
  });
}

async function kubeconfigExists() {
  try {
    await access(kubeconfig);
    return true;
  } catch {
    return false;
  }
}

// Builds a single-context kubeconfig scoped to `context`, so a spawned
// setup/verify script can't accidentally run against whatever context the
// candidate's own terminal currently has selected.
async function writeScopedKubeconfig(context) {
  const { stdout } = await run("kubectl", [
    "--kubeconfig",
    kubeconfig,
    "config",
    "view",
    "--minify",
    "--flatten",
    "--context",
    context
  ], { quiet: true });

  const dir = await mkdtemp(join(tmpdir(), "lab-kubeconfig-"));
  const path = join(dir, "config");
  await writeFile(path, stdout, { mode: 0o600 });

  return {
    path,
    cleanup: () => rm(dir, { recursive: true, force: true })
  };
}

async function getClusterStatus() {
  const hasKubeconfig = await kubeconfigExists();

  if (!hasKubeconfig) {
    return {
      state: provisionInFlight ? "provisioning" : "not-provisioned",
      kubeconfig: false,
      nodes: []
    };
  }

  try {
    const nodes = [];
    for (const context of clusterContexts) {
      const { stdout } = await run("kubectl", [
        "--kubeconfig",
        kubeconfig,
        "--context",
        context,
        "get",
        "nodes",
        "-o",
        "json"
      ], { quiet: true });
      const parsed = JSON.parse(stdout);
      for (const node of parsed.items) {
        nodes.push({
          name: node.metadata.name,
          context,
          ready: node.status.conditions.some((condition) => (
            condition.type === "Ready" && condition.status === "True"
          )),
          version: node.status.nodeInfo.kubeletVersion
        });
      }
    }

    return {
      state: nodes.length > 0 && nodes.every((node) => node.ready) ? "ready" : "not-ready",
      kubeconfig: true,
      nodes
    };
  } catch (error) {
    return {
      state: provisionInFlight ? "provisioning" : "not-ready",
      kubeconfig: true,
      nodes: [],
      error: error.stderr || error.message
    };
  }
}

async function runProvision(script) {
  if (!provisionInFlight) {
    const operation = run(script, []);
    provisionInFlight = operation;
    operation.finally(() => {
      if (provisionInFlight === operation) {
        provisionInFlight = null;
      }
    }).catch(() => {
      // The original promise is returned to callers; this prevents a duplicate unhandled rejection.
    });
  }

  return provisionInFlight;
}

app.get("/api/health", (_req, res) => {
  res.json({
    ok: true,
    service: "kube-exam-simulator-facilitator",
    phase: 7,
    provisioning: Boolean(provisionInFlight)
  });
});

app.get("/api/status", async (_req, res) => {
  const cluster = await getClusterStatus();

  res.json({
    phase: 7,
    cluster,
    terminal: "configured",
    grading: "configured",
    startupError
  });
});

app.get("/api/logs", (_req, res) => {
  res.json({
    logs: recentLogs
  });
});

app.get("/api/kubeconfig", async (_req, res) => {
  try {
    const contents = await readFile(kubeconfig, "utf8");
    res.type("text/yaml").send(contents);
  } catch {
    res.status(404).json({ error: "kubeconfig is not available yet" });
  }
});

app.post("/api/reset", async (_req, res) => {
  try {
    const result = await runProvision(resetScript);
    const cluster = await getClusterStatus();
    res.json({
      ok: true,
      stdout: result.stdout,
      stderr: result.stderr,
      cluster
    });
  } catch (error) {
    res.status(500).json({
      ok: false,
      error: error.message,
      stdout: error.stdout,
      stderr: error.stderr
    });
  }
});

// ── Lab helpers ────────────────────────────────────────────────────

async function loadTask(labDir) {
  const raw = await readFile(join(labDir, "task.yaml"), "utf8");
  const task = parseYAML(raw);
  const required = ["id", "cert", "title", "prompt", "setup", "verify"];
  const missing = required.filter((k) => task[k] === undefined);
  if (missing.length) {
    throw new Error(`task.yaml missing: ${missing.join(", ")}`);
  }
  task._dir = labDir;
  return task;
}

async function discoverLabs() {
  const labs = [];
  let certs;
  try {
    certs = await readdir(labsRoot);
  } catch {
    return labs;
  }
  for (const cert of certs.sort()) {
    const certDir = join(labsRoot, cert);
    const s = await stat(certDir).catch(() => null);
    if (!s?.isDirectory()) continue;
    for (const entry of (await readdir(certDir)).sort()) {
      try {
        const task = await loadTask(join(certDir, entry));
        const { solution, _dir, ...safe } = task;
        labs.push(safe);
      } catch { /* skip */ }
    }
  }
  return labs;
}

// ── Lab API ────────────────────────────────────────────────────────

app.get("/api/labs", async (_req, res) => {
  try {
    const labs = await discoverLabs();
    res.json({ labs });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

app.get("/api/labs/:cert/:id", async (req, res) => {
  try {
    const labDir = join(labsRoot, req.params.cert, req.params.id);
    const task = await loadTask(labDir);
    const { solution, _dir, ...safe } = task;
    res.json(safe);
  } catch (error) {
    res.status(404).json({ error: error.message });
  }
});

app.post("/api/labs/:cert/:id/setup", async (req, res) => {
  let scoped;
  try {
    const labDir = join(labsRoot, req.params.cert, req.params.id);
    const task = await loadTask(labDir);
    const scriptPath = join(labDir, task.setup);
    appendLog("stdout", Buffer.from(`[runner] Setting up lab: ${task.id} (context: ${task.context || "cluster-1"})\n`));
    scoped = await writeScopedKubeconfig(task.context || "cluster-1");
    const result = await run("bash", [scriptPath], {
      env: { ...process.env, KUBECONFIG: scoped.path },
    });
    res.json({
      ok: true,
      lab: { id: task.id, cert: task.cert, title: task.title },
      prompt: task.prompt,
    });
  } catch (error) {
    res.status(500).json({
      ok: false,
      error: error.message,
      stdout: error.stdout,
      stderr: error.stderr,
    });
  } finally {
    if (scoped) await scoped.cleanup();
  }
});

app.post("/api/labs/:cert/:id/verify", async (req, res) => {
  let scoped;
  try {
    const labDir = join(labsRoot, req.params.cert, req.params.id);
    const task = await loadTask(labDir);
    const scriptPath = join(labDir, task.verify);
    appendLog("stdout", Buffer.from(`[runner] Verifying lab: ${task.id} (context: ${task.context || "cluster-1"})\n`));
    scoped = await writeScopedKubeconfig(task.context || "cluster-1");
    const result = await run("bash", [scriptPath], {
      env: { ...process.env, KUBECONFIG: scoped.path },
    });
    // Last line of stdout is the grading JSON
    const lines = result.stdout.trim().split("\n");
    const gradeLine = lines[lines.length - 1];
    let grade;
    try {
      grade = JSON.parse(gradeLine);
    } catch {
      throw new Error(`verify script did not produce valid JSON: ${gradeLine}`);
    }
    res.json({ ok: true, grade });
  } catch (error) {
    res.status(500).json({
      ok: false,
      error: error.message,
      stdout: error.stdout,
      stderr: error.stderr,
    });
  } finally {
    if (scoped) await scoped.cleanup();
  }
});

app.post("/api/grade", async (_req, res) => {
  try {
    const labs = await discoverLabs();
    const results = [];
    let totalScore = 0;
    let totalMax = 0;

    for (const lab of labs) {
      const labDir = join(labsRoot, lab.cert, lab.id);
      const scriptPath = join(labDir, lab.verify);
      const weight = Number(lab.weight) > 0 ? Number(lab.weight) : 1;

      let scoped;
      try {
        scoped = await writeScopedKubeconfig(lab.context || "cluster-1");
        const result = await run("bash", [scriptPath], {
          env: { ...process.env, KUBECONFIG: scoped.path },
          quiet: true
        });

        const lines = result.stdout.trim().split("\n");
        const gradeLine = lines[lines.length - 1];
        const grade = JSON.parse(gradeLine);
        const checkMax = Number(grade.max) > 0 ? Number(grade.max) : 1;
        const checkScore = Math.max(0, Number(grade.score) || 0);
        // Weight scales partial credit: (checks passed / checks total) * lab weight
        const weightedScore = Math.round((checkScore / checkMax) * weight * 100) / 100;

        results.push({
          id: lab.id,
          cert: lab.cert,
          title: lab.title,
          weight,
          score: weightedScore,
          max: weight,
          checks: grade.checks,
          raw: { score: checkScore, max: checkMax },
          ok: true
        });
        totalScore += weightedScore;
        totalMax += weight;
      } catch (error) {
        results.push({
          id: lab.id,
          cert: lab.cert,
          title: lab.title,
          weight,
          score: 0,
          max: weight,
          error: error.message,
          ok: false
        });
        totalMax += weight;
      } finally {
        if (scoped) await scoped.cleanup();
      }
    }

    // Round aggregate for stable UI display
    totalScore = Math.round(totalScore * 100) / 100;

    res.json({
      ok: true,
      score: totalScore,
      max: totalMax,
      percentage: totalMax > 0 ? Math.round((totalScore / totalMax) * 100) : 0,
      labs: results
    });
  } catch (error) {
    res.status(500).json({ ok: false, error: error.message });
  }
});

// ── Start ──────────────────────────────────────────────────────────

app.listen(port, "0.0.0.0", () => {
  console.log(`kube exam simulator facilitator listening on ${port}`);
  runProvision(ensureScript).catch((error) => {
    startupError = error.stderr || error.message;
    console.error(startupError);
  });
});
