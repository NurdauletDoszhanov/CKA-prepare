const statusNode = document.querySelector("#status");

async function refreshStatus() {
  try {
    const response = await fetch("/api/status");
    if (!response.ok) {
      throw new Error(`HTTP ${response.status}`);
    }

    const status = await response.json();
    statusNode.textContent = `Phase ${status.phase} ready`;
    statusNode.dataset.state = "ok";
  } catch (error) {
    statusNode.textContent = "Unavailable";
    statusNode.dataset.state = "error";
  }
}

refreshStatus();
