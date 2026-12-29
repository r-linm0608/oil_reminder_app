import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/jadwal.dart';
import '../models/kendaraan.dart';
import '../providers/kendaraan_provider.dart';
import '../services/database_service.dart';
import '../services/sync_service.dart';
import 'pengaturan_screen.dart';
import 'kendaraan_form_screen.dart';
import 'servis_form_screen.dart';
import 'odometer_form_screen.dart';

final _format = DateFormat('d MMM yyyy', 'id_ID');

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.watch<KendaraanProvider>();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Pengingat Ganti Oli'),
        actions: [
          IconButton(
            icon: const Icon(Icons.sync),
            tooltip: 'Sinkronkan',
            onPressed: SyncService.instance.sinkron,
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: 'Pengaturan',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const PengaturanScreen()),
            ),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(24),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: ValueListenableBuilder<String>(
              valueListenable: SyncService.instance.status,
              builder: (_, teks, _) => Text(teks),
            ),
          ),
        ),
      ),
      body: p.memuat
          ? const Center(child: CircularProgressIndicator())
          : p.daftar.isEmpty
          ? const Center(child: Text('Belum ada kendaraan.'))
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
              itemCount: p.daftar.length,
              itemBuilder: (_, i) => _Kartu(p.daftar[i]),
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const KendaraanFormScreen()),
        ),
        icon: const Icon(Icons.add),
        label: const Text('Kendaraan'),
      ),
    );
  }
}

class _Kartu extends StatelessWidget {
  const _Kartu(this.j);
  final Jadwal j;

  @override
  Widget build(BuildContext context) {
    final k = j.kendaraan;
    final sisa = j.sisaHari;
    final warna = sisa <= 0
        ? Colors.red
        : sisa <= 7
        ? Colors.orange
        : Colors.green;
    final status = sisa < 0
        ? 'Terlambat ${-sisa} hari'
        : sisa == 0
        ? 'Ganti oli hari ini'
        : '$sisa hari lagi';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          children: [
            ListTile(
              leading: Icon(
                k.jenis == JenisKendaraan.motor
                    ? Icons.two_wheeler
                    : Icons.directions_car,
                color: warna,
                size: 36,
              ),
              title: Text('${k.nama} (${k.plat})'),
              subtitle: Text(
                'Odometer aktual: ${k.odometerAktual} km\n'
                'Sisa KM ganti oli: ${j.sisaKm} km\n'
                '$status · ${_format.format(j.jatuhTempo)}\n',
              ),
              isThreeLine: true,
              trailing: PopupMenuButton<String>(
                onSelected: (aksi) => _aksi(context, aksi),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'riwayat', child: Text('Riwayat')),
                  PopupMenuItem(value: 'ubah', child: Text('Ubah')),
                  PopupMenuItem(value: 'hapus', child: Text('Hapus')),
                ],
              ),
            ),
            Wrap(
              spacing: 8,
              alignment: WrapAlignment.end,
              children: [
                OutlinedButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => OdometerFormScreen(k)),
                  ),
                  icon: const Icon(Icons.speed),
                  label: const Text('Update Odometer'),
                ),

                FilledButton.tonal(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => ServisFormScreen(j)),
                  ),
                  child: const Text('Sudah ganti oli'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _aksi(BuildContext context, String aksi) async {
    final k = j.kendaraan;
    if (aksi == 'ubah') {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => KendaraanFormScreen(awal: k)),
      );
    } else if (aksi == 'hapus') {
      final p = context.read<KendaraanProvider>();
      final ya = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('Hapus ${k.nama}?'),
          content: const Text('Riwayat servisnya ikut terhapus.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Batal'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Hapus'),
            ),
          ],
        ),
      );
      if (ya == true) await p.hapus(k.id!);
    } else {
      final riwayat = await DatabaseService.instance.riwayat(k.id!);
      if (!context.mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        builder: (_) => ListView(
          children: [
            for (final s in riwayat)
              ListTile(
                title: Text('${_format.format(s.tanggal)} · ${s.km} km'),
                subtitle: Text(' · Rp${s.biaya}'),
              ),
          ],
        ),
      );
    }
  }
}
