'use strict';

const code = location.hash.slice(1);
history.replaceState(null, '', location.pathname);
const start = document.getElementById('open');
const status = document.getElementById('status');
const records = document.getElementById('records');
const patient = document.createElement('section');
patient.setAttribute('aria-labelledby', 'patient-name-label');
patient.hidden = true;
status.before(patient);

async function request(action, data) {
  const response = await fetch(`/vault/beam/${action}`, {
    method: 'POST',
    headers: {'Content-Type': 'application/json'},
    body: JSON.stringify({code, ...data}),
    cache: 'no-store',
    credentials: 'omit',
  });
  if (!response.ok) {
    if (response.status === 404) throw new Error('This QR has expired or been revoked.');
    throw new Error('The records could not be loaded. Try again in a moment.');
  }
  return response;
}

function addText(parent, tag, text, className = '') {
  const element = document.createElement(tag);
  element.textContent = text;
  if (className) element.className = className;
  parent.append(element);
  return element;
}

function showPatient(documents) {
  const names = new Set(documents.map(record => record.patientName.trim()));
  const name = names.size === 1 ? names.values().next().value : '';
  patient.replaceChildren();
  patient.hidden = !name;
  if (name) {
    addText(patient, 'div', 'Patient', 'meta').id = 'patient-name-label';
    addText(patient, 'h2', name);
  }
  return name;
}

function showRecord(record, sharedPatient) {
  const row = document.createElement('article');
  addText(row, 'h2', record.title);
  const name = record.patientName.trim();
  if (name && !sharedPatient) addText(row, 'p', `Patient: ${name}`);
  addText(row, 'p', [record.category, record.doctorOrLabName, record.date.split('T')[0]].filter(Boolean).join(' · '), 'meta');
  if (record.summary) addText(row, 'p', record.summary);
  const metrics = Object.entries(record.keyMetrics);
  if (metrics.length > 0) {
    const list = document.createElement('dl');
    for (const [label, value] of metrics) {
      addText(list, 'dt', label);
      addText(list, 'dd', value);
    }
    row.append(list);
  }
  if (record.tags.length > 0) addText(row, 'p', record.tags.join(' · '), 'meta');
  if (record.rawClinicalReportText) {
    const details = document.createElement('details');
    addText(details, 'summary', 'Read saved report text');
    addText(details, 'pre', record.rawClinicalReportText);
    row.append(details);
  }
  if (record.hasAttachment) {
    const button = addText(row, 'button', `Download ${record.fileName}`);
    button.type = 'button';
    button.onclick = async () => {
      button.disabled = true;
      try {
        const response = await request('file', {id: record.id});
        const url = URL.createObjectURL(await response.blob());
        const download = document.createElement('a');
        download.download = record.fileName;
        download.href = url;
        download.click();
        setTimeout(() => URL.revokeObjectURL(url), 60_000);
      } catch (error) {
        status.textContent = error.message;
      } finally {
        button.disabled = false;
      }
    };
  } else if (record.fileName) {
    addText(row, 'p', 'This record contains saved text. The original file is unavailable.', 'meta');
  }
  records.append(row);
}

if (/^[A-Za-z0-9_-]{32}$/.test(code)) {
  start.hidden = false;
  start.onclick = async () => {
    start.disabled = true;
    try {
      const response = await request('read', {});
      const {documents} = await response.json();
      status.textContent = `${documents.length} shared ${documents.length === 1 ? 'record' : 'records'}`;
      const sharedPatient = showPatient(documents);
      records.replaceChildren();
      documents.sort((a, b) => b.date.localeCompare(a.date))
        .forEach(record => showRecord(record, sharedPatient));
      start.hidden = true;
    } catch (error) {
      status.textContent = error.message;
    } finally {
      start.disabled = false;
    }
  };
} else {
  status.textContent = 'Scan the full MediRoutine QR code to open the shared records.';
}
