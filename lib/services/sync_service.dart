import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'database_service.dart';

/// Kirim antrean ke Apps Script, lalu tarik perubahan dari spreadsheet.
class SyncService {
  SyncService._();
  static final instance = SyncService._();

  final _db = DatabaseService.instance;

  /// Teks status untuk ditampilkan di aplikasi.
  final status = ValueNotifier<String>('Belum sinkron');

  /// Dipanggil bila ada data baru dari server.
  Future<void> Function()? onBerubah;

  bool _jalan = false;
  bool _ulang = false;
  Timer? _timer;
  StreamSubscription<List<ConnectivityResult>>? _koneksi;

  void mulai() {
    _timer ??= Timer.periodic(const Duration(seconds: 30), (_) => sinkron());
    _koneksi ??= Connectivity().onConnectivityChanged.listen((hasil) {
      if (!hasil.contains(ConnectivityResult.none)) sinkron();
    });
    sinkron();
  }

  Future<void> sinkron() async {
    if (_jalan) {
      _ulang = true;
      return;
    }
    _jalan = true;
    try {
      do {
        _ulang = false;
        await _proses();
      } while (_ulang);
    } catch (e) {
      debugPrint('SYNC: $e');
      final n = await _db.jumlahAntrean();
      status.value = 'Offline/gagal, $n data menunggu';
    } finally {
      _jalan = false;
    }
  }

  Future<void> _proses() async {
    final pref = await SharedPreferences.getInstance();
    final url = pref.getString('api_url') ?? '';
    final token = pref.getString('api_token') ?? '';
    if (url.isEmpty || token.isEmpty) {
      status.value = 'Sinkronisasi belum diatur';
      return;
    }

    Future<Map<String, dynamic>> kirim(Map<String, Object?> body) async {
      final res = await _post(Uri.parse(url), {...body, 'token': token});
      // AUTH/SERVER: biarkan di antrean, coba lagi nanti.
      if (res['ok'] != true && res['kode'] != 'TOLAK') {
        throw Exception(res['pesan']);
      }
      return res;
    }

    String? penolakan;
    for (var a = await _db.antreanPertama();
        a != null;
        a = await _db.antreanPertama()) {
      status.value = 'Mengirim data...';
      final data = {...a.data};

      for (final f in a.foto.entries) {
        final file = File(f.value as String);
        if (!await file.exists()) continue;
        final res = await kirim({
          'action': 'upload',
          'jenis': f.key,
          'nama': '${a.opId}_${f.key}.jpg',
          'base64': base64Encode(await file.readAsBytes()),
        });
        final kolom = f.key == 'odometer' ? 'foto' : 'foto_${f.key}';
        data[kolom] = res['url'];
      }

      final res = await kirim({
        'action': 'push',
        'op_id': a.opId,
        'aksi': a.aksi,
        'data': data,
      });

      if (res['ok'] == true) {
        await _db.selesaiAntrean(a.seq);
        for (final path in a.foto.values) {
          final file = File(path as String);
          if (await file.exists()) await file.delete();
        }
      } else {
        penolakan = '${res['pesan']}';
        await _db.batalkan(a);
        await pref.setInt('rev', 0); // tarik ulang semua dari pusat
      }
    }

    final res = await kirim({'action': 'pull', 'sejak': pref.getInt('rev') ?? 0});
    final kendaraan = res['kendaraan'] as List<dynamic>;
    final servis = res['servis'] as List<dynamic>;
    final diterapkan = await _db.terapkan(kendaraan, servis);
    if (!diterapkan) {
      _ulang = true; // ada input baru saat menarik data
      return;
    }
    await pref.setInt('rev', res['rev'] as int);
    if (kendaraan.isNotEmpty || servis.isNotEmpty || penolakan != null) {
      await onBerubah?.call();
    }
    final jam = TimeOfDayText.sekarang();
    status.value = penolakan == null
        ? 'Tersinkron $jam'
        : 'Ditolak server: $penolakan';
  }

  /// Apps Script membalas POST dengan redirect 302; hasilnya diambil via GET.
  Future<Map<String, dynamic>> _post(Uri url, Map<String, Object?> body) async {
    final client = http.Client();
    try {
      final req = http.Request('POST', url)
        ..followRedirects = false
        ..headers['Content-Type'] = 'application/json'
        ..body = jsonEncode(body);
      var res = await http.Response.fromStream(
        await client.send(req).timeout(const Duration(seconds: 60)),
      );
      final lokasi = res.headers['location'];
      if (res.statusCode == 302 && lokasi != null) {
        res = await client
            .get(Uri.parse(lokasi))
            .timeout(const Duration(seconds: 60));
      }
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      return jsonDecode(res.body) as Map<String, dynamic>;
    } finally {
      client.close();
    }
  }
}

class TimeOfDayText {
  static String sekarang() {
    final t = DateTime.now();
    String dua(int n) => n.toString().padLeft(2, '0');
    return '${dua(t.hour)}:${dua(t.minute)}';
  }
}
