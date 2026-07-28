// ── Selectors ──────────────────────────────────────────────────────
const examPicker = document.querySelector("#exam-picker");
const appContainer = document.querySelector("#app-container");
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
const labBadgeContext = document.querySelector("#lab-badge-context");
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
const iframeTerminal = document.querySelector("#iframe-terminal");
const iframeDesktop = document.querySelector("#iframe-desktop");
const tabTerminal = document.querySelector("#tab-terminal");
const tabDesktop = document.querySelector("#tab-desktop");
const terminalOverlay = document.querySelector("#terminal-overlay");
const btnActivateTerminal = document.querySelector("#btn-activate-terminal");

// ── Exam / Cert State ─────────────────────────────────────────────
let selectedCert = null; // "cka" | "ckad" | "cks"
let allLabs = [];
let currentLab = null;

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

// ── Exam Picker ───────────────────────────────────────────────────
async function fetchAllLabs() {
  try {
    const response = await fetch("/api/labs");
    if (!response.ok) throw new Error("Failed to fetch labs list.");
    const data = await response.json();
    allLabs = data.labs ?? [];
  } catch (error) {
    allLabs = [];
  }
}

function updatePickerCounts() {
  const ckaCount = allLabs.filter(l => l.cert === "cka").length;
  const ckadCount = allLabs.filter(l => l.cert === "ckad").length;
  const cksCount = allLabs.filter(l => l.cert === "cks").length;
  
  const el = (id, val) => { const e = document.getElementById(id); if (e) e.textContent = val; };
  el("cka-task-count", `${ckaCount} task${ckaCount !== 1 ? "s" : ""}`);
  el("ckad-task-count", `${ckadCount} task${ckadCount !== 1 ? "s" : ""}`);
  el("cks-task-count", `${cksCount} task${cksCount !== 1 ? "s" : ""}`);
}

function selectCert(cert) {
  selectedCert = cert;
  
  // Hide picker, show app
  examPicker.style.display = "none";
  appContainer.style.display = "flex";
  
  // Highlight the active cert pill
  document.querySelectorAll(".cert-pill").forEach(pill => {
    pill.classList.toggle("active", pill.dataset.cert === cert);
  });
  
  // Populate lab dropdown filtered by cert
  populateLabDropdown();
  
  // Reset report and lab details on switch
  labDetailsContainer.style.display = "none";
  reportContainer.style.display = "none";
  
  // Start timer on first cert selection
  if (!timerRunning && timeLeftSeconds > 0) {
    startTimer();
  }
  
  appendLog(`Certification selected: ${cert.toUpperCase()}`);
}

function populateLabDropdown() {
  const filtered = allLabs.filter(lab => lab.cert === selectedCert);
  
  labSelect.innerHTML = `<option value="" disabled selected>-- Select a Task (${filtered.length} available) --</option>`;
  
  filtered.forEach(lab => {
    const option = document.createElement("option");
    option.value = `${lab.cert}/${lab.id}`;
    option.textContent = `${lab.title}`;
    labSelect.appendChild(option);
  });
}

// Exam picker card click handlers
document.querySelectorAll(".exam-card").forEach(card => {
  card.addEventListener("click", () => {
    selectCert(card.dataset.cert);
  });
});

// Cert switcher pill handlers
document.querySelectorAll(".cert-pill").forEach(pill => {
  pill.addEventListener("click", () => {
    selectCert(pill.dataset.cert);
  });
});

// ── Lab selection ─────────────────────────────────────────────────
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
    currentLab = lab;

    // Fill badges & content
    labBadgeCert.textContent = lab.cert.toUpperCase();
    labBadgeWeight.textContent = `Weight: ${lab.weight ?? 1}`;
    labBadgeDomain.textContent = lab.domain ?? "Core";
    labBadgeContext.textContent = `Context: ${lab.context ?? "cluster-1"}`;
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

    // Seed automatically — on the real exam the task's starting state is
    // just already there, there's nothing to click before you can begin.
    await runLabSetup(cert, id);
  } catch (error) {
    appendLog(`Error: ${error.message}`);
  }
}

// ── Lab Actions ────────────────────────────────────────────────────
async function runLabSetup(cert, id) {
  btnLabSetup.disabled = true;
  btnLabSetup.textContent = "Resetting...";
  appendLog(`[${id}] Seeding lab state into the cluster...`);

  try {
    const response = await fetch(`/api/labs/${cert}/${id}/setup`, { method: "POST" });
    const result = await response.json();

    if (!response.ok || result.ok === false) {
      throw new Error(result.error || `HTTP ${response.status}`);
    }

    appendLog(`[${id}] Seeding complete. Instructions loaded.`);
    const context = currentLab?.context ?? "cluster-1";
    appendLog(`Run "kubectl config use-context ${context}" in the terminal before working on this task.`);
    appendLog(`Prompt:\n${result.prompt}`);

    // Auto load terminal
    activateConsole();
  } catch (error) {
    appendLog(`[${id}] Seeding failed: ${error.message}`);
  } finally {
    btnLabSetup.disabled = false;
    btnLabSetup.textContent = "Reset Task";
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
    
    // Filter results to only the selected cert
    const certLabs = (result.labs ?? []).filter(lab => lab.cert === selectedCert);
    let certScore = 0, certMax = 0;
    certLabs.forEach(lab => { certScore += lab.score; certMax += lab.max; });
    const certPct = certMax > 0 ? Math.round((certScore / certMax) * 100) : 0;
    
    appendLog(`${selectedCert.toUpperCase()} Grading Complete! Score: ${certScore}/${certMax} (${certPct}%)`);
    
    certLabs.forEach(lab => {
      const status = lab.ok ? `${lab.score}/${lab.max}` : "ERROR";
      appendLog(`- ${lab.title}: ${status}`);
    });

    // Populate Report Pane
    reportScoreNum.textContent = `${certScore}/${certMax}`;
    reportScorePct.textContent = `(${certPct}%)`;
    reportProgressFill.style.width = `${certPct}%`;

    let details = reportContainer.querySelector("#report-lab-list");
    if (!details) {
      details = document.createElement("div");
      details.id = "report-lab-list";
      details.className = "report-lab-list";
      reportContainer.appendChild(details);
    }
    details.innerHTML = certLabs.map((lab) => {
      const status = lab.ok ? `${lab.score}/${lab.max}` : "ERROR";
      const cls = lab.ok && lab.score === lab.max ? "pass" : "fail";
      return `<div class="report-lab-row ${cls}"><span>${lab.title}</span><strong>${status}</strong></div>`;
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
    if (!iframeTerminal.dataset.loaded) {
      appendLog("Opening jumphost terminal session...");
      iframeTerminal.src = "/terminal/";
      iframeTerminal.dataset.loaded = "true";
    }
    iframeTerminal.style.display = "block";
    iframeDesktop.style.display = "none";
  } else {
    if (!iframeDesktop.dataset.loaded) {
      appendLog("Opening remote desktop session...");
      iframeDesktop.src = "/desktop/vnc.html?autoconnect=true&resize=remote&path=desktop/websockify";
      iframeDesktop.dataset.loaded = "true";
    }
    iframeDesktop.style.display = "block";
    iframeTerminal.style.display = "none";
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
(async () => {
  refreshStatus();
  setInterval(refreshStatus, 15000);
  updateTimerDisplay();
  
  // Fetch labs first to show counts on picker
  await fetchAllLabs();
  updatePickerCounts();
})();
