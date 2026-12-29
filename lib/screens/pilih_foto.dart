import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Ambil foto dari kamera dan simpan permanen agar aman saat offline.
class PilihFoto extends StatelessWidget {
  const PilihFoto({
    super.key,
    required this.label,
    required this.path,
    required this.onChanged,
  });

  final String label;
  final String? path;
  final ValueChanged<String> onChanged;

  Future<void> _ambil() async {
    final foto = await ImagePicker().pickImage(
      source: ImageSource.camera,
      maxWidth: 1280,
      imageQuality: 70,
    );
    if (foto == null) return;
    final dir = await getApplicationDocumentsDirectory();
    final tujuan = p.join(
      dir.path,
      '${DateTime.now().microsecondsSinceEpoch}.jpg',
    );
    await File(foto.path).copy(tujuan);
    onChanged(tujuan);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton.icon(
          onPressed: _ambil,
          icon: const Icon(Icons.camera_alt),
          label: Text(path == null ? 'Foto $label' : 'Ulangi foto $label'),
        ),
        if (path != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Image.file(File(path!), height: 160, fit: BoxFit.cover),
          ),
      ],
    ),
  );
}
