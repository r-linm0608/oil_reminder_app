import 'dart:convert';

import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../models/jadwal.dart';
import '../models/kendaraan.dart';
import '../models/servis.dart';

const _uuid = Uuid();

/// Satu perubahan yang menunggu dikirim ke server.
class Antrean {
  final int seq;
  final String opId;
  final String aksi;
  final Map<String, dynamic> data;
  final Map<String, dynamic> foto; // jenis foto -> path lokal

  Antrean.fromMap(Map<String, Object?> m)
    : seq = m['seq'] as int,
      opId = m['op_id'] as String,
      aksi = m['aksi'] as String,
      data = jsonDecode(m['data'] as String) as Map<String, dynamic>,
      foto = jsonDecode(m['foto'] as String) as Map<String, dynamic>;
}

class DatabaseService {
  DatabaseService._();
  static final instance = DatabaseService._();

  Future<Database>? _db;
  Future<Database> get db => _db ??= _buka();

  Future<Database> _buka() async {
    return openDatabase(
      join(await getDatabasesPath(), 'oil_reminder.db'),
      version: 3,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE kendaraan(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            nama TEXT NOT NULL,
            plat TEXT NOT NULL,
            jenis TEXT NOT NULL,
            interval_km INTEGER NOT NULL,
            interval_hari INTEGER NOT NULL,
            odometer_aktual INTEGER NOT NULL DEFAULT 0
          )''');
        await db.execute('''
          CREATE TABLE servis(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            kendaraan_id INTEGER NOT NULL
              REFERENCES kendaraan(id) ON DELETE CASCADE,
            tanggal TEXT NOT NULL,
            km INTEGER NOT NULL,
            biaya INTEGER NOT NULL
          )''');
        await _keVersi3(db);
      },
      onUpgrade: (db, lama, baru) async {
        if (lama < 2 && !await _adaKolom(db, 'kendaraan', 'odometer_aktual')) {
          await db.execute(
            'ALTER TABLE kendaraan ADD COLUMN '
            'odometer_aktual INTEGER NOT NULL DEFAULT 0',
          );
        }
        if (lama < 3) await _keVersi3(db);
      },
    );
  }

  /// Tambah kolom sinkronisasi + antrean, dan antrekan data lama.
  Future<void> _keVersi3(Database db) async {
    for (final t in ['kendaraan', 'servis']) {
      await db.execute('ALTER TABLE $t ADD COLUMN uuid TEXT');
      await db.execute(
        'ALTER TABLE $t ADD COLUMN deleted INTEGER NOT NULL DEFAULT 0',
      );
      for (final r in await db.query(t, columns: ['id'])) {
        await db.update(
          t,
          {'uuid': _uuid.v4()},
          where: 'id = ?',
          whereArgs: [r['id']],
        );
      }
      await db.execute('CREATE UNIQUE INDEX idx_${t}_uuid ON $t(uuid)');
    }
    await db.execute('''
      CREATE TABLE antrean(
        seq INTEGER PRIMARY KEY AUTOINCREMENT,
        op_id TEXT NOT NULL,
        aksi TEXT NOT NULL,
        data TEXT NOT NULL,
        foto TEXT NOT NULL
      )''');

    // Data yang sudah ada di HP ikut dikirim ke spreadsheet.
    for (final k in await db.query('kendaraan')) {
      final servis = await db.query(
        'servis',
        where: 'kendaraan_id = ?',
        whereArgs: [k['id']],
        orderBy: 'tanggal ASC, id ASC',
      );
      if (servis.isEmpty) continue;
      await _antre(db, 'tambah_kendaraan', _dataKendaraan(k, servis.first));
      for (final s in servis.skip(1)) {
        await _antre(db, 'ganti_oli', {
          'uuid': s['uuid'],
          'kendaraan_uuid': k['uuid'],
          'tanggal': s['tanggal'],
          'km': s['km'],
          'biaya': s['biaya'],
        });
      }
    }
  }

  Map<String, Object?> _dataKendaraan(
    Map<String, Object?> k, [
    Map<String, Object?>? servis,
  ]) => {
    'uuid': k['uuid'],
    'nama': k['nama'],
    'plat': k['plat'],
    'jenis': k['jenis'],
    'interval_km': k['interval_km'],
    'interval_hari': k['interval_hari'],
    if (servis != null) ...{
      'odometer': k['odometer_aktual'],
      'servis_uuid': servis['uuid'],
      'tanggal_servis': servis['tanggal'],
      'km_servis': servis['km'],
    },
  };

  Future<void> _antre(
    DatabaseExecutor d,
    String aksi,
    Map<String, Object?> data, [
    Map<String, String> foto = const {},
  ]) => d.insert('antrean', {
    'op_id': _uuid.v4(),
    'aksi': aksi,
    'data': jsonEncode(data),
    'foto': jsonEncode(foto),
  });

  Future<bool> _adaKolom(DatabaseExecutor d, String t, String kolom) async {
    final info = await d.rawQuery('PRAGMA table_info($t)');
    return info.any((c) => c['name'] == kolom);
  }

  /// Insert yang tetap jalan pada database lama yang punya kolom tambahan.
  Future<int> _sisip(
    DatabaseExecutor d,
    String t,
    Map<String, Object?> data,
  ) async {
    if (t == 'kendaraan' && await _adaKolom(d, t, 'km_per_hari')) {
      data['km_per_hari'] = 0;
    }
    if (t == 'servis' && await _adaKolom(d, t, 'oli')) data['oli'] = '';
    return d.insert(t, data);
  }

  Future<Map<String, Object?>> _baris(
    DatabaseExecutor d,
    int kendaraanId,
  ) async => (await d.query(
    'kendaraan',
    where: 'id = ?',
    whereArgs: [kendaraanId],
  )).single;

  /// Simpan kendaraan baru sekaligus catatan ganti oli terakhirnya.
  Future<void> tambahKendaraan(Kendaraan k, DateTime tanggal, int km) async {
    final d = await db;
    await d.transaction((txn) async {
      final dataK = {...k.toMap(), 'uuid': _uuid.v4()};
      final id = await _sisip(txn, 'kendaraan', dataK);
      final dataS = {
        ...Servis(kendaraanId: id, tanggal: tanggal, km: km).toMap(),
        'uuid': _uuid.v4(),
      };
      await _sisip(txn, 'servis', dataS);
      await _antre(txn, 'tambah_kendaraan', _dataKendaraan(dataK, dataS));
    });
  }

  Future<void> ubahKendaraan(Kendaraan k) async {
    final d = await db;
    await d.transaction((txn) async {
      // Odometer hanya boleh berubah lewat updateOdometer / ganti oli.
      final data = k.toMap()..remove('odometer_aktual');
      await txn.update('kendaraan', data, where: 'id = ?', whereArgs: [k.id]);
      await _antre(
        txn,
        'ubah_kendaraan',
        _dataKendaraan(await _baris(txn, k.id!)),
      );
    });
  }

  Future<void> hapusKendaraan(int id) async {
    final d = await db;
    await d.transaction((txn) async {
      final k = await _baris(txn, id);
      await txn.update(
        'kendaraan',
        {'deleted': 1},
        where: 'id = ?',
        whereArgs: [id],
      );
      await _antre(txn, 'hapus_kendaraan', {'uuid': k['uuid']});
    });
  }

  Future<void> tambahServis(
    Servis s, [
    Map<String, String> foto = const {},
  ]) async {
    final d = await db;
    await d.transaction((txn) async {
      final hasil = await txn.update(
        'kendaraan',
        {'odometer_aktual': s.km},
        where: 'id = ? AND odometer_aktual <= ?',
        whereArgs: [s.kendaraanId, s.km],
      );
      if (hasil == 0) {
        throw Exception(
          'Odometer servis tidak boleh lebih kecil dari odometer aktual.',
        );
      }
      final uuid = _uuid.v4();
      await _sisip(txn, 'servis', {...s.toMap(), 'uuid': uuid});
      final k = await _baris(txn, s.kendaraanId);
      await _antre(txn, 'ganti_oli', {
        'uuid': uuid,
        'kendaraan_uuid': k['uuid'],
        'tanggal': s.tanggal.toIso8601String(),
        'km': s.km,
        'biaya': s.biaya,
      }, foto);
    });
  }

  Future<void> updateOdometer(
    int kendaraanId,
    int odometerBaru, [
    Map<String, String> foto = const {},
  ]) async {
    final d = await db;
    await d.transaction((txn) async {
      final hasil = await txn.update(
        'kendaraan',
        {'odometer_aktual': odometerBaru},
        where: 'id = ? AND odometer_aktual <= ?',
        whereArgs: [kendaraanId, odometerBaru],
      );
      if (hasil == 0) {
        throw Exception(
          'Odometer tidak boleh lebih kecil dari data sebelumnya.',
        );
      }
      final k = await _baris(txn, kendaraanId);
      await _antre(txn, 'update_odometer', {
        'uuid': _uuid.v4(),
        'kendaraan_uuid': k['uuid'],
        'km': odometerBaru,
      }, foto);
    });
  }

  /// Urut dari yang terbaru.
  Future<List<Servis>> riwayat(int kendaraanId) async {
    final d = await db;
    final rows = await d.query(
      'servis',
      where: 'kendaraan_id = ? AND deleted = 0',
      whereArgs: [kendaraanId],
      orderBy: 'tanggal DESC, id DESC',
    );
    return rows.map(Servis.fromMap).toList();
  }

  /// Daftar jadwal, yang paling mendesak di atas.
  Future<List<Jadwal>> semuaJadwal() async {
    final d = await db;
    final hasil = <Jadwal>[];
    for (final row in await d.query('kendaraan', where: 'deleted = 0')) {
      final k = Kendaraan.fromMap(row);
      final r = await riwayat(k.id!);
      if (r.isNotEmpty) hasil.add(Jadwal(k, r.first));
    }
    hasil.sort((a, b) => a.jatuhTempo.compareTo(b.jatuhTempo));
    return hasil;
  }

  // ---------- Dipakai SyncService ----------

  Future<Antrean?> antreanPertama() async {
    final rows = await (await db).query('antrean', orderBy: 'seq', limit: 1);
    return rows.isEmpty ? null : Antrean.fromMap(rows.first);
  }

  Future<int> jumlahAntrean() async {
    final r = await (await db).rawQuery('SELECT COUNT(*) FROM antrean');
    return Sqflite.firstIntValue(r) ?? 0;
  }

  Future<void> selesaiAntrean(int seq) async {
    await (await db).delete('antrean', where: 'seq = ?', whereArgs: [seq]);
  }

  /// Server menolak: buang data lokal yang hanya ada di HP ini.
  /// Data lain dikembalikan lewat tarik ulang penuh.
  Future<void> batalkan(Antrean a) async {
    final d = await db;
    await d.transaction((txn) async {
      final tabel = switch (a.aksi) {
        'tambah_kendaraan' => 'kendaraan',
        'ganti_oli' => 'servis',
        _ => null,
      };
      if (tabel != null) {
        await txn.delete(tabel, where: 'uuid = ?', whereArgs: [a.data['uuid']]);
      }
      await txn.delete('antrean', where: 'seq = ?', whereArgs: [a.seq]);
    });
  }

  /// Terapkan data dari server. Dilewati bila masih ada antrean,
  /// supaya perubahan lokal yang belum terkirim tidak tertimpa.
  Future<bool> terapkan(List<dynamic> kendaraan, List<dynamic> servis) async {
    final d = await db;
    return d.transaction((txn) async {
      final sisa = Sqflite.firstIntValue(
        await txn.rawQuery('SELECT COUNT(*) FROM antrean'),
      );
      if (sisa != 0) return false;

      int angka(dynamic v) => int.tryParse('$v') ?? 0;

      Future<void> simpan(
        String t,
        String uuid,
        Map<String, Object?> data,
      ) async {
        final n = await txn.update(
          t,
          data,
          where: 'uuid = ?',
          whereArgs: [uuid],
        );
        if (n == 0) await _sisip(txn, t, {...data, 'uuid': uuid});
      }

      for (final k in kendaraan) {
        await simpan('kendaraan', k['uuid'] as String, {
          'nama': '${k['nama']}',
          'plat': '${k['plat']}',
          'jenis': k['jenis'] == 'mobil' ? 'mobil' : 'motor',
          'interval_km': angka(k['interval_km']),
          'interval_hari': angka(k['interval_hari']),
          'odometer_aktual': angka(k['odometer']),
          'deleted': k['deleted'] == true ? 1 : 0,
        });
      }

      for (final s in servis) {
        final induk = await txn.query(
          'kendaraan',
          columns: ['id'],
          where: 'uuid = ?',
          whereArgs: [s['kendaraan_uuid']],
        );
        final tanggal = DateTime.tryParse('${s['tanggal']}');
        if (induk.isEmpty || tanggal == null) continue;
        await simpan('servis', s['uuid'] as String, {
          'kendaraan_id': induk.first['id'],
          'tanggal': tanggal.toIso8601String(),
          'km': angka(s['km']),
          'biaya': angka(s['biaya']),
          'deleted': s['deleted'] == true ? 1 : 0,
        });
      }
      return true;
    });
  }
}
