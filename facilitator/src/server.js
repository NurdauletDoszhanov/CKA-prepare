import express from "express";
import { spawn } from "node:child_process";
import { access, readFile } from "node:fs/promises";

const app = express();
const port = Number(process.env.PORT ?? 8081);
const kubeconfig = process.env.KUBECONFIG ?? "/shared/config";
const resetScript = "/usr/src/facilitator/scripts/reset-cluster.sh";
const ensureScript = "/usr/src/facilitator/scripts/ensure-cluster.sh";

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
  return new Promise((resolve, reject) => {
    const child = spawn(command, args, {
      env: process.env,
      stdio: ["ignore", "pipe", "pipe"],
      ...options
    });

    let stdout = "";
    let stderr = "";

    child.stdout.on("data", (chunk) => {
      stdout += chunk.toString();
      appendLog("stdout", chunk);
    });

    child.stderr.on("data", (chunk) => {
      stderr += chunk.toString();
      appendLog("stderr", chunk);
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
    const { stdout } = await run("kubectl", [
      "--kubeconfig",
      kubeconfig,
      "get",
      "nodes",
      "-o",
      "json"
    ]);
    const parsed = JSON.parse(stdout);
    const nodes = parsed.items.map((node) => ({
      name: node.metadata.name,
      ready: node.status.conditions.some((condition) => (
        condition.type === "Ready" && condition.status === "True"
      )),
      version: node.status.nodeInfo.kubeletVersion
    }));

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
    phase: 1,
    provisioning: Boolean(provisionInFlight)
  });
});

app.get("/api/status", async (_req, res) => {
  const cluster = await getClusterStatus();

  res.json({
    phase: 1,
    cluster,
    terminal: "configured",
    grading: "not-configured",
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

app.listen(port, "0.0.0.0", () => {
  console.log(`kube exam simulator facilitator listening on ${port}`);
  runProvision(ensureScript).catch((error) => {
    startupError = error.stderr || error.message;
    console.error(startupError);
  });
});
