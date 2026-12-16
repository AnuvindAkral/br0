'use strict';

const $ = (selector, root = document) => root.querySelector(selector);
const $$ = (selector, root = document) => [...root.querySelectorAll(selector)];
const escapeText = value => String(value).replace(/[&<>"']/g, character => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[character]);
const icon = name => `<svg aria-hidden="true"><use href="icons.svg#${name}"></use></svg>`;
const iconButton = (name, label, action, extra = '') => `<button class="icon-button ${extra}" data-action="${action}" aria-label="${label}" title="${label}">${icon(name)}</button>`;
const backHeading = (title, detail = '') => `<div class="panel-heading"><div class="panel-heading-left">${iconButton('arrow-left', 'Back to overview', 'overview', 'back-button')}<h2>${title}</h2></div><span class="subtle">${detail}</span></div>`;
const seededClips = [
  { id: 1, text: 'Monday works. Let’s keep Friday for a quick check-in.', source: 'Notes', age: '2m ago' },
  { id: 2, text: 'Make the next step small enough to start today.', source: 'Your draft', age: '8m ago' },
  { id: 3, text: 'https://example.com/design-review', source: 'Sample link', age: '14m ago' },
  { id: 4, text: 'The source stays beside the draft, so the decision is easier to check.', source: 'Design notes', age: '21m ago' },
  { id: 5, text: 'Could we look at the compact layout before changing the wider view?', source: 'Sample message', age: '32m ago' },
  { id: 6, text: 'A useful meeting note keeps decisions, questions and next steps distinct.', source: 'Meeting notes', age: '45m ago' },
  { id: 7, text: 'Bring the original passage. We can improve the wording together.', source: 'Your draft', age: '1h ago' },
  { id: 8, text: 'Try the smallest version with three people, then compare what happened.', source: 'Project checkpoint', age: '1h ago' },
  { id: 9, text: 'Keep the keyboard path complete. Hover should be an extra way in.', source: 'Design notes', age: '2h ago' },
  { id: 10, text: 'Today: review the source, send the draft, take a proper break.', source: 'Morning note', age: '2h ago' }
];
const utterances = [
  { speaker: 'Speaker 1', text: 'Let’s keep the first version small. The source and the draft should stay together.' },
  { speaker: 'Speaker 2', text: 'Agreed. We can try it with three people and compare the notes on Monday.' },
  { speaker: 'Speaker 1', text: 'I’ll put the open questions in the review. We don’t need to solve everything today.' },
  { speaker: 'Speaker 2', text: 'The compact view feels useful. Keep the next action clear and the rest within reach.' },
  { speaker: 'Speaker 1', text: 'Let’s write down what changed and check it against the original conversation.' }
];
const guideSteps = [
  { title: 'Open the layout menu.', copy: 'Click the highlighted Layout control in the sample app below.', target: '#dummy-layout', button: 'Open menu' },
  { title: 'Give the source its own column.', copy: 'Choose Two columns to keep your draft beside the original.', target: '#dummy-columns', button: 'Two columns' },
  { title: 'Bring the original into view.', copy: 'Place the sample source on the left, ready to compare.', target: '#dummy-source', button: 'Place source' },
  { title: 'Now you can compare them.', copy: 'Source beside draft. Only the sample app changed.', target: null, button: 'Try again' }
];
const readingLines = [
  'A good idea doesn’t always arrive in a straight line.',
  'Sometimes you need to say it aloud, then give it a little room.',
  'Keep the useful part. Leave the rest for later.',
  'You can come back when the next step is clear.'
];
const mediaQuery = matchMedia('(prefers-reduced-motion: reduce)');
const state = {
  view: 'overview', lastView: 'overview', outline: 'sidekick', width: 560, actualWidth: 560,
  pinned: true, closed: false, theme: 'default', reduced: mediaQuery.matches,
  mediaPlaying: true, shuffled: false, trackIndex: 0,
  favorites: new Set([2, 8]), clipTab: 'recent', selectedClip: 0,
  guideStep: 0, guideMenu: false, guideColumns: false, guideSource: false,
  readerPlaying: false, readerLine: 0, readerSize: 20,
  dictation: { active: false, word: 0, seconds: 0, startedAt: null, receipt: null }, presenting: false,
  meterMode: 'waveform', meeting: { started: false, ended: false, paused: false, seconds: 0, line: 0, word: 0, finals: [], saved: false, showActions: false, reviewActions: [false, false, false], keptNote: '' },
  touring: false
};
const timers = { dwell: null, close: null, meeting: null, meter: null, reader: null, dictation: null, tour: null, feedback: null, transition: null };
const island = $('#island');
const body = $('#island-body');
const position = $('#notch-position');
let tourIndex = 0;
let meterFrame = 0;

function clearTimer(name) {
  if (timers[name] !== null) clearTimeout(timers[name]);
  timers[name] = null;
}

function notify(message) {
  $('#feedback').textContent = message;
  $('#feedback').classList.add('visible');
  clearTimer('feedback');
  timers.feedback = setTimeout(() => { timers.feedback = null; $('#feedback').classList.remove('visible'); }, 4000);
}

function contentHeight() {
  const narrow = state.actualWidth < 486;
  switch (state.view) {
    case 'clipboard': return narrow ? 415 : 400;
    case 'meeting': return state.meeting.started ? (narrow ? 316 : 288) : (narrow ? 332 : 300);
    case 'reader': return narrow ? 345 : 330;
    case 'guide': return narrow ? 286 : 244;
    case 'dictation': return narrow ? 268 : 230;
    default: return narrow ? 224 : 210;
  }
}

function shapePath(width, height) {
  const left = 12;
  const right = width - 12;
  const radius = state.outline === 'focus' ? 30 : 23;
  const bottom = height;
  const neck = 24;
  if (state.outline === 'sidekick' && state.view === 'overview') {
    const split = Math.round(width * .505);
    return `M0 0 C12 0 12 14 12 ${neck} V${bottom - 39} Q12 ${bottom - 16} 35 ${bottom - 16} H${split - 17} Q${split - 2} ${bottom - 16} ${split + 1} ${bottom - 8} Q${split + 4} ${bottom} ${split + 21} ${bottom} H${right - 23} Q${right} ${bottom} ${right} ${bottom - 23} V${neck} C${right} 14 ${right} 0 ${width} 0 Z`;
  }
  return `M0 0 C12 0 12 14 ${left} ${neck} V${bottom - radius} Q${left} ${bottom} ${left + radius} ${bottom} H${right - radius} Q${right} ${bottom} ${right} ${bottom - radius} V${neck} C${right} 14 ${right} 0 ${width} 0 Z`;
}

function updateGeometry() {
  const available = $('#desktop').clientWidth - 16;
  state.actualWidth = Math.min(state.width, state.outline === 'focus' ? 460 : 560, available);
  position.style.width = `${state.actualWidth}px`;
  position.classList.toggle('is-narrow', state.actualWidth < 486);
  const height = contentHeight();
  island.style.height = `${state.closed ? 32 : height}px`;
  $('#island-path').setAttribute('d', shapePath(state.actualWidth, height));
  const shape = $('.island-shape');
  shape.setAttribute('viewBox', `0 0 ${state.actualWidth} ${height}`);
  shape.setAttribute('preserveAspectRatio', 'none');
  updateGuideHighlight();
}

function renderOverview() {
  const tracks = [{ title: 'Open water', artist: 'Kaito · sample track' }, { title: 'A little daylight', artist: 'Nori · sample track' }, { title: 'Room to think', artist: 'Hana · sample track' }];
  const track = tracks[state.trackIndex];
  body.innerHTML = `<div class="overview-grid"><section class="media-bay" aria-label="Simulated playback"><div class="track-info"><div class="cover-art" aria-label="Original geometric sample album cover" role="img"></div><div class="track-text"><p class="track-title">${track.title}</p><p class="track-artist">${track.artist}</p></div></div><div class="media-transport">${iconButton('skip-back', 'Previous sample track', 'previous')}${iconButton(state.mediaPlaying ? 'pause' : 'play', state.mediaPlaying ? 'Pause demo playback' : 'Play demo playback', 'playPause', 'play-button')}${iconButton('skip-forward', 'Next sample track', 'next')}<button class="icon-button shuffle-button" data-action="shuffle" aria-label="Shuffle sample tracks" aria-pressed="${state.shuffled}">${icon('shuffle')}</button></div><div class="media-progress" aria-hidden="true"><span></span></div><div class="media-meta"><span>0:42</span><span>Demo playback</span><span>3:18</span></div></section><section class="today-bay" aria-label="Sample today and clipboard"><div class="bay-title"><span>Today</span><small>Tue 24</small></div><div class="calendar-event"><div><strong>Design catch-up</strong><p>10:30 · 25 min · sample</p></div>${iconButton('mic', 'Open meeting demo', 'meeting', 'meeting-launch')}</div><div class="clips-launch"><button class="bay-link" data-action="clipboard">${icon('clipboard')}Clipboard</button><span class="clip-count">10 recent</span></div><div class="quick-actions"><button data-action="guide">${icon('cursor')}Guide</button><button data-action="reader">${icon('reader')}Read</button><button data-action="talk">${icon('mic')}Talk</button></div></section></div>`;
}

function visibleClips() {
  return state.clipTab === 'favorites' ? seededClips.filter(clip => state.favorites.has(clip.id)) : seededClips;
}

function renderClipboard() {
  const clips = visibleClips();
  state.selectedClip = Math.min(state.selectedClip, Math.max(0, clips.length - 1));
  body.innerHTML = `${backHeading('A useful little shelf.', 'Sample clips')}<div class="clips-toolbar"><div class="segmented" aria-label="Clipboard list"><button data-action="recent" aria-pressed="${state.clipTab === 'recent'}">Recent <span>10</span></button><button data-action="favorites" aria-pressed="${state.clipTab === 'favorites'}">Favorites <span>${state.favorites.size}</span></button></div><span>In this preview</span></div><div class="clip-list" aria-label="${state.clipTab === 'recent' ? 'Recent sample clips' : 'Favorite sample clips'}">${clips.length ? clips.map((clip, index) => `<div class="clip-row ${index === state.selectedClip ? 'selected' : ''}" data-clip-row="${index}"><button class="clip-copy" data-action="copy" data-id="${clip.id}" data-index="${index}" aria-label="Copy: ${escapeText(clip.text)}"><span>${escapeText(clip.text)}</span><small>${clip.source} · ${clip.age}</small></button><button class="icon-button clip-favorite" data-action="favorite" data-id="${clip.id}" aria-label="${state.favorites.has(clip.id) ? 'Remove favorite' : 'Save favorite'}" aria-pressed="${state.favorites.has(clip.id)}">${icon('star')}</button></div>`).join('') : '<p class="empty-clips">Nothing saved here yet.<br>Star a recent clip to keep it within reach.</p>'}</div><div class="panel-footer"><span>Copy a line. Keep the good ones.</span><span>↑ ↓ select · Enter copy</span></div>`;
}

function renderMeetingConsent() {
  body.innerHTML = `${backHeading('Before we begin.', 'Meeting demo')}<div class="consent-title">${icon('mic')}<h2>Keep everyone in the loop.</h2></div><p class="consent-copy">In the real app, start recording only after everyone agrees. This preview uses synthetic text and a simulated audio graph.</p><label class="consent-check"><input id="demo-consent" type="checkbox">I understand this demo uses sample content, with no microphone or Mac audio.</label><div class="button-row"><button class="primary-button" id="start-demo" data-action="start-meeting" disabled>${icon('play')}Start demo</button><button class="secondary-button" data-action="overview">Back</button></div><p class="consent-note">No real recording, participant identification or audio permissions.</p>`;
}

function clock(seconds) {
  const value = Math.floor(seconds);
  return `${String(Math.floor(value / 60)).padStart(2, '0')}:${String(value % 60).padStart(2, '0')}`;
}

function transcriptMarkup() {
  const meeting = state.meeting;
  const sentence = utterances[meeting.line % utterances.length];
  const words = sentence.text.split(' ');
  const finalLines = meeting.finals.map(line => `<p class="transcript-line"><span>${line.speaker} · ${line.time}</span>${escapeText(line.text)}</p>`).join('');
  return `<div id="final-lines">${finalLines}</div><p class="transcript-line current" id="current-line"><span>${sentence.speaker} · ${clock(meeting.seconds)}</span><span class="current-words" style="font-size:inherit;line-height:inherit;display:inline">${escapeText(words.slice(0, Math.max(1, meeting.word)).join(' '))}</span><span class="partial-word" style="font-size:inherit;line-height:inherit;display:inline">${meeting.ended ? '' : ' …'}</span></p>`;
}

function meetingActionsMarkup() {
  const actions = ['Try the compact layout with three people.', 'Compare the sample notes on Monday.', 'Keep open questions beside the draft.'];
  return `<div class="action-list"><p>Illustrative follow-ups · review before using</p>${actions.map((text, index) => `<label><input type="checkbox" data-meeting-action="${index}" ${state.meeting.reviewActions[index] ? 'checked' : ''}>${text}</label>`).join('')}</div>`;
}

function meterMarkup() {
  if (state.meterMode === 'ascii') return '<pre class="ascii-meter" id="ascii-meter" aria-label="Simulated sample audio dot matrix">· · ⠂ ⠆ ⠒ ⠲ ⠶ ⠿ ⠶ ⠲ ⠒ ⠆ ⠂ · ·</pre>';
  return `<div class="waveform" aria-label="Simulated sample audio waveform">${Array.from({ length: 52 }, (_, index) => `<i style="height:${5 + ((index * 7) % 20)}px"></i>`).join('')}</div>`;
}

function renderMeeting() {
  if (!state.meeting.started) { renderMeetingConsent(); return; }
  const meeting = state.meeting;
  const status = meeting.ended ? 'Demo ended' : meeting.paused ? 'Demo paused' : 'Live demo';
  body.innerHTML = `<div class="panel-heading"><div class="panel-heading-left">${iconButton('arrow-left', 'Back to overview', 'overview', 'back-button')}<h2>Design catch-up</h2></div><span class="meeting-clock" id="meeting-clock">${clock(meeting.seconds)}</span></div><div class="bay-title"><span class="live-label ${!meeting.paused && !meeting.ended ? 'capture-active' : ''}" id="live-label">${status}</span><span class="section-label">Sample text + audio · speakers illustrative</span></div><div class="audio-strip" id="audio-strip">${meterMarkup()}<button class="icon-button meter-toggle" data-action="meter" aria-label="${state.meterMode === 'waveform' ? 'Show sample dot matrix' : 'Show sample waveform'}" title="Switch sample audio visualization">${icon(state.meterMode === 'waveform' ? 'dots' : 'waveform')}</button></div><div id="meeting-reading">${meeting.showActions ? meetingActionsMarkup() : `<div class="transcript" id="transcript" aria-label="Synthetic meeting transcript">${transcriptMarkup()}</div>`}</div><div class="meeting-actions"><div>${meeting.ended ? `<button class="secondary-button" data-action="restart-meeting">${icon('play')}New demo</button>` : `<button class="secondary-button" data-action="pause-meeting">${icon(meeting.paused ? 'play' : 'pause')}${meeting.paused ? 'Resume' : 'Pause'}</button><button class="secondary-button end-button" data-action="end-meeting">${icon('stop')}End</button>`}</div><div><button class="secondary-button" data-action="meeting-actions" aria-pressed="${meeting.showActions}">${icon(meeting.showActions ? 'reader' : 'flag')}${meeting.showActions ? 'Transcript' : 'Actions'}</button><button class="secondary-button" data-action="save-note" ${meeting.saved ? 'disabled' : ''}>${icon(meeting.saved ? 'check' : 'save')}${meeting.saved ? 'Kept' : 'Keep note'}</button></div></div>`;
  scrollTranscript();
}

function renderGuide() {
  const step = guideSteps[state.guideStep];
  body.innerHTML = `${backHeading('A nudge, right on screen.', 'Demo Guide')}<div class="guide-content"><div class="guide-icon">${icon('cursor')}</div><div><h2>${step.title}</h2><p class="guide-copy">${step.copy}</p></div></div><div class="guide-footer"><span class="guide-step">${Math.min(state.guideStep + 1, 3)} / 3 steps</span><div class="button-row">${state.guideStep < 3 ? '<button class="secondary-button" data-action="guide-next">Next</button>' : ''}<button class="primary-button" data-action="guide-perform">${icon(state.guideStep === 3 ? 'steps' : 'cursor')}${step.button}</button></div></div><p class="guide-caption">Demo app only. No screen reading or real application control.</p>`;
  renderDummyApp();
}

function renderDummyApp() {
  $('#dummy-menu').hidden = !state.guideMenu;
  $('#dummy-document').classList.toggle('two-column', state.guideColumns);
  $('.dummy-second').hidden = !state.guideColumns;
  $('#dummy-source').textContent = state.guideSource ? 'Source placed · demo' : 'Place the source here';
  $('.dummy-second p').textContent = state.guideSource ? '“Monday works. Let’s keep Friday for a quick check-in.”' : 'Your selected source will appear here.';
  updateGuideHighlight();
}

function updateGuideHighlight() {
  const app = $('#dummy-app');
  const targetSelector = guideSteps[state.guideStep].target;
  const highlight = $('#guide-highlight');
  const cursor = $('#guide-cursor');
  if (state.view !== 'guide' || state.closed || !targetSelector || app.hidden) {
    highlight.hidden = true;
    cursor.setAttribute('hidden', '');
    return;
  }
  const target = $(targetSelector);
  if (!target || target.getClientRects().length === 0) return;
  const rect = target.getBoundingClientRect();
  const parent = app.getBoundingClientRect();
  highlight.hidden = false;
  cursor.removeAttribute('hidden');
  Object.assign(highlight.style, { left: `${rect.left - parent.left - 4}px`, top: `${rect.top - parent.top - 4}px`, width: `${rect.width + 8}px`, height: `${rect.height + 8}px` });
  Object.assign(cursor.style, { left: `${rect.left - parent.left + rect.width - 9}px`, top: `${rect.top - parent.top + rect.height - 4}px` });
}

function renderReader() {
  body.innerHTML = `${backHeading('A little room to read.', 'Sample script')}<div class="reader-lines" id="reader-lines" style="--reader-size:${state.readerSize}px" tabindex="0" aria-label="Sample reader script">${readingLines.map((line, index) => `<p class="reader-line ${index === state.readerLine ? 'current' : ''}">${escapeText(line)}</p>`).join('')}</div><div class="reader-toolbar"><div>${iconButton('skip-back', 'Previous reader line', 'reader-previous')}${iconButton(state.readerPlaying ? 'pause' : 'play', state.readerPlaying ? 'Pause sample reader' : 'Play sample reader', 'reader-play', 'play-button')}${iconButton('skip-forward', 'Next reader line', 'reader-next')}</div><span>${state.readerLine + 1} / ${readingLines.length}</span><div><button class="icon-button" data-action="reader-smaller" aria-label="Smaller reader text">A−</button><button class="icon-button" data-action="reader-larger" aria-label="Larger reader text">A+</button></div></div><p class="consent-note">${state.reduced ? 'Reduced motion · manual line navigation stays available.' : 'Sample script · manual navigation always takes priority.'}</p>`;
  const lines = $$('.reader-line');
  const scroller = $('#reader-lines');
  scroller.scrollTop = Math.max(0, lines[state.readerLine].offsetTop - lines[0].offsetTop - 10);
}

const dictationText = 'Monday works. Let’s keep Friday for a quick check-in.';

function renderDictation() {
  const dictation = state.dictation;
  const words = dictationText.split(' ');
  const liveText = words.slice(0, dictation.word).join(' ');
  const receipt = dictation.receipt;
  body.innerHTML = `${backHeading(dictation.active ? 'Listening.' : receipt ? 'Thought captured.' : 'Say it your way.', 'Dictation demo')}<div class="audio-strip">${meterMarkup()}<button class="icon-button" data-action="dictation-meter" aria-label="Switch sample audio visualization">${icon(state.meterMode === 'waveform' ? 'dots' : 'waveform')}</button></div><p class="dictation-words" id="dictation-words">${dictation.active ? escapeText(liveText || 'A thought is taking shape…') : receipt ? escapeText(receipt.text) : 'Start a sample thought. Stop to place it in the field below.'}</p><div class="dictation-footer"><button class="primary-button" data-action="${dictation.active ? 'stop-dictation' : 'start-dictation'}">${icon(dictation.active ? 'stop' : 'mic')}${dictation.active ? 'Stop & insert demo' : 'Start listening demo'}</button><span class="meeting-clock" id="dictation-clock">${clock(dictation.seconds)}</span></div>${receipt && !dictation.active ? `<p class="dictation-receipt">Recent · ${escapeText(receipt.date)} · started ${escapeText(receipt.time)}</p>` : `<p class="dictation-receipt ${dictation.active ? 'capture-active' : ''}">Sample words + audio graph · no microphone</p>`}`;
}

function startDictationDemo() {
  if (state.presenting) { notify('Turn off the presentation demo to show the notch.'); return; }
  state.dictation = { active: true, word: 1, seconds: 0, startedAt: new Date(), receipt: state.dictation.receipt };
  setView('dictation');
  $('#dictation-field').focus({ preventScroll: true });
}

function stopDictationDemo() {
  if (!state.dictation.active) return;
  const dictation = state.dictation;
  dictation.active = false;
  const text = dictationText.split(' ').slice(0, Math.max(1, dictation.word)).join(' ');
  const field = $('#dictation-field');
  field.value += (field.value ? '\n' : '') + text;
  dictation.receipt = { text, seconds: dictation.seconds, date: dictation.startedAt.toLocaleDateString(undefined, { day: 'numeric', month: 'short', year: 'numeric' }), time: dictation.startedAt.toLocaleTimeString(undefined, { hour: '2-digit', minute: '2-digit' }) };
  renderDictation();
  syncActivity();
  notify('Sample words inserted into the demo text field.');
}

function dictationTick() {
  timers.dictation = null;
  if (state.view !== 'dictation' || !state.dictation.active || state.closed || document.hidden) return;
  state.dictation.seconds += .5;
  state.dictation.word = Math.min(dictationText.split(' ').length, state.dictation.word + 1);
  if ($('#dictation-words')) $('#dictation-words').textContent = dictationText.split(' ').slice(0, state.dictation.word).join(' ');
  if ($('#dictation-clock')) $('#dictation-clock').textContent = clock(state.dictation.seconds);
  timers.dictation = setTimeout(dictationTick, 500);
}

function render() {
  island.className = `island outline-${state.outline}${state.closed ? ' is-closed' : ''}`;
  island.dataset.view = state.view;
  $('#island-content').inert = state.closed;
  $('#island-content').setAttribute('aria-hidden', String(state.closed));
  $('#pin').setAttribute('aria-pressed', String(state.pinned));
  $('#pin').setAttribute('aria-label', state.pinned ? 'Unpin notch' : 'Pin notch');
  $('#pin').innerHTML = icon(state.pinned ? 'pin' : 'pin-off');
  $('#header-state').textContent = state.view === 'overview' ? state.outline[0].toUpperCase() + state.outline.slice(1) : state.view === 'meeting' ? 'Meeting demo' : state.view === 'guide' ? 'Guide demo' : state.view;
  $('#desktop-note').hidden = state.view === 'guide';
  $('#dummy-app').hidden = state.view !== 'guide';
  $('#dictation-app').hidden = state.view !== 'dictation';
  $('#desktop').classList.toggle('has-dictation', state.view === 'dictation');
  const renderers = { overview: renderOverview, clipboard: renderClipboard, meeting: renderMeeting, guide: renderGuide, reader: renderReader, dictation: renderDictation };
  if (renderers[state.view]) renderers[state.view]();
  $$('#state-options button').forEach(button => button.setAttribute('aria-pressed', String(button.dataset.view === state.view)));
  $$('#shape-options button').forEach(button => button.setAttribute('aria-pressed', String(button.dataset.outline === state.outline)));
  document.body.classList.toggle('theme-artwork', state.theme === 'artwork');
  document.body.classList.toggle('reduce-motion', state.reduced);
  $('#stage-footnote').textContent = state.view === 'meeting' ? 'Synthetic meeting demo. Pauses when this view is hidden.' : state.view === 'guide' ? 'Cursor-led guidance in a dummy application. Every step is simulated.' : 'A desktop simulation. No audio, screen or app access.';
  updateGeometry();
  syncActivity();
}

function setView(view, { pin = true, tour = false } = {}) {
  if (state.presenting && view !== 'idle') { notify('Turn off the presentation demo to show the notch.'); return; }
  if (!tour && state.touring) stopTour();
  clearTimer('dwell');
  clearTimer('close');
  if (view === 'hover') {
    state.pinned = false;
    closeNotch({ preserveTour: tour });
    timers.dwell = setTimeout(() => setView('overview', { pin: false, tour }), 180);
    return;
  }
  if (view === 'idle') { closeNotch({ preserveTour: tour }); return; }
  if (state.view === 'dictation' && view !== 'dictation') state.dictation.active = false;
  state.view = view;
  state.lastView = view;
  state.closed = false;
  state.pinned = pin;
  render();
  island.classList.add('is-changing');
  clearTimer('transition');
  timers.transition = setTimeout(() => { timers.transition = null; island.classList.remove('is-changing'); }, state.reduced ? 0 : 280);
}

function closeNotch({ preserveTour = false } = {}) {
  if (!preserveTour && state.touring) stopTour();
  if (state.view !== 'idle') state.lastView = state.view;
  state.closed = true;
  state.pinned = false;
  if (state.view === 'meeting' && state.meeting.started && !state.meeting.ended) state.meeting.paused = true;
  state.readerPlaying = false;
  state.dictation.active = false;
  state.view = 'idle';
  render();
}

async function copyClip(id) {
  const clip = seededClips.find(item => item.id === id);
  if (!clip) return;
  try {
    if (!navigator.clipboard?.writeText) throw new Error('Clipboard unavailable');
    await navigator.clipboard.writeText(clip.text);
    notify('Copied to your clipboard.');
    $('#manual-copy').hidden = true;
  } catch {
    notify('Clipboard access was blocked. The text is ready to copy below.');
    $('#manual-copy').hidden = false;
    $('#copy-text').value = clip.text;
    $('#copy-text').focus();
    $('#copy-text').select();
  }
}

function favoriteClip(id) {
  if (state.favorites.has(id)) state.favorites.delete(id);
  else if (state.favorites.size < 10) state.favorites.add(id);
  renderClipboard();
  notify(state.favorites.has(id) ? 'Kept in this preview’s favorites.' : 'Removed from favorites.');
}

function startMeetingDemo() {
  state.meeting = { started: true, ended: false, paused: false, seconds: 0, line: 0, word: 1, finals: [], saved: false, showActions: false, reviewActions: [false, false, false], keptNote: '' };
  state.view = 'meeting';
  state.closed = false;
  state.pinned = true;
  render();
}

function scrollTranscript() {
  const transcript = $('#transcript');
  if (transcript && transcript.dataset.manual !== 'true') transcript.scrollTop = transcript.scrollHeight;
}

function updateTranscript() {
  const meeting = state.meeting;
  const sentence = utterances[meeting.line % utterances.length];
  meeting.word += state.reduced ? 2 : 1;
  if (meeting.word > sentence.text.split(' ').length) {
    meeting.finals.push({ speaker: sentence.speaker, text: sentence.text, time: clock(meeting.seconds) });
    meeting.finals = meeting.finals.slice(-5);
    meeting.line += 1;
    meeting.word = 1;
  }
  const transcript = $('#transcript');
  if (transcript) {
    transcript.innerHTML = transcriptMarkup();
    scrollTranscript();
  }
  const clockElement = $('#meeting-clock');
  if (clockElement) clockElement.textContent = clock(meeting.seconds);
}

function meetingTick() {
  timers.meeting = null;
  if (!isMeetingActive()) return;
  const delay = state.reduced ? 660 : 330;
  state.meeting.seconds += delay / 1000;
  updateTranscript();
  timers.meeting = setTimeout(meetingTick, delay);
}

function isMeetingActive() {
  return state.view === 'meeting' && !state.closed && !document.hidden && state.meeting.started && !state.meeting.ended && !state.meeting.paused;
}

function animateMeter() {
  timers.meter = null;
  if ((!isMeetingActive() && !isDictationActive()) || state.reduced) return;
  meterFrame += 1;
  $$('.waveform i').forEach((bar, index) => {
    bar.style.height = `${4 + Math.round(Math.abs(Math.sin(index * .61 + meterFrame * .42) * Math.cos(index * .19 - meterFrame * .2)) * 23)}px`;
  });
  const matrix = $('#ascii-meter');
  if (matrix) {
    const dots = ['·', '⠂', '⠆', '⠒', '⠲', '⠶', '⠿'];
    matrix.textContent = Array.from({ length: 26 }, (_, index) => dots[Math.floor(Math.abs(Math.sin(index * .46 + meterFrame * .2)) * 6)]).join(' ');
  }
  timers.meter = setTimeout(animateMeter, 150);
}

function readerTick() {
  timers.reader = null;
  if (state.view !== 'reader' || !state.readerPlaying || state.closed || document.hidden || state.reduced) return;
  state.readerLine += 1;
  if (state.readerLine >= readingLines.length) { state.readerLine = readingLines.length - 1; state.readerPlaying = false; }
  renderReader();
  syncActivity();
}

function syncActivity() {
  clearTimer('meeting');
  clearTimer('meter');
  clearTimer('reader');
  clearTimer('dictation');
  if (isMeetingActive()) {
    timers.meeting = setTimeout(meetingTick, state.reduced ? 660 : 330);
  }
  if (isDictationActive()) timers.dictation = setTimeout(dictationTick, 500);
  if ((isMeetingActive() || isDictationActive()) && !state.reduced) timers.meter = setTimeout(animateMeter, 150);
  if (state.view === 'reader' && state.readerPlaying && !state.closed && !document.hidden && !state.reduced) timers.reader = setTimeout(readerTick, 3200);
}

function isDictationActive() {
  return state.view === 'dictation' && state.dictation.active && !state.closed && !document.hidden;
}

function performGuideStep(skip = false) {
  if (state.guideStep === 3) {
    state.guideStep = 0;
    state.guideMenu = false;
    state.guideColumns = false;
    state.guideSource = false;
  } else {
    if (state.guideStep === 0) state.guideMenu = true;
    if (state.guideStep === 1) { state.guideColumns = true; state.guideMenu = false; }
    if (state.guideStep === 2) state.guideSource = true;
    state.guideStep += 1;
  }
  renderGuide();
  if (!skip) notify(state.guideStep === 3 ? 'Demo complete. Only the sample application changed.' : 'Step performed in the sample application.');
}

function handleAction(action, button) {
  const viewActions = ['overview', 'clipboard', 'meeting', 'guide', 'reader', 'dictation'];
  if (viewActions.includes(action)) { setView(action); return; }
  switch (action) {
    case 'playPause':
      state.mediaPlaying = !state.mediaPlaying;
      renderOverview();
      notify(state.mediaPlaying ? 'Demo playback resumed. No real audio is controlled.' : 'Demo playback paused. No real audio is controlled.');
      break;
    case 'previous': case 'next':
      state.trackIndex = (state.trackIndex + (action === 'next' ? 1 : 2)) % 3;
      renderOverview();
      notify('Changed the sample track.');
      break;
    case 'shuffle': state.shuffled = !state.shuffled; renderOverview(); notify(`Sample shuffle ${state.shuffled ? 'on' : 'off'}.`); break;
    case 'talk': notify('Talk belongs to the native app. This preview does not use your microphone.'); break;
    case 'start-dictation': startDictationDemo(); break;
    case 'stop-dictation': stopDictationDemo(); break;
    case 'dictation-meter': state.meterMode = state.meterMode === 'waveform' ? 'ascii' : 'waveform'; renderDictation(); break;
    case 'recent': case 'favorites': state.clipTab = action; state.selectedClip = 0; renderClipboard(); break;
    case 'copy': state.selectedClip = Number(button.dataset.index); copyClip(Number(button.dataset.id)); break;
    case 'favorite': favoriteClip(Number(button.dataset.id)); break;
    case 'start-meeting': if ($('#demo-consent')?.checked) startMeetingDemo(); break;
    case 'restart-meeting': state.meeting.started = false; render(); break;
    case 'pause-meeting': state.meeting.paused = !state.meeting.paused; renderMeeting(); syncActivity(); break;
    case 'end-meeting': state.meeting.ended = true; state.meeting.paused = true; state.meeting.saved = false; renderMeeting(); syncActivity(); notify('Demo ended. You can keep the sample note in this preview.'); break;
    case 'meeting-actions': state.meeting.showActions = !state.meeting.showActions; renderMeeting(); break;
    case 'save-note':
      state.meeting.keptNote = [...state.meeting.finals.map(line => `${line.speaker}: ${line.text}`), `${utterances[state.meeting.line % utterances.length].speaker}: ${utterances[state.meeting.line % utterances.length].text.split(' ').slice(0, Math.max(1, state.meeting.word)).join(' ')}`].join('\n');
      state.meeting.saved = true; renderMeeting(); notify('Sample note kept in this preview’s memory. It clears on reload.'); break;
    case 'meter': state.meterMode = state.meterMode === 'waveform' ? 'ascii' : 'waveform'; renderMeeting(); break;
    case 'guide-next': performGuideStep(true); break;
    case 'guide-perform': performGuideStep(); break;
    case 'reader-play':
      if (state.reduced) { notify('Reduced motion is on. Use the previous and next line buttons.'); break; }
      state.readerPlaying = !state.readerPlaying;
      if (state.readerPlaying && state.readerLine === readingLines.length - 1) state.readerLine = 0;
      renderReader(); syncActivity(); break;
    case 'reader-previous': case 'reader-next':
      state.readerPlaying = false;
      state.readerLine = Math.min(readingLines.length - 1, Math.max(0, state.readerLine + (action === 'reader-next' ? 1 : -1)));
      renderReader(); syncActivity(); break;
    case 'reader-smaller': case 'reader-larger':
      state.readerSize = Math.max(16, Math.min(26, state.readerSize + (action === 'reader-larger' ? 2 : -2)));
      renderReader(); break;
  }
}

body.addEventListener('click', event => {
  const button = event.target.closest('button[data-action]');
  if (!button || button.disabled || island.classList.contains('is-changing')) return;
  if (state.touring) stopTour();
  handleAction(button.dataset.action, button);
});
body.addEventListener('change', event => {
  if (event.target.id === 'demo-consent') $('#start-demo').disabled = !event.target.checked;
  if (event.target.hasAttribute('data-meeting-action')) state.meeting.reviewActions[Number(event.target.dataset.meetingAction)] = event.target.checked;
});
body.addEventListener('focusin', event => {
  const row = event.target.closest('[data-clip-row]');
  if (row) {
    state.selectedClip = Number(row.dataset.clipRow);
    $$('.clip-row').forEach(item => item.classList.toggle('selected', item === row));
  }
});
body.addEventListener('wheel', event => {
  const transcript = event.target.closest('#transcript');
  if (transcript) transcript.dataset.manual = 'true';
}, { passive: true });

$('#state-options').addEventListener('click', event => {
  const button = event.target.closest('[data-view]');
  if (button) setView(button.dataset.view);
});
$('#shape-options').addEventListener('click', event => {
  const button = event.target.closest('[data-outline]');
  if (!button) return;
  state.outline = button.dataset.outline;
  const descriptions = { bridge: 'An even, connected edge. Everything shares the same quiet baseline.', sidekick: 'Unequal bays. Media stays light; Today has a little more room.', focus: 'A tighter silhouette for one thing at a time. Less width, same clarity.' };
  $('#shape-description').textContent = descriptions[state.outline];
  render();
});
$('#theme').addEventListener('change', event => { state.theme = event.target.value; render(); });
$('#width').addEventListener('change', event => { state.width = Number(event.target.value); updateGeometry(); });
$('#reduce-motion').checked = state.reduced;
$('#reduce-motion').addEventListener('change', event => {
  state.reduced = mediaQuery.matches || event.target.checked;
  event.target.checked = state.reduced;
  if (state.reduced) state.readerPlaying = false;
  render();
  $('#motion-note').textContent = state.reduced ? 'Reduced motion · same content, still silhouettes' : '180 ms dwell · 280 ms open · 180 ms close';
});
mediaQuery.addEventListener('change', event => {
  state.reduced = event.matches || $('#reduce-motion').checked;
  $('#reduce-motion').checked = state.reduced;
  if (state.reduced) state.readerPlaying = false;
  render();
});
$('#pin').addEventListener('click', () => { state.pinned = !state.pinned; render(); notify(state.pinned ? 'Pinned open. Escape closes the notch.' : 'Unpinned. Move away from the notch to close it.'); });
$('#close').addEventListener('click', () => closeNotch());
position.addEventListener('pointerenter', () => {
  clearTimer('close');
  if (!state.closed) return;
  clearTimer('dwell');
  timers.dwell = setTimeout(() => setView(state.lastView || 'overview', { pin: false }), 180);
});
position.addEventListener('pointerleave', () => {
  clearTimer('dwell');
  if (!state.pinned && !state.closed) {
    clearTimer('close');
    timers.close = setTimeout(() => closeNotch(), 180);
  }
});
$('#dismiss-copy').addEventListener('click', () => { $('#manual-copy').hidden = true; });
$('#command-preview').addEventListener('click', () => state.dictation.active ? stopDictationDemo() : startDictationDemo());
$('#presenting').addEventListener('change', event => {
  state.presenting = event.target.checked;
  if (state.presenting) { closeNotch(); notify('Hidden in the presentation demo. This does not exclude a Mac window from screen sharing.'); }
  else setView('overview');
});
$('#dummy-layout').addEventListener('click', () => { if (state.view === 'guide' && state.guideStep === 0) performGuideStep(); });
$('#dummy-columns').addEventListener('click', () => { if (state.view === 'guide' && state.guideStep === 1) performGuideStep(); });
$('#dummy-source').addEventListener('click', () => { if (state.view === 'guide' && state.guideStep === 2) performGuideStep(); });

document.addEventListener('keydown', event => {
  const editing = /^(INPUT|TEXTAREA|SELECT)$/.test(event.target.tagName);
  if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === 'k') {
    event.preventDefault(); setView('overview'); $('#pin').focus(); return;
  }
  if (event.key === 'Escape') { event.preventDefault(); closeNotch(); $('#state-options [data-view="overview"]').focus(); return; }
  if (editing || event.metaKey || event.ctrlKey || event.altKey) return;
  if (state.view === 'clipboard' && ['ArrowDown', 'ArrowUp'].includes(event.key)) {
    event.preventDefault();
    const clips = visibleClips();
    if (!clips.length) return;
    state.selectedClip = (state.selectedClip + (event.key === 'ArrowDown' ? 1 : clips.length - 1)) % clips.length;
    const buttons = $$('.clip-copy');
    buttons[state.selectedClip]?.focus();
    buttons[state.selectedClip]?.scrollIntoView({ block: 'nearest' });
    return;
  }
  if (state.view === 'clipboard' && event.key === 'Enter' && !event.target.closest('button')) {
    event.preventDefault(); const clip = visibleClips()[state.selectedClip]; if (clip) copyClip(clip.id); return;
  }
  if (event.code === 'Space' && !event.target.closest('button')) {
    event.preventDefault();
    if (state.view === 'overview') handleAction('playPause');
    if (state.view === 'reader') handleAction('reader-play');
    if (state.view === 'meeting' && state.meeting.started && !state.meeting.ended) handleAction('pause-meeting');
    return;
  }
  if (event.target === document.body && event.key.toLowerCase() === 'g') setView('guide');
  if (event.target === document.body && event.key.toLowerCase() === 'm') setView('meeting');
});

let commandDown = null;
let lastCommandTap = null;
document.addEventListener('keydown', event => {
  if (event.key === 'Meta' && !event.repeat) commandDown = { code: event.code, time: performance.now(), chord: false };
  else if (commandDown && event.key !== 'Meta') commandDown.chord = true;
});
document.addEventListener('keyup', event => {
  if (event.key !== 'Meta' || !commandDown) return;
  const press = commandDown;
  commandDown = null;
  if (press.chord) { lastCommandTap = null; return; }
  const now = performance.now();
  if (state.dictation.active) { stopDictationDemo(); lastCommandTap = null; return; }
  if (now - press.time >= 2000) { lastCommandTap = null; return; }
  if (lastCommandTap && lastCommandTap.code === event.code && now - lastCommandTap.time < 400) {
    lastCommandTap = null;
    startDictationDemo();
  } else lastCommandTap = { code: event.code, time: now };
});
window.addEventListener('blur', () => { commandDown = null; lastCommandTap = null; });

function stopTour() {
  clearTimer('tour');
  state.touring = false;
  $('#tour').setAttribute('aria-pressed', 'false');
  $('#tour span').textContent = 'Play the tour';
  $('#tour').innerHTML = `${icon('play')}<span>Play the tour</span>`;
}

const tourSteps = [
  { delay: 1600, run: () => setView('overview', { tour: true }) },
  { delay: 1900, run: () => setView('clipboard', { tour: true }) },
  { delay: 1800, run: () => { state.meeting.started = false; setView('meeting', { tour: true }); } },
  { delay: 7000, run: () => { startMeetingDemo(); notify('Autoplay tour · synthetic meeting content only.'); } },
  { delay: 1800, run: () => { state.guideStep = 0; state.guideMenu = false; state.guideColumns = false; state.guideSource = false; setView('guide', { tour: true }); } },
  { delay: 1700, run: () => performGuideStep(true) },
  { delay: 1700, run: () => performGuideStep(true) },
  { delay: 1900, run: () => performGuideStep(true) },
  { delay: 2600, run: () => { state.readerLine = 0; setView('reader', { tour: true }); } },
  { delay: 1800, run: () => { state.readerLine = 1; renderReader(); } },
  { delay: 1500, run: () => setView('overview', { tour: true }) },
  { delay: 1600, run: () => setView('idle', { tour: true }) },
  { delay: 0, run: () => { setView('overview', { tour: true }); stopTour(); } }
];

function advanceTour() {
  if (!state.touring || document.hidden) return;
  const step = tourSteps[tourIndex];
  if (!step) { stopTour(); return; }
  step.run();
  tourIndex += 1;
  if (state.touring) timers.tour = setTimeout(advanceTour, step.delay);
}
$('#tour').addEventListener('click', () => {
  if (state.presenting) { notify('Turn off the presentation demo to play the tour.'); return; }
  if (state.touring) { stopTour(); return; }
  state.touring = true;
  tourIndex = 0;
  $('#tour').setAttribute('aria-pressed', 'true');
  $('#tour').innerHTML = `${icon('pause')}<span>Stop the tour</span>`;
  advanceTour();
});
document.addEventListener('visibilitychange', () => {
  syncActivity();
  if (document.hidden && state.touring) clearTimer('tour');
  else if (state.touring) advanceTour();
});
new ResizeObserver(() => updateGeometry()).observe($('#desktop'));
window.addEventListener('pagehide', () => Object.keys(timers).forEach(clearTimer));

// A small inspection surface for repeatable browser QA; no system integrations.
window.notchLab = {
  setView,
  getState: () => ({ view: state.view, outline: state.outline, closed: state.closed, pinned: state.pinned, reduced: state.reduced, actualWidth: state.actualWidth, favoriteCount: state.favorites.size, mediaPlaying: state.mediaPlaying, guideStep: state.guideStep, meeting: { ...state.meeting }, dictation: { ...state.dictation }, activeTimers: Object.keys(timers).filter(name => timers[name] !== null) })
};
render();
