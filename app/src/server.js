import express from "express";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const app = express();
const port = Number(process.env.PORT ?? 8080);
const facilitatorUrl = process.env.FACILITATOR_URL ?? "http://facilitator:8081";

app.disable("x-powered-by");
app.use(express.json());

async function getFacilitatorJson(pathname, options = {}) {
  const response = await fetch(`${facilitatorUrl}${pathname}`, options);
  const body = await response.text();
  const parsed = body ? JSON.parse(body) : {};

  if (!response.ok) {
    const error = new Error(parsed.error || `facilitator returned HTTP ${response.status}`);
    error.status = response.status;
    error.body = parsed;
    throw error;
  }

  return parsed;
}

app.get("/api/health", (_req, res) => {
  res.json({
    ok: true,
    service: "kube-exam-simulator-app",
    phase: 7
  });
});

app.get("/api/status", async (_req, res) => {
  try {
    const status = await getFacilitatorJson("/api/status");
    res.json(status);
  } catch (error) {
    res.status(error.status ?? 503).json({
      phase: 7,
      cluster: {
        state: "unknown",
        kubeconfig: false,
        nodes: [],
        error: error.body?.error ?? error.message
      },
      terminal: "configured",
      grading: "configured"
    });
  }
});

app.get("/api/logs", async (_req, res) => {
  try {
    const logs = await getFacilitatorJson("/api/logs");
    res.json(logs);
  } catch (error) {
    res.status(error.status ?? 503).json(error.body ?? { error: error.message });
  }
});

app.post("/api/reset", async (_req, res) => {
  try {
    const result = await getFacilitatorJson("/api/reset", {
      method: "POST",
      headers: {
        "content-type": "application/json"
      },
      body: "{}"
    });
    res.json(result);
  } catch (error) {
    res.status(error.status ?? 500).json(error.body ?? { error: error.message });
  }
});

// ── Lab API proxy ──────────────────────────────────────────────────

app.get("/api/labs", async (_req, res) => {
  try {
    const data = await getFacilitatorJson("/api/labs");
    res.json(data);
  } catch (error) {
    res.status(error.status ?? 503).json(error.body ?? { error: error.message });
  }
});

app.get("/api/labs/:cert/:id", async (req, res) => {
  try {
    const data = await getFacilitatorJson(`/api/labs/${req.params.cert}/${req.params.id}`);
    res.json(data);
  } catch (error) {
    res.status(error.status ?? 404).json(error.body ?? { error: error.message });
  }
});

app.post("/api/labs/:cert/:id/setup", async (req, res) => {
  try {
    const data = await getFacilitatorJson(`/api/labs/${req.params.cert}/${req.params.id}/setup`, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: "{}"
    });
    res.json(data);
  } catch (error) {
    res.status(error.status ?? 500).json(error.body ?? { error: error.message });
  }
});

app.post("/api/labs/:cert/:id/verify", async (req, res) => {
  try {
    const data = await getFacilitatorJson(`/api/labs/${req.params.cert}/${req.params.id}/verify`, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: "{}"
    });
    res.json(data);
  } catch (error) {
    res.status(error.status ?? 500).json(error.body ?? { error: error.message });
  }
});

app.post("/api/grade", async (_req, res) => {
  try {
    const data = await getFacilitatorJson("/api/grade", {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: "{}"
    });
    res.json(data);
  } catch (error) {
    res.status(error.status ?? 500).json(error.body ?? { error: error.message });
  }
});

app.use(express.static(path.join(__dirname, "..", "public")));

app.get("*", (_req, res) => {
  res.sendFile(path.join(__dirname, "..", "public", "index.html"));
});

app.listen(port, "0.0.0.0", () => {
  console.log(`kube exam simulator app listening on ${port}`);
});
