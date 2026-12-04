// Receiver for the visit log of the SOTA/POTA/GL App (Google Apps Script, bound to a spreadsheet).
// The watch sends {"token", "id", "entries": [[seq, epoch seconds, kind, text], ...]} as JSON
// through the phone. Rows go to the sheet "log"; the answer is {"ok": true, "upTo": next seq}.
// Entries already received (same id, seq not above the last one) are skipped, so a resend after a
// lost answer does not make duplicate rows.
// Script property TOKEN must match logToken on the watch (see README.md in this folder).

var KINDS = ['JCC/JCG', 'SOTA', 'POTA'];

function doPost(e) {
  var body;
  try {
    body = JSON.parse(e.postData.contents);
  } catch (err) {
    return reply({ok: false, error: 'bad json'});
  }
  var props = PropertiesService.getScriptProperties();
  var token = props.getProperty('TOKEN');
  if (!token || body.token !== token) {
    return reply({ok: false, error: 'token'});
  }
  var id = String(body.id || '');
  var entries = body.entries || [];
  var lock = LockService.getScriptLock();
  lock.waitLock(20000);
  try {
    var key = 'last_' + id;
    var last = Number(props.getProperty(key));
    if (props.getProperty(key) === null) { last = -1; }
    var rows = [];
    entries.forEach(function (x) {
      var seq = Number(x[0]);
      if (seq <= last) { return; }
      rows.push([new Date(Number(x[1]) * 1000), KINDS[x[2]] || String(x[2]), String(x[3]), id, seq]);
      last = seq;
    });
    if (rows.length > 0) {
      var sheet = logSheet();
      sheet.getRange(sheet.getLastRow() + 1, 1, rows.length, 5).setValues(rows);
      props.setProperty(key, String(last));
    }
    return reply({ok: true, upTo: last + 1});
  } finally {
    lock.releaseLock();
  }
}

function logSheet() {
  var book = SpreadsheetApp.getActiveSpreadsheet();
  var sheet = book.getSheetByName('log');
  if (!sheet) {
    sheet = book.insertSheet('log');
    sheet.appendRow(['日時', '種類', '番号', '記録の ID', '通し番号']);
  }
  return sheet;
}

function reply(obj) {
  return ContentService.createTextOutput(JSON.stringify(obj)).setMimeType(ContentService.MimeType.JSON);
}
