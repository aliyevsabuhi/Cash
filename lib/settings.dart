import 'dart:convert';
import 'dart:io';
import 'package:aliyev_apk/shortcut_settings_page.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:sqflite/sqflite.dart';
import 'db_helper.dart';
import 'main.dart' as main;

String? _logoPath;

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final serverIp = TextEditingController();
  final port = TextEditingController();
  final database = TextEditingController();
  final ededperfeks = TextEditingController();
  final cekiperfeks = TextEditingController();
  final terminalIp = TextEditingController();
  final terminalPort = TextEditingController();
  final username = TextEditingController();
  final password = TextEditingController();

  final shopName = TextEditingController();
  final shopAddress = TextEditingController();
  final shopPhone = TextEditingController();
  final cashierNo = TextEditingController();
  final workHours = TextEditingController();

  final lastcashieridn = TextEditingController();
  final Lastproductidn = TextEditingController();
  final lastsaleidn = TextEditingController();
  final lastrefundidn = TextEditingController();
  final lastdiscountcardidn = TextEditingController();
  final lastbonusidn = TextEditingController();
  final miqyas = TextEditingController();


// 🛠️ Terminal Test Paneli üçün Controller və Cavab dəyişəni
  final terminalCommandController = TextEditingController(text: "getInfo");
  String terminalResponseLog = "";
  bool isTerminalLoading = false;
  String? _nbaAccessToken;

  bool isAuthorized = false;
  bool showServer = false;
  bool showTerminal = false;

  File? logoFile;

  @override
  void initState() {
    super.initState();
    _askPassword();
    Future.microtask(() async {
      await DBHelper.initDb(); // DB açılır
      await _loadSettingsFromDb(); // DB-dən oxunur
    });
    main.activeCashierName = null;
  }

  Future<void> _pickLogo() async {
    final picker = ImagePicker();
    final pickedFile = await picker.pickImage(source: ImageSource.gallery);
    if (pickedFile != null) {
      setState(() {
        logoFile = File(pickedFile.path);
        _logoPath = pickedFile.path;
      });
    }
  }



  // 🔑 NBA Token Alıcı (Əgər NBA seçilibsə)
  Future<String?> _getNbaAccessToken() async {
    if (_nbaAccessToken != null && _nbaAccessToken!.isNotEmpty) {
      return _nbaAccessToken;
    }
    try {
      Map<String, dynamic> body = {
        "operationId": "toLogin",
        "version": 1,
        "parameters": {
          "pin": password.text.trim(),
          "role": "user",
          "cashregister_factory_number": username.text.trim()
        }
      };

      final response = await http.post(
        Uri.parse("http://${terminalIp.text}:${terminalPort.text}"),
        headers: {"Content-Type": "application/json"},
        body: jsonEncode(body),
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final res = jsonDecode(response.body);
        if (res['code'] == 0 || res['code'] == "0") {
          if (res['data'] != null && res['data']['access_token'] != null) {
            _nbaAccessToken = res['data']['access_token'];
            return _nbaAccessToken;
          }
        }
      }
    } catch (e) {
      debugPrint("NBA Login Xətası: $e");
    }
    return null;
  }

  // 🚀 Terminala Əmr Göndərmə Metodu (Test Paneli Üçün)
  Future<void> _sendCustomTerminalCommand() async {
    String op = terminalCommandController.text.trim();
    if (op.isEmpty) return;

    setState(() {
      isTerminalLoading = true;
      terminalResponseLog = "Sorğu göndərilir...";
    });

    try {
      Map<String, dynamic> body = {};

      if (main.selectedProvider == "NBA") {
        // Əgər əmr getInfo-dursa tokenə ehtiyac yoxdur
        if (op == "getInfo") {
          body = {
            "operationId": "getInfo",
            "version": 1
          };
        } else {
          String? token = await _getNbaAccessToken();
          if (token == null) {
            setState(() {
              terminalResponseLog = "Xəta: NBA Token alına bilmədi!";
              isTerminalLoading = false;
            });
            return;
          }
          body = {
            "operationId": op,
            "version": 1,
            "parameters": {
              "access_token": token,
            }
          };
        }
      } else {
        // CasPOS üçün
        body = {
          "operation": op,
          "username": username.text.trim(),
          "password": password.text.trim(),
          "data": {}
        };
      }

      final response = await http.post(
        Uri.parse("http://${terminalIp.text}:${terminalPort.text}"),
        headers: {"Content-Type": "application/json"},
        body: jsonEncode(body),
      ).timeout(const Duration(seconds: 15));

      setState(() {
        terminalResponseLog = "Status: ${response.statusCode}\nCavab:\n${response.body}";
      });
    } catch (e) {
      setState(() {
        terminalResponseLog = "Bağlantı xətası: $e";
      });
    } finally {
      setState(() {
        isTerminalLoading = false;
      });
    }
  }

  Future<void> _saveSettingsToDb() async {
    final db = await DBHelper.initDb();

    final data = {
      "server_ip": serverIp.text.trim(),
      "port": port.text.trim(),
      "db": database.text.trim(),
      "ededperfeks": ededperfeks.text.trim(),
      "cekiperfeks": cekiperfeks.text.trim(),
      "terminal_ip": terminalIp.text.trim(),
      "terminal_port": terminalPort.text.trim(),
      "username": username.text.trim(),
      "password": password.text.trim(),
      "shop_name": shopName.text.trim(),
      "shop_address": shopAddress.text.trim(),
      "shop_phone": shopPhone.text.trim(),
      "cashier_no": cashierNo.text.trim(),
      "cash_idn": main.cashidn.text.trim(),
      "work_hours": workHours.text.trim(),
      "selectedProvider": main.selectedProvider,
      "showTerminal": showTerminal ? 1 : 0,
      "showServer": showServer ? 1 : 0,
      "logoPath": _logoPath ?? "",
      "last_cashier_idn": lastcashieridn.text.trim(),
      "last_product_idn": Lastproductidn.text.trim(),
      "last_sale_idn": lastsaleidn.text.trim(),
      "last_refund_idn": lastrefundidn.text.trim(),
      "last_discount_card_idn": lastdiscountcardidn.text.trim(),
      "last_bonus_idn": lastbonusidn.text.trim(),
      "miqyas": miqyas.text.trim(),
    };

    final rows = await db.query('settings');
    if (rows.isEmpty) {
      await db.insert('settings', data);
    } else {
      await db.update('settings', data, where: 'id = ?', whereArgs: [rows.first['id']]);
    }

    main.terminalIp.text = terminalIp.text.trim();
    main.terminalPort.text = terminalPort.text.trim();

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text("Yadda saxlanıldı"), backgroundColor: Colors.green),
    );
  }



  Future<void> _loadSettingsFromDb() async {
    final db = await DBHelper.initDb();
    final rows = await db.query('settings');
    if (rows.isNotEmpty) {
      final data = rows.first;

      setState(() {
        serverIp.text = (data["server_ip"] ?? "").toString();
        port.text = (data["port"] ?? "").toString();
        database.text = (data["db"] ?? "").toString();
        ededperfeks.text = (data["ededperfeks"] ?? "").toString();
        cekiperfeks.text = (data["cekiperfeks"] ?? "").toString();
        terminalIp.text = (data["terminal_ip"] ?? "").toString();
        terminalPort.text = (data["terminal_port"] ?? "").toString();
        username.text = (data["username"] ?? "").toString();
        password.text = (data["password"] ?? "").toString();
        shopName.text = (data["shop_name"] ?? "").toString();
        shopAddress.text = (data["shop_address"] ?? "").toString();
        shopPhone.text = (data["shop_phone"] ?? "").toString();
        cashierNo.text = (data["cashier_no"] ?? "").toString();
        workHours.text = (data["work_hours"] ?? "").toString();
        miqyas.text = (data["miqyas"] ?? "1").toString();
        main.selectedProvider = (data["selectedProvider"] ?? "Seçilməyib").toString();
        showTerminal = (data["showTerminal"]?.toString() == "1");
        showServer = (data["showServer"]?.toString() == "1");
        _logoPath = (data["logoPath"] ?? "").toString();

        lastcashieridn.text = (data["last_cashier_idn"] ?? "0").toString();
        Lastproductidn.text = (data["last_product_idn"] ?? "0").toString();
        lastsaleidn.text = (data["last_sale_idn"] ?? "0").toString();
        lastrefundidn.text = (data["last_refund_idn"] ?? "0").toString();
        lastdiscountcardidn.text = (data["last_discount_card_idn"] ?? "0").toString();
        lastbonusidn.text = (data["last_bonus_idn"] ?? "0").toString();
      });
    }
  }


  void _askPassword() {
    TextEditingController passCtrl = TextEditingController();
    FocusNode focusNode = FocusNode();

    Future.delayed(Duration.zero, () {
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) {
          void handleLogin() {
            String pass = passCtrl.text.trim();
            if (pass == "12345678") {
              setState(() {
                isAuthorized = true;
                showTerminal = true;
                showServer = false;
              });
              Navigator.pop(context);
            } else if (pass == "soffen142536") {
              setState(() {
                isAuthorized = true;
                showTerminal = true;
                showServer = true;
              });
              Navigator.pop(context);
            } else {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text("Yanlış şifrə"), backgroundColor: Colors.red),
              );
            }
          }

          return AlertDialog(
            title: const Text("Daxil ol"),
            content: TextField(
              controller: passCtrl,
              focusNode: focusNode,
              obscureText: true,
              autofocus: true,
              decoration: const InputDecoration(labelText: "Şifrə"),
              onSubmitted: (value) => handleLogin(),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  setState(() {
                    main.isAdmin = false;   // 🔑 Geri basanda admin status sıfırlanır
                  });
                  Navigator.of(context).pop();
                },
                child: const Text("Geri"),
              ),
              ElevatedButton(
                onPressed: handleLogin,
                child: const Text("Daxil ol"),
              ),
            ],
          );
        },
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!isAuthorized) {
      return const Center(child: CircularProgressIndicator());
    }

    return Center(
      child: Container(
        width: 420,
        height: MediaQuery.of(context).size.height * 0.9,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: const [BoxShadow(blurRadius: 10, color: Colors.black12)],
        ),
        child: Column(
          children: [
            const Text("Tənzimləmələr", style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    // 🔑 Qısayollara Keçid Düyməsi
                    Card(
                      elevation: 2,
                      margin: const EdgeInsets.symmetric(vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      child: ListTile(
                        leading: const Icon(Icons.keyboard_outlined, color: Colors.blueAccent),
                        title: const Text("Qısayol Düymələri", style: TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: const Text("Kassa düymələri üçün klaviatura qısayolları"),
                        trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(builder: (context) => const ShortcutSettingsPage()),
                          );
                        },
                      ),
                    ),
                    const Divider(height: 20),
                    if (showServer) ...[
                      TextField(controller: serverIp, decoration: const InputDecoration(labelText: "Server IP")),
                      TextField(controller: port, decoration: const InputDecoration(labelText: "Port")),
                      TextField(controller: database, decoration: const InputDecoration(labelText: "Database")),
                      TextField(controller: ededperfeks, decoration: const InputDecoration(labelText: "Ədəd perfeksi")),
                      TextField(controller: cekiperfeks, decoration: const InputDecoration(labelText: "Çəki perfeksi")),
                      const Divider(height: 30),
                      TextField(controller: shopName, decoration: const InputDecoration(labelText: "Mağaza adı")),
                      const SizedBox(height: 15),
                      if (_logoPath != null)
                        Container(
                          height: 120,
                          width: 120,
                          decoration: BoxDecoration(border: Border.all(color: Colors.grey)),
                          child: Image.file(File(_logoPath!), fit: BoxFit.contain),
                        ),
                      const SizedBox(height: 10),
                      ElevatedButton.icon(
                        onPressed: _pickLogo,
                        icon: const Icon(Icons.image),
                        label: const Text("Logo seç"),
                      ),
                      TextField(controller: shopAddress, decoration: const InputDecoration(labelText: "Ünvan")),
                      TextField(controller: shopPhone, decoration: const InputDecoration(labelText: "Telefon")),
                      TextField(controller: cashierNo, decoration: const InputDecoration(labelText: "Kassa №")),
                      TextField(controller: lastcashieridn, decoration: const InputDecoration(labelText: "Last Cashier Idn")),
                      TextField(controller: Lastproductidn, decoration: const InputDecoration(labelText: "Last Product Idn")),
                      TextField(controller: lastsaleidn, decoration: const InputDecoration(labelText: "Last Sale Idn")),
                      TextField(controller: lastrefundidn, decoration: const InputDecoration(labelText: "Last Refund Idn")),
                      TextField(controller: lastdiscountcardidn, decoration: const InputDecoration(labelText: "Last Discount Idn")),
                      TextField(controller: lastbonusidn, decoration: const InputDecoration(labelText: "Last Bonus Idn")),
                      TextField(controller: workHours, decoration: const InputDecoration(labelText: "İş saatı")),
                      TextField(controller: miqyas, decoration: const InputDecoration(labelText: "Miqyas")),
                    ],
                    if (showTerminal) ...[
                      DropdownButtonFormField<String>(
                        value: main.selectedProvider,
                        decoration: const InputDecoration(labelText: "Vergi İnteqrasiyası"),
                        items: main.providers.map((String value) {
                          return DropdownMenuItem<String>(value: value, child: Text(value));
                        }).toList(),
                        onChanged: (newValue) => setState(() => main.selectedProvider = newValue!),
                      ),
                      if (main.selectedProvider != "Seçilməyib") ...[
                        TextField(controller: terminalIp, decoration: const InputDecoration(labelText: "Terminal IP")),
                        TextField(controller: terminalPort, decoration: const InputDecoration(labelText: "Terminal Port")),
                        TextField(controller: username, decoration: const InputDecoration(labelText: "Username")),
                        TextField(
                          controller: password,
                          decoration: const InputDecoration(labelText: "Password"),
                          obscureText: true,
                        ),
                        const SizedBox(height: 20),
                        // 🛠️ TERMINAL TEST PANELİ
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.grey[100],
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.grey.shade300),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text("Terminal Test Paneli", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: terminalCommandController,
                                      decoration: const InputDecoration(
                                        labelText: "Əmr (Operation / OperationId)",
                                        isDense: true,
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  ElevatedButton(
                                    onPressed: isTerminalLoading ? null : _sendCustomTerminalCommand,
                                    child: isTerminalLoading
                                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                                        : const Text("Göndər"),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              const Text("Cavab (Response):", style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.grey)),
                              const SizedBox(height: 4),
                              Container(
                                width: double.infinity,
                                constraints: const BoxConstraints(maxHeight: 150),
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: Colors.black87,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: SingleChildScrollView(
                                  child: SelectableText(
                                    terminalResponseLog.isEmpty ? "Hələ ki əmr göndərilməyib..." : terminalResponseLog,
                                    style: const TextStyle(color: Colors.greenAccent, fontFamily: 'monospace', fontSize: 12),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                    const SizedBox(height: 20),
                  ],
                ),
              ),
            ),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _saveSettingsToDb,
                child: const Text("Yadda saxla"),
              ),
            ),
          ],
        ),
      ),
    );
  }
}