import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/sync_service.dart';

class PengaturanScreen extends StatefulWidget {
  const PengaturanScreen({super.key});

  @override
  State<PengaturanScreen> createState() => _PengaturanScreenState();
}

class _PengaturanScreenState extends State<PengaturanScreen> {
  final _url = TextEditingController();
  final _token = TextEditingController();

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      _url.text = p.getString('api_url') ?? '';
      _token.text = p.getString('api_token') ?? '';
    });
  }

  @override
  void dispose() {
    _url.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _simpan() async {
    final p = await SharedPreferences.getInstance();
    // Ganti server = tarik ulang dari awal.
    if (p.getString('api_url') != _url.text.trim()) await p.setInt('rev', 0);
    await p.setString('api_url', _url.text.trim());
    await p.setString('api_token', _token.text.trim());
    SyncService.instance.sinkron();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Pengaturan Sinkronisasi')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          controller: _url,
          decoration: const InputDecoration(
            labelText: 'URL Web App (berakhiran /exec)',
          ),
        ),
        TextField(
          controller: _token,
          decoration: const InputDecoration(labelText: 'Token petugas'),
        ),
        const SizedBox(height: 24),
        FilledButton(onPressed: _simpan, child: const Text('Simpan')),
      ],
    ),
  );
}
