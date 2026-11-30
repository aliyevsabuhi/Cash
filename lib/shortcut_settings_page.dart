import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'db_helper.dart'; // Öz DBHelper faylınızın yolu

class ShortcutSettingsPage extends StatefulWidget {
  const ShortcutSettingsPage({Key? key}) : super(key: key);

  @override
  State<ShortcutSettingsPage> createState() => _ShortcutSettingsPageState();
}

class _ShortcutSettingsPageState extends State<ShortcutSettingsPage> {
  bool isLoading = true;

  // Qısayolların cari dəyərləri
  Map<String, String> shortcuts = {
    'shortsale': 'F1',
    'shortwait': 'F2',
    'shortcut': 'F4',
    'shortfind': 'F3',
    'shortcash': 'F5',
    'shortcard': 'F6',
    'shortclient': 'F7',
    'shortexit': 'ESCAPE',
  };

  // Düymələrin Azərbaycan dilində adları
  final Map<String, String> shortcutLabels = {
    'shortsale': 'Satışı Tamamla',
    'shortwait': 'Satışı Gözlət',
    'shortcut': 'Qısayollar',
    'shortfind': 'Məhsul Axtarışı',
    'shortcash': 'Nəqd Ödəniş',
    'shortcard': 'Kartla Ödəniş',
    'shortclient': 'Müştəri Seçimi',
    'shortexit': 'Çıxış',
  };

  @override
  void initState() {
    super.initState();
    _loadShortcuts();
  }

  // Bazadan qısayolları oxuyuruq
  Future<void> _loadShortcuts() async {
    try {
      final db = await DBHelper.initDb();
      final rows = await db.query('settings', limit: 1);

      if (rows.isNotEmpty) {
        final data = rows.first;
        setState(() {
          shortcuts.forEach((key, defaultValue) {
            if (data[key] != null && data[key].toString().isNotEmpty) {
              shortcuts[key] = data[key].toString();
            }
          });
        });
      }
    } catch (e) {
      debugPrint("❌ Qısayolları oxuyarkən xəta: $e");
    } finally {
      setState(() => isLoading = false);
    }
  }

  // Bazada qısayolu yeniləyirik
  Future<void> _saveShortcut(String key, String newValue) async {
    try {
      final db = await DBHelper.initDb();
      final rows = await db.query('settings', limit: 1);

      if (rows.isNotEmpty) {
        int id = rows.first['id'] as int;
        await db.update('settings', {key: newValue}, where: 'id = ?', whereArgs: [id]);
      } else {
        await db.insert('settings', {key: newValue});
      }

      setState(() {
        shortcuts[key] = newValue;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("${shortcutLabels[key]} üçün qısayol '$newValue' olaraq yeniləndi."),
          duration: const Duration(seconds: 2),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      debugPrint("❌ Qısayolu yaddasaxlayarkən xəta: $e");
    }
  }

  // Klaviaturadan basılan düyməni tutan dialoq
  Future<void> _showKeyPickerDialog(String key) async {
    String tempKey = shortcuts[key] ?? "";

    final result = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        return _ShortcutCaptureDialog(
          title: shortcutLabels[key] ?? "Qısayol Seçin",
          initialShortcut: tempKey,
        );
      },
    );

    if (result != null && result.isNotEmpty) {
      await _saveShortcut(key, result);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Qısayol Düymələri Tənzimləmələri"),
        centerTitle: true,
      ),
      body: isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView.separated(
        padding: const EdgeInsets.all(16.0),
        itemCount: shortcuts.keys.length,
        separatorBuilder: (context, index) => const Divider(),
        itemBuilder: (context, index) {
          final dbKey = shortcuts.keys.elementAt(index);
          final label = shortcutLabels[dbKey] ?? dbKey;
          final currentShortcut = shortcuts[dbKey] ?? "Təyin edilməyib";

          return ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            title: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            trailing: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.blue.shade50,
                border: Border.all(color: Colors.blue.shade400, width: 1.5),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                currentShortcut,
                style: TextStyle(
                  color: Colors.blue.shade900,
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),
            ),
            onTap: () => _showKeyPickerDialog(dbKey),
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Klaviaturada basılan düyməni tutan xüsusi Dialoq Widgeti
// ---------------------------------------------------------------------------
class _ShortcutCaptureDialog extends StatefulWidget {
  final String title;
  final String initialShortcut;

  const _ShortcutCaptureDialog({
    Key? key,
    required this.title,
    required this.initialShortcut,
  }) : super(key: key);

  @override
  State<_ShortcutCaptureDialog> createState() => _ShortcutCaptureDialogState();
}

class _ShortcutCaptureDialogState extends State<_ShortcutCaptureDialog> {
  late String _capturedShortcut;
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _capturedShortcut = widget.initialShortcut;
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text("${widget.title} üçün düymə basın"),
      content: KeyboardListener(
        focusNode: _focusNode,
        autofocus: true,
        onKeyEvent: (KeyEvent event) {
          if (event is KeyDownEvent) {
            List<String> keys = [];

            // Shift, Ctrl, Alt kimi modifier düymələri
            if (HardwareKeyboard.instance.isControlPressed) keys.add("CTRL");
            if (HardwareKeyboard.instance.isAltPressed) keys.add("ALT");
            if (HardwareKeyboard.instance.isShiftPressed) keys.add("SHIFT");

            // Əsas düymə mətni
            String rawLabel = event.logicalKey.keyLabel.toUpperCase();

            // Təkcə CTRL, ALT, SHIFT basılanda onu əsas düymə kimi əlavə etmirik
            if (!['CONTROL LEFT', 'CONTROL RIGHT', 'ALT LEFT', 'ALT RIGHT', 'SHIFT LEFT', 'SHIFT RIGHT'].contains(rawLabel)) {
              keys.add(rawLabel);
            }

            if (keys.isNotEmpty) {
              setState(() {
                _capturedShortcut = keys.join("+");
              });
            }
          }
        },
        child: Container(
          width: 300,
          padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
          decoration: BoxDecoration(
            color: Colors.grey.shade100,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.blueAccent, width: 2),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                "Klaviaturada istədiyiniz düyməyə və ya kombinasiyaya basın:",
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: Colors.black54),
              ),
              const SizedBox(height: 16),
              Text(
                _capturedShortcut.isEmpty ? "Düymə gözlənilir..." : _capturedShortcut,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: Colors.blueAccent,
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, null),
          child: const Text("Ləğv et"),
        ),
        ElevatedButton(
          onPressed: () => Navigator.pop(context, _capturedShortcut),
          child: const Text("Yadda Saxla"),
        ),
      ],
    );
  }
}