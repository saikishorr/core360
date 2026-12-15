'use strict';
const form = document.querySelector('#build-form');
const button = document.querySelector('#build-button');
const flavor = document.querySelector('#flavor');
const packageOption = document.querySelector('#package');
const error = document.querySelector('#error');
const token = document.querySelector('meta[name="build-token"]').content;
let submitting = false;
let artifactKey = '';
let requestError = '';

function failure(message) { error.textContent = message; error.hidden = false; }
function downloadLink(name) {
  const link = document.createElement('a');
  link.href = '/download/' + encodeURIComponent(name);
  link.textContent = name;
  link.download = name;
  return link;
}
async function refresh() {
  try {
    const response = await fetch('/api/status', { cache: 'no-store' });
    if (!response.ok) throw new Error('Could not read build status.');
    const state = await response.json();
    const running = state.status === 'running';
    button.disabled = running || submitting;
    flavor.disabled = packageOption.disabled = running || submitting;
    button.textContent = running ? 'Building APKs...' : state.status === 'failed' ? 'Retry build' : 'Build APKs';
    document.querySelector('#state').textContent = { idle: 'Ready', running: 'Building', succeeded: 'Complete', failed: 'Failed' }[state.status];
    document.querySelector('#status').textContent = state.step;
    document.querySelector('#log').textContent = state.log || 'No build started yet.';
    error.hidden = true;
    if (state.status === 'failed') failure(state.step);
    if (requestError) failure(requestError);
    const key = JSON.stringify([state.artifacts, state.checksums]);
    if (key !== artifactKey) {
      artifactKey = key;
      const target = document.querySelector('#downloads');
      target.replaceChildren();
      for (const artifact of state.artifacts) {
        const row = document.createElement('div');
        row.className = 'download';
        row.append(downloadLink(artifact.name));
        const info = document.createElement('small');
        info.textContent = `${(artifact.bytes / 1048576).toFixed(1)} MB | SHA-256: ${artifact.sha256}`;
        row.append(info);
        target.append(row);
      }
      if (state.checksums) target.append(downloadLink(state.checksums));
    }
  } catch (_) {
    button.disabled = true;
    button.textContent = 'Reconnecting...';
    document.querySelector('#state').textContent = 'Disconnected';
    failure('Cannot reach the builder. Keep its Command Prompt open, or run apk-builder.cmd again and use the new page.');
  }
}
form.addEventListener('submit', async event => {
  event.preventDefault();
  if (button.disabled || submitting) return;
  submitting = true;
  requestError = '';
  button.disabled = true;
  error.hidden = true;
  try {
    const response = await fetch('/api/build', {
      method: 'POST', headers: { 'Content-Type': 'application/json', 'X-Build-Token': token },
      body: JSON.stringify({ flavor: flavor.value, package: packageOption.value })
    });
    const data = await response.json();
    if (!response.ok) throw new Error(data.error || data.message || 'Could not start build.');
  } catch (err) { requestError = err.message; failure(requestError); }
  finally { submitting = false; }
  await refresh();
});
async function poll() { await refresh(); setTimeout(poll, 1500); }
poll();
