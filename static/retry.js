/* PG Backup Studio: retry a failed, cancelled or interrupted backup or restore (decision 014), or resume it from its
 * checklist of finished components (decision 018).
 * Used by the Activity cards and the History rows of the main script (el, icon, api, toast, toastError, modal, busy,
 * pollJobs, go, enc, state); nothing runs at load time. */
'use strict';

const RETRY_STATUSES = ['failed', 'cancelled', 'interrupted'];
const NETWORK_ERROR = /connection|network|timed? ?out|timeout|could not connect|server closed|terminated abnormally|ssl syscall|eof detected|unreachable|refused|reset by peer|no route|could not receive|could not send|broken pipe/i;

/** `x`: a job snapshot or a History entry. History entries made before 0.13 lack `retry` and cannot be retried. */
function canRetry(x, fromHistory) {
  return (x.kind === 'backup' || x.kind === 'restore') && RETRY_STATUSES.includes(x.status) && (!fromHistory || !!x.retry);
}

function looksLikeNetwork(x) {
  return x.status === 'interrupted' || (!!x.error && NETWORK_ERROR.test(x.error));
}

/** Retry button for a job card / History row; null when the job cannot be retried. */
function retryButton(x, fromHistory) {
  if (!canRetry(x, fromHistory)) return null;
  const title = `Retry: start this ${x.kind} again with the same settings`;
  const b = el('button', { class: 'btn sm' + (looksLikeNetwork(x) ? ' primary' : '') + (fromHistory ? ' icon-only' : ''), type: 'button',
    title, 'aria-label': title }, icon('refresh'), fromHistory ? null : 'Retry');
  b.onclick = (e) => { e.stopPropagation(); retryJob(x, b); };
  return b;
}

/** Resume button: continue a halted backup / restore after its last finished component; null when it has no checklist.
 * `x.resume` = {done, label} from the server (History entry or job snapshot). */
function resumeButton(x, fromHistory) {
  if (!x.resume || !RETRY_STATUSES.includes(x.status)) return null;
  const title = `Resume: continue ${resumeWhere(x)}`;
  const b = el('button', { class: 'btn sm primary' + (fromHistory ? ' icon-only' : ''), type: 'button', title, 'aria-label': title },
    icon('play'), fromHistory ? null : 'Resume');
  b.onclick = (e) => { e.stopPropagation(); resumeJob(x, b); };
  return b;
}

function resumeWhere(x) {
  const r = x.resume || {};
  return r.label ? `after ${r.label} (${fmt.plural(r.done, x.kind === 'backup' ? 'object' : 'component')} done)` : 'from the start of the file';
}

async function resumeJob(x, btn) {
  const r = x.resume || {};
  const yes = await confirmBox({ title: `Resume the ${x.kind} of ${x.database}?`, confirmLabel: `Resume ${x.kind}`,
    message: x.kind === 'restore'
      ? `It goes on in ${x.database} as it is, ${resumeWhere(x)}. The component that was in progress when it halted was rolled back by the server, so it is restored again from its start; the finished ones are skipped.`
        + (r.uncertain ? ' The server is asked whether the last group of components was committed.' : '')
      : `The unfinished file is cut back to its last checkpoint (${resumeWhere(x)}), which drops the part that may be incomplete, and the backup goes on from there. The objects after that point are read as the database is now, so the file is not one single point in time.` });
  if (!yes) return;
  if (btn) busy(btn, true, 'Starting…');
  try {
    const res = await api('POST', `/api/history/${enc(x.id)}/resume`, { server_id: x.server && x.server.id });
    toast(`${x.kind === 'backup' ? 'Backup of' : 'Restore into'} ${x.database} resumed.`, 'ok');
    state.openJob = res.job_id;
    if (x.kind === 'restore' && x.server) delete state.dbs[x.server.id];
    state.history = null;
    await pollJobs();
    go(`#/activity/${enc(res.job_id)}`);
  } catch (e) {
    toastError(e, 'Not resumed');
  } finally {
    if (btn && btn.isConnected) busy(btn, false);
  }
}

/** Shown under a failed job whose error looks like a lost connection. */
function networkHint(j) {
  if (!canRetry(j) || !looksLikeNetwork(j)) return null;
  return el('div', { class: 'alert warn' }, icon('alert'), el('div', { class: 'body' },
    el('b', { text: j.status === 'interrupted' ? 'The app ended during this job' : 'The connection to the server was lost' }),
    j.resume ? `Check the network or VPN, then press Resume to continue ${resumeWhere(j)}, or Retry to start again from the beginning.`
      : `Check the network or VPN, then press Retry to start the ${j.kind} again with the same settings.`,
    j.kind === 'backup' && !j.resume ? ' A new backup file is written; the unfinished one was removed.' : ''));
}

async function retryJob(x, btn) {
  let target;
  if (x.kind === 'restore') {
    target = await retryRestoreTarget(x);
    if (!target) return;
  }
  if (btn) busy(btn, true, 'Starting…');
  try {
    const res = await api('POST', `/api/history/${enc(x.id)}/retry`, { server_id: x.server && x.server.id, target });
    toast(`${x.kind === 'backup' ? 'Backup of' : 'Restore into'} ${x.database} started again.`, 'ok');
    state.openJob = res.job_id;
    if (x.kind === 'restore' && x.server) delete state.dbs[x.server.id];
    await pollJobs();
    go(`#/activity/${enc(res.job_id)}`);
  } catch (e) {
    toastError(e, 'Not retried');
  } finally {
    if (btn && btn.isConnected) busy(btn, false);
  }
}

/** The failed attempt may have left the database half restored: drop and recreate it (typed confirmation), or restore
 * into it as it is. Resolves to the target for the request, or null when cancelled. */
function retryRestoreTarget(x) {
  const db = x.database;
  return new Promise((resolve) => {
    let done = false;
    let mode = x.target_mode === 'existing' ? 'existing' : 'recreate';
    const ok = el('button', { class: 'btn primary', type: 'button' }, icon('refresh'), 'Retry');
    const cancel = el('button', { class: 'btn', type: 'button' }, 'Cancel');
    const input = el('input', { class: 'input mono', autocomplete: 'off', spellcheck: 'false', 'aria-label': 'Type the database name to confirm' });
    const typed = el('div', { class: 'field' }, el('label', null, 'Type ', el('span', { class: 'mono', text: db }), ' to confirm'), input);
    const cards = el('div', { class: 'radio-cards', style: 'grid-template-columns: 1fr' });
    const draw = () => {
      clear(cards, [
        ['recreate', `Drop and recreate ${db}`, 'Removes everything in it, then restores the file from the start. Recommended.'],
        ['existing', `Restore into ${db} as it is`, 'Keeps what the failed attempt restored; objects that already exist give "already exists" errors.'],
      ].map(([k, t, d]) => el('button', { type: 'button', class: 'radio-card' + (mode === k ? ' on' : ''), onclick: () => { mode = k; draw(); } },
        el('span', { class: 't', text: t }), el('span', { class: 'd', text: d }))));
      typed.style.display = mode === 'recreate' ? '' : 'none';
      ok.className = 'btn ' + (mode === 'recreate' ? 'danger' : 'primary');
      ok.disabled = mode === 'recreate' && input.value !== db;
    };
    input.addEventListener('input', draw);
    input.addEventListener('keydown', (e) => { if (e.key === 'Enter' && !ok.disabled) ok.click(); });
    const m = modal({ title: `Retry the restore into ${db}?`, iconName: 'refresh', wide: true,
      body: [el('div', { class: 'subtle', text: `The file is ${x.file || 'the same backup file'}. The failed attempt may have left ${db} partly restored.` }), cards, typed],
      actions: [cancel, ok], onClose: () => { if (!done) resolve(null); } });
    draw();
    cancel.onclick = () => m.close();
    ok.onclick = () => {
      done = true;
      m.close();
      resolve(mode === 'recreate' ? { mode: 'recreate', confirm: db } : { mode: 'existing', allow_non_empty: true });
    };
  });
}
