import express from "express";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const app = express();
const port = Number(process.env.PORT ?? 8080);

app.disable("x-powered-by");

app.get("/api/health", (_req, res) => {
  res.json({
    ok: true,
    service: "kube-exam-simulator-app",
    phase: 0
  });
});

app.get("/api/status", (_req, res) => {
  res.json({
    phase: 0,
    cluster: "not-provisioned",
    terminal: "not-configured",
    grading: "not-configured"
  });
});

app.use(express.static(path.join(__dirname, "..", "public")));

app.get("*", (_req, res) => {
  res.sendFile(path.join(__dirname, "..", "public", "index.html"));
});

app.listen(port, "0.0.0.0", () => {
  console.log(`kube exam simulator app listening on ${port}`);
});
