import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider/path_provider.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite/sqflite.dart';

import 'db_helper.dart';
import 'main.dart';

String? _logoPath;

class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key});

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {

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
  final commandController = TextEditingController();

  String? _nbaAccessToken;

  bool isAuthorized = false;
  bool showServer = false;
  bool showTerminal = false;

  File? logoFile;
  List<dynamic> filteredSales = [];
  Map<String, dynamic>? selectedSale;
  bool isLoading = true;
  TextEditingController searchController = TextEditingController();
  DateTime startDate = DateTime.now().copyWith(
    hour: 6,
    minute: 0,
    second: 0,
    millisecond: 0,
    microsecond: 0,
  );
  DateTime endDate = DateTime.now();


  @override
  void initState() {
    super.initState();
    _loadSales();
    _loadSettingsFromDb();
    activeCashierName=null;
  }


  Future<void> _pickDateTime(bool isStart) async {
    DateTime? pickedDate = await showDatePicker(
      context: context,
      initialDate: isStart ? startDate : endDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2101),
    );

    if (pickedDate != null) {
      TimeOfDay? pickedTime = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.fromDateTime(isStart ? startDate : endDate),
      );

      if (pickedTime != null) {
        setState(() {
          DateTime finalDateTime = DateTime(
              pickedDate.year,
              pickedDate.month,
              pickedDate.day
          );
          if (isStart) {
            startDate = finalDateTime;
          } else {
            endDate = finalDateTime;
          }
          _loadSales(); // Yeni tarixlərə görə məlumatları yenidən çək
        });
      }
    }
  }
  // Məlumatları yükləyir


  String normalizeJsonContent(String content) {
    String fixed = content.trim();

    // Əgər array işarəsi yoxdursa → əlavə et
    if (!fixed.startsWith("[")) {
      fixed = "[$fixed]";
    }

    // Yapışan obyektləri ayır
    fixed = fixed.replaceAll("}{", "},{");

    return fixed;
  }



  Future<Set<String>> _loadSentIdns() async {
    final directory = await getApplicationDocumentsDirectory();
    final file = File('${directory.path}/Logs/sent_sales.txt');
    if (!await file.exists()) return {};

    final lines = await file.readAsLines();
    return lines.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet();
  }

  Future<bool> isSaleSent(String idn) async {
    final sentIdns = await _loadSentIdns();
    return sentIdns.contains(idn);
  }


  Future<void> _loadSales() async {
    setState(() => isLoading = true);
    try {
      final db = await DBHelper.initDb();
      final salesRows = await db.query('sales_history', orderBy: 'date DESC');
      final refundRows = await db.query('refund_history', orderBy: 'refund_date DESC');

      setState(() {
        allSales = salesRows.map((row) {
          final sale = Map<String, dynamic>.from(row);
          if (sale['items'] is String) {
            try {
              sale['items'] = jsonDecode(sale['items']);
            } catch (_) {
              sale['items'] = [];
            }
          }
          sale['is_synced'] = (sale['is_synced'] == 1);
          return sale;
        }).toList();

        // 🔑 Refundları da əlavə et
        final refunds = refundRows.map((row) {
          final refund = Map<String, dynamic>.from(row);

          // Refund üçün items listini formalaşdır
          refund['items'] = [
            {
              "name": refund['name'] ?? "Qaytarılan məhsul",
              "barcode": refund['item_code'] ?? "",
              "code": refund['item_code'] ?? "",
              "qty": refund['qty'] ?? 0,
              "price": refund['price'] ?? 0,
              "vatType": refund['vatType'] ?? 1,
            }
          ];

          refund['status'] = 'returned';
          return refund;
        }).toList();


        allSales.addAll(refunds);

        filteredSales = allSales.where((sale) {
          try {
            DateTime saleDate = DateTime.parse(
                (sale['date'] ?? sale['refund_date']).toString()
            );
            return !saleDate.isBefore(startDate) &&
                !saleDate.isAfter(endDate.add(const Duration(days: 1)));
          } catch (_) {
            return false;
          }
        }).toList();
      });
    } catch (e) {
      debugPrint("❌ DB oxuma xətası: $e");
    } finally {
      setState(() => isLoading = false);
    }
  }






// Logo faylını oxuyub cachedLogoImage-ə yazmaq
  Future<void> _loadLogo() async {
    try {
      if (_logoPath != null && _logoPath!.isNotEmpty) {
        final file = File(_logoPath!);
        if (await file.exists()) {
          cachedLogoImage = pw.MemoryImage(await file.readAsBytes());
          debugPrint("✅ Logo yükləndi: $_logoPath");
        } else {
          debugPrint("⚠️ Logo faylı tapılmadı: $_logoPath");
        }
      }
    } catch (e) {
      debugPrint("❌ Logo oxuma xətası: $e");
    }
  }

  Future<List<Map<String, dynamic>>> getSales() async {
    final db = await DBHelper.initDb();
    return await db.query('sales_history', orderBy: 'date DESC');
  }



  void _showError(String msg) {
    messengerKey.currentState?.removeCurrentSnackBar();

    messengerKey.currentState?.showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: Colors.red,
        duration: const Duration(seconds: 2), // Mesajın görünmə müddəti
      ),
    );
  }


  void _showSuccess(String msg) {
    messengerKey.currentState?.removeCurrentSnackBar();

    messengerKey.currentState?.showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: Colors.green,
        duration: const Duration(milliseconds: 800), // Uğur mesajı daha tez itsin
      ),
    );
  }


  void _filterSales(String query) {
    setState(() {
      filteredSales = allSales.where((sale) {
        final name = (sale['customer_name'] ?? "").toString().toLowerCase();
        final code = (sale['customer_code'] ?? "").toString().toLowerCase();
        final idn = (sale['idn'] ?? "").toString().toLowerCase();
        return name.contains(query.toLowerCase()) || code.contains(query.toLowerCase()) || idn.contains(query.toLowerCase());
      }).toList();
    });
  }

  Future<void> _loadSettingsFromDb() async {
    try {
      final db = await DBHelper.initDb();
      final rows = await db.query('settings');

      if (rows.isEmpty) {
        debugPrint("⚠️ Settings boşdur");
        return;
      }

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
        cashidn.text = (data["cash_idn"] ?? "100000000").toString();
        workHours.text = (data["work_hours"] ?? "").toString();
        selectedProvider = (data["selectedProvider"] ?? "Seçilməyib").toString();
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
      debugPrint("✅ settings DB oxundu");
    } catch (e) {
      debugPrint("❌ settings DB oxunmadı: $e");
    }
  }



  double _calculateTotal(String key) {
    double finalSum = filteredSales.fold(0.0, (sum, sale) {
      if (sale['status'] == 'returned') return sum;

      double total = double.tryParse(sale['total'].toString()) ?? 0.0;
      double nagd = double.tryParse(sale['nagd']?.toString() ?? "0") ?? 0.0;
      double kart = double.tryParse(sale['kart']?.toString() ?? "0") ?? 0.0;
      double bonus = double.tryParse(sale['bonus_paid']?.toString() ?? "0") ?? 0.0;

      double currentVal = 0.0;

      if (key == 'nagd') {
        currentVal = (nagd > total) ? total : nagd;
      } else if (key == 'kart') {
        currentVal = (kart > total) ? total : kart;
      } else if (key == 'bonus_paid') {
        currentVal = (bonus > total) ? total : bonus;
      } else if (key == 'total') {
        currentVal = total;
      }

      return double.parse((sum + currentVal).toStringAsFixed(2));
    });

    return finalSum;
  }

  double get totalRefunded => double.parse(
      filteredSales.fold(0.0, (sum, sale) {
        if (sale['status'] == 'returned') {
          // tam refund
          return sum + (double.tryParse(sale['mebleg']?.toString() ?? "0") ?? 0.0);
        } else if (sale.containsKey('mebleg')) {
          // partial refund sətiri
          return sum + (double.tryParse(sale['mebleg']?.toString() ?? "0") ?? 0.0);
        }
        return sum;
      }).toStringAsFixed(2)
  );


  Future<String?> _getNbaAccessToken() async {
    if (_nbaAccessToken != null && _nbaAccessToken!.isNotEmpty) {
      debugPrint("NBA Token (Keşdən istifadə olunur): $_nbaAccessToken");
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

      debugPrint("NBA toLogin Sorğusu göndərilir: ${jsonEncode(body)}");

      final response = await http.post(
        Uri.parse("http://${terminalIp.text}:${terminalPort.text}"),
        headers: {"Content-Type": "application/json"},
        body: jsonEncode(body),
      ).timeout(const Duration(seconds: 10));

      // 🔍 GƏLƏN CAVABI BURADA LOGA VERİRİK
      debugPrint("NBA toLogin Cavabı (${response.statusCode}): ${response.body}");



      if (response.statusCode == 200) {
        final res = jsonDecode(response.body);

        // Sənədləşməyə uyğun olaraq cavab strukturlarını yoxlayırıq:
        if (res['code'] == 0 || res['code'] == "0") {
          if (res['data'] != null && res['data']['access_token'] != null) {
            _nbaAccessToken = res['data']['access_token'];
            debugPrint("NBA Access Token uğurla alındı: $_nbaAccessToken");
            return _nbaAccessToken;
          }
        }

        // Əgər fərqli strukturda gələrsə ehtiyat yoxlamalar:
        if (res['access_token'] != null) {
          _nbaAccessToken = res['access_token'];
          return _nbaAccessToken;
        } else if (res['parameters'] != null && res['parameters']['access_token'] != null) {
          _nbaAccessToken = res['parameters']['access_token'];
          return _nbaAccessToken;
        }
      }
    } catch (e) {
      debugPrint("NBA Login Xətası: $e");

    }
    return null;
  }String nbaCashRegisterFactoryNumber = "";
  String? nbaLastOnlineTime;
  Map<String, dynamic>? lastNbaInfoData;

  String _s(dynamic v, [String fallback = ""]) {
    if (v == null) return fallback;
    final str = v.toString().trim();
    return (str.isEmpty || str.toLowerCase() == "null") ? fallback : str;
  }

  String _resolveNbaFactoryNumber({String? overrideValue}) {
    final String fromOverride = _s(overrideValue);
    if (fromOverride.isNotEmpty && fromOverride.toLowerCase() != "user") {
      return fromOverride;
    }

    final String saved = _s(nbaCashRegisterFactoryNumber);
    if (saved.isNotEmpty && saved.toLowerCase() != 'user') {
      return saved;
    }

    final String fromInfo =
    _s(lastNbaInfoData?['cashregister_factory_number']);
    if (fromInfo.isNotEmpty && fromInfo.toLowerCase() != 'user') {
      return fromInfo;
    }

    return '';
  }

  Uri _buildTerminalUri(String ip, String port, {bool isNba = false}) {
    final cleanIp = ip.trim();
    final cleanPort = port.trim();
    final base = "http://$cleanIp:$cleanPort";
    if (!isNba) return Uri.parse(base);
    return Uri.parse(base.endsWith("/api/v1") ? base : "$base/api/v1");
  }


  Future sendRequest(
      String method, {
        Map<String, dynamic>? extraData,
      }) async {
    try {
      final ip = terminalIp.text.trim();
      final port = terminalPort.text.trim();

      if (ip.isEmpty || port.isEmpty) {
        if (mounted) {
          _showError("Terminal IP və ya port daxil edilməyib!");
        }
        return null;
      }

      final bool isNba = selectedProvider == "NBA";
      final url = _buildTerminalUri(ip, port, isNba: isNba);

      final Map<String, dynamic> payloadData = {
        ...?extraData,
      };

      final Object requestBody;

      if (isNba && method == "getInfo") {
        requestBody = {
          "parameters": {},
          "operationId": "getInfo",
          "version": 1,
        };
      } else if (isNba && method == "login") {
        final String pinValue = password.text.trim();
        final String roleValue =
        _s(payloadData["role"], _s(username.text, "user"));
        final String factoryNumber = _resolveNbaFactoryNumber(
          overrideValue: payloadData["cashregister_factory_number"]?.toString(),
        );

        if (factoryNumber.isEmpty) {
          if (mounted) {
            _showError(
              "NKA zavod nömrəsi (cashregister_factory_number) təyin edilməyib!",
            );
          }
          return null;
        }

        requestBody = {
          "parameters": {
            "pin": pinValue,
            "role": roleValue,
            "cashregister_factory_number": factoryNumber,
          },
          "operationId": "toLogin",
          "version": 1,
        };
      } else if (isNba && method == "logout") {
        final String tokenValue =
        _s(payloadData["access_token"], _s(_nbaAccessToken));

        requestBody = {
          "parameters": {
            "access_token": tokenValue,
          },
          "operationId": "toLogout",
          "version": 1,
        };
      } else if (isNba && method == "controlTape") {
        final String tokenValue =
        _s(payloadData["access_token"], _s(_nbaAccessToken));

        requestBody = {
          "parameters": {
            "access_token": tokenValue,
          },
          "operationId": "getControlTape",
          "version": 1,
        };
      } else {
        requestBody = {
          "data": payloadData,
          "operation": method,
          "username": username.text.trim(),
          "password": password.text.trim(),
        };
      }

      final encodedBody = jsonEncode(requestBody);
      debugPrint("➡️ REQUEST URL: $url");
      debugPrint("➡️ REQUEST PAYLOAD: $encodedBody");

      final response = await http
          .post(
        url,
        headers: {
          "Content-Type": "application/json",
          "Accept": "application/json",
        },
        body: encodedBody,
      )
          .timeout(const Duration(seconds: 60));

      debugPrint("⬅️ RESPONSE STATUS: ${response.statusCode}");
      debugPrint("⬅️ RESPONSE BODY: ${response.body}");

      if (response.statusCode == 200) {
        if (response.body.trim().isEmpty) {
          if (mounted) {
            _showError("Terminaldan boş cavab qayıtdı.");
          }
          return null;
        }

        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (decoded is Map<String, dynamic>) {
          return decoded;
        } else if (decoded is Map) {
          return Map<String, dynamic>.from(decoded);
        } else {
          if (mounted) {
            _showError("Terminal cavabı gözlənilən JSON obyekt formatında deyil.");
          }
          return null;
        }
      } else {
        if (mounted) {
          _showError("Server xətası: ${response.statusCode}");
        }
        return null;
      }
    } catch (e, stack) {
      debugPrint("❌ sendRequest xətası ($method): $e");
      debugPrint("$stack");
      if (mounted) {
        _showError("Şəbəkə xətası: $e");
      }
      return null;
    }
  }

  Future<String?> loginAndGetToken({bool forceRefresh = false}) async {
    if (!forceRefresh && _s(_nbaAccessToken).isNotEmpty) {
      return _nbaAccessToken!.trim();
    }

    String serial = _resolveNbaFactoryNumber();
    if (serial.isEmpty) {
      final info = await getNbaInfo();
      if (info != null) {
        lastNbaInfoData = info;
        serial = _resolveNbaFactoryNumber();
      }
    }

    if (serial.isEmpty) {
      if (mounted) {
        _showError(
          "NKA zavod nömrəsi (cashregister_factory_number) təyin edilməyib!",
        );
      }
      return null;
    }

    final String roleValue = _s(username.text, "user");
    final Map<String, dynamic> payload = {
      "operationId": "toLogin",
      "version": 1,
      "parameters": {
        "pin": password.text.trim(),
        "role": roleValue,
        "cashregister_factory_number": serial,
      },
    };

    final url = _buildTerminalUri(
      terminalIp.text,
      terminalPort.text,
      isNba: true,
    );

    debugPrint("NBA toLogin Sorğusu göndərilir: ${jsonEncode(payload)}");

    final response = await http
        .post(
      url,
      headers: {
        "Content-Type": "application/json",
        "Accept": "application/json",
      },
      body: jsonEncode(payload),
    )
        .timeout(const Duration(seconds: 15));

    debugPrint("NBA toLogin Cavabı (${response.statusCode}): ${response.body}");

    if (response.statusCode == 200) {
      final res = jsonDecode(utf8.decode(response.bodyBytes));
      final String code = _s(res["code"]);
      if (code == "0") {
        final dynamic dataObj = res["data"];
        final String token = _s(
          dataObj is Map ? dataObj["access_token"] : res["access_token"],
        );
        if (token.isNotEmpty) {
          _nbaAccessToken = token;
          nbaCashRegisterFactoryNumber = serial;
          return token;
        }
      } else {
        if (mounted) {
          _showError("NBA Giriş Xətası: ${_s(res["message"], "code: $code")}");
        }
      }
    }
    return null;
  }

  Future getNbaInfo() async {
    try {
      final res = await sendRequest("getInfo");
      if (res == null) return null;

      final String code = _s(res["code"]);
      final dynamic dataObj = res["data"];

      if (code == "0" && dataObj is Map) {
        final Map<String, dynamic> infoMap = Map<String, dynamic>.from(dataObj);
        lastNbaInfoData = infoMap;

        final factoryNum = _s(infoMap["cashregister_factory_number"]);
        if (factoryNum.isNotEmpty && factoryNum.toLowerCase() != "user") {
          nbaCashRegisterFactoryNumber = factoryNum;
        }

        final lastOnline = _s(infoMap["last_online_time"]);
        nbaLastOnlineTime = lastOnline.isNotEmpty ? lastOnline : null;

        if (lastOnline.isNotEmpty) {
          final parsed = DateTime.tryParse(lastOnline);
          if (parsed != null) {
            final diffDays =
                DateTime.now().toUtc().difference(parsed.toUtc()).inDays;
            if (diffDays >= 1 && mounted) {
              _showError(
                "Kassa $diffDays gündür onlayn olmayıb! (7 gündən sonra bloklana bilər)",
              );
            }
          }
        }

        return infoMap;
      } else {
        final errMsg = _s(res["message"], "getInfo xətası (code: $code)");
        if (mounted) {
          _showError(errMsg);
        }
        return null;
      }
    } catch (e, stack) {
      debugPrint("❌ getNbaInfo xətası: $e");
      debugPrint("$stack");
      return null;
    }
  }

  Future<void> _handleRefundInTerminal(
      Map<String, dynamic> sale, {
        List<dynamic>? specificItems,
      }) async {
    if (isLoading) return;

    if (specificItems == null) {
      bool confirm = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text("Diqqət"),
          content: const Text(
            "Bütün satışı qaytarmağa əminsiniz? Bu əməliyyat geri qaytarıla bilməz.",
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text("Xeyr", style: TextStyle(color: Colors.grey)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () => Navigator.pop(context, true),
              child: const Text("Bəli, Qaytar"),
            ),
          ],
        ),
      ) ??
          false;

      if (!confirm) return;
    }

    if (mounted) setState(() => isLoading = true);

    double _parseQty(dynamic v) {
      final parsed = double.tryParse((v ?? 0).toString()) ?? 0.0;
      return double.parse(parsed.toStringAsFixed(3));
    }

    double _parseMoney(dynamic v) {
      return double.tryParse((v ?? 0).toString()) ?? 0.0;
    }

    try {
      if (selectedProvider == "Seçilməyib") {
        if (specificItems == null) {
          await _handleFullRefund(sale);
        } else {
          final db = await DBHelper.initDb();
          for (final item in specificItems) {
            final Map<String, dynamic> itemMap =
            item is Map ? Map<String, dynamic>.from(item) : <String, dynamic>{};
            final double qty = _parseQty(itemMap['qty'] ?? itemMap['quantity'] ?? 0);
            final double price =
            _parseMoney(itemMap['salePrice'] ?? itemMap['price'] ?? 0);
            await db.insert('refund_history', {
              'sale_idn': _s(sale['idn']),
              'kassa': int.tryParse(cashierNo.text.trim()) ?? 0,
              'cashier_id': activeCashierId,
              'item_code': _s(itemMap['barcode'] ?? itemMap['code']),
              'name': _s(itemMap['name'], "Adsız məhsul"),
              'qty': qty,
              'price': price,
              'mebleg': roundPrice(qty * price),
              'refund_date': DateTime.now().toIso8601String(),
              'synced': 0,
            });
          }
          if (mounted) _showSuccess("Qaytarma yadda saxlanıldı (Offline rejim)");
        }
        return;
      }

      final bool isNba = selectedProvider == "NBA";
      final url = _buildTerminalUri(
        terminalIp.text,
        terminalPort.text,
        isNba: isNba,
      );

      Map<String, dynamic> refundRequestData = {};

      if (isNba) {
        String? token = _s(_nbaAccessToken).isNotEmpty
            ? _nbaAccessToken!.trim()
            : (await loginAndGetToken())?.trim();

        if (token == null || token.isEmpty) {
          if (mounted) _showError("NBA Token alına bilmədi!");
          return;
        }

        int prevDocNum = nbaLastDocNumber;
        if (prevDocNum <= 0) {
          final info = lastNbaInfoData ?? await getNbaInfo();
          prevDocNum = int.tryParse(_s(info?["last_doc_number"], "0")) ?? 0;
        }

        final String parentDocId = _s(sale['document_id']);
        final List<dynamic> itemsList = specificItems ??
            (sale['items'] is List ? sale['items'] as List<dynamic> : const []);

        final Map<double, double> vatGroupSums = {};

        final List nbaRefundItems = itemsList.map((item) {
    final Map<String, dynamic> itemMap =
    item is Map ? Map<String, dynamic>.from(item) : <String, dynamic>{};
    final double qty = _parseQty(itemMap['qty'] ?? itemMap['quantity'] ?? 0);
    final double price =
    roundPrice(_parseMoney(itemMap['salePrice'] ?? itemMap['price'] ?? 0));
    final double itemSum = roundPrice(qty * price);
    final double vatPercent = double.tryParse(
    _s(
    itemMap['vatPercent'] ??
    itemMap['itemVatPercent'] ??
    itemMap['vatType'],
    "18.0",
    ),
    ) ??
    18.0;

    vatGroupSums[vatPercent] =
    roundPrice((vatGroupSums[vatPercent] ?? 0.0) + itemSum);

    final String rawCode = _s(itemMap['barcode'] ?? itemMap['code']);
    final int codeType =
    (itemMap['itemCodeType'] is int) ? itemMap['itemCodeType'] as int : 1;

    return {
    "itemName": _s(itemMap['name'], "Adsız məhsul"),
    "itemCodeType": codeType,
    "itemCode": rawCode,
    "itemQuantityType": (itemMap['itemQuantityType'] is int)
    ? itemMap['itemQuantityType'] as int
        : 0,
    "itemQuantity": qty,
    "itemPrice": price,
    "itemSum": itemSum,
    "itemVatPercent": vatPercent,
    };
    }).toList();

    final double totalRefundSum = roundPrice(
    nbaRefundItems.fold<double>(
    0.0,
    (sum, item) => sum + _parseMoney(item['itemSum']),
    ),
    );

    final double origTotal = _parseMoney(sale['total']);
    final double origCash = _parseMoney(sale['nagd']);
    final double origCashless = _parseMoney(sale['kart']);
    final double origBonus = _parseMoney(sale['bonus_paid']);

    double cashRefund;
    double cashlessRefund;
    double bonusRefund;

    if (specificItems == null) {
    cashRefund = roundPrice(origCash);
    cashlessRefund = roundPrice(origCashless);
    bonusRefund = roundPrice(origBonus);
    } else if (origTotal > 0) {
    final double ratio = totalRefundSum / origTotal;
    cashRefund = roundPrice(origCash * ratio);
    cashlessRefund = roundPrice(origCashless * ratio);
    bonusRefund = roundPrice(totalRefundSum - cashRefund - cashlessRefund);
    if (bonusRefund < 0) bonusRefund = 0.0;
    } else {
    cashRefund = totalRefundSum;
    cashlessRefund = 0.0;
    bonusRefund = 0.0;
    }

    final List vatAmounts = vatGroupSums.entries
        .map((e) => {
    "vatSum": roundPrice(e.value),
    "vatPercent": e.key,
    })
        .toList();

    refundRequestData = {
    "operationId": "createDocument",
    "version": 1,
    "parameters": {
    "access_token": token,
    "doc_type": "money_back",
    "prev_doc_number": prevDocNum,
    "data": {
    "cashier": _s(activeCashierName, "Kassir"),
    "currency": "AZN",
    "parentDocument": parentDocId,
    "moneyBackType": 0,
    "items": nbaRefundItems,
    "sum": totalRefundSum,
    "cashSum": cashRefund,
    "cashlessSum": cashlessRefund,
    "prepaymentSum": 0.0,
    "creditSum": 0.0,
    "bonusSum": bonusRefund,
    "vatAmounts": vatAmounts,
    },
    },
    };
    } else {
    final List<dynamic> rawItems = specificItems ??
    (sale['items'] is List ? sale['items'] as List<dynamic> : const []);

    refundRequestData = {
    "operation": "moneyBack",
    "username": username.text.trim(),
    "password": password.text.trim(),
    "data": {
    "parentDocumentId": _s(sale['sale_idn'], _s(sale['idn'])),
    "cashierName": _s(activeCashierName, "Naməlum Kassir"),
    "currency": "AZN",
    "cashPayment": specificItems == null
    ? _parseMoney(sale['nagd'])
        : _calculateSpecificTotal(specificItems, 'nagd'),
    "cardPayment": specificItems == null
    ? _parseMoney(sale['kart'])
        : _calculateSpecificTotal(specificItems, 'kart'),
    "bonusPayment":
    specificItems == null ? _parseMoney(sale['bonus_paid']) : 0.0,
    "items": rawItems.map((item) {
    final Map<String, dynamic> itemMap =
    item is Map ? Map<String, dynamic>.from(item) : <String, dynamic>{};
    final double qty = _parseQty(itemMap['qty'] ?? itemMap['quantity'] ?? 0);
    final double price =
    _parseMoney(itemMap['salePrice'] ?? itemMap['price'] ?? 0);
    return {
    "name": _s(itemMap['name'], "Adsız məhsul"),
    "code": _s(itemMap['barcode'] ?? itemMap['code']),
    "quantity": qty,
    "salePrice": price,
    "vatType": int.tryParse(_s(itemMap['vatType'], "1")) ?? 1,
    };
    }).toList(),
    },
    };
    }

    final encoded = jsonEncode(refundRequestData);
    debugPrint("➡️ REFUND REQUEST: $encoded");

    final response = await http
        .post(
    url,
    headers: {
    "Content-Type": "application/json",
    "Accept": "application/json",
    },
    body: encoded,
    )
        .timeout(const Duration(seconds: 20));

    debugPrint("⬅️ REFUND RESPONSE (${response.statusCode}): ${response.body}");

    if (response.statusCode == 200) {
    final resBody = jsonDecode(utf8.decode(response.bodyBytes));
    final String codeStr = _s(resBody['code']);
    final bool isSuccess = codeStr == "0";

    if (isSuccess) {
    final fiscal = (resBody['data'] is Map)
    ? Map<String, dynamic>.from(resBody['data'] as Map)
        : <String, dynamic>{};

    final int? newDocNum = int.tryParse(_s(fiscal['document_number']));
    if (isNba && newDocNum != null && newDocNum > 0) {
    nbaLastDocNumber = newDocNum;
    }

    if (specificItems == null) {
    await _handleFullRefund(sale);
    } else {
    final db = await DBHelper.initDb();
    for (final item in specificItems) {
    final Map<String, dynamic> itemMap =
    item is Map ? Map<String, dynamic>.from(item) : <String, dynamic>{};
    final double qty = _parseQty(itemMap['qty'] ?? itemMap['quantity'] ?? 0);
    final double price =
    _parseMoney(itemMap['salePrice'] ?? itemMap['price'] ?? 0);
    await db.insert('refund_history', {
    'sale_idn': _s(sale['idn']),
    'kassa': int.tryParse(cashierNo.text.trim()) ?? 0,
    'cashier_id': activeCashierId,
    'item_code': _s(itemMap['barcode'] ?? itemMap['code']),
    'name': _s(itemMap['name'], "Adsız məhsul"),
    'qty': qty,
    'price': price,
    'mebleg': roundPrice(qty * price),
    'refund_date': DateTime.now().toIso8601String(),
    'synced': 1,
    });
    }
    if (mounted) _showSuccess("Geri qaytarma uğurla tamamlandı!");
    }
    } else {
    final String errMsg = _s(resBody['message'], "Naməlum xəta (code: $codeStr)");
    try {
    final directory = await getApplicationDocumentsDirectory();
    final String dateSuffix =
    DateFormat('yyyy_MM_dd').format(DateTime.now());
    final fileRecovery =
    File('${directory.path}/Logs/sales_error_$dateSuffix.txt');
    await fileRecovery.parent.create(recursive: true);

    final String jsonLine = "Terminal Qaytarma Xətası:\n"
    "Sorğu: ${jsonEncode(refundRequestData)}\n"
    "Cavab: ${jsonEncode(resBody)}\n\n";

    await fileRecovery.writeAsString(
    jsonLine,
    mode: FileMode.append,
    flush: true,
    );
    } catch (e) {
    debugPrint("Log yazma xətası: $e");
    }

    if (mounted) _showError("Terminal Qaytarma Xətası: $errMsg");
    }
    } else {
    if (mounted) _showError("Server xətası: ${response.statusCode}");
    }
    } catch (e, stack) {
    debugPrint("❌ Refund xətası: $e\n$stack");
    if (mounted) _showError("Bağlantı xətası: ${e.toString()}");
    } finally {
    if (mounted) setState(() => isLoading = false);
    }
  }

/*
  Future<void> _handleRefundInTerminal(Map<String, dynamic> sale, {List<dynamic>? specificItems}) async {
    // Əgər tam refunddursa, istifadəçidən təsdiq alırıq
    if (specificItems == null) {
      bool confirm = await showDialog(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text("Diqqət"),
          content: const Text("Bütün satışı qaytarmağa əminsiniz? Bu əməliyyat geri qaytarıla bilməz."),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text("Xeyr", style: TextStyle(color: Colors.grey))
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () => Navigator.pop(context, true),
              child: const Text("Bəli, Qaytar"),
            ),
          ],
        ),
      ) ?? false;

      if (!confirm) return;
    }

    setState(() => isLoading = true);

    try {
      // Əgər inteqrasiya seçilməyibsə → sadəcə DB‑yə yazırıq
      if (selectedProvider == "Seçilməyib") {
        if (specificItems == null) {
          await _handleFullRefund(sale); // tam refund DB‑yə yazılır
        } else {
          // partial refund DB‑yə yazılır
          final db = await DBHelper.initDb();
          for (var item in specificItems) {
            await db.insert('refund_history', {
              'sale_idn': sale['idn'].toString(),
              'cashier_id': activeCashierId,
              'kassa': int.tryParse(cashierNo.text) ?? 0,
              'item_code': item['barcode'] ?? item['code'] ?? "",
              'name': item['name'],
              'qty': item['qty'],
              'price': item['price'],
              'mebleg': (item['qty'] * item['price']),   // 🔑 əlavə et
              'refund_date': DateTime.now().toIso8601String(),
              'synced': 0
            });
          }
          _showSuccess("Qaytarma yadda saxlanıldı (Offline rejim)");
        }
        setState(() => isLoading = false);
        return;
      }

      // 🔥 ƏDV cihazına göndəriləcək sorğu
      Map<String, dynamic> refundRequestData = {
        "operation": "moneyBack",
        "username": username.text.trim(),
        "password": password.text.trim(),
        "data": {
          "parentDocumentId": sale['document_id'],
          "cashierName": activeCashierName ?? "Naməlum Kassir",
          "currency": "AZN",
          "cashPayment": specificItems == null
              ? (double.tryParse(sale['nagd'].toString()) ?? 0.0)
              : _calculateSpecificTotal(specificItems, 'nagd'),
          "cardPayment": specificItems == null
              ? (double.tryParse(sale['kart'].toString()) ?? 0.0)
              : _calculateSpecificTotal(specificItems, 'kart'),
          "bonusPayment": specificItems == null
              ? (double.tryParse(sale['bonus_paid'].toString()) ?? 0.0)
              : 0.0,
          "items": (specificItems ?? sale['items']).map((item) {
            double qty = double.tryParse((item['qty'] ?? item['quantity'] ?? 0).toString()) ?? 0.0;
            double price = double.tryParse((item['salePrice'] ?? item['price'] ?? 0).toString()) ?? 0.0;
            return {
              "name": item['name'] ?? "Adsız məhsul",
              "code": (item['barcode'] ?? item['code'] ?? "").toString(),
              "quantity": qty,
              "salePrice": price,
              "vatType": int.tryParse(item['vatType']?.toString() ?? "1") ?? 1,
            };
          }).toList(),
        }
      };

      final ip = terminalIp.text.trim();
      final prt = terminalPort.text.trim();
      final url = Uri.parse("http://$ip:$prt");

      final response = await http.post(
        url,
        headers: {"Content-Type": "application/json"},
        body: jsonEncode(refundRequestData),
      ).timeout(const Duration(seconds: 20));

      if (response.statusCode == 200) {
        final resBody = jsonDecode(response.body);

        if (resBody['code'] == "0" || resBody['code'] == 0) {
          if (specificItems == null) {
            await _handleFullRefund(sale); // tam refund həm DB‑yə, həm terminala
          } else {
            // partial refund həm DB‑yə, həm terminala
            final db = await DBHelper.initDb();
            for (var item in specificItems) {
              await db.insert('refund_history', {
                'sale_idn': sale['idn'].toString(),
                'cashier_id': activeCashierId,
                'kassa': int.tryParse(cashierNo.text) ?? 0,
                'item_code': item['barcode'] ?? item['code'] ?? "",
                'name': item['name'],
                'qty': item['qty'],
                'price': item['price'],
                'mebleg': (item['qty'] * item['price']),   // 🔑 əlavə et
                'refund_date': DateTime.now().toIso8601String(),
                'synced': 0
              });
            }
            _showSuccess("Geri qaytarma uğurla tamamlandı!");
          }
        } else {
          try {
            final directory = await getApplicationDocumentsDirectory();
            final String dateSuffix = DateFormat('yyyy_MM_dd').format(DateTime.now());
            final fileRecovery = File('${directory.path}/Logs/sales_error_$dateSuffix.txt');

            final String jsonLine = "Terminal Qaytarma Xətası:\n"
                "Sorğu: ${jsonEncode(refundRequestData)}\n"
                "Cavab: ${jsonEncode(resBody)}\n\n";

            await fileRecovery.writeAsString(jsonLine, mode: FileMode.append, flush: true);
          } catch (e) {
            debugPrint("Terminal Qaytarma Xətası: ${resBody['message']}");
          }

          _showError("Terminal Qaytarma Xətası: ${resBody['message']}");
        }
      } else {
        _showError("Server xətası: ${response.statusCode}");
      }
    } catch (e) {
      _showError("Bağlantı xətası: $e");
    } finally {
      setState(() => isLoading = false);
    }
  }
  */



  double _calculateSpecificTotal(List<dynamic> items, String type) {
    double sum = 0;
    for (var item in items) {
      sum += (item['qty'] ?? 0) * (item['price'] ?? 0);
    }
    return sum;
  }


  Future<void> _showRefundCalc(Map<String, dynamic> sale, int itemIndex) async {
    final item = sale['items'][itemIndex];

    num maxQty = item['qty'] ?? item['quantity'] ?? 0;
    double price = double.tryParse(item['price'].toString()) ?? 0.0;

    if (maxQty <= 0) return;

    String currentInput = "1"; // Default olaraq 1 ədəd
    bool isFirstEntry = true;

    showDialog(
      context: context,
      builder: (BuildContext context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {

            void onDigitPress(String digit) {
              setDialogState(() {
                if (isFirstEntry) {
                  currentInput = digit;
                  isFirstEntry = false;
                } else {
                  currentInput += digit;
                }
              });
            }

            void onDelete() {
              setDialogState(() {
                if (currentInput.isNotEmpty) {
                  currentInput = currentInput.substring(0, currentInput.length - 1);
                  isFirstEntry = false;
                }
              });
            }

            void onConfirm() {
              double enteredQty = double.tryParse(currentInput) ?? 0;

              if (enteredQty <= 0) {
                _showSnackBar("Düzgün miqdar daxil edin", Colors.red);
              } else if (enteredQty > maxQty) {
                _showSnackBar("Maksimum qaytarma miqdarı: $maxQty", Colors.red);
              } else {
                Navigator.pop(context);

                _refundItemPartially(sale, itemIndex, enteredQty, price);
              }
            }

            _calcBtn(".", () {
              setDialogState(() {
                if (isFirstEntry) {
                  currentInput = "0.";
                  isFirstEntry = false;
                } else if (!currentInput.contains(".")) {
                  currentInput += ".";
                }
              });
            });

            return KeyboardListener(
              focusNode: FocusNode()..requestFocus(),
              onKeyEvent: (KeyEvent event) {
                if (event is KeyDownEvent) {
                  final logicalKey = event.logicalKey;
                  if (logicalKey.keyLabel.contains(RegExp(r'[0-9]'))) {
                    onDigitPress(logicalKey.keyLabel.replaceAll(RegExp(r'[^0-9]'), ''));
                  } else if (logicalKey == LogicalKeyboardKey.period || logicalKey == LogicalKeyboardKey.comma) {
                    setDialogState(() {
                      if (!currentInput.contains(".")) currentInput += ".";
                    });
                  } else if (logicalKey == LogicalKeyboardKey.backspace) {
                    onDelete();
                  } else if (logicalKey == LogicalKeyboardKey.enter) {
                    onConfirm();
                  } else if (logicalKey == LogicalKeyboardKey.escape) {
                    Navigator.pop(context);
                  }
                }
              },
              child: Dialog(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: Container(
                  width: 300,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        "Məhsul Qaytarma",
                        style: TextStyle(fontSize: 14, color: Colors.grey.shade600),
                      ),
                      Text(
                        item['name'],
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      Text("Satışda olan: $maxQty", style: const TextStyle(color: Colors.blueGrey)),
                      const SizedBox(height: 16),

                      // Displey
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade100,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.orange.shade200, width: 2),
                        ),
                        child: Text(
                          currentInput.isEmpty ? "0" : currentInput,
                          style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900),
                          textAlign: TextAlign.right,
                        ),
                      ),
                      const SizedBox(height: 20),

                      // Klaviatura
                      GridView.count(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        crossAxisCount: 3,
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 8,
                        childAspectRatio: 1.4,
                        children: [
                          for (var i = 1; i <= 9; i++)
                            _calcBtn("$i", () => onDigitPress("$i")),
                          _calcBtn(".", () {
                            setDialogState(() {
                              if (!currentInput.contains(".")) currentInput += ".";
                            });
                          }),
                          _calcBtn("0", () => onDigitPress("0")),
                          _calcBtn("⌫", () => onDelete(), color: Colors.orange.shade50, textColor: Colors.orange.shade900),
                        ],
                      ),
                      const SizedBox(height: 20),

                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: () => Navigator.pop(context),
                            child: const Text("Ləğv et", style: TextStyle(color: Colors.grey)),
                          ),
                          const SizedBox(width: 12),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.orange.shade700,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                            onPressed: onConfirm,
                            child: const Text("Təsdiqlə"),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

// Qeyd: _calcBtn vidjetinin eyni olduğunu fərz edirəm.
// Əgər yoxdursa, aşağıdakını əlavə edin:
  Widget _calcBtn(String label, VoidCallback onTap, {Color? color, Color? textColor}) {
    return Material(
      color: color ?? Colors.grey.shade200,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Center(
          child: Text(
            label,
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: textColor ?? Colors.black87),
          ),
        ),
      ),
    );
  }

  Widget _buildDateRangePicker() {
    String formatDT(DateTime dt) =>
        "${dt.day.toString().padLeft(2, '0')}.${dt.month.toString().padLeft(2, '0')}";

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      color: Colors.white,
      child: Row(
        children: [
          // Başlanğıc Tarixi
          Expanded(
            child: InkWell(
              onTap: () => _pickDateTime(true),
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.shade300),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text("Başlanğıc", style: TextStyle(fontSize: 10, color: Colors.grey)),
                    Text(formatDT(startDate), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 8.0),
            child: Icon(Icons.arrow_forward, size: 16, color: Colors.grey),
          ),
          // Bitmə Tarixi
          Expanded(
            child: InkWell(
              onTap: () => _pickDateTime(false),
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.grey.shade300),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text("Bitmə", style: TextStyle(fontSize: 10, color: Colors.grey)),
                    Text(formatDT(endDate), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          // Yeniləmə düyməsi
          IconButton(
            onPressed: _loadSales,
            icon: const Icon(Icons.refresh, color: Colors.blue),
            style: IconButton.styleFrom(backgroundColor: Colors.blue.shade50),
          )
        ],
      ),
    );
  }

  Future<void> _refundItemPartially(
      Map<String, dynamic> sale,
      int itemIndex,
      double refundQty,
      double price) async {

    List<Map<String, dynamic>> refundItems = [];

    setState(() {
      var item = sale['items'][itemIndex];
      num currentQty = item['qty'] ?? item['quantity'] ?? 0;
      double refundAmount = roundPrice(refundQty * price);

      if (currentQty <= refundQty) {
        item['qty'] = 0;
        item['is_returned'] = true;
      } else {
        double newQty = double.parse((currentQty - refundQty).toStringAsFixed(3));
        item['qty'] = newQty;
      }

      double total = double.tryParse(sale['total'].toString()) ?? 0.0;
      sale['total'] = (total - refundAmount).toStringAsFixed(2);

      double nagd = double.tryParse(sale['nagd']?.toString() ?? "0") ?? 0.0;
      double kart = double.tryParse(sale['kart']?.toString() ?? "0") ?? 0.0;
      if (nagd >= refundAmount) {
        sale['nagd'] = (nagd - refundAmount).toStringAsFixed(2);
      } else {
        double remainingRefund = refundAmount - nagd;
        sale['nagd'] = "0.00";
        sale['kart'] = (kart - remainingRefund).toStringAsFixed(2);
      }

      sale['refunded_amount'] =
          (double.tryParse(sale['refunded_amount']?.toString() ?? "0") ?? 0.0) +
              refundAmount;

      // 🔑 NBA və CasPOS üçün ortaq strukturda hazırlayırıq
      refundItems = [{
        "name": item['name'].toString(),
        "barcode": item['barcode'] ?? item['code'] ?? "",
        "code": item['code'] ?? item['barcode'] ?? "",
        "qty": roundQty(refundQty),
        "quantity": roundQty(refundQty),
        "price": roundPrice(price),
        "salePrice": roundPrice(price),
        "itemSum": refundAmount,
        "vatType": item['vatType'] ?? 1,
        "vatPercent": double.tryParse(item['vatPercent']?.toString() ?? "18.0") ?? 18.0,
      }];
    });

    // Terminala göndəririk (artıq yuxarıda düzəltdiyimiz _handleRefundInTerminal funksiyası işə düşəcək)
    await _handleRefundInTerminal(sale, specificItems: refundItems);
    await _syncRefundToServer(sale, refundItems, false);

    // Satışları yenidən yükləyirik
    await _loadSales();

    String displayQty = refundQty.toString().replaceAll(RegExp(r"([.]*0)(?!.*\d)"), "");
    _showSnackBar("$displayQty ədəd/kq qaytarıldı", Colors.orange);
  }


  void _showSnackBar(String message, Color color) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: color),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title: const Text("Günlük Satışlar"), centerTitle: true,
          actions: [
            _buildResendButton(),
          ]),
      body: Column(
        children: [
          _buildDateRangePicker(),
          _buildSummaryCard(),
          // Axtarış sahəsi
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: TextField(
              controller: searchController,
              onChanged: _filterSales,
              decoration: InputDecoration(
                hintText: "Axtar...",
                prefixIcon: const Icon(Icons.search),
                contentPadding: const EdgeInsets.symmetric(vertical: 0),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
              ),
            ),
          ),
          _buildTableHeader(), // Cədvəl başlığı
          Expanded(
            child: isLoading
                ? const Center(child: CircularProgressIndicator())
                : ListView.builder(
              itemCount: filteredSales.length,
              itemBuilder: (context, index) => _buildSaleCard(filteredSales[index]),
            ),
          ),
          // Detal bölməsi indi daha professional görünəcək
          if (selectedSale != null)
            AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              height: MediaQuery.of(context).size.height * 0.45,
              child: _buildDetailsSheet(),
            ),
        ],
      ),
    );
  }

  int get documentCount {
    final ids = filteredSales
        .where((s) => s is Map<String, dynamic> && s['idn'] != null)
        .map((sale) => sale['idn'].toString())
        .toSet();
    return ids.length;
  }


  Widget _buildSummaryCard() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: IntrinsicHeight( // Şaquli bölücü xətlərin tam hündürlükdə olması üçün
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _summaryItem("Nağd", _calculateTotal('nagd'), Colors.green),
            _vDivider(),
            _summaryItem("Kart", _calculateTotal('kart'), Colors.blue),
            _vDivider(),
            _summaryItem("Bonus", _calculateTotal('bonus_paid'), Colors.orange),
            _vDivider(),
            _summaryItem("Qaytarılan", totalRefunded, Colors.red),
            _vDivider(),
            _summaryItem("Yekun", _calculateTotal('total') - totalRefunded, Colors.blueGrey.shade900),
            _vDivider(),
            _summaryCountItem("Sənəd sayı", documentCount, Colors.purple), // 🔥 yeni widget
          ],
        ),
      ),
    );
  }

  Widget _summaryCountItem(String label, int count, Color color) {
    return Expanded(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(color: Colors.grey[600], fontSize: 10, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              "$count", // 🔥 manat işarəsi yoxdur
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }

// Hər bir məlumat bloku üçün kiçik köməkçi vidcet
  Widget _summaryItem(String label, double value, Color color) {
    return Expanded(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(color: Colors.grey[600], fontSize: 10, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: 4),
          FittedBox( // Məbləğ çox böyük olarsa avtomatik kiçilir (ekrandan çıxmır)
            fit: BoxFit.scaleDown,
            child: Text(
              "${value.toStringAsFixed(2)} ₼",
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }

// Şaquli bölücü xətt
  Widget _vDivider() {
    return VerticalDivider(
      color: Colors.grey.withOpacity(0.2),
      thickness: 1,
      indent: 5,
      endIndent: 5,
    );
  }

  Widget _summaryText(String label, double value, Color color) {
    return Column(
      children: [
        Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
        Text("${value.toStringAsFixed(2)} ₼", style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 15)),
      ],
    );
  }



  Widget _buildSaleCard(Map<String, dynamic> sale) {
    // Tarixi təhlükəsiz parse edirik
    DateTime dt;
    try {
      dt = DateTime.parse(sale['date'].toString());
    } catch (e) {
      dt = DateTime.now();
    }

    String formattedDate = "${dt.day.toString().padLeft(2, '0')}.${dt.month.toString().padLeft(2, '0')}.${dt.year} "
        "${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}";

    bool isReturned = sale['status'] == 'returned';
    bool isSelected = selectedSale == sale;

    // Məlumatları alırıq
    String idn = sale['idn'] ?? "---";
    String customer = sale['customer_name'] ?? "Adsız Müştəri";
    String cashier = sale['cashier_name'] ?? "---";
    String fiscal = sale['fiscal_code'] ?? "---";

    return InkWell(
      onTap: () => setState(() => selectedSale = isSelected ? null : sale),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
        decoration: BoxDecoration(
          color: isReturned ? Colors.red[50] : (isSelected ? Colors.blue[50] : Colors.white),
          border: Border(bottom: BorderSide(color: Colors.grey.shade200, width: 1)),
        ),
        child: Row(
          children: [
            // 1. TARİX
            SizedBox(
              width: 135,
              child: Text(
                formattedDate,
                style: TextStyle(
                    fontSize: 10,
                    color: isReturned ? Colors.red.shade300 : Colors.grey.shade600,
                    fontFamily: 'monospace'
                ),
              ),
            ),

            // 2. SƏNƏD № (IDN) - Başlıqdakı flex: 2 ilə eyni
            Expanded(
              flex: 2,
              child: Text(
                idn,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: isReturned ? Colors.red.shade400 : Colors.blue.shade700,
                ),
              ),
            ),

            // 3. MÜŞTƏRİ - Başlıqdakı flex: 3 ilə eyni
            Expanded(
              flex: 3,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4.0),
                child: Text(
                  customer,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                    color: isReturned ? Colors.red.shade900 : Colors.black87,
                    decoration: isReturned ? TextDecoration.lineThrough : null,
                  ),
                ),
              ),
            ),

            // 4. KASSİR - Başlıqdakı flex: 2 ilə eyni
            Expanded(
              flex: 2,
              child: Text(
                cashier,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11, color: isReturned ? Colors.red.shade300 : Colors.blueGrey),
              ),
            ),

            // 5. FİSKAL - Başlıqdakı flex: 2 ilə eyni
            Expanded(
              flex: 2,
              child: Text(
                fiscal,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 10,
                    fontFamily: 'monospace',
                    color: isReturned ? Colors.red.shade200 : Colors.grey
                ),
              ),
            ),

            // 6. MƏBLƏĞ - 18, 2 formatında (Məsələn: 15.00 ₼)
            SizedBox(
              width: 80,
              child: Text(
                // sale['total'] num və ya String ola bilər, ona görə parse edib formatlayırıq
                "${(double.tryParse(sale['total'].toString()) ?? 0.0).toStringAsFixed(2)} ₼",
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                  color: isReturned ? Colors.red : Colors.green.shade700,
                ),
              ),
            ),

            // 7. SYNC STATUS

            SizedBox(
              width: 50,
              child: _buildSyncAction(sale),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSyncAction(Map<String, dynamic> sale) {
    final status = sale['status'] ?? "";
    final bool isSynced = sale['is_synced'] == 1 || sale['is_synced'] == true;

    return Row(
      mainAxisSize: MainAxisSize.max, // 🔥 tam eni istifadə et
      children: [
        // 🧾 REPRINT
        Expanded(
          child: IconButton(
            padding: EdgeInsets.zero,
            icon: const Icon(Icons.receipt_long, color: Colors.blue, size: 18),
            onPressed: () => _reprintReceipt(sale),
          ),
        ),

        // 🔁 SYNC STATUS
        if (isSynced || status == 'done')
          const Expanded(
            child: Icon(Icons.cloud_done, color: Colors.green, size: 18),
          )
        else if (status == 'loading')
          const Expanded(
            child: SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          )
        else
          Expanded(
            child: IconButton(
              padding: EdgeInsets.zero,
              icon: const Icon(Icons.refresh, color: Colors.orange, size: 18),
              onPressed: () => _retrySync(sale),
            ),
          ),
      ],
    );
  }




  Future<void> _printReceipt(Map<String, dynamic> saleData) async {

    await _loadLogo();
    storeInfo = await loadStoreInfo();
    final font = cachedRegularFont ?? await PdfGoogleFonts.notoSansRegular();
    final boldFont = cachedBoldFont ?? await PdfGoogleFonts.notoSansBold();

    final pdf = pw.Document();
    final textStyle = pw.TextStyle(font: font, fontSize: 8);
    final boldStyle = pw.TextStyle(font: boldFont, fontSize: 9);

    final items = saleData['items'] as List;

    final String fiscalId = saleData['fiscal_code'] ?? "";
    final String qrLink = "https://monitoring.e-kassa.gov.az/#/index?doc=$fiscalId";

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat(
          70 * PdfPageFormat.mm,
          3000 * PdfPageFormat.mm,
        ),
        margin: const pw.EdgeInsets.all(0),
        build: (context) {
          double edv18Total = 0;
          double edvAzadTotal = 0;
          for (var item in items) {
            double total = (double.tryParse(item['qty'].toString()) ?? 0) * (double.tryParse(item['price'].toString()) ?? 0);
            if (item['vatType'].toString() == "1") {
              edv18Total += total;
            } else {
              edvAzadTotal += total;
            }
          }
          double totalTax = edv18Total - (edv18Total / 1.18);
          double nagdOdenis = double.tryParse(saleData['paid']?.toString() ?? "0") ?? 0;
          double qaliq = nagdOdenis > 0 ? (nagdOdenis - saleData['total']) : 0;

          return pw.Column(
            children: [

              if (cachedLogoImage != null)
                pw.Center(
                  child: pw.Container(
                    width: 160,
                    height: 80,
                    margin: const pw.EdgeInsets.only(bottom: 5),
                    child: pw.Image(cachedLogoImage!),
                  ),
                ),

              pw.Center(
                child: pw.Text(
                  storeInfo?.name ?? "",
                  style: pw.TextStyle(font: boldFont, fontSize: 7),
                  textAlign: pw.TextAlign.center,
                ),
              ),
              pw.Center(
                child: pw.Text(
                  storeInfo?.address ?? "",
                  style: pw.TextStyle(font: boldFont, fontSize: 7),
                  textAlign: pw.TextAlign.center,
                ),
              ),
              pw.Center(
                child: pw.Text(
                  storeInfo?.objectCode ?? "",
                  style: pw.TextStyle(font: boldFont, fontSize: 7),
                  textAlign: pw.TextAlign.center,
                ),
              ),
              pw.Center(
                child: pw.Text(
                  storeInfo?.taxpayerName ?? "",
                  style: pw.TextStyle(font: boldFont, fontSize: 7),
                  textAlign: pw.TextAlign.center,
                ),
              ),
              pw.Center(
                child: pw.Text(
                  storeInfo?.voen ?? "",
                  style: pw.TextStyle(font: boldFont, fontSize: 7),
                  textAlign: pw.TextAlign.center,
                ),
              ),
              pw.SizedBox(height: 5),
              pw.Center(child: pw.Text("Satış çeki № ${saleData['idn']}", style: boldStyle)),
              pw.Divider(),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text("Kassir: ${saleData['cashier_name']}", style: textStyle),
                  pw.Column(
                    children: [
                      pw.Text("Tarix: ${saleData['date'].toString().substring(0, 10)}", style: textStyle),
                      pw.Text("     Vaxt: ${saleData['date'].toString().substring(11, 16)}", style: textStyle),
                    ],
                  ),
                ],
              ),
              pw.Text("*********************************************", style: textStyle),
              pw.Row(
                children: [
                  pw.Expanded(flex: 4, child: pw.Text("Məhsulun adı", style: pw.TextStyle(font: boldFont, fontSize: 7))),
                  pw.Expanded(child: pw.Text("Say", style: pw.TextStyle(font: boldFont, fontSize: 7), textAlign: pw.TextAlign.right)),
                  pw.Expanded(child: pw.Text("Qiymət", style: pw.TextStyle(font: boldFont, fontSize: 7), textAlign: pw.TextAlign.right)),
                  pw.Expanded(child: pw.Text("Cəmi", style: pw.TextStyle(font: boldFont, fontSize: 7), textAlign: pw.TextAlign.right)),
                ],
              ),
              pw.Divider(borderStyle: pw.BorderStyle.dashed),
              ...items.map((item) {
                final qty = double.tryParse(item['qty'].toString()) ?? 0;
                final price = double.tryParse(item['price'].toString()) ?? 0;
                final total = qty * price;
                return pw.Column(
                  children: [
                    pw.Row(
                      children: [
                        pw.Expanded(
                          flex: 4,
                          child: pw.Column(
                            // Əgər işləyirsə bunu saxla:
                            children: [
                              if (item['barcode'] != null && item['barcode'].toString().isNotEmpty)
                                pw.Align(
                                  alignment: pw.Alignment.centerLeft,
                                  child: pw.Text("${item['barcode']}", style: textStyle.copyWith(fontSize: 7)),
                                ),

                              pw.Align(
                                alignment: pw.Alignment.centerLeft,
                                child: pw.Text("${item['name'] ?? ""}", style: textStyle.copyWith(fontSize: 7)),
                              ),
                            ],
                          ),
                        ),
                        pw.Expanded(child: pw.Text(qty.toStringAsFixed(2), style: textStyle, textAlign: pw.TextAlign.right)),
                        pw.Expanded(child: pw.Text(price.toStringAsFixed(2), style: textStyle, textAlign: pw.TextAlign.right)),
                        pw.Expanded(child: pw.Text(total.toStringAsFixed(2), style: textStyle, textAlign: pw.TextAlign.right)),
                      ],
                    ),
                    pw.Align(
                      alignment: pw.Alignment.centerLeft,
                      child: pw.Text(
                        item['vatType'].toString() == "1" ? "*ƏDV: 18%" : "*ƏDV-dən azad",
                        style: textStyle.copyWith(fontSize: 6),
                      ),
                    ),

                    pw.SizedBox(height: 2),
                  ],
                );
              }),

              pw.Text("-------------------------------------------------------------------", style: textStyle),

              /// ================= TAX SUMMARY =================
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text("Cəmi", style: boldStyle),
                  pw.Text("${saleData['total'].toStringAsFixed(2)}", style: boldStyle),
                ],
              ),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text("*ƏDV 18% = ${totalTax.toStringAsFixed(2)}", style: textStyle),
                  pw.Text("${edv18Total.toStringAsFixed(2)}", style: textStyle),
                ],
              ),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text("*ƏDV-dən azad", style: textStyle),
                  pw.Text("${edvAzadTotal.toStringAsFixed(2)}", style: textStyle),
                ],
              ),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text("*Toplam vergi = ${totalTax.toStringAsFixed(2)}", style: textStyle),
                  pw.SizedBox(),
                ],
              ),

              pw.Text("*********************************************", style: textStyle),

              /// ================= PAYMENT & CHANGE =================
              pw.Text("Ödəniş növü", style: boldStyle),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text("Kart (Nağdsız):", style: textStyle),
                  pw.Text("${saleData['kart'].toStringAsFixed(2)}", style: textStyle),
                ],
              ),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text("Nağd:", style: textStyle),
                  pw.Text("${saleData['nagd'].toStringAsFixed(2)}", style: textStyle),
                ],
              ),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text("Ödənilən (Nağd):", style: textStyle),
                  pw.Text("${nagdOdenis.toStringAsFixed(2)}", style: textStyle),
                ],
              ),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text("Qalıq:", style: boldStyle),
                  pw.Text("${qaliq.toStringAsFixed(2)}", style: boldStyle),
                ],
              ),

              pw.Divider(),

              /// ================= CUSTOMER INFO (YENİ) =================
              if (saleData['customer_name'] != null && saleData['customer_name'].toString().isNotEmpty) ...[
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text("Müştəri:", style: textStyle),
                    pw.Text("${saleData['customer_name']}", style: boldStyle.copyWith(fontSize: 8)),
                  ],
                ),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text("Qazandığı bonus:", style: textStyle),
                    pw.Text("${saleData['bonus'] ?? '0.00'}", style: textStyle),
                  ],
                ),
                pw.Divider(borderStyle: pw.BorderStyle.dashed),
              ],

              /// ================= FOOTER & QR =================
              ///
              ///
              pw.Center(
                child: pw.Text(storeInfo?.taxName ?? "",
                  style: pw.TextStyle(font: boldFont, fontSize: 7),
                  textAlign: pw.TextAlign.center,
                ),
              ),
              pw.Text("Fiskal ID: ${fiscalId.isEmpty ? 'OFFLINE' : fiscalId}",
                  style: textStyle),


              pw.SizedBox(height: 10),

              if (selectedProvider != "Seçilməyib")
                pw.Center(
                  child: pw.Column(
                    children: [
                      pw.BarcodeWidget(
                        barcode: pw.Barcode.qrCode(),
                        data: qrLink,
                        width: 60,
                        height: 60,
                      ),
                      pw.SizedBox(height: 4),
                      pw.Text("Çeki yoxlamaq üçün sayt\n    www.e-kassa.gov.az",
                          style: textStyle.copyWith(fontSize: 6)),
                    ],
                  ),
                ),

              pw.SizedBox(height: 10),
              pw.Center(child: pw.Text("TƏŞƏKKÜR EDİRİK!", style: boldStyle)),
            ],
          );
        },
      ),
    );

    final pdfBytes = await pdf.save();

// 1. Qoşulu printerləri alırıq
    final printers = await Printing.listPrinters();

    Printer? defaultPrinter;

    try {
      defaultPrinter = printers.firstWhere(
            (p) => p.isDefault,
      );
    } catch (e) {
      // Əgər siyahı tamamilə boşdursa, bura düşəcək
      defaultPrinter = null;
    }

// 3. Çap əməliyyatı
    if (defaultPrinter != null) {
      await Printing.directPrintPdf(
        printer: defaultPrinter,
        onLayout: (PdfPageFormat format) async {
          return await pdf.save();
        },
        format: PdfPageFormat(
          70 * PdfPageFormat.mm,
          3000 * PdfPageFormat.mm,
        ),
      );
    } else {
      // Printer ümumiyyətlə yoxdursa, köhnə üsulla seçimi aç
      await Printing.layoutPdf(onLayout: (PdfPageFormat format) async => pdfBytes);
    }
  }

  Future<void> _reprintReceipt(Map<String, dynamic> sale) async {
    try {
      _printReceipt(sale);
    } catch (e) {
      print("❌ Çek çap xətası: $e");
      _showError("Çek çap edilə bilmədi");
    }
  }

  Future<bool> _processServerSync(Map<String, dynamic> sale, List<dynamic> items) async {
    try {
      final db = await DBHelper.initDb();

      // DB-də yoxla: artıq göndərilibmi?
      final rows = await db.query('sales_history',
          columns: ['is_synced'],
          where: 'idn = ?',
          whereArgs: [sale['idn']]);
      if (rows.isNotEmpty && rows.first['is_synced'] == 1) {
        debugPrint("⚠️ Satış artıq göndərilib: ${sale['idn']}");
        return true;
      }

      final url = Uri.parse("http://${serverIp.text}:${port.text}/save-salenew");

      double total = double.tryParse(sale['total'].toString()) ?? 0.0;
      double nagd = double.tryParse(sale['nagd'].toString()) ?? 0.0;
      double kart = double.tryParse(sale['kart'].toString()) ?? 0.0;
      double bonus = double.tryParse(sale['bonus_paid'].toString()) ?? 0.0;

      final body = jsonEncode({
        "db": database.text.toString(),
        "sale": {
          "idn": sale['idn'],
          "tarix": sale['date'],
          "fiskal": sale['fiscal_code'] ?? "",
          "customer_id": sale['customer_id'] ?? 0,
          "discount_casd_id": sale['discount_casd_id'] ?? 0,
          "kassa": sale['kassa'] ?? 0,
          "cashier_id": sale['cashier_id'] ?? 0,
          "mebleg": total.toStringAsFixed(2),
          "nagd": nagd.toStringAsFixed(2),
          "kart": kart.toStringAsFixed(2),
          "bonus_paid": bonus.toStringAsFixed(2),
          "paid": nagd+kart+bonus,
        },
        "items": items.map((item) => {
          "barcode": item['barcode'] ?? "", // <-- əlavə edildi
          "code": item['code'],
          "name": item['name'],
          "qty": item['qty'],
          "price": (double.tryParse(item['price'].toString()) ?? 0.0).toStringAsFixed(2),
        }).toList(),
      });

      final response = await http.post(
        url,
        headers: {"Content-Type": "application/json"},
        body: body,
      ).timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final res = jsonDecode(response.body);
        if (res['success'] == true || res['code'] == 0) {
          // DB-də marker yaz
          await db.update(
            'sales_history',
            {'is_synced': 1},
            where: 'idn = ?',
            whereArgs: [sale['idn']],
          );
          debugPrint("✅ Satış serverə göndərildi: ${sale['idn']}");
          return true;
        }
        return false;
      } else {
        print("❌ Server Xətası: ${response.statusCode}");
        return false;
      }
    } catch (e) {
      print("❌ SYNC ERROR: $e");
      return false;
    }
  }




  Widget _buildResendButton() {
    return ElevatedButton.icon(
      icon: const Icon(Icons.sync),
      label: const Text("Serverə Göndər"),
      onPressed: () async {
        setState(() => isLoading = true);

        try {
          final unsyncedSales = allSales.where((sale) =>
          (sale['is_synced'] == false) ||
              (sale['is_refund_synced'] == false)
          ).toList();

          for (var sale in unsyncedSales) {
            try {
              // Satış göndərilir
              if (sale['is_synced'] == false) {
                final ok = await _processServerSync(sale, sale['items']);
                if (ok) {
                  sale['is_synced'] = true;
                } else {
                  print("❌ Satış göndərilmədi: IDN=${sale['idn']}");
                }
              }
              if (sale['is_refund_synced'] == false && sale['items'] != null) {
                final ok = await _syncRefundToServer(sale, sale['items'], false);
                if (ok) {
                  sale['is_refund_synced'] = true;
                } else {
                  print("❌ Refund göndərilmədi: IDN=${sale['idn']}");
                }
              }
            } catch (e) {
              // 🔥 Xəta olsa, yalnız həmin satış atlanır
              print("🚨 Göndərmə xətası (IDN=${sale['idn']}): $e");
              continue; // növbəti satışa keçsin
            }
          }

          _showSuccess("Sinxronizasiya tamamlandı, uğursuz olanlar saxlanıldı!");
        } catch (e) {
          _showError("Ümumi göndərmə xətası: $e");
        } finally {
          setState(() => isLoading = false);
        }
      },
    );
  }


  Future<void> _handleFullRefund(Map<String, dynamic> sale) async {
    setState(() {
      sale['status'] = 'returned';
      sale['is_refund_synced'] = false;
      for (var item in sale['items']) {
        item['is_returned'] = true;
      }
    });

    final db = await DBHelper.initDb();
    for (var item in sale['items']) {
      final qty = item['qty'];
      final price = item['price'];
      final mebleg = (qty * price);   // 🔑 məbləği hesabla

      await db.insert('refund_history', {
        'sale_idn': sale['idn'].toString(),
        'cashier_id': activeCashierId,
        'kassa': int.tryParse(cashierNo.text) ?? 0,
        'item_code': item['barcode'] ?? item['code'] ?? "",
        'name': item['name'],
        'qty': qty,
        'price': price,
        'mebleg': mebleg,   // 🔑 əlavə et
        'refund_date': DateTime.now().toIso8601String(),
        'synced': 0
      });
    }

    _showSnackBar("Satış tam qaytarıldı (Sinxronizasiya növbəsinə alındı)", Colors.orange);
  }

  Future<bool> _syncRefundToServer(
      Map<String, dynamic> sale,
      List<dynamic> items,
      bool isFullRefund) async {
    try {
      if (serverIp.text.isEmpty) {
        debugPrint("🚨 Server IP boşdur!");
        return false;
      }

      final  url = Uri.parse("http://${serverIp.text}:${port.text}/save-back") ;

      final body = jsonEncode({
        "db": database.text.toString(),
        "sale": {
          "idn": sale['sale_idn'],
          "tarix":  DateTime.parse(sale['refund_date']).toLocal().toIso8601String(),
          "cashier_id": sale['cashier_id'] ?? 0,
          "customer_id": sale['customer_id'] ?? 0,
          "kassa":   sale['cashier_no'] ?? 0,
          "mebleg": isFullRefund
              ? sale['total']
              : items.fold(0.0, (sum, item) => sum + (item['qty'] * item['price'])),
          "fiskal": sale['fiscal_code'] ?? "",
        },
        "items": items.map((item) => {
          "barcode": item['item_code'],   // 🔑 düzəliş
          "code": item['item_code'],      // 🔑 düzəliş
          "name": item['name'] ?? "Qaytarılan məhsul",
          "qty": item['qty'],
          "price": item['price']
        }).toList()
      });

      final response = await http.post(
        url,
        headers: {"Content-Type": "application/json"},
        body: body,
      ).timeout(const Duration(seconds: 20));

      if (response.statusCode == 200) {
        final db = await DBHelper.initDb();
        for (var item in items) {
          await db.update(
            'refund_history',
            {'synced': 1},
            where: 'sale_idn = ? AND item_code = ?',
            whereArgs: [sale['idn'], item['item_code']],
          );
        }
        debugPrint("✅ Refund serverə yazıldı: ${sale['idn']}");
        return true;
      } else {
        debugPrint("❗ Refund server xətası: ${response.body}");
        return false;
      }
    } catch (e) {
      debugPrint("🚨 Refund şəbəkə xətası: $e");
      return false;
    }
  }



  Future<void> _retrySync(Map<String, dynamic> sale) async {
    try {
      setState(() {
        sale['sync_status'] = 'loading';
      });

      bool success = await _processServerSync(sale, sale['items']);

      setState(() {
        sale['is_synced'] = success;
        sale['sync_status'] = success ? 'done' : 'error';
      });


    } catch (e) {
      print("❌ RETRY XƏTA: $e");

      setState(() {
        sale['sync_status'] = 'error';
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("Göndərilmədi: $e"),
          backgroundColor: Colors.red,
        ),
      );
    }
  }




  Widget _buildTableHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
      decoration: BoxDecoration(
        color: Colors.blueGrey[50], // Daha müasir bir fon rəngi
        border: Border(
          bottom: BorderSide(color: Colors.blueGrey.shade100, width: 1.5),
        ),
      ),
      child: Row(
        children: [
          // 1. Tarix
          const SizedBox(
            width: 135,
            child: Text("TARİX",
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11, color: Colors.blueGrey)),
          ),

          // 2. Sənəd № (IDN) - Genişliyi bir az artırdıq
          const Expanded(
            flex: 2,
            child: Text("SƏNƏD №",
                textAlign: TextAlign.center,
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11, color: Colors.blueGrey)),
          ),

          // 3. Müştəri
          const Expanded(
            flex: 3,
            child: Text("MÜŞTƏRİ",
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11, color: Colors.blueGrey)),
          ),

          // 4. Kassir - flex: 2 kifayətdir
          const Expanded(
            flex: 2,
            child: Text("KASSİR",
                textAlign: TextAlign.center,
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11, color: Colors.blueGrey)),
          ),

          // 5. Fiskal
          const Expanded(
            flex: 2,
            child: Text("FİSKAL",
                textAlign: TextAlign.center,
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11, color: Colors.blueGrey)),
          ),

          // 6. Məbləğ
          const SizedBox(
            width: 80,
            child: Text("MƏBLƏĞ",
                textAlign: TextAlign.right,
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11, color: Colors.blueGrey)),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailsSheet() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.2), blurRadius: 10, spreadRadius: 2)],
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: Column(
        children: [
          Container(
            height: 5,
            width: 40,
            margin: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(color: Colors.grey[300], borderRadius: BorderRadius.circular(10)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 15),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text("Məhsul Detalları", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                IconButton(icon: const Icon(Icons.cancel), onPressed: () => setState(() => selectedSale = null)),
              ],
            ),
          ),
          const Divider(),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              itemCount: (selectedSale!['items'] as List).length,
              separatorBuilder: (_, __) => const Divider(height: 1, color: Colors.black12),
              itemBuilder: (context, idx) {
                final item = selectedSale!['items'][idx];
                bool itemReturned = item['is_returned'] ?? false;

                // SQL-dən gələn miqdar 'qty' və ya 'quantity' ola bilər, hər ikisini yoxlayırıq
                num currentQty = item['qty'] ?? item['quantity'] ?? 0;

                return ListTile(
                  dense: true,
                  title: Text(item['name'],
                      style: TextStyle(
                          fontSize: 13,
                          decoration: itemReturned && currentQty == 0 ? TextDecoration.lineThrough : null
                      )),
                  subtitle: Text("$currentQty x ${item['price']} ₼", style: const TextStyle(fontSize: 11)),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text("${(currentQty * item['price']).toStringAsFixed(2)} ₼",
                          style: const TextStyle(fontWeight: FontWeight.bold)),

                      if (selectedSale!['status'] != 'returned' && currentQty > 0)
                        IconButton(
                            icon: const Icon(Icons.remove_circle_outline, color: Colors.orange, size: 20),
                            onPressed: () => _showRefundCalc(selectedSale!, idx)
                        ),

                      if (itemReturned && currentQty == 0)
                        const Icon(Icons.check_circle, color: Colors.red, size: 20),
                    ],
                  ),
                );
              },
            ),
          ),
          // Alt hissədə cəmi və qaytar düyməsi
          _buildBottomActionArea(),
        ],
      ),
    );
  }

  Widget _buildBottomActionArea() {
    if (selectedSale == null) return const SizedBox.shrink();

    bool isReturned = selectedSale!['status'] == 'returned';

    double nagd = double.tryParse(selectedSale!['nagd']?.toString() ?? "0") ?? 0.0;
    double kart = double.tryParse(selectedSale!['kart']?.toString() ?? "0") ?? 0.0;
    double bonus = double.tryParse(selectedSale!['bonus_paid']?.toString() ?? "0") ?? 0.0;

    return Container(
      padding: const EdgeInsets.all(16.0),
      decoration: BoxDecoration(
        color: Colors.grey[50],
        border: Border(top: BorderSide(color: Colors.grey.shade300)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Ödəniş növlərinin xülasəsi
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _paymentMiniDetail("Nağd", nagd, Colors.green),
              _paymentMiniDetail("Kart", kart, Colors.blue),
              _paymentMiniDetail("Bonus", bonus, Colors.orange),
            ],
          ),
          const SizedBox(height: 15),

          // Qaytarma düyməsi
          if (!isReturned)
            SizedBox(
              width: double.infinity,
              height: 45,
              child: ElevatedButton.icon(
                onPressed: () => _handleRefundInTerminal(selectedSale!),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.red[700],
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  elevation: 0,
                ),
                icon: const Icon(Icons.assignment_return, size: 20),
                label: const Text(
                  "BÜTÜN SATIŞI QAYTAR",
                  style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 1),
                ),
              ),
            )
          else
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.red[100],
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Text(
                "BU SATIŞ TAMAMİLƏ QAYTARILIB",
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold, fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }

  Widget _paymentMiniDetail(String label, double value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 10, color: Colors.grey)),
        Text(
          "${value.toStringAsFixed(2)} ₼",
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: color),
        ),
      ],
    );
  }
}