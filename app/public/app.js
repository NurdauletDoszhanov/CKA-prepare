// ── Selectors ──────────────────────────────────────────────────────
const statusPhase = document.querySelector("#status-phase");
const statusCluster = document.querySelector("#status-cluster");
const statusGrading = document.querySelector("#status-grading");
const timerDisplay = document.querySelector("#timer");
const btnTimerToggle = document.querySelector("#btn-timer-toggle");
const labSelect = document.querySelector("#lab-select");
const labDetailsContainer = document.querySelector("#lab-details-container");
const labBadgeCert = document.querySelector("#lab-badge-cert");
const labBadgeWeight = document.querySelector("#lab-badge-weight");
const labBadgeDomain = document.querySelector("#lab-badge-domain");
const labTitle = document.querySelector("#lab-title");
const labPrompt = document.querySelector("#lab-prompt");
const btnLabSetup = document.querySelector("#btn-lab-setup");
const btnLabVerify = document.querySelector("#btn-lab-verify");
const outputBox = document.querySelector("#output-box");
const btnClearLogs = document.querySelector("#btn-clear-logs");
const reportContainer = document.querySelector("#report-container");
const reportScoreNum = document.querySelector("#report-score-num");
const reportScorePct = document.querySelector("#report-score-pct");
const reportProgressFill = document.querySelector("#report-progress-fill");
const btnRunGrading = document.querySelector("#btn-run-grading");
const btnResetCluster = document.querySelector("#btn-reset-cluster");
const workspaceIframe = document.querySelector("#workspace-iframe");
const tabTerminal = document.querySelector("#tab-terminal");
const tabDesktop = document.querySelector("#tab-desktop");
const terminalOverlay = document.querySelector("#terminal-overlay");
const btnActivateTerminal = document.querySelector("#btn-activate-terminal");

// ── Timer State ────────────────────────────────────────────────────
let timeLeftSeconds = 120 * 60; // 120 minutes
let timerInterval = null;
let timerRunning = false;

function formatTime(seconds) {
  const h = Math.floor(seconds / 3600);
  const m = Math.floor((seconds % 3600) / 60);
  const s = seconds % 60;
  
  const mStr = String(m).padStart(2, "0");
  const sStr = String(s).padStart(2, "0");
  
  if (h > 0) {
    return `${h}:${mStr}:${sStr}`;
  }
  return `${mStr}:${sStr}`;
}

function updateTimerDisplay() {
  timerDisplay.textContent = formatTime(timeLeftSeconds);
  if (timeLeftSeconds <= 0) {
    clearInterval(timerInterval);
    timerRunning = false;
    btnTimerToggle.textContent = "Finished";
    btnTimerToggle.disabled = true;
    appendLog("Time is up! Running overall grading...");
    runOverallGrading();
  }
}

function startTimer() {
  if (timerRunning) return;
  timerRunning = true;
  btnTimerToggle.textContent = "Pause";
  btnTimerToggle.style.background = "";
  timerInterval = setInterval(() => {
    if (timeLeftSeconds > 0) {
      timeLeftSeconds--;
      updateTimerDisplay();
    }
  }, 1000);
}

function pauseTimer() {
  if (!timerRunning) return;
  timerRunning = false;
  clearInterval(timerInterval);
  btnTimerToggle.textContent = "Resume";
  btnTimerToggle.style.background = "var(--color-warning)";
}

btnTimerToggle.addEventListener("click", () => {
  if (timerRunning) {
    pauseTimer();
  } else {
    startTimer();
  }
});

// Start timer on load
startTimer();

// ── Logger Helper ──────────────────────────────────────────────────
function appendLog(text) {
  const timestamp = new Date().toLocaleTimeString();
  outputBox.textContent += `[${timestamp}] ${text}\n`;
  outputBox.scrollTop = outputBox.scrollHeight;
}

btnClearLogs.addEventListener("click", () => {
  outputBox.textContent = "";
});

// ── Dynamic Status Updater ─────────────────────────────────────────
async function refreshStatus() {
  try {
    const response = await fetch("/api/status");
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    const status = await response.json();
    
    statusPhase.textContent = `Phase ${status.phase} Ready`;
    statusCluster.textContent = status.cluster?.state ?? "Unknown";
    
    // Status colors
    if (status.cluster?.state === "ready") {
      statusCluster.style.color = "var(--color-success)";
    } else if (status.cluster?.state === "provisioning") {
      statusCluster.style.color = "var(--color-warning)";
    } else {
      statusCluster.style.color = "var(--color-danger)";
    }

    statusGrading.textContent = status.grading === "configured" ? "Configured" : "Not Configured";
    statusGrading.style.color = status.grading === "configured" ? "var(--color-success)" : "var(--color-danger)";
  } catch (error) {
    statusCluster.textContent = "Error";
    statusCluster.style.color = "var(--color-danger)";
    statusGrading.textContent = "Error";
    statusGrading.style.color = "var(--color-danger)";
  }
}

// ── Load Lab Tasks ────────────────────────────────────────────────
let allLabs = [];

async function loadLabs() {
  try {
    const response = await fetch("/api/labs");
    if (!response.ok) throw new Error("Failed to fetch labs list.");
    const data = await response.json();
    allLabs = data.labs ?? [];
    
    labSelect.innerHTML = `<option value="" disabled selected>-- Select a Task --</option>`;
    
    allLabs.forEach(lab => {
      const option = document.createElement("option");
      option.value = `${lab.cert}/${lab.id}`;
      option.textContent = `[${lab.cert.toUpperCase()}] ${lab.title}`;
      labSelect.appendChild(option);
    });
  } catch (error) {
    appendLog(`Error loading labs: ${error.message}`);
    labSelect.innerHTML = `<option value="" disabled>Error loading tasks</option>`;
  }
}

labSelect.addEventListener("change", async (e) => {
  const [cert, id] = e.target.value.split("/");
  await displayLabDetails(cert, id);
});

async function displayLabDetails(cert, id) {
  try {
    appendLog(`Loading details for ${id}...`);
    const response = await fetch(`/api/labs/${cert}/${id}`);
    if (!response.ok) throw new Error("Could not load details");
    const lab = await response.json();

    // Fill badges & content
    labBadgeCert.textContent = lab.cert.toUpperCase();
    labBadgeWeight.textContent = `Weight: ${lab.weight ?? 1}`;
    labBadgeDomain.textContent = lab.domain ?? "Core";
    labTitle.textContent = lab.title;
    
    // Parse formatting (e.g. bold code styling)
    let formattedPrompt = lab.prompt
      .replace(/\*\*(.*?)\*\*/g, "<strong>$1</strong>")
      .replace(/`(.*?)`/g, "<code style='background:rgba(255,255,255,0.06); padding:2px 4px; border-radius:4px; font-family:var(--font-mono);'>$1</code>");
    labPrompt.innerHTML = formattedPrompt;

    labDetailsContainer.style.display = "flex";
    
    // Bind buttons
    btnLabSetup.onclick = () => runLabSetup(cert, id);
    btnLabVerify.onclick = () => runLabVerify(cert, id);
    
    appendLog(`Loaded task: "${lab.title}"`);
  } catch (error) {
    appendLog(`Error: ${error.message}`);
  }
}

// ── Lab Actions ────────────────────────────────────────────────────
async function runLabSetup(cert, id) {
  btnLabSetup.disabled = true;
  btnLabSetup.textContent = "Seeding...";
  appendLog(`[${id}] Seeding lab state into the cluster...`);
  
  try {
    const response = await fetch(`/api/labs/${cert}/${id}/setup`, { method: "POST" });
    const result = await response.json();
    
    if (!response.ok || result.ok === false) {
      throw new Error(result.error || `HTTP ${response.status}`);
    }
    
    appendLog(`[${id}] Seeding complete. Instructions loaded.`);
    appendLog(`Prompt:\n${result.prompt}`);
    
    // Auto load terminal
    activateConsole();
  } catch (error) {
    appendLog(`[${id}] Seeding failed: ${error.message}`);
  } finally {
    btnLabSetup.disabled = false;
    btnLabSetup.textContent = "Seed State";
  }
}

async function runLabVerify(cert, id) {
  btnLabVerify.disabled = true;
  btnLabVerify.textContent = "Verifying...";
  appendLog(`[${id}] Running lab verifier...`);
  
  try {
    const response = await fetch(`/api/labs/${cert}/${id}/verify`, { method: "POST" });
    const result = await response.json();
    
    if (!response.ok || result.ok === false) {
      throw new Error(result.error || `HTTP ${response.status}`);
    }
    
    const grade = result.grade ?? {};
    appendLog(`[${id}] Verification Complete: ${grade.score}/${grade.max}`);
    
    (grade.checks ?? []).forEach(check => {
      const mark = check.pass ? "✓" : "✗";
      appendLog(`  ${mark} ${check.name}: ${check.detail}`);
    });
  } catch (error) {
    appendLog(`[${id}] Verification error: ${error.message}`);
  } finally {
    btnLabVerify.disabled = false;
    btnLabVerify.textContent = "Verify Task";
  }
}

// ── Overall Grader Summary ──────────────────────────────────────────
async function runOverallGrading() {
  btnRunGrading.disabled = true;
  btnRunGrading.textContent = "Grading...";
  appendLog("Running overall grading across all workspace tasks...");
  
  try {
    const response = await fetch("/api/grade", { method: "POST" });
    const result = await response.json();
    
    if (!response.ok || result.ok === false) {
      throw new Error(result.error || `HTTP ${response.status}`);
    }
    
    appendLog(`Overall Grading Complete! Score: ${result.score}/${result.max} (${result.percentage}%)`);
    
    (result.labs ?? []).forEach(lab => {
      const status = lab.ok ? `${lab.score}/${lab.max}` : "ERROR";
      appendLog(`- [${lab.cert.toUpperCase()}] ${lab.title}: ${status}`);
    });

    // Populate Report Pane
    reportScoreNum.textContent = `${result.score}/${result.max}`;
    reportScorePct.textContent = `(${result.percentage}%)`;
    reportProgressFill.style.width = `${result.percentage}%`;

    let details = reportContainer.querySelector("#report-lab-list");
    if (!details) {
      details = document.createElement("div");
      details.id = "report-lab-list";
      details.className = "report-lab-list";
      reportContainer.appendChild(details);
    }
    details.innerHTML = (result.labs ?? []).map((lab) => {
      const status = lab.ok ? `${lab.score}/${lab.max}` : "ERROR";
      const cls = lab.ok && lab.score === lab.max ? "pass" : "fail";
      return `<div class="report-lab-row ${cls}"><span>[${lab.cert.toUpperCase()}] ${lab.title}</span><strong>${status}</strong></div>`;
    }).join("");

    reportContainer.style.display = "flex";
  } catch (error) {
    appendLog(`Overall Grading error: ${error.message}`);
  } finally {
    btnRunGrading.disabled = false;
    btnRunGrading.textContent = "End Exam & Run Grading";
  }
}

btnRunGrading.addEventListener("click", runOverallGrading);

// ── Factory Reset Cluster ─────────────────────────────────────────
async function performReset() {
  btnResetCluster.disabled = true;
  btnResetCluster.textContent = "Resetting Cluster...";
  appendLog("Requesting factory cluster reset (K3D deletion & restart)...");
  
  try {
    const response = await fetch("/api/reset", { method: "POST" });
    const result = await response.json();
    
    if (!response.ok || result.ok === false) {
      throw new Error(result.error || `HTTP ${response.status}`);
    }
    
    appendLog("Factory reset requested successfully.");
    if (result.stdout) appendLog(result.stdout);
    
    // Refresh connection status
    await refreshStatus();
  } catch (error) {
    appendLog(`Factory reset failed: ${error.message}`);
  } finally {
    btnResetCluster.disabled = false;
    btnResetCluster.textContent = "Factory Reset Cluster";
  }
}

btnResetCluster.addEventListener("click", performReset);

// ── Jumphost Terminal Activation & Swapping ────────────────────────
let currentTab = "terminal"; // "terminal" or "desktop"
let consoleActivated = false;

function activateConsole() {
  consoleActivated = true;
  terminalOverlay.style.display = "none";
  loadActiveTab();
}

function loadActiveTab() {
  if (!consoleActivated) return;
  
  if (currentTab === "terminal") {
    appendLog("Opening jumphost terminal session...");
    workspaceIframe.src = "/terminal/";
  } else {
    appendLog("Opening remote desktop session...");
    workspaceIframe.src = "/desktop/vnc.html?autoconnect=true&resize=remote&path=desktop/websockify";
  }
}

tabTerminal.addEventListener("click", () => {
  currentTab = "terminal";
  tabTerminal.style.color = "#06b6d4";
  tabTerminal.style.borderBottomColor = "#06b6d4";
  tabDesktop.style.color = "var(--text-muted)";
  tabDesktop.style.borderBottomColor = "transparent";
  loadActiveTab();
});

tabDesktop.addEventListener("click", () => {
  currentTab = "desktop";
  tabDesktop.style.color = "#06b6d4";
  tabDesktop.style.borderBottomColor = "#06b6d4";
  tabTerminal.style.color = "var(--text-muted)";
  tabTerminal.style.borderBottomColor = "transparent";
  loadActiveTab();
});

btnActivateTerminal.addEventListener("click", activateConsole);

// ── Startup ────────────────────────────────────────────────────────
refreshStatus();
loadLabs();
setInterval(refreshStatus, 15000);
updateTimerDisplay();
