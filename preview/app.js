const original = "Bro, I was thinking about what you said yesterday. Lowkey, I feel like we should actually give this a shot.";
const cleaned = "Bro, I was thinking about what you said yesterday. Lowkey, I feel like we should actually give this a shot.";
const voicedna = "Bro, I was thinking about what you said yesterday. Lowkey, I feel like we should actually give this a shot.";
const transform = "Hi,\n\nI was reflecting on our conversation yesterday and I think we should give this a try. Let me know what you think.\n\nBest";

const modeOutputs = { verbatim: original, clean: cleaned, voicedna: voicedna, transform: transform };

let currentMode = "verbatim";
document.querySelectorAll(".mode").forEach(b => {
  b.addEventListener("click", () => {
    document.querySelectorAll(".mode").forEach(x => x.classList.remove("active"));
    b.classList.add("active");
    currentMode = b.dataset.mode;
    document.getElementById("output").textContent = modeOutputs[currentMode];
  });
});

const dictateBtn = document.getElementById("dictateBtn");
const status = document.getElementById("status");
const notch = document.getElementById("notch");
const notchText = document.getElementById("notchText");
let recording = false;
dictateBtn.addEventListener("click", () => {
  recording = !recording;
  if (recording) {
    dictateBtn.textContent = "Stop dictation";
    status.textContent = "Recording…";
    notchText.textContent = "Listening…";
    notch.style.background = "#0a0a0a";
    document.getElementById("original").textContent = "—";
    document.getElementById("output").textContent = "—";
  } else {
    dictateBtn.textContent = "Start dictation";
    status.textContent = "Transcribing…";
    notchText.textContent = "Processing…";
    setTimeout(() => {
      document.getElementById("original").textContent = original;
      document.getElementById("output").textContent = modeOutputs[currentMode];
      status.textContent = "Inserted";
      notchText.textContent = "Ready";
      setTimeout(() => { notchText.textContent = "SpeakEZ"; status.textContent = "Idle"; }, 1500);
    }, 600);
  }
});

// Action cards
const actions = [
  { task: "Send proposal by Friday", owner: "Needs confirmation", deadline: "Friday", status: "identified" },
  { task: "Share documents after meeting", owner: "Needs confirmation", deadline: "Not specified", status: "identified" },
];
const ac = document.getElementById("actions");
actions.forEach(a => {
  const d = document.createElement("div");
  d.className = "action-card";
  d.innerHTML = `<strong>${a.task}</strong><br>Owner: ${a.owner} · Deadline: ${a.deadline} · Status: ${a.status}<br><small>Evidence: transcript segment</small>`;
  ac.appendChild(d);
});

const captureBtn = document.getElementById("captureBtn");
captureBtn.addEventListener("click", () => {
  const ok = confirm("Start meeting capture? (Consent required — simulated)");
  if (ok) { status.textContent = "Meeting recording (consented)"; notchText.textContent = "Recording"; }
});
EOF
echo written