import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/jadwal.dart';
import '../models/servis.dart';
import '../providers/kendaraan_provider.dart';
import 'input.dart';
import 'pilih_foto.dart';

class ServisFormScreen extends StatefulWidget {
  const ServisFormScreen(this.jadwal, {super.key});
  final Jadwal jadwal;

  @override
  State<ServisFormScreen> createState() => _ServisFormScreenState();
}

class _ServisFormScreenState extends State<ServisFormScreen> {
  final _form = GlobalKey<FormState>();
  final _km = TextEditingController();
  final _biaya = TextEditingController(text: '0');
  DateTime _tanggal = DateTime.now();
  bool _menyimpan = false;
  String? _kartu;
  String? _nota;

  @override
  void dispose() {
    _km.dispose();
    _biaya.dispose();
    super.dispose();
  }

  Future<void> _simpan() async {
    if (_menyimpan || !_form.currentState!.validate()) return;
    if (_kartu == null || _nota == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Foto kartu servis dan nota wajib')),
      );
      return;
    }
    setState(() => _menyimpan = true);

    try {
      await context.read<KendaraanProvider>().gantiOli(
        Servis(
          kendaraanId: widget.jadwal.kendaraan.id!,
          tanggal: _tanggal,
          km: int.parse(_km.text),
          biaya: int.parse(_biaya.text),
        ),
        {'kartu': _kartu!, 'nota': _nota!},
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('$e')));
      setState(() => _menyimpan = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Ganti Oli ${widget.jadwal.kendaraan.nama}'),
      ),
      body: Form(
        key: _form,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PilihTanggal(
                label: 'Tanggal ganti oli',
                nilai: _tanggal,
                onChanged: (t) => setState(() => _tanggal = t),
              ),
              kolomAngka(_km, 'Odometer (km)',
                  min: widget.jadwal.kendaraan.odometerAktual),

              kolomAngka(_biaya, 'Biaya (Rp)'),
              PilihFoto(
                label: 'kartu servis',
                path: _kartu,
                onChanged: (v) => setState(() => _kartu = v),
              ),
              PilihFoto(
                label: 'nota pembayaran',
                path: _nota,
                onChanged: (v) => setState(() => _nota = v),
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _menyimpan ? null : _simpan,
                child: Text(
                  _menyimpan ? 'Menyimpan...' : 'Simpan',),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
