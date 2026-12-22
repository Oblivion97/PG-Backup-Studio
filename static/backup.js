/* PG Backup Studio: the backup panel's table list (moved out of index.html). Two views: List (one table, sorted by
 * size or name) and Grid (cards grouped by size ranges fitted to the database's tables). Uses the page's helpers (el, clear,
 * fmt, icon, toast, tkey, store, refreshBackup) inside functions only. Text is always set through text nodes.
 */
'use strict';

function setOpt(b, schema, table, patch) {
  const k = tkey(schema, table);
  b.opts.set(k, Object.assign({ data: 'full', order_by: null, limit: 1000 }, b.opts.get(k) || {}, patch));
}

const PAGE_SIZES = [10, 25, 50, 100, 200, 500, 1000];
const DEFAULT_PAGE_SIZE = 100;
const DATA_OPTIONS = [['full', 'Full'], ['latest', 'Latest N'], ['schema', 'Schema only']];
// Which tables the list shows: [value, label, test(table, data option the backup will use)].
const SHOW_FILTERS = [
  ['all', 'All tables', () => true],
  ['large', 'Large tables', (t) => t.large],
  ['changed', 'Not full', (t, data) => data !== 'full'],
  ['full', 'Full only', (t, data) => data === 'full'],
  ['latest', 'Latest N only', (t, data) => data === 'latest'],
  ['schema', 'Schema only', (t, data) => data === 'schema'],
];
function pageSize() {
  const n = Number(store('tablePageSize'));
  return PAGE_SIZES.includes(n) ? n : DEFAULT_PAGE_SIZE;
}
const SIZE_UNITS = [['GB', 2 ** 30], ['MB', 2 ** 20], ['KB', 2 ** 10]];

// Smallest "round" size >= bytes: 1, 1.5, 2, 2.5, 3, 4, 5, 6, 7.5 × a power of ten, in KB, MB or GB (130 MB → 150 MB).
function niceSize(bytes) {
  const [, unit] = SIZE_UNITS.find(([, u]) => bytes >= u) || SIZE_UNITS[2];
  const x = Math.max(bytes / unit, 1), mag = 10 ** Math.floor(Math.log10(x));
  return [1, 1.5, 2, 2.5, 3, 4, 5, 6, 7.5, 10].map((m) => m * mag).find((v) => v >= x - 1e-9) * unit;
}
function sizeText(bytes) {
  if (!bytes) return '0';
  const [name, unit] = SIZE_UNITS.find(([, u]) => bytes >= u) || SIZE_UNITS[2];
  return `${+(bytes / unit).toFixed(2)} ${name}`;
}

// Size ranges fitted to this database's tables: up to 10 groups with about the same number of tables each, cut at
// round sizes (e.g. 0–1 MB, 1–5 MB, 5–20 MB, 20–100 MB, 100–200 MB, …). Returns the ascending upper bounds.
function sizeBounds(tables) {
  const sizes = tables.map((t) => t.size || 0).sort((x, y) => x - y);
  if (!sizes.length) return [];
  const groups = Math.min(10, Math.max(1, Math.round(Math.sqrt(sizes.length))));
  const bounds = [];
  for (let i = 1; i < groups; i++) {
    const cut = niceSize(sizes[Math.floor((i * sizes.length) / groups)] + 1);
    if (cut > (bounds[bounds.length - 1] || 0) && cut <= sizes[sizes.length - 1]) bounds.push(cut);
  }
  bounds.push(niceSize(sizes[sizes.length - 1] + 1));
  return bounds;
}
const rangeIndex = (bytes, bounds) => { const i = bounds.findIndex((hi) => (bytes || 0) < hi); return i < 0 ? bounds.length - 1 : i; };
const rangeLabel = (i, bounds) => `${sizeText(i ? bounds[i - 1] : 0)} – ${sizeText(bounds[i])}`;

function tablesCard(b) {
  const c = b.check;
  const card = el('div', { class: 'card' });
  const head = el('div', { class: 'card-h' }, el('h2', { text: 'Tables and data options' }),
    c ? el('span', { class: 'desc', text: `${fmt.plural(c.tables.length, 'table')} · ${c.tables.filter((t) => t.large).length} large` }) : null,
    c ? el('div', { class: 'grow' }) : null, c ? selectionButtons(b) : null);
  card.appendChild(head);
  if (!c) { card.appendChild(el('div', { class: 'loading' }, el('span', { class: 'spin' }), 'Waiting for the check…')); return card; }
  if (!c.tables.length) { card.appendChild(el('div', { class: 'empty' }, el('p', { text: 'No tables in the selected schemas.' }))); return card; }
  if (!b.view) b.view = store('tableView') === 'grid' ? 'grid' : 'list';
  const schemaMode = b.mode === 'schema';
  const optOf = (t) => b.opts.get(tkey(t.schema, t.name)) || { data: 'full' };
  const dataOf = (t) => schemaMode ? 'schema' : optOf(t).data;   // what the backup will really do with the table
  if (!SHOW_FILTERS.some(([v]) => v === b.show)) b.show = 'all';
  const showTest = SHOW_FILTERS.find(([v]) => v === b.show)[2];
  const perPage = pageSize();
  const filter = el('input', { class: 'input sm', placeholder: 'Filter tables', value: b.filter, 'data-filter': '1', 'aria-label': 'Filter tables' });
  const show = el('select', { class: 'input sm', style: 'width: auto', 'aria-label': 'Which tables to show' },
    SHOW_FILTERS.map(([v, t]) => el('option', { value: v, selected: b.show === v }, t)));
  const sizeSel = el('select', { class: 'input sm', style: 'width: auto', 'aria-label': 'Tables per page' },
    PAGE_SIZES.map((n) => el('option', { value: String(n), selected: n === perPage }, String(n))));
  const sort = el('select', { class: 'input sm', style: 'width: auto', 'aria-label': 'Sort tables' },
    [['size', 'Largest first'], ['name', 'By name']].map(([v, t]) => el('option', { value: v, selected: b.sort === v }, t)));
  const viewSeg = el('div', { class: 'seg sm', role: 'group', 'aria-label': 'View' });
  const all = el('input', { type: 'checkbox', 'aria-label': 'Select every table on this page' });
  const bulk = el('div', { class: 'toolbar bulk' });
  const pager = el('div', { class: 'row wrap', style: 'padding: 10px 18px; gap: 10px' });
  const scroller = el('div', { class: 'table-wrap', style: 'max-height: 640px; overflow-y: auto', 'data-tw': '1', onscroll: (e) => { b.tScroll = e.target.scrollTop; } });
  const bounds = sizeBounds(c.tables);   // grid groups, fitted to every table in the check (stable while filtering)
  let matched = [];
  let shown = [];

  const setMany = (keys, data) => {
    let skipped = 0;
    for (const t of c.tables) {
      const k = tkey(t.schema, t.name);
      if (!keys.has(k)) continue;
      const o = optOf(t);
      const order = o.order_by || t.default_order_column;
      if (data === 'latest' && !order) { skipped++; continue; }
      setOpt(b, t.schema, t.name, { data, order_by: order });
    }
    if (skipped) toast(`${fmt.plural(skipped, 'table')} kept their option: no primary key or date/time column to order "Latest N" by.`, 'warn');
    refreshBackup();
  };
  const drawBulk = () => {
    const n = b.sel.size;
    clear(bulk,
      el('span', { style: 'font-weight: 600', text: n ? `${fmt.plural(n, 'table')} selected` : 'Tick tables to change several at once' }),
      matched.length > shown.length && n < matched.length ? el('button', { class: 'btn sm ghost', type: 'button', onclick: () => { for (const t of matched) b.sel.add(tkey(t.schema, t.name)); draw(); } }, `Select all ${fmt.num(matched.length)} matching`) : null,
      n ? el('button', { class: 'btn sm ghost', type: 'button', onclick: () => { b.sel.clear(); draw(); } }, 'Clear selection') : null,
      el('div', { class: 'grow' }),
      el('span', { class: 'subtle', text: 'Set to' }),
      el('div', { class: 'seg sm' }, [['full', 'Full'], ['latest', 'Latest N'], ['schema', 'Schema only']].map(([v, label]) =>
        el('button', { type: 'button', disabled: !n || schemaMode, onclick: () => setMany(b.sel, v) }, label))));
  };
  const drawViewSeg = () => clear(viewSeg, [['list', 'List'], ['grid', 'Grid']].map(([v, label]) =>
    el('button', { type: 'button', class: b.view === v ? 'on' : '', 'aria-pressed': String(b.view === v),
      onclick: () => { if (b.view === v) return; b.view = v; store('tableView', v); b.page = 0; b.tScroll = 0; scroller.scrollTop = 0; drawViewSeg(); draw(); } }, label)));
  const emptyText = () => b.show === 'large' ? 'No large tables. Choose "All tables" to see every table.'
    : b.show === 'changed' ? 'Every table is backed up in full.'
    : b.show !== 'all' ? 'No table has this option. Choose "All tables" to see every table.' : 'No table matches the filter.';

  const listBody = () => {
    const tbody = el('tbody', null, shown.map((t) => tableRow(b, t, schemaMode, draw)));
    if (!shown.length) tbody.appendChild(el('tr', null, el('td', { colspan: '5' }, el('div', { class: 'empty', style: 'padding: 20px' }, el('p', { text: emptyText() })))));
    return el('table', { class: 't' },
      el('thead', null, el('tr', null, el('th', { style: 'width: 34px' }, all), el('th', null, 'Table'), el('th', { class: 'num' }, 'Size'), el('th', { class: 'num' }, 'Est. rows'), el('th', null, 'Data to back up'))),
      tbody);
  };
  const gridBody = () => {
    if (!shown.length) return el('div', { class: 'empty', style: 'padding: 20px' }, el('p', { text: emptyText() }));
    const totals = new Map();   // per range over every matching table, not just this page
    for (const t of matched) {
      const key = rangeIndex(t.size, bounds);
      const g = totals.get(key) || { count: 0, bytes: 0, keys: [] };
      g.count++; g.bytes += t.size || 0; g.keys.push(tkey(t.schema, t.name));
      totals.set(key, g);
    }
    const out = [];
    let cur = null;
    for (const t of shown) {
      const ri = rangeIndex(t.size, bounds);
      if (!cur || cur.ri !== ri) {
        const g = totals.get(ri);
        const allSel = g.keys.every((k) => b.sel.has(k));
        cur = { ri, grid: el('div', { class: 'tgrid' }) };
        out.push(el('div', { class: 'tg-h' },
          el('b', { text: rangeLabel(ri, bounds) }),
          el('span', { class: 'subtle', text: `${fmt.plural(g.count, 'table')} · ${fmt.bytes(g.bytes)}` }),
          el('div', { class: 'grow' }),
          el('button', { class: 'btn sm ghost', type: 'button',
            onclick: () => { for (const k of g.keys) { if (allSel) b.sel.delete(k); else b.sel.add(k); } draw(); } },
          allSel ? 'Clear group' : `Select group (${fmt.num(g.count)})`)), cur.grid);
      }
      cur.grid.appendChild(tableTile(b, t, schemaMode, draw));
    }
    return el('div', { class: 'tgroups' }, out);
  };

  const draw = () => {
    const q = b.filter.toLowerCase();
    const bySort = b.sort === 'name' ? (x, y) => x.qname.localeCompare(y.qname)
      : (x, y) => (y.large - x.large) || (y.size - x.size) || x.qname.localeCompare(y.qname);
    // grid: largest size range first, then the chosen order inside each range
    const order = b.view === 'grid' ? (x, y) => (rangeIndex(y.size, bounds) - rangeIndex(x.size, bounds)) || bySort(x, y) : bySort;
    matched = c.tables.filter((t) => showTest(t, dataOf(t)) && (!q || t.qname.toLowerCase().includes(q))).sort(order);
    const pages = Math.max(1, Math.ceil(matched.length / perPage));
    b.page = Math.min(Math.max(0, b.page), pages - 1);
    shown = matched.slice(b.page * perPage, (b.page + 1) * perPage);
    const top = scroller.scrollTop;
    clear(scroller, b.view === 'grid' ? gridBody() : listBody());
    scroller.scrollTop = top;
    const onPage = shown.filter((t) => b.sel.has(tkey(t.schema, t.name))).length;
    all.checked = shown.length > 0 && onPage === shown.length;
    all.indeterminate = onPage > 0 && onPage < shown.length;
    const from = matched.length ? b.page * perPage + 1 : 0;
    const turn = (d) => { b.page += d; scroller.scrollTop = 0; draw(); };
    clear(pager,
      el('span', { class: 'subtle', text: 'Show' }), sizeSel, el('span', { class: 'subtle', text: 'per page' }),
      el('span', { class: 'subtle', text: `${fmt.num(from)}–${fmt.num(b.page * perPage + shown.length)} of ${fmt.num(matched.length)} tables${matched.length < c.tables.length ? ` (${fmt.num(c.tables.length)} in total)` : ''}` }),
      el('div', { class: 'grow' }),
      pages > 1 ? el('button', { class: 'btn sm', type: 'button', disabled: b.page === 0, onclick: () => turn(-1) }, 'Previous') : null,
      pages > 1 ? el('span', { class: 'subtle', text: `Page ${b.page + 1} of ${pages}` }) : null,
      pages > 1 ? el('button', { class: 'btn sm', type: 'button', disabled: b.page >= pages - 1, onclick: () => turn(1) }, 'Next') : null);
    drawBulk();
  };
  filter.addEventListener('input', () => { b.filter = filter.value; b.page = 0; draw(); });
  show.addEventListener('change', () => { b.show = show.value; b.page = 0; refreshBackup(); });   // the summary chips follow it
  sort.addEventListener('change', () => { b.sort = sort.value; b.page = 0; draw(); });
  sizeSel.addEventListener('change', () => { store('tablePageSize', sizeSel.value); b.page = 0; b.tScroll = 0; scroller.scrollTop = 0; refreshBackup(); });
  all.addEventListener('change', () => { for (const t of shown) { const k = tkey(t.schema, t.name); if (all.checked) b.sel.add(k); else b.sel.delete(k); } draw(); });
  drawViewSeg();
  draw();
  card.append(
    el('div', { class: 'toolbar' }, el('div', { class: 'search' }, icon('search'), filter), show, sort, viewSeg, el('div', { class: 'grow' }),
      schemaMode ? el('span', { class: 'badge', text: 'Schema-only mode: no rows are copied' }) : null),
    selectionSummary(b, c.tables, dataOf), bulk, scroller, pager);
  return card;
}

// Which tables get each data option (Full / Latest N / Schema only): counts that filter the list when clicked, and the
// table names under each option. The open/closed state is kept on b so redraws keep it.
function selectionSummary(b, tables, dataOf) {
  const groups = new Map(DATA_OPTIONS.map(([v]) => [v, []]));
  for (const t of tables) (groups.get(dataOf(t)) || groups.get('full')).push(t);
  const pickShow = (v) => { b.show = b.show === v ? 'all' : v; b.page = 0; b.tScroll = 0; refreshBackup(); };
  const chips = el('div', { class: 'chips' }, DATA_OPTIONS.map(([v, label]) =>
    el('button', { type: 'button', class: 'chip' + (b.show === v ? ' on' : ''), 'aria-pressed': String(b.show === v),
      title: b.show === v ? 'Show all tables' : `Show only the ${label.toLowerCase()} tables`, onclick: () => pickShow(v) },
    `${label}: ${fmt.num(groups.get(v).length)}`)));
  const column = ([v, label]) => {
    const list = groups.get(v).slice().sort((x, y) => x.qname.localeCompare(y.qname));
    return el('div', { class: 'sel-col' },
      el('div', { class: 'sel-col-h' }, el('b', { text: label }), el('span', { class: 'subtle', text: fmt.plural(list.length, 'table') })),
      list.length ? el('ul', null, list.map((t) => {
        const o = b.opts.get(tkey(t.schema, t.name));
        const extra = v === 'latest' && o ? ` (newest ${o.limit} by ${o.order_by})` : '';
        return el('li', { title: t.qname + extra, text: t.qname + extra });
      })) : el('div', { class: 'subtle', text: 'None' }));
  };
  const details = el('details', { class: 'adv', open: b.summaryOpen || null,
    ontoggle: (e) => { b.summaryOpen = e.target.open; } },
    el('summary', null, icon('chevron'), 'Show the tables for each option'),
    el('div', { class: 'sel-cols' }, DATA_OPTIONS.map(column)));
  return el('div', { class: 'sel-summary' },
    el('div', { class: 'row wrap', style: 'gap: 10px' }, el('span', { style: 'font-weight: 600', text: 'Selection' }), chips), details);
}

// The pieces one table shows in either view: tick box, name with badges, size, rows, data option controls.
function tableParts(b, t, schemaMode, redraw) {
  const k = tkey(t.schema, t.name);
  const o = b.opts.get(k) || { data: 'full', order_by: t.default_order_column, limit: 1000 };
  const seg = el('div', { class: 'seg sm' }, [['full', 'Full'], ['latest', 'Latest N'], ['schema', 'Schema only']].map(([v, label]) =>
    el('button', { type: 'button', class: o.data === v ? 'on' : '', disabled: schemaMode || (v === 'latest' && !t.order_columns.length && !o.order_by),
      title: v === 'latest' && !t.order_columns.length ? 'No primary key or date/time column to order by' : null,
      onclick: () => { setOpt(b, t.schema, t.name, { data: v, order_by: o.order_by || t.default_order_column }); refreshBackup(); } }, label)));
  const option = [seg];
  if (o.data === 'latest' && !schemaMode) {
    const cols = t.order_columns.slice();
    if (o.order_by && !cols.some((c) => c.name === o.order_by)) cols.push({ name: o.order_by, type: '?', pk: false, timestamp_like: false, index: null });
    const sel = el('select', { class: 'input sm', 'aria-label': 'Ordering column', onchange: (e) => { setOpt(b, t.schema, t.name, { order_by: e.target.value }); refreshBackup(); } },
      cols.map((c) => el('option', { value: c.name, selected: c.name === o.order_by },
        `${c.name} (${c.type}${c.pk ? ', PK' : ''})${c.name === t.default_order_column ? ' · suggested' : ''}${c.index && c.index.usable ? ' · indexed' : ''}`)));
    const n = el('input', { class: 'input sm n', value: String(o.limit), inputmode: 'numeric', 'aria-label': 'Number of newest rows',
      onchange: (e) => { setOpt(b, t.schema, t.name, { limit: e.target.value }); refreshBackup(); } });
    const chosen = cols.find((c) => c.name === o.order_by);
    const idx = chosen && chosen.index;
    option.push(el('div', { class: 'order-cell' }, el('span', { class: 'subtle', text: 'newest' }), n, el('span', { class: 'subtle', text: 'rows by' }), sel));
    if (idx && idx.message) option.push(el('div', { class: 'advice ' + (idx.usable ? 'good' : 'bad') }, icon(idx.usable ? 'check' : 'alert'), el('span', { text: idx.message })));
  }
  if (t.option_error) option.push(el('div', { class: 'advice bad', style: 'color: var(--danger)' }, icon('alert'), el('span', { text: t.option_error })));
  const pick = el('input', { type: 'checkbox', checked: b.sel.has(k), 'aria-label': `Select ${t.qname}`,
    onchange: (e) => { if (e.target.checked) b.sel.add(k); else b.sel.delete(k); redraw(); } });
  const name = el('div', { class: 'cell-name' }, el('span', { class: 'n', text: t.qname, title: t.qname }),
    t.large ? el('span', { class: 'badge warn', title: 'Over the large-table threshold (' + t.large_reason.join(' and ') + ')' }, 'large') : null,
    t.kind === 'partitioned' ? el('span', { class: 'badge info', text: `${t.partitions} partitions` }) : null);
  const size = [fmt.bytes(t.size), t.size_exact ? '' : ' ≈'];
  const sizeTitle = t.size_exact ? '' : 'Estimated (no permission for the exact size)';
  const rows = t.rows_unknown ? el('span', { class: 'subtle', text: 'not analyzed' }) : '≈ ' + fmt.num(t.est_rows);
  const rowsText = t.rows_unknown ? 'rows not analyzed' : `≈ ${fmt.num(t.est_rows)} rows`;
  return { pick, name, size, sizeTitle, rows, rowsText, option };
}

function tableRow(b, t, schemaMode, redraw) {
  const p = tableParts(b, t, schemaMode, redraw);
  return el('tr', { class: t.large ? 'large' : '' },
    el('td', null, p.pick),
    el('td', null, p.name),
    el('td', { class: 'num', title: p.sizeTitle }, ...p.size),
    el('td', { class: 'num' }, p.rows),
    el('td', null, ...p.option));
}

function tableTile(b, t, schemaMode, redraw) {
  const p = tableParts(b, t, schemaMode, redraw);
  return el('div', { class: 'tcard' + (t.large ? ' large' : '') },
    el('div', { class: 'row', style: 'gap: 8px; min-width: 0' }, p.pick, p.name),
    el('div', { class: 'subtle', title: p.sizeTitle }, ...p.size, ' · ', p.rowsText),
    ...p.option);
}

/* ---------- export / import of the selection: mode, schemas and the data option of every table, as a .json file ---------- */

const SELECTION_FORMAT = 'pg-backup-studio-selection';
const SELECTION_MODES = ['full', 'schema', 'data'];

function selectionButtons(b) {
  const file = el('input', { type: 'file', accept: '.json,application/json', style: 'display:none', 'aria-label': 'Selection file' });
  file.onchange = () => { const f = file.files[0]; file.value = ''; if (f) importSelectionFile(b, f); };
  const off = b.checking || b.starting;
  return el('div', { class: 'row', style: 'gap: 8px' },
    el('button', { class: 'btn sm', type: 'button', disabled: off, title: 'Save the mode, schemas and table options to a file', onclick: () => exportSelection(b) }, icon('backup'), 'Export…'),
    el('button', { class: 'btn sm', type: 'button', disabled: off, title: 'Apply a saved selection to the tables of this database', onclick: () => file.click() }, icon('restore'), 'Import…'), file);
}

/** The file's content. Every table is listed, the "full" ones too, so an import can also set a table back to full. */
function selectionDocument(b) {
  return {
    format: SELECTION_FORMAT, version: 1, exported_at: new Date().toISOString(), database: b.db, mode: b.mode,
    schemas: b.schemasAll.map((name) => ({ name, selected: b.schemas.has(name) })),
    tables: b.check.tables.filter((t) => b.schemas.has(t.schema)).map((t) => {
      const k = tkey(t.schema, t.name);
      const o = b.opts.get(k) || { data: 'full' };
      const row = { schema: t.schema, table: t.name, data: o.data };
      if (o.data === 'latest') { row.order_by = o.order_by; row.limit = Number(o.limit); }
      if (b.sel.has(k)) row.ticked = true;
      return row;
    }),
  };
}

/** <database>_<server>_<YYYY-MM-DD_HHMMSS>.json in local time; characters a file name cannot hold become "-". */
function selectionFileName(db, serverName, at) {
  const safe = (v) => v.replace(/[<>:"/\\|?*\u0000-\u001f]+/g, '-').trim().replace(/\s+/g, '-').slice(0, 80);
  const two = (n) => String(n).padStart(2, '0');
  const day = `${at.getFullYear()}-${two(at.getMonth() + 1)}-${two(at.getDate())}`;
  return `${safe(db)}_${safe(serverName)}_${day}_${two(at.getHours())}${two(at.getMinutes())}${two(at.getSeconds())}.json`;
}

/** Check a parsed file; returns { database, mode, schemas: Map(name → selected), tables: Map(key → option) } or throws. */
function readSelection(doc) {
  if (!doc || typeof doc !== 'object' || doc.format !== SELECTION_FORMAT) throw new Error('This is not a table selection exported by PG Backup Studio.');
  if (doc.version !== 1) throw new Error('This file was made by a newer version of PG Backup Studio. Update the app first.');
  const bad = () => new Error('This selection file is damaged.');
  const text = (v) => typeof v === 'string' && v !== '';
  if (!SELECTION_MODES.includes(doc.mode) || !Array.isArray(doc.schemas) || !Array.isArray(doc.tables)) throw bad();
  const schemas = new Map();
  for (const s of doc.schemas) {
    if (!s || !text(s.name) || typeof s.selected !== 'boolean') throw bad();
    schemas.set(s.name, s.selected);
  }
  const tables = new Map();
  for (const t of doc.tables) {
    if (!t || !text(t.schema) || !text(t.table) || !DATA_OPTIONS.some(([v]) => v === t.data)) throw bad();
    if (t.data === 'latest' && (!text(t.order_by) || !Number.isInteger(t.limit) || t.limit < 1)) throw bad();
    tables.set(tkey(t.schema, t.table), { schema: t.schema, table: t.table, data: t.data, order_by: t.order_by || null, limit: t.limit || 1000, ticked: t.ticked === true });
  }
  return { database: text(doc.database) ? doc.database : '', mode: doc.mode, schemas, tables };
}

/** Give the tables that exist here (same schema and name) their option from the file. Other tables keep theirs. */
function applySelection(b, file) {
  const matched = [], changed = [], kept = [];
  const here = new Set();
  b.sel.clear();
  for (const t of b.check.tables) {
    const k = tkey(t.schema, t.name);
    here.add(k);
    const o = file.tables.get(k);
    if (!o) continue;
    let order = o.order_by || t.default_order_column;
    if (o.data === 'latest' && !t.order_columns.some((c) => c.name === order)) {
      if (!t.default_order_column) { kept.push(t.qname); continue; }
      changed.push(`${t.qname}: ordered by ${t.default_order_column}, because "Latest N" cannot use ${order} here`);
      order = t.default_order_column;
    }
    setOpt(b, t.schema, t.name, { data: o.data, order_by: order, limit: o.limit });
    if (o.ticked) b.sel.add(k);
    matched.push(t.qname);
  }
  return { matched, changed, kept,
    missing: [...file.tables].filter(([k]) => !here.has(k)).map(([, o]) => `${o.schema}.${o.table}`),
    others: b.check.tables.length - matched.length - kept.length };
}

async function exportSelection(b) {
  // The table list follows the schemas of the last check: check again when they were changed since.
  if (JSON.stringify(JSON.parse(b.checkKey).schemas) !== JSON.stringify(backupRequestOptions(b).schemas)) await runCheck();
  if (state.backup !== b) return;
  if (!b.check || b.checkError) { toast(b.checkError || 'The pre-backup check failed.', 'err', 'Not exported'); return; }
  const doc = selectionDocument(b);
  wsGridDownload(selectionFileName(b.db, server(b.sid).name, new Date()), JSON.stringify(doc, null, 2) + '\n', 'application/json');
  toast(`Exported the options of ${fmt.plural(doc.tables.length, 'table')}.`, 'ok');
}

async function importSelectionFile(b, f) {
  let file;
  try {
    if (f.size > 20 * 1024 * 1024) throw new Error('This file is too large to be a table selection.');
    file = readSelection(JSON.parse(await f.text()));
  } catch (e) {
    toast(e instanceof SyntaxError ? `${f.name} is not a JSON file.` : e.message, 'err', 'Not imported');
    return;
  }
  if (state.backup !== b) return;
  const schemas = new Set(b.schemasAll.filter((s) => (file.schemas.has(s) ? file.schemas.get(s) : b.schemas.has(s))));
  if (!schemas.size) { toast('None of the schemas selected in this file exist in this database.', 'err', 'Not imported'); return; }
  const before = { mode: b.mode, schemas: b.schemas };
  b.mode = file.mode;
  b.schemas = schemas;
  await runCheck();   // the tables of the schemas that are selected now
  if (state.backup !== b) return;
  if (!b.check || b.checkError) {
    Object.assign(b, before);
    refreshBackup();
    toast(b.checkError || 'The pre-backup check failed.', 'err', 'Not imported');
    return;
  }
  const r = applySelection(b, file);
  b.show = 'all'; b.filter = ''; b.page = 0; b.tScroll = 0;
  await runCheck();
  if (state.backup !== b) return;
  showImportResult(b, file, r);
}

function showImportResult(b, file, r) {
  const text = `${fmt.num(r.matched.length)} of ${fmt.plural(file.tables.size, 'table')} in the file matched and got their saved option.`;
  if (!r.missing.length && !r.changed.length && !r.kept.length && !r.others) { toast(text, 'ok', 'Selection imported'); return; }
  const list = (title, names) => names.length ? el('div', { class: 'field' }, el('label', null, `${title} (${fmt.num(names.length)})`),
    el('div', { class: 'mono', style: 'max-height: 180px; overflow: auto; font-size: 12.5px' }, names.map((n) => el('div', { text: n })))) : null;
  const ok = el('button', { class: 'btn primary', type: 'button' }, 'OK');
  const m = modal({ title: 'Selection imported', iconName: 'restore', sub: file.database ? `From ${file.database} to ${b.db}` : b.db,
    body: [
      el('p', { style: 'margin: 0 0 12px', text }),
      r.others ? el('p', { class: 'subtle', style: 'margin: 0 0 12px', text: `${fmt.plural(r.others, 'table')} of this database ${r.others === 1 ? 'is' : 'are'} not in the file and kept the option already set.` }) : null,
      list('Not in this database, or in a schema that is not selected', r.missing),
      list('Different ordering column', r.changed),
      list('Kept the option already set: no column to order "Latest N" by', r.kept),
    ],
    actions: [ok] });
  ok.onclick = () => m.close();
}
