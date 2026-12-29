import 'package:flutter/foundation.dart';

import '../models/jadwal.dart';
import '../models/kendaraan.dart';
import '../models/servis.dart';
import '../services/database_service.dart';
import '../services/notification_service.dart';
import '../services/sync_service.dart';

class KendaraanProvider extends ChangeNotifier {
  final _db = DatabaseService.instance;

  List<Jadwal> daftar = [];
  bool memuat = true;

  Future<void> muat() async {
    daftar = await _db.semuaJadwal();
    memuat = false;
    notifyListeners();
    await NotificationService.instance.jadwalkanUlang(daftar);
  }

  /// Segarkan layar lalu kirim ke server tanpa membuat petugas menunggu.
  Future<void> _tersimpan() async {
    await muat();
    SyncService.instance.sinkron();
  }

  Future<void> tambah(Kendaraan k, DateTime tanggal, int km) async {
    await _db.tambahKendaraan(k, tanggal, km);
    await _tersimpan();
  }

  Future<void> ubah(Kendaraan k) async {
    await _db.ubahKendaraan(k);
    await _tersimpan();
  }

  Future<void> hapus(int id) async {
    await _db.hapusKendaraan(id);
    await _tersimpan();
  }

  Future<void> updateOdometer(
    int kendaraanId,
    int odometerBaru, [
    Map<String, String> foto = const {},
  ]) async {
    await _db.updateOdometer(kendaraanId, odometerBaru, foto);
    await _tersimpan();
  }

  Future<void> gantiOli(
    Servis s, [
    Map<String, String> foto = const {},
  ]) async {
    await _db.tambahServis(s, foto);
    await _tersimpan();
  }
}
