"use strict";

const samplePrompt = "Draft Maya a short follow-up confirming what I owe her.";
const sampleDraft = [
  "Hi Maya,",
  "",
  "I’ll send you two options by Thursday so you have them for Friday’s team review.",
  "",
  "Thanks!",
].join("\n");

const excerpt = document.getElementById("excerpt");
const attach = document.getElementById("attach");
const sample = document.getElementById("sample");
const composer = document.getElementById("composer");
const prompt = document.getElementById("prompt");
const context = document.getElementById("context-state");
const contextText = document.getElementById("context-text");
const ask = document.getElementById("ask");
const result = document.getElementById("result");
const resultTitle = document.getElementById("result-title");
const receipt = document.getElementById("receipt-text");
const draft = document.getElementById("draft");
const copy = document.getElementById("copy");
const discard = document.getElementById("discard");
const reset = document.getElementById("reset");
const feedback = document.getElementById("feedback");

let attached = false;
let draftRevision = 0;

function announce(message) {
  feedback.textContent = message;
}

function updateAsk() {
  ask.disabled = !attached || prompt.value.trim() === "";
}

function updateAttachment() {
  attach.setAttribute("aria-pressed", String(attached));
  attach.textContent = attached ? "Remove excerpt" : "Attach excerpt";
  context.dataset.attached = String(attached);
  contextText.textContent = attached ? "Client call excerpt attached" : "No excerpt attached";
  updateAsk();
}

function updateCopy() {
  copy.disabled = draft.value.trim() === "";
  copy.textContent = "Copy draft";
}

function clearResult() {
  draftRevision += 1;
  result.hidden = true;
  result.querySelector("details").open = false;
  receipt.textContent = "";
  draft.value = "";
  updateCopy();
}

attach.addEventListener("click", () => {
  attached = !attached;
  updateAttachment();
  announce(attached ? "Client call excerpt attached." : "Client call excerpt removed.");
});

sample.addEventListener("click", () => {
  if (prompt.value.trim() === "") {
    prompt.value = samplePrompt;
    updateAsk();
    announce("Sample voice text loaded. You can edit your instruction.");
    sample.classList.remove("sample-played");
    requestAnimationFrame(() => sample.classList.add("sample-played"));
  } else {
    announce("Your instruction is already filled in. Clear it to load the sample voice text.");
  }
  prompt.focus();
});

prompt.addEventListener("input", updateAsk);

composer.addEventListener("submit", (event) => {
  event.preventDefault();
  if (ask.disabled) return;

  // The preview uses one prepared response for this sample transcript.
  draftRevision += 1;
  receipt.textContent = excerpt.textContent;
  draft.value = sampleDraft;
  result.hidden = false;
  result.querySelector("details").open = true;
  updateCopy();
  resultTitle.focus();
  announce("Prepared draft ready. The exact attached excerpt is shown in the context receipt.");
});

draft.addEventListener("input", () => {
  draftRevision += 1;
  updateCopy();
});

copy.addEventListener("click", async () => {
  const revision = draftRevision;
  const value = draft.value;
  try {
    await navigator.clipboard.writeText(value);
    if (revision !== draftRevision) return;
    copy.textContent = "Copied";
    announce("Draft copied to the clipboard.");
  } catch {
    if (revision !== draftRevision) return;
    draft.focus();
    draft.select();
    announce("Draft selected. Use your keyboard’s copy command.");
    copy.textContent = "Copy unavailable";
  }
});

discard.addEventListener("click", () => {
  clearResult();
  ask.disabled ? prompt.focus() : ask.focus();
  announce("Draft discarded. Your instruction and attachment are available in the composer.");
});

reset.addEventListener("click", () => {
  composer.reset();
  attached = false;
  updateAttachment();
  clearResult();
  prompt.focus();
  announce("Preview reset.");
});
