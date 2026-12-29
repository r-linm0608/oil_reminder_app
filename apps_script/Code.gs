/**
 * API + panel admin Monitoring Kendaraan.
 * Tempel di Spreadsheet: Ekstensi > Apps Script, lalu jalankan setup() sekali.
 */

const FOLDER_INDUK = 'DATA';
const FOLDER_FOTO = {
  odometer: 'foto_odometer',
  kartu: 'foto_kartu_service',
  nota: 'nota_payment',
};

// Urutan kolom. Jangan diubah/digeser di spreadsheet.
const SKEMA = {
  Kendaraan: ['uuid', 'plat', 'nama', 'jenis', 'interval_km', 'interval_hari',
    'odometer', 'petugas', 'updated_at', 'deleted', 'rev'],
  Servis: ['uuid', 'kendaraan_uuid', 'tanggal', 'km', 'biaya', 'petugas',
    'foto_kartu', 'foto_nota', 'updated_at', 'deleted', 'rev'],
  Odometer: ['uuid', 'kendaraan_uuid', 'km', 'foto', 'petugas', 'waktu'],
  Petugas: ['nama', 'token', 'aktif'],
  Log: ['waktu', 'petugas', 'aksi', 'op_id', 'status', 'pesan'],
};

/* ---------------- SETUP (jalankan manual sekali) ---------------- */

function setup() {
  const ss = SpreadsheetApp.getActive();
  ss.setSpreadsheetTimeZone('Asia/Jakarta');

  Object.keys(SKEMA).forEach(function (nama) {
    const sh = ss.getSheetByName(nama) || ss.insertSheet(nama);
    const h = SKEMA[nama];
    sh.getRange(1, 1, 1, h.length).setValues([h])
      .setFontWeight('bold').setBackground('#1b5e20').setFontColor('#ffffff');
    sh.setFrozenRows(1);
  });

  const centang = SpreadsheetApp.newDataValidation().requireCheckbox().build();
  ss.getSheetByName('Kendaraan').getRange('J2:J').setDataValidation(centang);
  ss.getSheetByName('Servis').getRange('J2:J').setDataValidation(centang);
  ss.getSheetByName('Petugas').getRange('C2:C').setDataValidation(centang);
  ss.getSheetByName('Kendaraan').getRange('D2:D').setDataValidation(
    SpreadsheetApp.newDataValidation().requireValueInList(['motor', 'mobil']).build());
  ss.getSheetByName('Servis').getRange('C2:C').setNumberFormat('dd-mm-yyyy');

  const petugas = ss.getSheetByName('Petugas');
  if (petugas.getLastRow() < 2) {
    petugas.appendRow(['Petugas 1', 'tk-' + Utilities.getUuid().slice(0, 8), true]);
  }

  siapkanFolder_();
  buatDashboard_(ss);
}

function siapkanFolder_() {
  const induk = DriveApp.getFoldersByName(FOLDER_INDUK);
  if (!induk.hasNext()) throw new Error('Folder "' + FOLDER_INDUK + '" tidak ditemukan');
  const data = induk.next();
  const props = PropertiesService.getScriptProperties();
  Object.keys(FOLDER_FOTO).forEach(function (kunci) {
    const it = data.getFoldersByName(FOLDER_FOTO[kunci]);
    const folder = it.hasNext() ? it.next() : data.createFolder(FOLDER_FOTO[kunci]);
    props.setProperty('folder_' + kunci, folder.getId());
  });
}

function buatDashboard_(ss) {
  const sh = ss.getSheetByName('Dashboard') || ss.insertSheet('Dashboard', 0);
  sh.clear();
  sh.getRange('A1:K1').setValues([['Plat', 'Nama', 'Odometer', 'uuid',
    'Servis terakhir', 'KM servis', 'Target KM', 'Sisa KM', 'Jatuh tempo',
    'Sisa hari', 'Status']])
    .setFontWeight('bold').setBackground('#1b5e20').setFontColor('#ffffff');
  sh.setFrozenRows(1);

  sh.getRange('A2').setFormula(
    '=IFERROR(FILTER(HSTACK(Kendaraan!B2:C, Kendaraan!G2:G, Kendaraan!A2:A), ' +
    'Kendaraan!A2:A<>"", Kendaraan!J2:J<>TRUE), "")');
  sh.getRange('E2').setFormula(
    '=MAP(D2:D, LAMBDA(id, IF(id="", "", IFERROR(1/(1/MAXIFS(Servis!C:C, Servis!B:B, id, Servis!J:J, "<>TRUE")), ""))))');
  sh.getRange('F2').setFormula(
    '=MAP(D2:D, E2:E, LAMBDA(id, t, IF(t="", "", MAXIFS(Servis!D:D, Servis!B:B, id, Servis!J:J, "<>TRUE"))))');
  sh.getRange('G2').setFormula(
    '=MAP(D2:D, F2:F, LAMBDA(id, km, IF(km="", "", km + XLOOKUP(id, Kendaraan!A:A, Kendaraan!E:E))))');
  sh.getRange('H2').setFormula(
    '=MAP(G2:G, C2:C, LAMBDA(t, o, IF(t="", "", t - o)))');
  sh.getRange('I2').setFormula(
    '=MAP(D2:D, E2:E, LAMBDA(id, t, IF(t="", "", t + XLOOKUP(id, Kendaraan!A:A, Kendaraan!F:F))))');
  sh.getRange('J2').setFormula(
    '=MAP(I2:I, LAMBDA(j, IF(j="", "", INT(j) - TODAY())))');
  sh.getRange('K2').setFormula(
    '=MAP(D2:D, H2:H, J2:J, LAMBDA(id, km, hr, IF(id="", "", IF(km="", "BELUM ADA SERVIS", ' +
    'IF(OR(km<=0, hr<=0), "GANTI OLI", IF(OR(km<=500, hr<=7), "SEGERA", "AMAN"))))))');
  sh.getRange('E2:E').setNumberFormat('dd-mm-yyyy');
  sh.getRange('I2:I').setNumberFormat('dd-mm-yyyy');
  sh.hideColumns(4);

  const area = [sh.getRange('K2:K')];
  const warna = function (teks, bg) {
    return SpreadsheetApp.newConditionalFormatRule()
      .whenTextEqualTo(teks).setBackground(bg).setRanges(area).build();
  };
  sh.setConditionalFormatRules([
    warna('GANTI OLI', '#f4c7c3'),
    warna('SEGERA', '#fce8b2'),
    warna('AMAN', '#b7e1cd'),
  ]);
}

/* ---------------- EDIT MANUAL OLEH ADMIN ---------------- */

// Perubahan admin diberi rev baru supaya ikut terkirim ke HP.
function onEdit(e) {
  const sh = e.range.getSheet();
  const nama = sh.getName();
  if (nama !== 'Kendaraan' && nama !== 'Servis') return;

  const kunci = LockService.getScriptLock();
  kunci.waitLock(10000);
  try {
    const h = SKEMA[nama];
    const awal = Math.max(2, e.range.getRow());
    const akhir = e.range.getLastRow();
    for (let r = awal; r <= akhir; r++) {
      const nilai = sh.getRange(r, 1, 1, h.length).getValues()[0];
      if (nilai.slice(1, 6).every(function (v) { return v === ''; })) continue;
      if (!nilai[0]) sh.getRange(r, 1).setValue(Utilities.getUuid());
      if (nilai[h.indexOf('deleted')] === '') sh.getRange(r, h.indexOf('deleted') + 1).setValue(false);
      sh.getRange(r, h.indexOf('updated_at') + 1).setValue(new Date().toISOString());
      sh.getRange(r, h.indexOf('rev') + 1).setValue(revBaru_());
    }
  } finally {
    kunci.releaseLock();
  }
}

/* ---------------- API ---------------- */

function doGet() {
  return json_({ ok: true, pesan: 'API aktif' });
}

function doPost(e) {
  try {
    const req = JSON.parse(e.postData.contents);
    const petugas = cekToken_(req.token);
    if (!petugas) return json_({ ok: false, kode: 'AUTH', pesan: 'Token tidak valid' });

    const kunci = LockService.getScriptLock();
    kunci.waitLock(30000);
    try {
      if (req.action === 'upload') return json_(upload_(req));
      if (req.action === 'push') return json_(push_(req, petugas));
      if (req.action === 'pull') return json_(pull_(req));
      return json_({ ok: false, pesan: 'Action tidak dikenal' });
    } finally {
      SpreadsheetApp.flush();
      kunci.releaseLock();
    }
  } catch (err) {
    // Galat tak terduga: aplikasi akan mencoba lagi.
    return json_({ ok: false, kode: 'SERVER', pesan: String(err.message || err) });
  }
}

function json_(o) {
  return ContentService.createTextOutput(JSON.stringify(o))
    .setMimeType(ContentService.MimeType.JSON);
}

function cekToken_(token) {
  if (!token) return null;
  const rows = sheet_('Petugas').getDataRange().getValues().slice(1);
  const r = rows.find(function (x) { return String(x[1]) === String(token) && x[2] === true; });
  return r ? r[0] : null;
}

function upload_(req) {
  const folderId = PropertiesService.getScriptProperties().getProperty('folder_' + req.jenis);
  if (!folderId) return { ok: false, pesan: 'Jenis foto tidak dikenal' };
  wajib_(/^[\w-]+\.jpg$/.test(req.nama), 'Nama berkas tidak valid');

  const folder = DriveApp.getFolderById(folderId);
  const ada = folder.getFilesByName(req.nama); // aman bila dikirim ulang
  const file = ada.hasNext() ? ada.next() : folder.createFile(
    Utilities.newBlob(Utilities.base64Decode(req.base64), 'image/jpeg', req.nama));
  return { ok: true, url: file.getUrl() };
}

function push_(req, petugas) {
  const log = sheet_('Log');
  const sudah = log.getRange('D:D').createTextFinder(req.op_id).matchEntireCell(true).findNext();
  if (sudah) {
    const lama = log.getRange(sudah.getRow(), 5, 1, 2).getValues()[0];
    return { ok: lama[0] === 'OK', kode: lama[0] === 'OK' ? '' : 'TOLAK', pesan: lama[1] };
  }

  let status = 'OK';
  let pesan = '';
  try {
    jalankan_(req.aksi, req.data, petugas);
  } catch (err) {
    if (!err.tolak) throw err;
    status = 'DITOLAK';
    pesan = err.message;
  }
  log.appendRow([new Date(), aman_(petugas), aman_(req.aksi), req.op_id, status, pesan]);
  return { ok: status === 'OK', kode: status === 'OK' ? '' : 'TOLAK', pesan: pesan };
}

function jalankan_(aksi, d, petugas) {
  wajib_(d && d.uuid, 'uuid kosong');
  const now = new Date().toISOString();

  if (aksi === 'tambah_kendaraan' || aksi === 'ubah_kendaraan') {
    wajib_(d.nama && d.plat, 'Nama dan plat wajib diisi');
    wajib_(d.jenis === 'motor' || d.jenis === 'mobil', 'Jenis tidak valid');
    wajib_(bulat_(d.interval_km, 1) && bulat_(d.interval_hari, 1), 'Interval tidak valid');
    const lama = cari_('Kendaraan', d.uuid);
    const plat = String(d.plat).toUpperCase().trim();
    const kembar = baca_('Kendaraan').some(function (k) {
      return k.uuid !== d.uuid && k.deleted !== true &&
        String(k.plat).toUpperCase().trim() === plat;
    });
    wajib_(!kembar, 'Plat ' + plat + ' sudah terdaftar');

    if (aksi === 'tambah_kendaraan') {
      wajib_(bulat_(d.odometer, 0) && bulat_(d.km_servis, 0), 'Odometer tidak valid');
      wajib_(tanggal_(d.tanggal_servis), 'Tanggal tidak valid');
      tulis_('Kendaraan', lama, {
        uuid: d.uuid, plat: plat, nama: d.nama, jenis: d.jenis,
        interval_km: d.interval_km, interval_hari: d.interval_hari,
        odometer: d.odometer, petugas: petugas, updated_at: now,
        deleted: false, rev: revBaru_(),
      });
      tulis_('Servis', cari_('Servis', d.servis_uuid), {
        uuid: d.servis_uuid, kendaraan_uuid: d.uuid,
        tanggal: tanggal_(d.tanggal_servis), km: d.km_servis, biaya: 0,
        petugas: petugas, foto_kartu: '', foto_nota: '', updated_at: now,
        deleted: false, rev: revBaru_(),
      });
    } else {
      wajib_(lama && lama.deleted !== true, 'Kendaraan tidak ditemukan');
      tulis_('Kendaraan', lama, {
        plat: plat, nama: d.nama, jenis: d.jenis, interval_km: d.interval_km,
        interval_hari: d.interval_hari, petugas: petugas, updated_at: now,
        rev: revBaru_(),
      });
    }
    return;
  }

  if (aksi === 'hapus_kendaraan') {
    const k = cari_('Kendaraan', d.uuid);
    if (k) tulis_('Kendaraan', k, { deleted: true, petugas: petugas, updated_at: now, rev: revBaru_() });
    return;
  }

  const k = cari_('Kendaraan', d.kendaraan_uuid);
  wajib_(k && k.deleted !== true, 'Kendaraan tidak ditemukan');
  wajib_(bulat_(d.km, 0), 'Odometer tidak valid');

  if (aksi === 'update_odometer') {
    wajib_(d.km >= Number(k.odometer),
      'Odometer ' + d.km + ' lebih kecil dari data pusat (' + k.odometer + ')');
    tambahBaris_('Odometer', {
      uuid: d.uuid, kendaraan_uuid: d.kendaraan_uuid, km: d.km,
      foto: d.foto || '', petugas: petugas, waktu: new Date(),
    });
    tulis_('Kendaraan', k, { odometer: d.km, petugas: petugas, updated_at: now, rev: revBaru_() });
    return;
  }

  if (aksi === 'ganti_oli') {
    wajib_(tanggal_(d.tanggal), 'Tanggal tidak valid');
    wajib_(bulat_(d.biaya, 0), 'Biaya tidak valid');
    const terakhir = Math.max.apply(null, [0].concat(baca_('Servis')
      .filter(function (s) { return s.kendaraan_uuid === d.kendaraan_uuid && s.deleted !== true; })
      .map(function (s) { return Number(s.km); })));
    wajib_(d.km >= terakhir, 'KM lebih kecil dari servis terakhir (' + terakhir + ')');
    tulis_('Servis', cari_('Servis', d.uuid), {
      uuid: d.uuid, kendaraan_uuid: d.kendaraan_uuid, tanggal: tanggal_(d.tanggal),
      km: d.km, biaya: d.biaya, petugas: petugas, foto_kartu: d.foto_kartu || '',
      foto_nota: d.foto_nota || '', updated_at: now, deleted: false, rev: revBaru_(),
    });
    tulis_('Kendaraan', k, {
      odometer: Math.max(Number(k.odometer), d.km),
      petugas: petugas, updated_at: now, rev: revBaru_(),
    });
    return;
  }

  wajib_(false, 'Aksi tidak dikenal');
}

// Kirim hanya baris yang berubah sejak sinkron terakhir.
function pull_(req) {
  const sejak = Number(req.sejak) || 0;
  const rev = Number(PropertiesService.getScriptProperties().getProperty('rev')) || 0;
  const baru = function (nama) {
    return baca_(nama)
      .filter(function (r) { return r.uuid && Number(r.rev) > sejak; })
      .map(function (r) {
        delete r._baris;
        if (r.tanggal instanceof Date) {
          r.tanggal = Utilities.formatDate(r.tanggal, 'Asia/Jakarta', 'yyyy-MM-dd');
        }
        r.deleted = r.deleted === true;
        return r;
      });
  };
  return { ok: true, rev: rev, kendaraan: baru('Kendaraan'), servis: baru('Servis') };
}

/* ---------------- BANTUAN ---------------- */

function sheet_(nama) {
  return SpreadsheetApp.getActive().getSheetByName(nama);
}

function revBaru_() {
  const props = PropertiesService.getScriptProperties();
  const n = (Number(props.getProperty('rev')) || 0) + 1;
  props.setProperty('rev', String(n));
  return n;
}

function baca_(nama) {
  const h = SKEMA[nama];
  const sh = sheet_(nama);
  const n = sh.getLastRow() - 1;
  if (n < 1) return [];
  return sh.getRange(2, 1, n, h.length).getValues().map(function (row, i) {
    const o = { _baris: i + 2 };
    h.forEach(function (k, j) { o[k] = row[j]; });
    return o;
  });
}

function cari_(nama, uuid) {
  return baca_(nama).find(function (r) { return r.uuid === uuid; }) || null;
}

function tulis_(nama, lama, data) {
  if (!lama) return tambahBaris_(nama, data);
  const h = SKEMA[nama];
  Object.keys(data).forEach(function (k) {
    sheet_(nama).getRange(lama._baris, h.indexOf(k) + 1).setValue(aman_(data[k]));
  });
}

// function tambahBaris_(nama, data) {
//   sheet_(nama).appendRow(SKEMA[nama].map(function (k) {
//     return data[k] === undefined ? '' : aman_(data[k]);
//   }));
// }

function tambahBaris_(nama, data) {
  const sh = sheet_(nama);
  const nilai = SKEMA[nama].map(function (k) {
    return data[k] === undefined ? '' : aman_(data[k]);
  });
  // Cari baris terakhir berdasarkan kolom A, abaikan kotak centang kosong.
  const kolomA = sh.getRange('A:A').getValues();
  let akhir = kolomA.length;
  while (akhir > 1 && kolomA[akhir - 1][0] === '') akhir--;
  if (akhir >= sh.getMaxRows()) sh.insertRowAfter(akhir);
  sh.getRange(akhir + 1, 1, 1, nilai.length).setValues([nilai]);
}

// Jalankan sekali: naikkan data yang terlanjur ada di bawah.
function rapikan() {
  ['Kendaraan', 'Servis'].forEach(function (nama) {
    const sh = sheet_(nama);
    sh.getRange(2, 1, sh.getMaxRows() - 1, SKEMA[nama].length).sort(1);
  });
}

// Cegah teks dari HP dibaca sebagai rumus.
function aman_(v) {
  return typeof v === 'string' && /^[=+\-@]/.test(v) ? "'" + v : v;
}

function wajib_(syarat, pesan) {
  if (syarat) return;
  const e = new Error(pesan);
  e.tolak = true;
  throw e;
}

function bulat_(v, min) {
  return Number.isInteger(v) && v >= min;
}

function tanggal_(s) {
  const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(s || '');
  return m ? new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3])) : null;
}


const HARI_SIMPAN = 0; // yang baru dihapus disimpan dulu, agar HP lain sempat sinkron

function bersihkan() {
  const kunci = LockService.getScriptLock();
  kunci.waitLock(30000);
  try {
    const batas = Date.now() - HARI_SIMPAN * 86400000;
    const lewat = function (r) {
      return r.deleted === true && new Date(r.updated_at).getTime() <= batas;
    };
    const buang = baca_('Kendaraan').filter(lewat).map(function (r) { return r.uuid; });
    const ikut = function (r) { return buang.indexOf(r.kendaraan_uuid) >= 0; };

    hapusBaris_('Odometer', ikut);
    hapusBaris_('Servis', function (r) { return ikut(r) || lewat(r); });
    hapusBaris_('Kendaraan', lewat);
  } finally {
    kunci.releaseLock();
  }
}

function hapusBaris_(nama, cocok) {
  // Dari bawah ke atas supaya nomor baris tidak bergeser.
  baca_(nama).filter(cocok).reverse().forEach(function (r) {
    sheet_(nama).deleteRow(r._baris);
  });
}

function perbaikiDashboard() {
  const ss = SpreadsheetApp.getActive();
  const lokasiAsal = ss.getSpreadsheetLocale();
  ss.setSpreadsheetLocale('en_US'); // agar rumus berkoma terbaca
  try {
    buatDashboard_(ss);
    SpreadsheetApp.flush();
  } finally {
    ss.setSpreadsheetLocale(lokasiAsal); // pemisah disesuaikan otomatis
  }
}
