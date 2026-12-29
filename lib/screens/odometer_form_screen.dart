
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../models/kendaraan.dart';
import '../providers/kendaraan_provider.dart';
import 'input.dart';
import 'pilih_foto.dart';

class OdometerFormScreen extends StatefulWidget {
  const OdometerFormScreen(this.kendaraan, {super.key});

  final Kendaraan kendaraan;

  @override
  State<OdometerFormScreen> createState() =>
      _OdometerFormScreenState();
}

class _OdometerFormScreenState
    extends State<OdometerFormScreen> {

  final _form = GlobalKey<FormState>();
  final _km = TextEditingController();

  bool _menyimpan = false;
  String? _foto;

  @override
  void initState() {
    super.initState();

    // Isi awal dengan odometer terakhir
    _km.text = '${widget.kendaraan.odometerAktual}';
  }

  @override
  void dispose() {
    _km.dispose();
    super.dispose();
  }

  Future<void> _simpan() async {
    if (_menyimpan ||
        !_form.currentState!.validate()) {
      return;
    }

    if (_foto == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Foto odometer wajib diambil')),
      );
      return;
    }

    setState(() => _menyimpan = true);

    try {
      await context
          .read<KendaraanProvider>()
          .updateOdometer(
            widget.kendaraan.id!,
            int.parse(_km.text),
            {'odometer': _foto!},
          );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Odometer berhasil diperbarui'),
        ),
      );

      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );

      setState(() => _menyimpan = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.kendaraan;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Update Odometer'),
      ),
      body: Form(
        key: _form,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment:
                CrossAxisAlignment.stretch,
            children: [
              Text(
                k.nama,
                style: Theme.of(context)
                    .textTheme.titleLarge,
              ),

              Text('Nomor polisi: ${k.plat}'),

              const SizedBox(height: 24),

              Text(
                'Odometer terakhir: '
                '${k.odometerAktual} km',
              ),

              const SizedBox(height: 16),

              kolomAngka(
                _km,
                'Odometer aktual (km)',
                min: k.odometerAktual,
              ),

              PilihFoto(
                label: 'odometer',
                path: _foto,
                onChanged: (v) => setState(() => _foto = v),
              ),

              const SizedBox(height: 24),

              FilledButton(
                onPressed: _menyimpan ? null : _simpan,
                child: Text(
                  _menyimpan
                      ? 'Menyimpan...'
                      : 'Simpan Odometer',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
