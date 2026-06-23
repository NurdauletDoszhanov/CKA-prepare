const statusNode = document.querySelector("#status");
const clusterNode = document.querySelector("#cluster");
const terminalNode = document.querySelector("#terminal");
const outputNode = document.querySelector("#output");
const resetButton = document.querySelector("#reset");

async function refreshStatus() {
  try {
    const response = await fetch("/api/status");
    if (!response.ok) {
      throw new Error(`HTTP ${response.status}`);
    }

    const status = await response.json();
    statusNode.textContent = `Phase ${status.phase} ready`;
    statusNode.dataset.state = "ok";
    clusterNode.textContent = status.cluster?.state ?? "Unknown";
    terminalNode.textContent = status.terminal ?? "Unknown";

    if (status.cluster?.nodes?.length) {
      outputNode.textContent = status.cluster.nodes
        .map((node) => `${node.name} ${node.ready ? "Ready" : "NotReady"} ${node.version}`)
        .join("\n");
    } else {
      outputNode.textContent = status.cluster?.error ?? "Cluster is still provisioning.";
    }
  } catch (error) {
    statusNode.textContent = "Unavailable";
    statusNode.dataset.state = "error";
    clusterNode.textContent = "Unknown";
    outputNode.textContent = error.message;
  }
}

async function resetCluster() {
  resetButton.disabled = true;
  resetButton.textContent = "Resetting";
  outputNode.textContent = "Resetting the disposable cluster...";

  try {
    const response = await fetch("/api/reset", { method: "POST" });
    const result = await response.json();

    if (!response.ok || result.ok === false) {
      throw new Error(result.error || `HTTP ${response.status}`);
    }

    outputNode.textContent = result.stdout || "Cluster reset complete.";
    await refreshStatus();
  } catch (error) {
    outputNode.textContent = error.message;
  } finally {
    resetButton.disabled = false;
    resetButton.textContent = "Reset cluster";
  }
}

resetButton.addEventListener("click", resetCluster);
refreshStatus();
setInterval(refreshStatus, 10000);
