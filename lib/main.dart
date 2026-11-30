import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:aliyev_apk/reports.dart';
import 'package:aliyev_apk/settings.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider/path_provider.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import 'db_helper.dart';


Future<bool> _ensureSingleInstance() async {
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    try {
      final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 63712);
      return true;
    } catch (e) {
      return false;
    }
  }
  return true;
}


Future<double> loadMiqyas() async {
  try {
    final db = await DBHelper.initDb();
    final rows = await db.query('settings', limit: 1);
    if (rows.isEmpty) return 1;

    final miqyasStr = rows.first['miqyas']?.toString();
    if (miqyasStr == null || miqyasStr.isEmpty) return 1;

    final parsed = double.tryParse(miqyasStr.replaceAll(',', '.'));
    return parsed ?? 1;
  } catch (e) {
    debugPrint("❌ Miqyas DB oxunmadı: $e");
    return 1;
  }
}

Future<void> getShiftStatus() async {
  if (selectedProvider == "Seçilməyib") return;

  try {
    final db = await DBHelper.initDb();

    final config = await DBHelper.getProviderSchema(
      db,
      selectedProvider,
      "shiftStatus",
    );

    if (config == null) {
      debugPrint(
        "shiftStatus config tapılmadı: $selectedProvider",
      );
      return;
    }

    final endpointPath =
    (config['endpoint_path'] ?? '').toString();

    final requestSchema =
    (config['request_schema'] ?? '{}').toString();

    String requestBody = requestSchema
        .replaceAll('{{username}}', username.text.trim())
        .replaceAll('{{password}}', password.text.trim());

    final body = jsonDecode(requestBody);

    final response = await http.post(
      Uri.parse(
        "http://${terminalIp.text}:${terminalPort.text}$endpointPath",
      ),
      headers: {
        "Content-Type": "application/json",
      },
      body: jsonEncode(body),
    ).timeout(
      const Duration(seconds: 10),
    );

    if (response.statusCode != 200) {
      debugPrint(
        "HTTP Error: ${response.statusCode}",
      );
      return;
    }

    final res = jsonDecode(response.body);

    if (res['code'].toString() == '0') {
      setState(() {
        if (selectedProvider == "NBA") {
          isShiftOpen =
              res['data']?['shift_open'] ?? false;

          shiftOpenTime =
              res['data']?['shift_open_time'] ?? '';
        } else {
          isShiftOpen =
              res['shift_open'] ?? false;

          shiftOpenTime =
              res['shift_open_time'] ?? '';
        }
      });
    }
  } catch (e) {
    debugPrint(
      "Növbə statusu alınarkən xəta: $e",
    );
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final isSingleInstance = await _ensureSingleInstance();
  if (!isSingleInstance) {
    exit(0);
  }
  /*
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }
  */

  await DBHelper.initDb();
  final double miqyasVal = await loadMiqyas();

  runApp(
    ScreenUtilInit(
      designSize: const Size(1280, 720),
      minTextAdapt: true,
      splitScreenMode: true,
      builder: (context, child) {
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(miqyasVal),
          ),
          child: const MyApp(),
        );
      },
    ),
  );
}


String? _nbaAccessToken;
final GlobalKey<ScaffoldMessengerState> messengerKey =
GlobalKey<ScaffoldMessengerState>();

String? _logoPath;

int? activeCashierId = 0;
int? activeCustomerId = 0;
int? activediscountId=0;
int? activeCashNo=0;

int nbaLastDocNumber = 0;

List<Map<String, dynamic>> productsFromApi = [];
List<Map<String, dynamic>> selectedproductsFromApi = [];
List<dynamic> allSales = [];
StoreInfo? storeInfo;

pw.Font? cachedRegularFont;
pw.Font? cachedBoldFont;
pw.MemoryImage? cachedLogoImage;

List<Map<String, dynamic>> allProducts = [];
List<Map<String, dynamic>> types = [];
List<Map<String, dynamic>> filteredProducts = [];
List<Map<String, dynamic>> allSelectedProducts = [];
List<Map<String, dynamic>> allBonuses = [];

int? selectedTypeId;

double floorTo2Decimals(double value) {
  return (value * 100).floor() / 100;
}
double roundTo2(double value) {
  return double.parse(value.toStringAsFixed(2));
}
int toQepik(num value) {
  return (value * 100).round();
}
double fromQepik(int value) {
  return value / 100;
}
double roundQty(num value) {
  return double.parse(value.toStringAsFixed(3));
}
double roundPrice(num value) {
  return double.parse(value.toStringAsFixed(2));
}
class StoreInfo {
  final String name;
  final String voen;
  final String address;
  final String phone;
  final String objectCode;
  final String taxpayerName;
  final String taxName;
  final int bonuscard;
  final int endirimcard;
  final int musterilist;



  StoreInfo({
    required this.name,
    required this.voen,
    required this.address,
    required this.phone,
    required this.objectCode,
    required this.taxpayerName,
    required this.taxName,
    required this.bonuscard,
    required this.endirimcard,
    required this.musterilist,
  });

  // DB-dən oxumaq üçün
  factory StoreInfo.fromDb(Map<String, dynamic> row) {
    return StoreInfo(
      name: row['name']?.toString() ?? "",
      voen: row['voen']?.toString() ?? "",
      address: row['address']?.toString() ?? "",
      phone: row['phone']?.toString() ?? "",
      objectCode: row['object_code']?.toString() ?? "",
      taxpayerName: row['taxpayer_name']?.toString() ?? "",
      taxName: row['tax_name']?.toString() ?? "",
      bonuscard: row['bonuscard'] ?? 0,
      endirimcard: row['endirimcard'] ?? 0,
      musterilist: row['musterilist'] ?? 0,


    );
  }

  // DB-yə yazmaq üçün
  Map<String, dynamic> toDb() {
    return {
      "name": name,
      "voen": voen,
      "address": address,
      "phone": phone,
      "object_code": objectCode,
      "taxpayer_name": taxpayerName,
      "tax_name": taxName,
      "bonuscard": bonuscard,
      "endirimcard": endirimcard,
      "musterilist": musterilist,
    };
  }
}


class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      scaffoldMessengerKey: messengerKey,

      title: '',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: Colors.blue,
      ),
      home: const MainPage(),
    );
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



// Mağaza məlumatını DB-yə yazmaq
Future<void> saveStoreInfo(StoreInfo store) async {
  try {
    final db = await DBHelper.initDb();

    // Köhnə məlumatları silirik ki, yalnız sonuncu qalacaq
    await db.delete('store_info');

    // Yeni məlumatı DB-yə yazırıq
    await db.insert('store_info', store.toDb());

    debugPrint("✅ Store məlumatı DB-yə yazıldı");
  } catch (e) {
    debugPrint("❌ Store DB-yə yazılmadı: $e");
  }
}

// Mağaza məlumatını DB-dən oxumaq
Future<StoreInfo?> loadStoreInfo() async {
  try {
    final db = await DBHelper.initDb();
    final rows = await db.query('store_info', limit: 1); // yalnız bir sətir oxuyuruq
    if (rows.isEmpty) return null;

    return StoreInfo.fromDb(rows.first); // 🔑 artıq DB map istifadə olunur
  } catch (e) {
    debugPrint("❌ Store DB oxunmadı: $e");
    return null;
  }
}

// API ilə sinxronizasiya
Future<void> _syncStoreWithApi() async {
  try {
    final url = Uri.parse(
        "http://${serverIp.text}:${port.text}/store-info?db=${database.text}"
    );
    final res = await http.get(url).timeout(const Duration(seconds: 10));

    if (res.statusCode == 200) {
      final data = jsonDecode(utf8.decode(res.bodyBytes));

      dynamic storeData;
      if (data is List && data.isNotEmpty) {
        storeData = data[0];
      } else {
        storeData = data;
      }

      // 🔥 DB-yə yazılır
      await saveStoreInfo(StoreInfo.fromDb(Map<String, dynamic>.from(storeData)));

      print("✅ Store sync OK");
    } else {
      print("❌ API error: ${res.statusCode}");
    }
  } catch (e) {
    debugPrint("Store sync xətası: $e");
  }
}

Future<void> _syncDiscountCardHistory() async {
  try {
    final url = Uri.parse("http://${serverIp.text}:${port.text}/discount_card_history?db=${database.text}");
    final res = await http.get(url).timeout(const Duration(seconds: 10));

    if (res.statusCode == 200) {
      final data = jsonDecode(utf8.decode(res.bodyBytes));
      final db = await DBHelper.initDb();

      final rows = await db.query('settings');
      final lastDiscountCardIdn = rows.isNotEmpty ? rows.first['last_discount_card_idn']?.toString() ?? "" : "";
      final apiMaxIdn = data['last_discount_card_idn'].toString();

      if (apiMaxIdn != lastDiscountCardIdn) {
        // 🔥 dəyişiklik var → endirim kartlarını yenidən çəkirik
        await _syncEndirimKartlariWithApi();
        await db.update('settings', {'last_discount_card_idn': apiMaxIdn});
      } else {
        debugPrint("ℹ️ Endirim kartlarında dəyişiklik yoxdur.");
      }
    }
  } catch (e) {
    debugPrint("❌ Endirim kart history sync xətası: $e");
  }
}


Future<void> _syncEndirimKartlariWithApi() async {
  try {
    final url = Uri.parse(
      "http://${serverIp.text}:${port.text}/endirimkartlari?db=${database.text}",
    );

    final res = await http.get(url).timeout(const Duration(seconds: 10));

    if (res.statusCode == 200) {
      final List<dynamic> decodedData = jsonDecode(utf8.decode(res.bodyBytes));
      List<Map<String, dynamic>> fetchedList = List<Map<String, dynamic>>.from(decodedData);

      final db = await DBHelper.initDb();

      // 🔥 Transaction içində yazırıq ki, kilidlənmə olmasın
      await db.transaction((txn) async {
        await txn.delete('discount_cards');
        for (var item in fetchedList) {
          await txn.insert('discount_cards', {
            'idn': item['idn']?.toString() ?? "",
            'kod': item['kod']?.toString() ?? "",
            'kontragent': item['kontragent'] ?? "",
          });
        }
      });

      debugPrint("✅ Endirim kartları DB‑yə yazıldı: ${fetchedList.length}");
    }
  } catch (e) {
    debugPrint("❌ Endirim kartları sync xətası: $e");
  }
}

Future<List<Map<String, dynamic>>> _loadEndirimKartlariFromDb() async {
  try {
    final db = await DBHelper.initDb();
    final rows = await db.query('discount_cards');

    debugPrint("📂 Endirim kartları DB‑dən yükləndi: ${rows.length}");
    return rows;
  } catch (e) {
    debugPrint("❌ Endirim kartları DB‑dən oxunmadı: $e");
    return [];
  }
}
Future<bool> _processDeletedSync(Map<String, dynamic> item) async {
  try {
    final db = await DBHelper.initDb();

    // DB-də yoxla: artıq göndərilibmi?
    final rows = await db.query(
      'deleted_history',
      columns: ['synced'],
      where: 'id = ?',
      whereArgs: [item['id']],
    );
    if (rows.isNotEmpty && rows.first['synced'] == 1) {
      debugPrint("⚠️ Silinmiş məhsul artıq göndərilib: ${item['item_code']}");
      return true;
    }

    final url = Uri.parse("http://${serverIp.text}:${port.text}/save-deleted");

    final body = jsonEncode({
      "db": database.text.toString(),
      "items": [
        {
          "tarix": DateTime.parse(item['deleted_date']).toLocal().toIso8601String(),
          "barcode": item['item_code'],
          "code": item['item_code'],
          "name":item['item_name'],
          "qty": item['qty'],
          "price": item['price'],
          "kassa": item['kassa'] ?? 0,
          "kassir": item['cashier_id'] ?? 0,
        }
      ]
    });

    final response = await http.post(
      url,
      headers: {"Content-Type": "application/json"},
      body: body,
    ).timeout(const Duration(seconds: 10));

    if (response.statusCode == 200) {
      final res = jsonDecode(response.body);
      if (res['success'] == true) {
        await db.update(
          'deleted_history',
          {'synced': 1},
          where: 'id = ?',
          whereArgs: [item['id']],
        );
        debugPrint("✅ Silinmiş məhsul serverə göndərildi: ${item['item_code']}");
        return true;
      }
      return false;
    } else {
      print("❌ Server Xətası: ${response.statusCode}");
      return false;
    }
  } catch (e) {
    print("🚨 Deleted SYNC ERROR: $e");
    return false;
  }
}

Future<void> _checkAndSyncDeletedHistory() async {
  try {
    final db = await DBHelper.initDb();
    final rows = await db.query('deleted_history', where: 'synced = ?', whereArgs: [0]);
    final unsyncedDeleted = rows.map((row) => Map<String, dynamic>.from(row)).toList();

    if (unsyncedDeleted.isEmpty) {
      debugPrint("✅ Göndəriləcək silinmiş məhsul yoxdur");
      return;
    }

    for (var item in unsyncedDeleted) {
      bool success = await _processDeletedSync(item);
      if (success) {
        item['synced'] = 1;
        await db.update(
          'deleted_history',
          {'synced': 1},
          where: 'id = ?',
          whereArgs: [item['id']],
        );
      }
    }

    debugPrint("💾 Deleted_history sync tamamlandı.");
  } catch (e) {
    print("🚨 Deleted sync xətası: $e");
  }
}








Future<bool> _syncRefundToServer(Map<String, dynamic> sale, List<dynamic> items, bool isFullRefund) async {
  try {
    final url = Uri.parse("http://${serverIp.text}:${port.text}/save-back");

    final body = jsonEncode({
      "db": database.text.toString(),
      "sale": {
        "idn": sale['idn'], // Orijinal satışın IDN-i (və ya yeni IDN yaradırsınızsa o)
        "tarix": DateTime.now().toIso8601String(),
        "cashier_id": sale['cashier_id'] ?? 0,
        "customer_id": sale['customer_id'] ?? 0,
        "kassa":  int.tryParse(cashierNo.text) ?? 0,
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
    ).timeout(const Duration(seconds: 10));

    if (response.statusCode == 200) {
      print("✅ Geri qaytarma serverə yazıldı");
      sale['is_refund_synced'] = true;   // 🔥 Lokal status yenilənir
      return true;
    }
    else {
      print("❗ Geri qaytarma server xətası: ${response.body}");
      return false;
    }
  } catch (e) {
    print("🚨 Geri qaytarma şəbəkə xətası: $e");
    return false;
  }
}



//MAIN PAGE BASLANGIC

class MainPage extends StatefulWidget {
  const MainPage({super.key});

  @override
  State<MainPage> createState() => _MainPageState();
}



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

final  lastcashieridn = TextEditingController();
final Lastproductidn = TextEditingController();
final lastsaleidn = TextEditingController();
final lastrefundidn = TextEditingController();
final lastdiscountcardidn = TextEditingController();
final lastbonusidn = TextEditingController();


List<dynamic> endirimKartlari = [];

bool isAuthorized = false;
bool showServer = false;
bool showTerminal = false;

bool isBonusEnabled = false;
bool isDiscountEnabled = false;
bool isClientList = false;

File? logoFile;

String selectedProvider = "Seçilməyib";
List<String> providers = ["Seçilməyib", "CasPOS", "Omnitech", "NBA", "OneClick", "AzSmart"];

int get settingsIndex => isAdmin ? 2 : 1;



bool isAdmin = false; // Defolt olaraq admin deyil
bool isEndirim = false; // Defolt olaraq admin deyil
String? activeCashierName; // Cari kassirin adı

String currentGlobalIdn = "";

int selectedIndex = 0;

bool isShiftOpen = false;
String shiftOpenTime = "";



class _MainPageState extends State<MainPage> {

  void updateUser(Cashier cashier) {
    setState(() {
      isAdmin = (cashier.admin == 1);
      isEndirim = (cashier.endirim == 1);
      activeCashierName = cashier.name;
    });
  }


  List<Widget> get pages => [
    SalesPage(
      onLogin: updateUser,
      onGoSettings: () {
        setState(() {
          selectedIndex = isAdmin ? 2 : 1;
        });
      },
    ),
    if (isAdmin)
      const ReportsPage(),
    const SettingsPage(),
  ];





  int selectedIndex = 0;

  bool isAdmin = false;
  bool isEndirim = false;
  bool isLoading = false;
  String activeCashierName = "Giriş edilməyib";






  bool? nbaShiftOpen;
  DateTime? nbaShiftOpenTime;


  Future<void> _openShift() async {
    if (selectedProvider == "NBA") {
      String token = _nbaAccessToken?.trim() ?? "";
      if (token.isEmpty) {
        token = (await loginAndGetToken())?.trim() ?? "";
      }
      if (token.isEmpty) {
        if (mounted) _showError("NBA access_token alınmadı, növbə açıla bilmədi!");
        return;
      }

      final res = await sendRequest(
        "openShift",
        extraData: {"access_token": token},
      );

      final String code = res?["code"]?.toString().trim() ?? "";
      if (code == "0") {
        if (mounted) _showSuccess("Növbə açıldı!");
        await getShiftStatus();
      } else if (code == "503") {
        if (mounted) _showSuccess("Növbə artıq açıqdır.");
        await getShiftStatus();
      } else {
        final msg = res?["message"]?.toString().trim().isNotEmpty == true
            ? res!["message"].toString()
            : "Növbə açılarkən xəta baş verdi!";
        if (mounted) _showError(msg);
      }
      return;
    }

    await _sendTerminalCommand("openShift", "Növbə açıldı!");
    await getShiftStatus();
  }

// 2. Növbəni Bağla
  Future<void> _closeShift() async {
    bool confirm = await _showConfirm("Növbəni bağlamaq istəyirsiniz?");
    if (!confirm) return;

    if (selectedProvider == "NBA") {
      String token = _nbaAccessToken?.trim() ?? "";
      if (token.isEmpty) {
        token = (await loginAndGetToken())?.trim() ?? "";
      }
      if (token.isEmpty) {
        if (mounted) _showError("NBA access_token alınmadı, növbə bağlana bilmədi!");
        return;
      }

      final res = await sendRequest(
        "closeShift",
        extraData: {"access_token": token},
      );

      final String code = res?["code"]?.toString().trim() ?? "";
      if (code == "0") {
        if (mounted) _showSuccess("Növbə bağlandı!");
        await getShiftStatus();
      } else {
        final msg = res?["message"]?.toString().trim().isNotEmpty == true
            ? res!["message"].toString()
            : "Növbə bağlanarkən xəta baş verdi!";
        if (mounted) _showError(msg);
      }
      return;
    }

    await _sendTerminalCommand("closeShift", "Növbə bağlandı!");
    await getShiftStatus();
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


  Future<void> loadSettingsToControllers() async {
    final db = await DBHelper.initDb();
    final rows = await db.query('settings');
    if (rows.isNotEmpty) {
      final data = rows.first;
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

      // 🔥 cashidn boşdursa default veririk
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
    }
  }

  @override
  void initState() {
    super.initState();

    _initializeAsync();

  }

  Future<void> _initializeAsync() async {

    await _loadSettingsFromDb(); // qoşulma məlumatları
    storeInfo = await loadStoreInfo();
    isBonusEnabled = storeInfo?.bonuscard == 1;
    isDiscountEnabled = storeInfo?.endirimcard == 1;
    isClientList = storeInfo?.musterilist == 1;
    if (serverIp.text.isEmpty)
    {
      _checkConfig();
    }
    else {
      // Kassirlər
      final cashiers = await _loadCashiersFromDb();
      if (cashiers.isEmpty) {
        await _syncCashiersWithApi(""); // DB boşdursa API çağır
      } else {
        _syncCashierHistory(); // doludursa background sync
      }

      // Məhsullar
      await _loadProductsFromDb();
      if (allProducts.isEmpty) {
        await _fetchProducts(); // DB boşdursa API çağır
      } else {
        _syncProductHistory(); // doludursa background sync
      }

      // Seçilmiş məhsullar
      await _loadSelectedProductsFromDb();
      if (allSelectedProducts.isEmpty) {
        await _fetchSelectedProducts(""); // DB boşdursa API çağır
      } else {
        _syncSelectedProductHistory(); // doludursa background sync
      }

      // ENDİRİM KARTLARİ
      await _loadEndirimKartlariFromDb();
      if (allSelectedProducts.isEmpty) {
        await _fetchSelectedProducts(""); // DB boşdursa API çağır
      } else {
        _syncDiscountCardHistory(); // doludursa background sync
      }
      _loadBonusesFromDb();
      _syncStoreWithApi();

    }

  }


  void _refreshTypesFromSelected(List<Map<String, dynamic>> data) {
    final uniqueTypes = <int, String>{};
    for (var p in data) {
      int? tId = int.tryParse(p['type_id']?.toString() ?? "");
      if (tId != null) {
        uniqueTypes[tId] = p['type_name'] ?? "Kateqoriya $tId";
      }
    }

    setState(() {
      types = uniqueTypes.entries
          .map((e) => {"id": e.key, "name": e.value})
          .toList();
      // ❌ Burada selectedTypeId = types.first['id']; yazma
    });
  }


  // Kassirləri DB-dən oxumaq
  Future<List<Cashier>> _loadCashiersFromDb() async {
    try {
      final db = await DBHelper.initDb();
      final rows = await db.query('cashiers');

      return rows.map((row) => Cashier.fromJson(row)).toList();
    } catch (e) {
      debugPrint("❌ Main Kassirlər DB-dən oxunmadı: $e");
      return [];
    }
  }



  Future<void> _syncCashierHistory() async {
    try {
      final url = Uri.parse("http://${serverIp.text}:${port.text}/cashier_history?db=${database.text}");
      final res = await http.get(url).timeout(const Duration(seconds: 10));

      if (res.statusCode == 200) {
        final data = jsonDecode(utf8.decode(res.bodyBytes));
        final db = await DBHelper.initDb();

        final rows = await db.query('settings');
        final lastCashierIdn = rows.isNotEmpty ? rows.first['last_cashier_idn']?.toString() ?? "" : "";
        final apiMaxIdn = data['last_cashier_idn'].toString();

        if (apiMaxIdn != lastCashierIdn) {
          // 🔥 Kassirləri yenidən yüklə
          await _syncCashiersWithApi(apiMaxIdn);
        } else {
          debugPrint("ℹ️ Kassirlərdə dəyişiklik yoxdur.");
        }
      }
    } catch (e) {
      debugPrint("❌ Kassir history sync xətası: $e");
    }
  }
  Future<void> _syncCashiersWithApi(String apiMaxIdn) async {
    try {
      final url = Uri.parse("http://${serverIp.text}:${port.text}/cashier?db=${database.text}");
      final res = await http.get(url).timeout(const Duration(seconds: 10));

      if (res.statusCode == 200) {
        final List<dynamic> decodedData = jsonDecode(utf8.decode(res.bodyBytes));
        final db = await DBHelper.initDb();

        await db.transaction((txn) async {
          await txn.delete('cashiers');
          for (var item in decodedData) {
            await txn.insert('cashiers', {
              'idn': item['idn'].toString(),
              'name': item['name'] ?? "",
              'kod': item['kod']?.toString() ?? "",
              'admin': int.tryParse(item['admin'].toString()) ?? 0,
              'endirim': int.tryParse(item['endirim'].toString()) ?? 0,
            });
          }
        });

        // settings cədvəlində son idn yenilənir
        await db.update('settings', {'last_cashier_idn': apiMaxIdn});

        debugPrint("✅ Kassirlər DB‑yə yazıldı: ${decodedData.length}");
      }
    } catch (e) {
      debugPrint("❌ Kassirlər sync xətası: $e");
    }
  }


  Future<void> _syncProductHistory() async {
    try {
      final url = Uri.parse("http://${serverIp.text}:${port.text}/product_history?db=${database.text}");
      final res = await http.get(url).timeout(const Duration(seconds: 30));

      if (res.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        final serverLastProductIdn = decoded["last_product_idn"].toString();

        final db = await DBHelper.initDb();
        final rows = await db.query('settings');
        final localLastProductIdn = rows.isNotEmpty ? rows.first['last_product_idn']?.toString() : "";

        if (localLastProductIdn != serverLastProductIdn) {
          await _fetchProducts();

          // settings cədvəlində son idn-i yeniləyirik
          if (rows.isNotEmpty) {
            await db.update(
              'settings',
              {"last_product_idn": serverLastProductIdn},
              where: 'id = ?',
              whereArgs: [rows.first['id']],
            );
          } else {
            await db.insert('settings', {"last_product_idn": serverLastProductIdn});
          }

          debugPrint("✅ Məhsul history sync edildi: $serverLastProductIdn");
        } else {
          debugPrint("ℹ️ Məhsullarda dəyişiklik yoxdur.");
        }

      }
    } catch (e) {
      debugPrint("❌ Product history sync xətası: $e");
    }
  }

  Future<void> _fetchProducts() async {
    try {
      final url = Uri.parse("http://${serverIp.text}:${port.text}/product?db=${database.text}");
      final res = await http.get(url).timeout(const Duration(seconds: 10));

      if (res.statusCode == 200) {
        final List<dynamic> decodedData = jsonDecode(utf8.decode(res.bodyBytes));
        final List<Map<String, dynamic>> fetchedList = List<Map<String, dynamic>>.from(decodedData);

        final db = await DBHelper.initDb();
        await db.transaction((txn) async {
          await txn.delete('products');

          for (var item in fetchedList) {
            await txn.insert(
              'products',
              {
                'idn': item['idn']?.toString() ?? "",
                'barcode': item['barcode']?.toString() ?? "",
                'name': item['name'] ?? "",
                'price': item['price'] ?? 0.0,
                'endsatis': item['endsatis'] ?? 0.0,
                'vatType': item['vatType']?.toString() ?? "",
                'alis': item['alis'] ?? 0.0,
                'plu': item['plu']?.toString() ?? "",
                'prefeks': item['prefeks']?.toString() ?? "",
              },
            );
          }
        });

        debugPrint("✅ Məhsullar DB‑yə yazıldı: ${fetchedList.length} ədəd");

        await _loadProductsFromDb();
      }
    } catch (e) {
      debugPrint("❌ Məhsul API xətası: $e");
      if (allProducts.isEmpty) {
        await _loadProductsFromDb();
      }
    }
  }






  Future<void> _loadProductsFromDb() async {
    final db = await DBHelper.initDb();
    final rows = await db.query('products');

    if (!mounted) return;
    setState(() {
      allProducts = rows;
      productsFromApi = rows;
    });

    debugPrint("📦 DB‑dən ${allProducts.length} məhsul gətirildi.");

    // Əgər DB boşdursa → API çağır
    if (rows.isEmpty) {
      await _fetchProducts();
    } else {
      // Əks halda API‑ni background‑da çağır, UI bloklanmasın
      _syncProductHistory();
    }
  }



  Future<void> _loadBonusesFromDb() async {
    try {
      final db = await DBHelper.initDb();
      final rows = await db.query('bonuses');

      if (!mounted) return;

      if (rows.isNotEmpty) {
        setState(() {
          allBonuses = rows;
        });
        debugPrint("📂 Bonuslar DB‑dən yükləndi: ${rows.length}");
      } else {
        // 🔥 Əgər DB boşdursa → API çağır
        debugPrint("⚠️ Bonuslar DB‑də tapılmadı, API çağırılır...");
        await _fetchBonuses();
      }
    } catch (e) {
      debugPrint("❌ Bonusları DB‑dən oxuma xətası: $e");
    }
  }

  Future<void> _fetchBonuses() async {
    try {
      if (serverIp.text.isEmpty || port.text.isEmpty || database.text.isEmpty) {
        debugPrint("❌ Bonus API çağırışı dayandırıldı: konfiqurasiya boşdur.");
        return;
      }

      final url = Uri.parse("http://${serverIp.text}:${port.text}/bonus?db=${database.text}");
      final res = await http.get(url).timeout(const Duration(seconds: 10));

      if (res.statusCode == 200) {
        final List<dynamic> decodedData = jsonDecode(utf8.decode(res.bodyBytes));
        final List<Map<String, dynamic>> fetchedList = List<Map<String, dynamic>>.from(decodedData);

        final db = await DBHelper.initDb();
        await db.transaction((txn) async {
          await txn.delete('bonuses');
          for (var item in fetchedList) {
            await txn.insert('bonuses', {
              'idn': item['idn'],
              'kod': item['kod']?.toString() ?? "",
              'kontragent': item['kontragent'] ?? "",
              'bonus': item['bonus'] ?? 0,
              'bonusmanat': item['bonusmanat'] ?? 0,
            });
          }
        });

        debugPrint("✅ API-dən ${fetchedList.length} müştəri bonusu yeniləndi.");

        // 🔥 DB-dən oxu
        await _loadBonusesFromDb();
      }
    } catch (e) {
      debugPrint("❌ Bonus API xətası: $e");
      if (allBonuses.isEmpty) {
        await _loadBonusesFromDb();
      }
    }
  }




  Future<void> _syncSelectedProductHistory() async {
    try {
      final url = Uri.parse("http://${serverIp.text}:${port.text}/product_history?db=${database.text}");
      final res = await http.get(url).timeout(const Duration(seconds: 30));

      if (res.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        final serverLastSelectedIdn = decoded["last_product_idn"].toString();

        final db = await DBHelper.initDb();
        final rows = await db.query('settings');
        final localLastSelectedIdn = rows.isNotEmpty ? rows.first['last_product_idn']?.toString() : "";

        if (localLastSelectedIdn != serverLastSelectedIdn) {
          // 🔥 dəyişiklik var → seçilmiş məhsulları yenidən çəkirik
          await _fetchSelectedProducts(serverLastSelectedIdn);
        } else {
          debugPrint("ℹ️ Seçilmiş məhsullarda dəyişiklik yoxdur.");
        }
      }
    } catch (e) {
      debugPrint("❌ Seçilmiş məhsul history sync xətası: $e");
    }
  }


  Future<void> _fetchSelectedProducts(String serverLastSelectedIdn) async {
    try {
      if (serverIp.text.isEmpty || port.text.isEmpty || database.text.isEmpty) {
        debugPrint("❌ Seçilmiş məhsul API çağırışı dayandırıldı: konfiqurasiya boşdur.");
        return;
      }

      final url = Uri.parse("http://${serverIp.text}:${port.text}/productselected?db=${database.text}");
      final res = await http.get(url).timeout(const Duration(seconds: 60));

      if (res.statusCode == 200) {
        final List<dynamic> decodedData = jsonDecode(utf8.decode(res.bodyBytes));
        final List<Map<String, dynamic>> fetchedList = List<Map<String, dynamic>>.from(decodedData);

        final db = await DBHelper.initDb();
        await db.transaction((txn) async {
          await txn.delete('selected_products');
          for (var item in fetchedList) {
            await txn.insert('selected_products', {
              'idn': item['idn']?.toString() ?? "",
              'barcode': item['barcode']?.toString() ?? "",
              'name': item['name'] ?? "",
              'price': item['price'] ?? 0.0,
              'endsatis': item['endsatis'] ?? 0.0,
              'vatType': item['vatType']?.toString() ?? "",
              'alis': item['alis'] ?? 0.0,
              'plu': item['plu']?.toString() ?? "",
              'prefeks': item['prefeks']?.toString() ?? "",
              'type_id': int.tryParse(item['type_id']?.toString() ?? "") ?? 0,
              'type_name': item['type_name'] ?? "",
            });
          }
        });

        // settings cədvəlində son selected idn yenilənir
        final rows = await db.query('settings');
        if (rows.isNotEmpty) {
          await db.update(
            'settings',
            {"last_product_idn": serverLastSelectedIdn},
            where: 'id = ?',
            whereArgs: [rows.first['id']],
          );
        }

        if (!mounted) return;
        setState(() {
          allSelectedProducts = fetchedList;
        });
        _refreshTypesFromSelected(fetchedList);


        debugPrint("✅ Seçilmiş məhsullar DB‑yə yazıldı: ${allSelectedProducts.length} ədəd");
      }
    } catch (e) {
      debugPrint("❌ Seçilmiş məhsul API xətası: $e");
      if (allSelectedProducts.isEmpty) {
        await _loadSelectedProductsFromDb();
      }
    }
  }


  Future<void> _loadSelectedProductsFromDb() async {
    try {
      final db = await DBHelper.initDb();
      final rows = await db.query('selected_products');

      if (!mounted) return;
      setState(() {
        allSelectedProducts = rows;
        selectedproductsFromApi = rows;
      });
      _refreshTypesFromSelected(rows);
      debugPrint("📂 Seçilmişlər DB‑dən yükləndi: ${rows.length}");
    } catch (e) {
      debugPrint("❌ Seçilmişləri DB‑dən oxuma xətası: $e");
    }
  }

  final GlobalKey<ScaffoldState> scaffoldKey = GlobalKey<ScaffoldState>();



  Future<void> _checkConfig() async {

    if (serverIp.text.isEmpty || port.text.isEmpty || database.text.isEmpty) {
      setState(() {
        selectedIndex = 2; // Tənzimləmələr səhifəsinə at
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _showError("Zəhmət olmasa tənzimləmələri tamamlayın!");
      });
    }
    else
    {
    }
  }


  Future<Map<String, dynamic>?> fetchNbaControlTape() async {
    String token = _nbaAccessToken?.trim() ?? "";
    if (token.isEmpty) {
      token = (await loginAndGetToken())?.trim() ?? "";
    }
    if (token.isEmpty) {
      if (mounted) {
        _showError("NBA access_token alınmadı, nəzarət lenti çəkilə bilmədi.");
      }
      return null;
    }

    final res = await sendRequest(
      "controlTape",
      extraData: {"access_token": token},
    );

    if (res == null) return null;

    final String code = res["code"]?.toString().trim() ?? "";
    if (code == "0" && res["data"] is Map) {
      return Map<String, dynamic>.from(res["data"] as Map);
    } else {
      final msg = res["message"]?.toString().trim().isNotEmpty == true
          ? res["message"].toString()
          : "getControlTape xətası (code: $code)";
      if (mounted) {
        _showError(msg);
      }
      return null;
    }
  }

  String _nbaTxLabel(String? type) {
    switch (type?.toLowerCase().trim()) {
      case "deposit":
        return "Mədaxil";
      case "withdraw":
        return "Məxaric";
      case "sale":
        return "Satış";
      case "prepay":
        return "Avans";
      case "money_back":
        return "Geri qaytarma";
      case "rollback":
        return "Ləğv";
      case "correction":
        return "Korreksiya";
      default:
        return type ?? "Əməliyyat";
    }
  }

  DateTime? _parseNbaUtc(dynamic raw) {
    if (raw == null) return null;
    final s = raw.toString().trim();
    if (s.isEmpty) return null;
    // Bəzi cavablarda boşluq/sətir qırılması ola bilər
    final cleaned = s.replaceAll(RegExp(r'\s+'), '');
    return DateTime.tryParse(cleaned)?.toLocal();
  }

  String _fmtDateTime(DateTime? dt) {
    if (dt == null) return "";
    return DateFormat("dd.MM.yyyy HH:mm:ss").format(dt);
  }

  String _fmtDate(DateTime? dt) {
    if (dt == null) return "";
    return DateFormat("dd.MM.yyyy").format(dt);
  }

  String _fmtTime(DateTime? dt) {
    if (dt == null) return "";
    return DateFormat("HH:mm:ss").format(dt);
  }
  Map<String, dynamic>? lastNbaInfoData; // getNbaInfo() uğurlu olanda bunu da doldurun: lastNbaInfoData = Map<String, dynamic>.from(dataObj);


  Future<void> _printControlTapePdf({
    required Map<String, dynamic> tapeData,
    required List tapeList,
    required double sumItems,
    required double sumVat,
    required double sumTotal,
    required DateTime? reportDt,
    required DateTime? openDt,
    required DateTime? closeDt,
    required String tsName,
    required String tsAddress,
    required String phoneStr,
    required String voName,
    required String voen,
    required String objectCode,
    required String kassaNo,
    required String cashierDisplay,
    required String nkaModel,
    required String nkaSerial,
    required String nmqRegNo,
  }) async {
    final font = cachedRegularFont ?? await PdfGoogleFonts.notoSansRegular();
    final boldFont = cachedBoldFont ?? await PdfGoogleFonts.notoSansBold();

    final pdf = pw.Document();
    final textStyle = pw.TextStyle(font: font, fontSize: 6.8, color: PdfColors.black);
    final boldStyle = pw.TextStyle(font: boldFont, fontSize: 7.5, color: PdfColors.black);
    final italicBoldStyle = pw.TextStyle(
      font: boldFont,
      fontStyle: pw.FontStyle.italic,
      fontSize: 7.0,
      color: PdfColors.black,
    );

    // Termal lentiniz 58mm-dirsə 58.0, 80mm-dirsə 72.0 / 80.0 qoyun
    const double paperWidthMm = 72.0;
    final PdfPageFormat pageFormat = PdfPageFormat(
      paperWidthMm * PdfPageFormat.mm,
      297 * PdfPageFormat.mm,
      marginLeft: 3 * PdfPageFormat.mm,
      marginRight: 3 * PdfPageFormat.mm,
      marginTop: 3 * PdfPageFormat.mm,
      marginBottom: 8 * PdfPageFormat.mm,
    );

    pw.Widget _line(String char, pw.TextStyle st) {
      return pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 2),
        child: pw.Text(char * 44, style: st, maxLines: 1, softWrap: false),
      );
    }

    pdf.addPage(
      pw.MultiPage(
        pageFormat: pageFormat,
        build: (context) {
          return [
            // YUXARI HİSSƏ: getInfo obyekt və VÖ məlumatları
            pw.Text("TS adı: $tsName", textAlign: pw.TextAlign.center, style: textStyle),
            pw.Text("TS ünvanı: $tsAddress", textAlign: pw.TextAlign.center, style: textStyle),
            pw.Text("Telefon nömrəsi: $phoneStr", textAlign: pw.TextAlign.center, style: textStyle),
            pw.SizedBox(height: 5),
            pw.Text("VÖ ADI: $voName", textAlign: pw.TextAlign.center, style: textStyle),
            pw.Text("VÖEN: $voen", textAlign: pw.TextAlign.center, style: textStyle),
            pw.Text("Obyektin kodu: $objectCode", textAlign: pw.TextAlign.center, style: textStyle),
            pw.SizedBox(height: 8),

            pw.Text("Nəzarət lenti", textAlign: pw.TextAlign.center, style: boldStyle),
            pw.SizedBox(height: 6),

            // KASSA / KASSİR / TARİX / SAAT
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Expanded(child: pw.Text("Kassa nömrəsi: $kassaNo", style: textStyle)),
                pw.Text("Tarix: ${_fmtDate(reportDt)}", style: textStyle),
              ],
            ),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Expanded(child: pw.Text("Kassir: $cashierDisplay", style: textStyle)),
                pw.Text("Saat: ${_fmtTime(reportDt)}", style: textStyle),
              ],
            ),
            _line("-", textStyle),

            // NÖVBƏ MƏLUMATLARI
            pw.Text("Növbə №: ${tapeData["shift_number"] ?? ''}", style: textStyle),
            pw.Text("Növbənin açılma vaxtı: ${_fmtDateTime(openDt)}", style: textStyle),
            pw.Text("Növbənin bağlanma vaxtı: ${_fmtDateTime(closeDt)}", style: textStyle),
            pw.Text("Çek sayı: ${tapeData["documents_quantity"] ?? tapeList.length}", style: textStyle),
            _line("-", textStyle),

            // SÜTUN BAŞLIQLARI
            pw.Row(
              children: [
                pw.Expanded(flex: 4, child: pw.Text("Əməliyyat", style: boldStyle)),
                pw.Expanded(
                  flex: 2,
                  child: pw.Text("Əmtəə sayı", textAlign: pw.TextAlign.right, style: boldStyle),
                ),
                pw.Expanded(
                  flex: 2,
                  child: pw.Text("Cəmi vergi", textAlign: pw.TextAlign.right, style: boldStyle),
                ),
                pw.Expanded(
                  flex: 3,
                  child: pw.Text("Cəmi məbləğ", textAlign: pw.TextAlign.right, style: boldStyle),
                ),
              ],
            ),
            pw.SizedBox(height: 4),

            // ƏMƏLİYYAT SƏTİRLƏRİ
            ...tapeList.map((tx) {
              final String type = tx["type"]?.toString() ?? "";
              final String label = _nbaTxLabel(type);
              final String num = tx["number"]?.toString() ?? "";
              final bool isDeposit = type.toLowerCase().trim() == "deposit";
              final double qty = double.tryParse(tx["item_count"]?.toString() ?? "0") ?? 0;
              final double vat = double.tryParse(tx["total_vat"]?.toString() ?? "0") ?? 0;
              final double total = double.tryParse(tx["total_sum"]?.toString() ?? "0") ?? 0;
              final DateTime? txDt = _parseNbaUtc(tx["createdAtUtc"]);
              final bool delivered = tx["delivered"] == true;
              final String? fiscalId =
                  tx["parent_document_id"]?.toString() ?? tx["document_id"]?.toString();

              return pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 5),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Row(
                      children: [
                        pw.Expanded(
                          flex: 4,
                          child: pw.Text("$label №$num", style: italicBoldStyle),
                        ),
                        pw.Expanded(
                          flex: 2,
                          child: pw.Text(
                            isDeposit ? "-" : qty.toStringAsFixed(2),
                            textAlign: pw.TextAlign.right,
                            style: textStyle,
                          ),
                        ),
                        pw.Expanded(
                          flex: 2,
                          child: pw.Text(
                            isDeposit ? "-" : vat.toStringAsFixed(2),
                            textAlign: pw.TextAlign.right,
                            style: textStyle,
                          ),
                        ),
                        pw.Expanded(
                          flex: 3,
                          child: pw.Text(
                            total.toStringAsFixed(2),
                            textAlign: pw.TextAlign.right,
                            style: textStyle,
                          ),
                        ),
                      ],
                    ),
                    pw.Text("Tarix: ${_fmtDateTime(txDt)}", style: textStyle),
                    pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text(
                          "Status: ${delivered ? 'göndərilib' : 'göndərilməyib'}",
                          style: textStyle,
                        ),
                        pw.Text(_fmtDateTime(txDt), style: textStyle),
                      ],
                    ),
                    if (fiscalId != null && fiscalId.isNotEmpty)
                      pw.Text("Fiskal ID: $fiscalId", style: textStyle),
                  ],
                ),
              );
            }),

            _line("-", textStyle),

            // YEKUN
            pw.Row(
              children: [
                pw.Expanded(flex: 4, child: pw.Text("YEKUN", style: boldStyle)),
                pw.Expanded(
                  flex: 2,
                  child: pw.Text(
                    sumItems.toStringAsFixed(2),
                    textAlign: pw.TextAlign.right,
                    style: boldStyle,
                  ),
                ),
                pw.Expanded(
                  flex: 2,
                  child: pw.Text(
                    sumVat.toStringAsFixed(2),
                    textAlign: pw.TextAlign.right,
                    style: boldStyle,
                  ),
                ),
                pw.Expanded(
                  flex: 3,
                  child: pw.Text(
                    sumTotal.toStringAsFixed(2),
                    textAlign: pw.TextAlign.right,
                    style: boldStyle,
                  ),
                ),
              ],
            ),
            _line("-", textStyle),

            // AŞAĞI HİSSƏ: Vergi aparatı / NKA məlumatları
            pw.Text("NKA-nın modeli: $nkaModel", style: textStyle),
            pw.Text("NKA-nın zavod nömrəsi: $nkaSerial", style: textStyle),
            pw.Text("NMQ-nin qeydiyyat nömrəsi: $nmqRegNo", style: textStyle),
            pw.SizedBox(height: 10),
          ];
        },
      ),
    );

    final pdfBytes = await pdf.save();
    final printers = await Printing.listPrinters();

    Printer? defaultPrinter;
    try {
      defaultPrinter = printers.firstWhere((p) => p.isDefault);
    } catch (_) {
      defaultPrinter = printers.isNotEmpty ? printers.first : null;
    }

    if (defaultPrinter != null) {
      await Printing.directPrintPdf(
        printer: defaultPrinter,
        usePrinterSettings: true,
        format: pageFormat,
        onLayout: (PdfPageFormat format) async => pdfBytes,
      );
    } else {
      await Printing.layoutPdf(
        usePrinterSettings: true,
        format: pageFormat,
        onLayout: (PdfPageFormat format) async => pdfBytes,
      );
    }
  }

  Future<void> _showControlTapeDialog() async {
    if (!mounted) return;

    Map<String, dynamic>? info = lastNbaInfoData;
    if (selectedProvider == "NBA" && info == null) {
      info = await getNbaInfo();
      if (info != null) {
        lastNbaInfoData = info;
      }
    }

    final tapeData = selectedProvider == "NBA" ? await fetchNbaControlTape() : null;
    if (!mounted) return;

    if (selectedProvider == "NBA" && tapeData == null) {
      return;
    }

    final Map<String, dynamic> safeTapeData = tapeData ?? <String, dynamic>{};

    final List tapeList = (safeTapeData["tape"] is List)
    ? (safeTapeData["tape"] as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList()
        : [];

    double sumItems = 0;
    double sumVat = 0;
    double sumTotal = 0;

    for (final item in tapeList) {
    final String type = item["type"]?.toString().toLowerCase().trim() ?? "";
    final double qty = double.tryParse(item["item_count"]?.toString() ?? "0") ?? 0;
    final double vat = double.tryParse(item["total_vat"]?.toString() ?? "0") ?? 0;
    final double total = double.tryParse(item["total_sum"]?.toString() ?? "0") ?? 0;

    if (type != "deposit") {
    sumItems += qty;
    }
    if (type == "money_back" || type == "rollback") {
    sumVat -= vat;
    sumTotal -= total;
    } else {
    sumVat += vat;
    sumTotal += total;
    }
    }

    final DateTime? reportDt = _parseNbaUtc(safeTapeData["createdAtUtc"]) ?? DateTime.now();
    final DateTime? openDt = _parseNbaUtc(safeTapeData["shiftOpenAtUtc"]);
    final DateTime? closeDt = _parseNbaUtc(safeTapeData["shiftCloseAtUtc"]);

    final String tsName = info?["object_name"]?.toString() ?? storeInfo?.name ?? "";
    final String tsAddress = info?["object_address"]?.toString() ?? storeInfo?.address ?? "";
    final String phoneStr = storeInfo?.phone.isNotEmpty == true ? storeInfo!.phone : "012 000 00 00";
    final String voName = info?["company_name"]?.toString() ?? storeInfo?.taxpayerName ?? "";
    final String voen = info?["company_tax_number"]?.toString() ?? storeInfo?.voen ?? "";
    final String objectCode = info?["object_tax_number"]?.toString() ?? storeInfo?.objectCode ?? "";
    final String kassaNo = cashierNo.text.trim().isEmpty ? '001' : cashierNo.text.trim();
    final String cashierDisplay = activeCashierName ?? 'Administrator';

    final String nkaModel = info?["cashregister_model"]?.toString() ?? "";
    final String nkaSerial = info?["cashregister_factory_number"]?.toString() ?? nbaCashRegisterFactoryNumber;
    final String nmqRegNo = info?["cashbox_tax_number"]?.toString() ?? "";

    await showDialog(
    context: context,
    builder: (ctx) {
    return AlertDialog(
    title: Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
    const Text("Nəzarət lenti"),
    IconButton(
    icon: const Icon(Icons.close),
    onPressed: () => Navigator.of(ctx).pop(),
    ),
    ],
    ),
    content: SizedBox(
    width: 440,
    child: SingleChildScrollView(
    child: DefaultTextStyle(
    style: const TextStyle(color: Colors.black, fontSize: 12.5, height: 1.35),
    child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
    // YUXARI HİSSƏ: getInfo obyekt və VÖ məlumatları
    Text("TS adı: $tsName", textAlign: TextAlign.center),
    Text("TS ünvanı: $tsAddress", textAlign: TextAlign.center),
    Text("Telefon nömrəsi: $phoneStr", textAlign: TextAlign.center),
    const SizedBox(height: 8),
    Text("VÖ ADI: $voName", textAlign: TextAlign.center),
    Text("VÖEN: $voen", textAlign: TextAlign.center),
    Text("Obyektin kodu: $objectCode", textAlign: TextAlign.center),
    const SizedBox(height: 12),
    const Text(
    "Nəzarət lenti",
    textAlign: TextAlign.center,
    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
    ),
    const SizedBox(height: 10),

    // KASSA / KASSİR / TARİX / SAAT
    Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
    Text("Kassa nömrəsi: $kassaNo"),
    Text("Tarix: ${_fmtDate(reportDt)}"),
    ],
    ),
    Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
    Text("Kassir: $cashierDisplay"),
    Text("Saat: ${_fmtTime(reportDt)}"),
    ],
    ),
    const Divider(color: Colors.black54),

    // NÖVBƏ MƏLUMATLARI
    Text("Növbə №: ${safeTapeData["shift_number"] ?? ''}"),
    Text("Növbənin açılma vaxtı: ${_fmtDateTime(openDt)}"),
    Text("Növbənin bağlanma vaxtı: ${_fmtDateTime(closeDt)}"),
    Text("Çek sayı: ${safeTapeData["documents_quantity"] ?? tapeList.length}"),
    const Divider(color: Colors.black54),

    // SÜTUN BAŞLIQLARI
    const Row(
    children: [
    Expanded(flex: 4, child: Text("Əməliyyat", style: TextStyle(fontWeight: FontWeight.bold))),
    Expanded(flex: 2, child: Text("Əmtəə sayı", textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.bold))),
    Expanded(flex: 2, child: Text("Cəmi vergi", textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.bold))),
    Expanded(flex: 3, child: Text("Cəmi məbləğ", textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.bold))),
    ],
    ),
    const SizedBox(height: 6),

    // ƏMƏLİYYAT SƏTİRLƏRİ
    ...tapeList.map((tx) {
    final String type = tx["type"]?.toString() ?? "";
    final String label = _nbaTxLabel(type);
    final String num = tx["number"]?.toString() ?? "";
    final bool isDeposit = type.toLowerCase().trim() == "deposit";
    final double qty = double.tryParse(tx["item_count"]?.toString() ?? "0") ?? 0;
    final double vat = double.tryParse(tx["total_vat"]?.toString() ?? "0") ?? 0;
    final double total = double.tryParse(tx["total_sum"]?.toString() ?? "0") ?? 0;
    final DateTime? txDt = _parseNbaUtc(tx["createdAtUtc"]);
    final bool delivered = tx["delivered"] == true;
    final String? fiscalId = tx["parent_document_id"]?.toString() ?? tx["document_id"]?.toString();

    return Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
    Row(
    children: [
    Expanded(
    flex: 4,
    child: Text(
    "$label №$num",
    style: const TextStyle(fontStyle: FontStyle.italic, fontWeight: FontWeight.w600),
    ),
    ),
    Expanded(
    flex: 2,
    child: Text(
    isDeposit ? "-" : qty.toStringAsFixed(2),
    textAlign: TextAlign.right,
    ),
    ),
    Expanded(
    flex: 2,
    child: Text(
    isDeposit ? "-" : vat.toStringAsFixed(2),
    textAlign: TextAlign.right,
    ),
    ),
    Expanded(
    flex: 3,
    child: Text(
    total.toStringAsFixed(2),
    textAlign: TextAlign.right,
    ),
    ),
    ],
    ),
    Text("Tarix: ${_fmtDateTime(txDt)}"),
    Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
    Text("Status: ${delivered ? 'göndərilib' : 'göndərilməyib'}"),
    Text(_fmtDateTime(txDt)),
    ],
    ),
    if (fiscalId != null && fiscalId.isNotEmpty)
    Text("Fiskal ID: $fiscalId"),
    ],
    ),
    );
    }),

    const Divider(color: Colors.black54),

    // YEKUN
    Row(
    children: [
    const Expanded(flex: 4, child: Text("YEKUN", style: TextStyle(fontWeight: FontWeight.bold))),
    Expanded(flex: 2, child: Text(sumItems.toStringAsFixed(2), textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.bold))),
    Expanded(flex: 2, child: Text(sumVat.toStringAsFixed(2), textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.bold))),
    Expanded(flex: 3, child: Text(sumTotal.toStringAsFixed(2), textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.bold))),
    ],
    ),
    const Divider(color: Colors.black54),

    // AŞAĞI HİSSƏ: Vergi aparatı / NKA məlumatları
    Text("NKA-nın modeli: $nkaModel"),
    Text("NKA-nın zavod nömrəsi: $nkaSerial"),
    Text("NMQ-nin qeydiyyat nömrəsi: $nmqRegNo"),
    ],
    ),
    ),
    ),
    ),
    actions: [
    TextButton.icon(
    onPressed: () async {
    await _printControlTapePdf(
    tapeData: safeTapeData,
    tapeList: tapeList,
    sumItems: sumItems,
    sumVat: sumVat,
    sumTotal: sumTotal,
    reportDt: reportDt,
    openDt: openDt,
    closeDt: closeDt,
    tsName: tsName,
    tsAddress: tsAddress,
    phoneStr: phoneStr,
    voName: voName,
    voen: voen,
    objectCode: objectCode,
    kassaNo: kassaNo,
    cashierDisplay: cashierDisplay,
    nkaModel: nkaModel,
    nkaSerial: nkaSerial,
    nmqRegNo: nmqRegNo,
    );
    },
    icon: const Icon(Icons.picture_as_pdf),
    label: const Text("PDF / Çap"),
    ),
    TextButton(
    onPressed: () => Navigator.of(ctx).pop(),
    child: const Text("Bağla"),
    ),
    ],
    );
    },
    );
  }
// 3. X-Report Dialoqu
  Future<void> _showXReportDialog() async {
    DateTime start = DateTime.now();
    DateTime end = DateTime.now();

    await showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDState) => AlertDialog(
          title: const Text("X-Hesabat"),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text("Başlanğıc: ${start.toString().split(' ')[0]}"),
                trailing: const Icon(Icons.calendar_today),
                onTap: () async {
                  final d = await showDatePicker(context: context, initialDate: start, firstDate: DateTime(2024), lastDate: DateTime(2030));
                  if (d != null) setDState(() => start = d);
                },
              ),
              ListTile(
                title: Text("Son: ${end.toString().split(' ')[0]}"),
                trailing: const Icon(Icons.calendar_today),
                onTap: () async {
                  final d = await showDatePicker(context: context, initialDate: end, firstDate: DateTime(2024), lastDate: DateTime(2030));
                  if (d != null) setDState(() => end = d);
                },
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text("Ləğv et")),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(context);
                _sendXReport(start, end);
              },
              child: const Text("Təsdiqlə"),
            ),
          ],
        ),
      ),
    );
  }

// X-Report sorğusu
  double _nbaCalcVatFromGross(dynamic rawList) {
    if (rawList is! List) return 0.0;
    double vatSum = 0.0;
    for (final entry in rawList) {
      if (entry is Map) {
        final double amount = double.tryParse(entry['vatSum']?.toString() ?? '0') ?? 0.0;
        final double percent = double.tryParse(entry['vatPercent']?.toString() ?? '0') ?? 0.0;
        if (percent > 0 && amount > 0) {
          // Vergi daxil məbləğdən vergi məbləğini çıxarır: məbləğ - (məbləğ / (1 + %/100))
          vatSum += amount - (amount / (1.0 + (percent / 100.0)));
        }
      }
    }
    return double.parse(vatSum.toStringAsFixed(2));
  }


  Future<void> _printXReport(
      Map<String, dynamic> res, {
        DateTime? startDate,
        DateTime? endDate,
      }) async {
    storeInfo ??= await loadStoreInfo();
    final bool isNba = selectedProvider == "NBA";

    Map<String, dynamic>? info = lastNbaInfoData;
    if (isNba && info == null) {
      info = await getNbaInfo();
      if (info != null) {
        lastNbaInfoData = info;
      }
    }

    final Map<String, dynamic> data = (res['data'] is Map)
        ? Map<String, dynamic>.from(res['data'] as Map)
        : <String, dynamic>{};

    Map<String, dynamic> cur = <String, dynamic>{};
    if (isNba && data['currencies'] is List && (data['currencies'] as List).isNotEmpty) {
      final currencies = (data['currencies'] as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      cur = currencies.firstWhere(
            (c) => (c['currency']?.toString().toUpperCase() ?? '') == 'AZN',
        orElse: () => currencies.first,
      );
    }

    final font = cachedRegularFont ?? await PdfGoogleFonts.notoSansRegular();
    final boldFont = cachedBoldFont ?? await PdfGoogleFonts.notoSansBold();

    final pdf = pw.Document();
    final textStyle = pw.TextStyle(font: font, fontSize: 6.8);
    final boldStyle = pw.TextStyle(font: boldFont, fontSize: 7.5);
    final sectionStyle = pw.TextStyle(font: boldFont, fontSize: 7.2);

    double _d(dynamic v) => double.tryParse(v?.toString() ?? '0') ?? 0.0;
    int _i(dynamic v) => int.tryParse(v?.toString() ?? '0') ?? 0;
    String _f2(double v) => v.toStringAsFixed(2);

    final DateTime? openDt = _parseNbaUtc(data['shiftOpenAtUtc']) ?? startDate;
    final DateTime? reportDt = _parseNbaUtc(data['createdAtUtc']) ?? endDate ?? DateTime.now();

    final String headerDate = _fmtDate(reportDt);
    final String headerTime = _fmtTime(reportDt);
    final String shiftOpenStr = _fmtDateTime(openDt);
    final String reportTimeStr = _fmtDateTime(reportDt);

    final String tsName = info?['object_name']?.toString().trim() ?? storeInfo?.name.trim() ?? "";
    final String tsAddress = info?['object_address']?.toString().trim() ?? storeInfo?.address.trim() ?? "";
    final String phoneStr = (storeInfo?.phone.trim().isNotEmpty == true) ? storeInfo!.phone.trim() : "012 000 00 00";
    final String voName = info?['company_name']?.toString().trim() ?? storeInfo?.taxpayerName.trim() ?? "";
    final String voen = info?['company_tax_number']?.toString().trim() ?? storeInfo?.voen.trim() ?? "";
    final String objectCode = info?['object_tax_number']?.toString().trim() ?? storeInfo?.objectCode.trim() ?? "";
    final String shopCode = info?['cashbox_tax_number']?.toString().trim().isNotEmpty == true
        ? info!['cashbox_tax_number'].toString().trim()
        : (cashierNo.text.trim().isNotEmpty ? cashierNo.text.trim() : "001");
    final String kassaNo = cashierNo.text.trim().isNotEmpty ? cashierNo.text.trim() : "001";
    final String cashierDisplay = activeCashierName?.trim().isNotEmpty == true
        ? activeCashierName!.trim()
        : "Administrator";

    final int firstDocNo = _i(data['firstDocNumber']);
    final int lastDocNo = _i(data['lastDocNumber']);
    final int unsentDocCount = _i(data['docCountToSend']);
    final String reportNo = data['reportNumber']?.toString() ?? "";

    // Satış
    final int saleCount = isNba ? _i(cur['saleCount']) : _i(data['saleCount']);
    final double saleSum = isNba ? _d(cur['saleSum']) : _d(data['saleTotal']);
    final double saleCash = isNba ? _d(cur['saleCashSum']) : _d(data['saleCashTotal']);
    final double saleCashless = isNba ? _d(cur['saleCashlessSum']) : _d(data['saleCashlessTotal']);
    final double saleBonus = isNba ? _d(cur['saleBonusSum']) : _d(data['saleBonusTotal']);
    final double salePrepay = isNba ? _d(cur['salePrepaymentSum']) : 0.0;
    final double saleCredit = isNba ? _d(cur['saleCreditSum']) : 0.0;
    final double saleVat = isNba ? _nbaCalcVatFromGross(cur['saleVatAmounts']) : _d(data['saleVatTotal']);

    // Geri qaytarma
    final int returnCount = isNba ? _i(cur['moneyBackCount']) : _i(data['saleReturnCount']);
    final double returnSum = isNba ? _d(cur['moneyBackSum']) : _d(data['saleReturnTotal']);
    final double returnCash = isNba ? _d(cur['moneyBackCashSum']) : _d(data['saleReturnCashTotal']);
    final double returnCashless = isNba ? _d(cur['moneyBackCashlessSum']) : _d(data['saleReturnCashlessTotal']);
    final double returnBonus = isNba ? _d(cur['moneyBackBonusSum']) : 0.0;
    final double returnPrepay = isNba ? _d(cur['moneyBackPrepaymentSum']) : 0.0;
    final double returnCredit = isNba ? _d(cur['moneyBackCreditSum']) : 0.0;
    final double returnVat = isNba ? _nbaCalcVatFromGross(cur['moneyBackVatAmounts']) : 0.0;

    // Ləğv etmə
    final int rollbackCount = isNba ? _i(cur['rollbackCount']) : 0;
    final double rollbackSum = isNba ? _d(cur['rollbackSum']) : 0.0;
    final double rollbackCash = isNba ? _d(cur['rollbackCashSum']) : 0.0;
    final double rollbackCashless = isNba ? _d(cur['rollbackCashlessSum']) : 0.0;
    final double rollbackBonus = isNba ? _d(cur['rollbackBonusSum']) : 0.0;
    final double rollbackPrepay = isNba ? _d(cur['rollbackPrepaymentSum']) : 0.0;
    final double rollbackCredit = isNba ? _d(cur['rollbackCreditSum']) : 0.0;
    final double rollbackVat = isNba ? _nbaCalcVatFromGross(cur['rollbackVatAmounts']) : 0.0;

    // Mədaxil və məxaric
    final int depositCount = isNba ? _i(cur['depositCount']) : 0;
    final double depositSum = isNba ? _d(cur['depositSum']) : _d(data['cashInTotal']);
    final int withdrawCount = isNba ? _i(cur['withdrawCount']) : 0;
    final double withdrawSum = isNba ? _d(cur['withdrawSum']) : _d(data['cashOutTotal']);

    // Korreksiya
    final int correctionCount = isNba ? _i(cur['correctionCount']) : 0;
    final double correctionSum = isNba ? _d(cur['correctionSum']) : 0.0;
    final double correctionCash = isNba ? _d(cur['correctionCashSum']) : 0.0;
    final double correctionCashless = isNba ? _d(cur['correctionCashlessSum']) : 0.0;
    final double correctionBonus = isNba ? _d(cur['correctionBonusSum']) : 0.0;
    final double correctionPrepay = isNba ? _d(cur['correctionPrepaymentSum']) : 0.0;
    final double correctionCredit = isNba ? _d(cur['correctionCreditSum']) : 0.0;
    final double correctionVat = isNba ? _nbaCalcVatFromGross(cur['correctionVatAmounts']) : 0.0;

    // Avans (beh) ödənişi
    final int prepayCount = isNba ? _i(cur['prepayCount']) : 0;
    final double prepaySum = isNba ? _d(cur['prepaySum']) : 0.0;
    final double prepayCash = isNba ? _d(cur['prepayCashSum']) : 0.0;
    final double prepayCashless = isNba ? _d(cur['prepayCashlessSum']) : 0.0;
    final double prepayBonus = isNba ? _d(cur['prepayBonusSum']) : 0.0;
    final double prepayPrepay = isNba ? _d(cur['prepayPrepaymentSum']) : 0.0;
    final double prepayCredit = isNba ? _d(cur['prepayCreditSum']) : 0.0;
    final double prepayVat = isNba ? _nbaCalcVatFromGross(cur['prepayVatAmounts']) : 0.0;

    // Nisyə (kredit) ödənişi
    final int creditCount = isNba ? _i(cur['creditpayCount']) : 0;
    final double creditSum = isNba ? _d(cur['creditpaySum']) : 0.0;
    final double creditCash = isNba ? _d(cur['creditpayCashSum']) : 0.0;
    final double creditCashless = isNba ? _d(cur['creditpayCashlessSum']) : 0.0;
    final double creditBonus = isNba ? _d(cur['creditpayBonusSum']) : 0.0;
    final double creditPrepay = isNba ? _d(cur['creditpayPrepaymentSum']) : 0.0;
    final double creditCredit = isNba ? _d(cur['creditpayCreditSum']) : 0.0;
    final double creditVat = isNba ? _nbaCalcVatFromGross(cur['creditpayVatAmounts']) : 0.0;

    final double turnoverSum = double.parse(
      ((saleSum + prepaySum + creditSum + correctionSum + depositSum) -
          (returnSum + rollbackSum + withdrawSum))
          .toStringAsFixed(2),
    );
    final double turnoverVat = double.parse(
      ((saleVat + prepayVat + creditVat + correctionVat) - (returnVat + rollbackVat))
          .toStringAsFixed(2),
    );

    final String nkaModel = info?['cashregister_model']?.toString().trim() ?? "";
    final String nkaSerial = info?['cashregister_factory_number']?.toString().trim() ??
        nbaCashRegisterFactoryNumber;
    final String nmqRegNo = info?['cashbox_tax_number']?.toString().trim() ?? "";

    // Sağ sütunun kəsilməməsi üçün sabit enli sağ sahə və sol mətnin bükülməsi
    pw.Widget _lr(String left, String right, pw.TextStyle st) {
      return pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 0.6),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              child: pw.Text(left, style: st, softWrap: true),
            ),
            pw.SizedBox(width: 4),
            pw.Text(right, style: st, textAlign: pw.TextAlign.right),
          ],
        ),
      );
    }

    pw.Widget _dashLine() {
      return pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 3),
        child: pw.Container(
          height: 0.6,
          color: PdfColors.grey700,
        ),
      );
    }

    pw.Widget _blockWithPayments({
      required String title,
      required String countLabel,
      required int count,
      required String sumLabel,
      required double sum,
      required double cash,
      required double cashless,
      required double bonus,
      required double prepay,
      required double credit,
      required double vat,
    }) {
      return pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          pw.SizedBox(height: 4),
          pw.Center(child: pw.Text(title, style: sectionStyle)),
          pw.SizedBox(height: 2),
          _lr(countLabel, "$count", textStyle),
          _lr(sumLabel, _f2(sum), boldStyle),
          _lr("*Nağd:", _f2(cash), textStyle),
          _lr("*Nağdsız:", _f2(cashless), textStyle),
          _lr("*Bonus:", _f2(bonus), textStyle),
          _lr("- Avans (beh) məbləği:", _f2(prepay), textStyle),
          _lr("- Nisyə (kredit) alınmış məbləği:", _f2(credit), textStyle),
          _lr("Vergi məbləğinin cəmi:", _f2(vat), textStyle),
        ],
      );
    }

    // Printer lentiniz 58mm-dirsə 58.0, 80mm-dirsə 72.0 / 80.0 qoyun
    const double paperWidthMm = 72.0;
    final PdfPageFormat pageFormat = PdfPageFormat(
      paperWidthMm * PdfPageFormat.mm,
      297 * PdfPageFormat.mm,
      marginLeft: 3 * PdfPageFormat.mm,
      marginRight: 3 * PdfPageFormat.mm,
      marginTop: 3 * PdfPageFormat.mm,
      marginBottom: 8 * PdfPageFormat.mm,
    );

    pdf.addPage(
      pw.MultiPage(
        pageFormat: pageFormat,
        build: (context) {
          return [
            pw.Text("TS adı: $tsName", textAlign: pw.TextAlign.center, style: textStyle),
            pw.Text("TS ünvanı: $tsAddress", textAlign: pw.TextAlign.center, style: textStyle),
            pw.Text("Telefon nömrəsi: $phoneStr", textAlign: pw.TextAlign.center, style: textStyle),
            pw.SizedBox(height: 4),
            pw.Text("VÖ ADI: $voName", textAlign: pw.TextAlign.center, style: textStyle),
            pw.Text("VÖEN: $voen", textAlign: pw.TextAlign.center, style: textStyle),
            pw.Text("Obyektin kodu: $objectCode", textAlign: pw.TextAlign.center, style: textStyle),
            pw.SizedBox(height: 6),

            pw.Text("X-hesabat", textAlign: pw.TextAlign.center, style: boldStyle),
            pw.Text("Çek nömrəsi № $reportNo", textAlign: pw.TextAlign.center, style: textStyle),
            pw.SizedBox(height: 6),

            _lr("Mağaza: $shopCode", "Tarix: $headerDate", textStyle),
            _lr("Kassa nömrəsi: $kassaNo", "Saat: $headerTime", textStyle),
            _lr("Kassir: $cashierDisplay", "", textStyle),
            _dashLine(),

            _lr("Növbənin açılma vaxtı:", shiftOpenStr, textStyle),
            _lr("Hesabatın alınma vaxtı:", reportTimeStr, textStyle),
            pw.SizedBox(height: 3),

            pw.Center(child: pw.Text("KASSA ÇEKLƏRİ", style: sectionStyle)),
            _lr("Birinci kassa çekinin №:", "$firstDocNo", textStyle),
            _lr("Sonuncu kassa çekinin №:", "$lastDocNo", textStyle),
            pw.SizedBox(height: 4),

            _lr("Dövriyyə:", _f2(turnoverSum), boldStyle),
            _lr("Dövriyyə üzrə vergi:", _f2(turnoverVat), textStyle),

            _blockWithPayments(
              title: "SATIŞ",
              countLabel: "Satış çeklərinin sayı:",
              count: saleCount,
              sumLabel: "Satış məbləğinin cəmi:",
              sum: saleSum,
              cash: saleCash,
              cashless: saleCashless,
              bonus: saleBonus,
              prepay: salePrepay,
              credit: saleCredit,
              vat: saleVat,
            ),

            _blockWithPayments(
              title: "GERİ QAYTARMA",
              countLabel: "Geri qaytarma çeklərinin sayı:",
              count: returnCount,
              sumLabel: "Geri qaytarma məbləğinin cəmi:",
              sum: returnSum,
              cash: returnCash,
              cashless: returnCashless,
              bonus: returnBonus,
              prepay: returnPrepay,
              credit: returnCredit,
              vat: returnVat,
            ),

            _blockWithPayments(
              title: "LƏĞV ETMƏ",
              countLabel: "Ləğv etmə çeklərinin sayı:",
              count: rollbackCount,
              sumLabel: "Ləğv etmə məbləğinin cəmi:",
              sum: rollbackSum,
              cash: rollbackCash,
              cashless: rollbackCashless,
              bonus: rollbackBonus,
              prepay: rollbackPrepay,
              credit: rollbackCredit,
              vat: rollbackVat,
            ),

            pw.SizedBox(height: 4),
            pw.Center(child: pw.Text("MƏDAXİL", style: sectionStyle)),
            _lr("Mədaxil çeklərinin sayı:", "$depositCount", textStyle),
            _lr("Mədaxil məbləğinin cəmi:", _f2(depositSum), textStyle),

            pw.SizedBox(height: 4),
            pw.Center(child: pw.Text("MƏXARİC", style: sectionStyle)),
            _lr("Məxaric çeklərinin sayı:", "$withdrawCount", textStyle),
            _lr("Məxaric məbləğinin cəmi:", _f2(withdrawSum), textStyle),

            _blockWithPayments(
              title: "KORREKSİYA",
              countLabel: "Korreksiya çeklərinin sayı:",
              count: correctionCount,
              sumLabel: "Korreksiya məbləğinin cəmi:",
              sum: correctionSum,
              cash: correctionCash,
              cashless: correctionCashless,
              bonus: correctionBonus,
              prepay: correctionPrepay,
              credit: correctionCredit,
              vat: correctionVat,
            ),

            _blockWithPayments(
              title: "AVANS (BEH) ÖDƏNİŞİ",
              countLabel: "Avans (beh) ödənişi çeklərinin sayı:",
              count: prepayCount,
              sumLabel: "Avans (beh) ödənişi məbləğinin cəmi:",
              sum: prepaySum,
              cash: prepayCash,
              cashless: prepayCashless,
              bonus: prepayBonus,
              prepay: prepayPrepay,
              credit: prepayCredit,
              vat: prepayVat,
            ),

            _blockWithPayments(
              title: "NİSYƏ (KREDİT) ÖDƏNİŞİ",
              countLabel: "Nisyə (kredit) ödənişi çeklərinin sayı:",
              count: creditCount,
              sumLabel: "Nisyə (kredit) ödənişi məbləğinin cəmi:",
              sum: creditSum,
              cash: creditCash,
              cashless: creditCashless,
              bonus: creditBonus,
              prepay: creditPrepay,
              credit: creditCredit,
              vat: creditVat,
            ),

            _dashLine(),
            pw.Text("DVX-ya göndərilməyən çeklərin sayı: $unsentDocCount", style: textStyle),
            pw.Text("NKA-nın modeli: $nkaModel", style: textStyle),
            pw.Text("NKA-nın zavod nömrəsi: $nkaSerial", style: textStyle),
            pw.Text("NMQ-nin qeydiyyat nömrəsi: $nmqRegNo", style: textStyle),
            pw.SizedBox(height: 12),
          ];
        },
      ),
    );

    final pdfBytes = await pdf.save();
    final printers = await Printing.listPrinters();

    Printer? defaultPrinter;
    try {
      defaultPrinter = printers.firstWhere((p) => p.isDefault);
    } catch (_) {
      defaultPrinter = printers.isNotEmpty ? printers.first : null;
    }

    if (defaultPrinter != null) {
      await Printing.directPrintPdf(
        printer: defaultPrinter,
        usePrinterSettings: true,
        format: pageFormat,
        onLayout: (PdfPageFormat format) async => pdfBytes,
      );
    } else {
      await Printing.layoutPdf(
        usePrinterSettings: true,
        format: pageFormat,
        onLayout: (PdfPageFormat format) async => pdfBytes,
      );
    }
  }


  Future<void> _sendXReport(DateTime start, DateTime end) async {
    if (selectedProvider == "NBA") {
      if (!mounted) return;
      setState(() => isLoading = true);

      try {
        String token = _nbaAccessToken?.trim() ?? "";
        if (token.isEmpty) {
          token = (await loginAndGetToken())?.trim() ?? "";
        }
        if (token.isEmpty) {
          if (mounted) {
            _showError("NBA access_token alınmadı, X-Hesabat alına bilmədi!");
          }
          return;
        }

        if (lastNbaInfoData == null) {
          final info = await getNbaInfo();
          if (info != null) {
            lastNbaInfoData = info;
          }
        }

        final res = await sendRequest(
          "xReport",
          extraData: {"access_token": token},
        );

        if (!mounted || res == null) return;

        final String code = res["code"]?.toString().trim() ?? "";
        if (code == "0" && res["data"] is Map) {
          if (mounted) _showSuccess("X-Hesabat alındı, çap edilir...");
          debugPrint("TERMINAL RESPONSE: ${jsonEncode(res)}");
          await _printXReport(res, startDate: start, endDate: end);
        } else {
          final String errMsg =
          res["message"]?.toString().trim().isNotEmpty == true
              ? res["message"].toString()
              : "getXReport xətası (code: $code)";
          await _logError("Terminal Xətası: $errMsg - ${jsonEncode(res)}");
          if (mounted) _showError("Terminal Xətası: $errMsg");
        }
      } catch (e) {
        if (mounted) _showError("Bağlantı xətası: $e");
      } finally {
        if (mounted) setState(() => isLoading = false);
      }
      return;
    }

    Map<String, dynamic> data = {
      "startDate": start.toIso8601String().split('T')[0],
      "endDate": end.toIso8601String().split('T')[0],
    };
    await _sendTerminalCommand(
      "getPeriodicZReport",
      "X-Hesabat çap edilir...",
      extraData: data,
    );
  }

  Future<void> _logError(String message) async {
    try {
      final directory = await getApplicationDocumentsDirectory();
      final String dateSuffix = DateFormat('yyyy_MM_dd').format(DateTime.now());
      final file = File('${directory.path}/Logs/sales_error_$dateSuffix.txt');
      await file.writeAsString("[${DateTime.now().toIso8601String()}] $message\n", mode: FileMode.append, flush: true);
    } catch (e) {
      debugPrint("Loq yazma xətası: $e");
    }
  }
  Future<void> _sendTerminalCommand(
      String operation,
      String successMsg, {
        Map<String, dynamic>? extraData,
      }) async {
    if (!mounted) return;
    setState(() => isLoading = true);
    try {
      String uname = username.text.trim();
      String pword = password.text.trim();

      Map<String, dynamic> body = {
        "operation": operation,
        "username": uname,
        "password": pword,
        "data": extraData ?? {},
      };

      final response = await http
          .post(
        Uri.parse("http://${terminalIp.text.trim()}:${terminalPort.text.trim()}"),
        headers: {"Content-Type": "application/json"},
        body: jsonEncode(body),
      )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final res = jsonDecode(utf8.decode(response.bodyBytes));
        if (res['code'] == "0" || res['code'] == 0) {
          if (mounted) _showSuccess(successMsg);
          debugPrint("TERMINAL RESPONSE: ${response.body}");
          if (operation == "getPeriodicZReport") {
            await _printXReport(res);
          }
        } else {
          try {
            final directory = await getApplicationDocumentsDirectory();
            final String jsonLine =
                "${jsonEncode("Terminal Xətası: ${res['message']} - ${response.body}")}\n";
            final String dateSuffix = DateFormat('yyyy_MM_dd').format(DateTime.now());
            final fileRecovery = File('${directory.path}/Logs/sales_error_$dateSuffix.txt');
            await fileRecovery.parent.create(recursive: true);
            await fileRecovery.writeAsString(jsonLine, mode: FileMode.append, flush: true);
          } catch (e) {
            debugPrint("Terminal Xətası: ${res['message']}");
          }
          if (mounted) _showError("Terminal Xətası: ${res['message']}");
        }
      } else {
        if (mounted) _showError("Server xətası: ${response.statusCode}");
      }
    } catch (e) {
      if (mounted) _showError("Bağlantı xətası: $e");
    } finally {
      if (mounted) setState(() => isLoading = false);
    }
  }

  double _sumVatList(dynamic rawList) {
    if (rawList is! List) return 0.0;
    double sum = 0.0;
    for (final entry in rawList) {
      if (entry is Map) {
        sum += double.tryParse(entry['vatSum']?.toString() ?? '0') ?? 0.0;
      }
    }
    return sum;
  }



  pw.Widget _row(String title, dynamic value, pw.TextStyle style) {
    return pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(title, style: style),
        pw.Text(
          (value is num) ? value.toStringAsFixed(2) : value.toString(),
          style: style,
        ),
      ],
    );
  }

  void _showResponseDialog(dynamic res) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Terminal Cavabı"),
        content: SingleChildScrollView(
          child: Text(
            const JsonEncoder.withIndent('  ').convert(res),
            style: const TextStyle(fontSize: 12),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("Bağla"),
          ),
        ],
      ),
    );
  }

// Təsdiqləmə pəncərəsi köməkçisi
  Future<bool> _showConfirm(String text) async {
    return await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(text),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text("Xeyr")),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text("Bəli")),
        ],
      ),
    ) ?? false;
  }
  void _showError(String msg) {
    // Əvvəlki mesajı dərhal sil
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
    // Əvvəlki mesajı dərhal sil
    messengerKey.currentState?.removeCurrentSnackBar();

    messengerKey.currentState?.showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: Colors.green,
        duration: const Duration(milliseconds: 800), // Uğur mesajı daha tez itsin
      ),
    );
  }



  @override
  Widget build(BuildContext context) {
    int safeIndex = selectedIndex;
    if (safeIndex >= pages.length) {
      safeIndex = pages.length - 1;
    }
    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            key: ValueKey("rail_${isAdmin}"),
            selectedIndex: safeIndex,
            labelType: NavigationRailLabelType.all,
            minWidth: 80,
            onDestinationSelected: (index) {
              setState(() => selectedIndex = index);
            },
            destinations: [
              const NavigationRailDestination(
                icon: Icon(Icons.point_of_sale_outlined),
                label: Text("Satış"),
              ),
              if (isAdmin)
                const NavigationRailDestination(
                  icon: Icon(Icons.bar_chart_outlined),
                  label: Text("Günlük satış"),
                ),
              const NavigationRailDestination(
                icon: Icon(Icons.settings_outlined),
                label: Text("Ayarlar"),
              ),
            ],
            trailing: Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (selectedProvider != "Seçilməyib") ...[
                    _railActionBtn(Icons.play_arrow, "Növbəni\nAç", Colors.green, _openShift),
                    _railActionBtn(Icons.stop, "Növbəni\nBağla", Colors.red, _closeShift),
                    if (isAdmin)
                      _railActionBtn(Icons.receipt_long, "X\nHesabat", Colors.blueGrey, _showXReportDialog),
                    if (isAdmin)
                      _railActionBtn(Icons.receipt,"Nəzarət\nLenti", Colors.green, _showControlTapeDialog,
                      ),
                    const SizedBox(height: 10),
                  ],
                ],
              ),
            ),
          ),
          VerticalDivider(width: 1.w),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              // 🔥 Burada 'pages' artıq yuxarıda təyin edildiyi üçün 'Undefined' olmayacaq
              child: pages[safeIndex],
            ),
          ),
        ],
      ),
    );
  }

  String nbaCashRegisterFactoryNumber = "";
  Future<Map<String, dynamic>?> sendRequest(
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

      final url = Uri.parse("http://$ip:$port");

      final Map<String, dynamic> payloadData = {
        ...?extraData,
      };

      final Object requestBody;

      if (selectedProvider == "NBA" && method == "getInfo") {
        requestBody = {
          "parameters": {},
          "operationId": "getInfo",
          "version": 1,
        };
      } else if (selectedProvider == "NBA" && method == "login") {
        final String pinValue =
        (payloadData["pin"]?.toString().trim().isNotEmpty == true)
            ? payloadData["pin"].toString().trim()
            : password.text.trim();

        final String factoryNumber =
        (payloadData["cashregister_factory_number"]?.toString().trim().isNotEmpty == true)
            ? payloadData["cashregister_factory_number"].toString().trim()
            : nbaCashRegisterFactoryNumber.trim();

        requestBody = {
          "parameters": {
            "pin": pinValue,
            "role": "user",
            "cashregister_factory_number": factoryNumber,
          },
          "operationId": "toLogin",
          "version": 1,
        };
      } else if (selectedProvider == "NBA" && method == "logout") {
        final String tokenValue =
        (payloadData["access_token"]?.toString().trim().isNotEmpty == true)
            ? payloadData["access_token"].toString().trim()
            : (_nbaAccessToken?.trim() ?? "");

        requestBody = {
          "parameters": {
            "access_token": tokenValue,
          },
          "operationId": "toLogout",
          "version": 1,
        };

      } else if (selectedProvider == "NBA" && method == "controlTape") {
        final String tokenValue =
        (payloadData["access_token"]?.toString().trim().isNotEmpty == true)
            ? payloadData["access_token"].toString().trim()
            : (_nbaAccessToken?.trim() ?? "");

        requestBody = {
          "parameters": {
            "access_token": tokenValue,
          },
          "operationId": "getControlTape",
          "version": 1,
        };
      } else if (selectedProvider == "NBA" && method == "openShift") {
        final String tokenValue =
        (payloadData["access_token"]?.toString().trim().isNotEmpty == true)
            ? payloadData["access_token"].toString().trim()
            : (_nbaAccessToken?.trim() ?? "");

        requestBody = {
          "parameters": {
            "access_token": tokenValue,
          },
          "operationId": "openShift",
          "version": 1,
        };
      } else if (selectedProvider == "NBA" && method == "closeShift") {
        final String tokenValue =
        (payloadData["access_token"]?.toString().trim().isNotEmpty == true)
            ? payloadData["access_token"].toString().trim()
            : (_nbaAccessToken?.trim() ?? "");

        requestBody = {
          "parameters": {
            "access_token": tokenValue,
          },
          "operationId": "closeShift",
          "version": 1,
        };
        // sendRequest() daxilində selectedProvider == "NBA" blokunda:
      } else if (selectedProvider == "NBA" &&
          (method == "shiftStatus" || method == "getShiftStatus")) {
        final String tokenValue =
        (payloadData["access_token"]?.toString().trim().isNotEmpty == true)
            ? payloadData["access_token"].toString().trim()
            : (_nbaAccessToken?.trim() ?? "");

        requestBody = {
          "parameters": {
            "access_token": tokenValue,
          },
          "operationId": "getShiftStatus",
          "version": 1,
        };
      } else if (selectedProvider == "NBA" && method == "xReport") {
        final String tokenValue =
        (payloadData["access_token"]?.toString().trim().isNotEmpty == true)
            ? payloadData["access_token"].toString().trim()
            : (_nbaAccessToken?.trim() ?? "");

        requestBody = {
          "parameters": {
            "access_token": tokenValue,
          },
          "operationId": "getXReport",
          "version": 1,
        };
      }

      else {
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

  String? nbaLastOnlineTime;

  Future<Map<String, dynamic>?> getNbaInfo() async {
    try {
      final res = await sendRequest("getInfo");

      if (res == null) return null;

      final String code = res["code"]?.toString().trim() ?? "";
      final dynamic dataObj = res["data"];

      if (code == "0" && dataObj is Map) {
        final factoryNum =
            dataObj["cashregister_factory_number"]?.toString().trim() ?? "";
        if (factoryNum.isNotEmpty) {
          nbaCashRegisterFactoryNumber = factoryNum;
        }

        final lastOnline = dataObj["last_online_time"]?.toString().trim();
        nbaLastOnlineTime = lastOnline;

        // Kassa offline müddətini yoxla (7 gün limitinə xəbərdarlıq)
        if (lastOnline != null && lastOnline.isNotEmpty) {
          final parsed = DateTime.tryParse(lastOnline);
          if (parsed != null) {
            final diffDays = DateTime.now().toUtc().difference(parsed.toUtc()).inDays;
            if (diffDays >= 1 && mounted) {
              _showError(
                "Kassa $diffDays gündür onlayn olmayıb! (7 gündən sonra bloklana bilər)",
              );
            }
          }
        }

        return Map<String, dynamic>.from(dataObj);
      } else {
        final errMsg = res["message"]?.toString().trim().isNotEmpty == true
            ? res["message"].toString()
            : "getInfo xətası (code: $code)";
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

  Future<String?> loginAndGetToken() async {
    try {
      final Map<String, dynamic> payload = {
        "username": username.text.trim(),
        "password": password.text.trim(),
      };


      final res = await sendRequest("login", extraData: payload);


      if (res == null) {
        if (mounted) {
          _showError("NBA terminaldan cavab alınmadı (bağlantı və ya parametr xətası).");
        }
        return null;
      }

      final String code = res["code"]?.toString().trim() ?? "";
      final dynamic dataObj = res["data"];

      final String? token = (res["access_token"]?.toString().isNotEmpty == true
          ? res["access_token"]?.toString()
          : null) ??
          (dataObj is Map
              ? dataObj["access_token"]?.toString()
              : null);

      if (code == "0") {
        if (token != null && token.isNotEmpty) {
          _nbaAccessToken = token;
          return token;
        } else {
          if (mounted) {
            _showError("Login uğurlu göründü, amma access_token boş gəldi.");
          }
          return null;
        }
      } else {
        final String errMsg = res["message"]?.toString().trim().isNotEmpty == true
            ? res["message"].toString()
            : "Login xətası (code: $code)";
        if (mounted) {
          _showError(errMsg);
        }
        return null;
      }
    } catch (e, stack) {
      debugPrint("❌ loginAndGetToken xətası: $e");
      debugPrint("$stack");
      if (mounted) {
        _showError("Token alınarkən xəta baş verdi: $e");
      }
      return null;
    }
  }

}



Widget _railActionBtn(IconData icon, String label, Color color, VoidCallback onTap) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
        decoration: BoxDecoration(
          color: color.withOpacity(0.12),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withOpacity(0.3), width: 1),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 24),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                color: color,
                fontWeight: FontWeight.bold,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    ),
  );
}



//MAIN PAGE SONU


// --- SALES PAGE ---


class SalesPage extends StatefulWidget {


  final Function(Cashier) onLogin;
  final VoidCallback onGoSettings;

  const SalesPage({
    super.key,
    required this.onLogin,
    required this.onGoSettings,
  });


  @override
  State<SalesPage> createState() => _SalesPageState();
}




class Cashier {
  final String idn;
  final String name;
  final String kod;
  final int admin; // 🔥 Bu sətiri əlavə edin
  final int endirim;

  Cashier({
    required this.idn,
    required this.name,
    required this.kod,
    required this.admin, // 🔥 Bura da əlavə edin
    required this.endirim,
  });

  factory Cashier.fromJson(Map<String, dynamic> json) {
    return Cashier(
      idn: json['idn'],
      name: json['name'] ?? "",
      kod: json['kod']?.toString() ?? "",
      admin: json['admin'] ?? 0, // 🔥 API-dən gələn admin dəyərini oxuyuruq
      endirim: json['endirim'] ?? 0,
    );
  }
}


final cashidn = TextEditingController();


class _SalesPageState extends State<SalesPage> with TickerProviderStateMixin {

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


  bool _isDialogOpen = false;

  double globalDiscountPercent = 0.0;

  final FocusNode _pageFocusNode = FocusNode();

  final barcodeController = TextEditingController();
  final FocusNode barcodeFocusNode = FocusNode();
  final bonusCardController = TextEditingController();
  final searchController = TextEditingController();

  final pluSearchController = TextEditingController();
  final nagdController = TextEditingController();
  final kartController = TextEditingController();

  final ScrollController _scrollController = ScrollController();
  String? lastAddedBarcode;
  bool isProcessingSale = false;
  bool hasDiscountCard = false;
  bool _isCashierDialogOpen = false;

  int selectedCartIndex = -1;
  final TextEditingController bonusPaymentController = TextEditingController(text: "0.00");
  // final bonusController = TextEditingController();
  double customerBonusBalance = 0.0;
  double customerBonustoManatBalance = 0.0;
  String? selectedCustomerName;

  final TextEditingController bonusController = TextEditingController();
  final TextEditingController endirimController = TextEditingController();

  final FocusNode bonusFocusNode = FocusNode();
  final FocusNode endirimFocusNode = FocusNode();


  Timer? _timer;
  bool isOnline = false;
  bool isLoadingProducts = false;

  List<Map<String, dynamic>> productsFromApi = [];

  late TabController _tabController;




  double total = 0;
  double qaytarilan = 0;
  double catismayan = 0;   // çatışmayan məbləğ


  bool isLoading = false;
  String lastResponse = "";

  final AudioPlayer _successPlayer = AudioPlayer();
  final AudioPlayer _errorPlayer = AudioPlayer();


  List<Map<String, dynamic>> cart = [];

  List<Map<String, dynamic>> pendingSales = [];



  @override
  void initState() {
    super.initState();
    _loadShortcutsFromDb();

    // 🚀 Bütün fokusları yan keçənvə 0 gecikmə ilə işləyən daxili klaviatura dinləyicisi
    ServicesBinding.instance.keyboard.addHandler(_onHardwareKeyEvent);

    _tabController = TabController(length: 2, vsync: this); //
    _tabController.addListener(() {
      if (_tabController.indexIsChanging) {
        setState(() {});
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (activeCashierName == null) {
        _showCashierLoginDialog();
      }
    });

    Future.microtask(() async {
      _loadData(); //
    });

    _successPlayer.setSource(AssetSource("sounds/ding.mp3")); // [cite: 123]
    _errorPlayer.setSource(AssetSource("sounds/not.mp3")); // [cite: 123]
    _successPlayer.setReleaseMode(ReleaseMode.stop); // [cite: 123]
    _errorPlayer.setReleaseMode(ReleaseMode.stop); // [cite: 123]
    _successPlayer.setVolume(1.0); // [cite: 123]
    _errorPlayer.setVolume(1.0); // [cite: 123]


  }





  @override
  void dispose() {
    ServicesBinding.instance.keyboard.removeHandler(
      _onHardwareKeyEvent,
    );

    _timer?.cancel();

    _pageFocusNode.dispose();
    barcodeFocusNode.dispose();
    bonusFocusNode.dispose();
    endirimFocusNode.dispose();

    _tabController.dispose();

    super.dispose();
  }

  bool _onHardwareKeyEvent(KeyEvent event) {
    // Sinxronizasiya zamanı klaviatura qısayollarını da blokla.
    if (isLoadingProducts) return true;

    if (event is KeyDownEvent) {
      String pressedCombo = _getPressedKeyString(event);
      _handleShortcutTrigger(pressedCombo);
    }
    return false; // Hadisənin sistem daxilində davam etməsinə icazə verir
  }

  Future<void> _loadShortcutsFromDb() async {
    try {
      final db = await DBHelper.initDb();
      final rows = await db.query('settings', limit: 1);

      if (rows.isNotEmpty) {
        final data = rows.first;
        setState(() {
          shortcuts.forEach((key, defaultValue) {
            if (data[key] != null && data[key].toString().isNotEmpty) {
              shortcuts[key] = data[key].toString().trim().toUpperCase();
            }
          });
        });
      }
    } catch (e) {
      debugPrint("❌ Qısayolları bazadan oxuyarkən xəta: $e");
    }
  }


  String _getPressedKeyString(KeyEvent event) {
    List<String> keys = [];

    // Modifier düymələri (CTRL, ALT, SHIFT)
    if (HardwareKeyboard.instance.isControlPressed) keys.add("CTRL");
    if (HardwareKeyboard.instance.isAltPressed) keys.add("ALT");
    if (HardwareKeyboard.instance.isShiftPressed) keys.add("SHIFT");

    String rawLabel = event.logicalKey.keyLabel.toUpperCase();

    // Sistem və modifier düymələrini süzgəcdən keçiririk
    const ignoredKeys = [
      'CONTROL LEFT', 'CONTROL RIGHT',
      'ALT LEFT', 'ALT RIGHT',
      'SHIFT LEFT', 'SHIFT RIGHT',
      'META LEFT', 'META RIGHT', 'WINDOWS'
    ];

    if (!ignoredKeys.contains(rawLabel) && rawLabel.isNotEmpty) {
      if (rawLabel == 'ESCAPE' || event.logicalKey == LogicalKeyboardKey.escape) {
        rawLabel = "ESCAPE";
      }
      keys.add(rawLabel);
    }

    return keys.join("+");
  }






  void _handleShortcutTrigger(String pressedCombo) {
    if (pressedCombo.isEmpty) return;

    if (pressedCombo == shortcuts['shortsale']) {
      _completeSale();
    } else if (pressedCombo == shortcuts['shortwait']) {
      _holdCurrentSale();
    }
    else if (pressedCombo == shortcuts['shortfind']) {
      _tabController.animateTo(0); // Məhsullar Tab-ı
    } else if (pressedCombo == shortcuts['shortcut']) {
      _tabController.animateTo(1); // Qısayollar Tab-ı
    } else if (pressedCombo == shortcuts['shortcash']) {
      _showPaymentInput("NAĞD ÖDƏNİŞ", nagdController);
    } else if (pressedCombo == shortcuts['shortcard']) {
      _showPaymentInput("KARTLA ÖDƏNİŞ", kartController);
    } else if (pressedCombo == shortcuts['shortclient']) {
      _showCustomerSelectionDialog();
    } else if (pressedCombo == shortcuts['shortexit']) {
      _showCashierLoginDialog();
    }
  }


  Future<void> _saveCashiersToDb(List<dynamic> data) async {
    try {
      final db = await DBHelper.initDb();

      // Köhnə kassirləri silirik
      await db.delete('cashiers');

      // Yeni kassirləri DB-yə yazırıq
      for (var item in data) {
        await db.insert('cashiers', {
          'idn': item['idn'],
          'name': item['name'] ?? "",
          'kod': item['kod']?.toString() ?? "",
          'admin': item['admin'] ?? 0,
        });
      }

      debugPrint("✅ Kassirlər DB-yə yazıldı: ${data.length}");
    } catch (e) {
      debugPrint("❌ Kassirlər DB-yə yazıla bilmədi: $e");
    }
  }



  void handleResponse(List<dynamic> data) {
    setState(() {
      allSelectedProducts = List<Map<String, dynamic>>.from(data);

      final uniqueTypes = <int, String>{};

      for (var p in allSelectedProducts) {
        final tId =
        int.tryParse((p['type_id'] ?? p['class'] ?? p['tip']).toString());

        if (tId != null) {
          uniqueTypes[tId] =
              p['type_name']?.toString() ?? "Kateqoriya $tId";
        }
      }

      types = uniqueTypes.entries
          .map((e) => {"id": e.key, "name": e.value})
          .toList();

      if (types.isNotEmpty && selectedTypeId == null) {
        selectedTypeId = types.first['id'];
      }

      _filterSelected();
    });
  }



  void _filterSelected() {
    if (selectedTypeId == null) return;

    setState(() {
      filteredProducts = allSelectedProducts.where((p) {
        var pTypeId = int.tryParse(p['type_id']?.toString() ?? "");
        return pTypeId == selectedTypeId;
      }).toList();
    });

    print("selectedTypeId=$selectedTypeId");

    for (var p in allSelectedProducts.take(5)) {
      print(
          "type_id=${p['type_id']} type=${p['type_id'].runtimeType}");
    }
  }







  void _showNumericCalcForBonus() {
    if (selectedCustomerName == null) return;

    String currentInput = bonusPaymentController.text == "0.00" ? "" : bonusPaymentController.text;
    bool isFirstEntry = true;
    final FocusNode dialogFocusNode = FocusNode();

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {

            // Köməkçi funksiyalar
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
                }
              });
            }



            void onConfirm() {
              double enteredAmount = double.tryParse(currentInput) ?? 0.0;

              if (enteredAmount > roundTo2(customerBonustoManatBalance)) {
                _showError("Müştərinin balansı kifayət deyil! (Max: ${roundTo2(customerBonustoManatBalance)})");
              } else if (enteredAmount > total) {
                _showError("Bonus məbləği ümumi məbləğdən çox ola bilməz!");
              } else {
                setState(() {
                  bonusPaymentController.text = enteredAmount == 0 ? "0.00" : enteredAmount.toStringAsFixed(2);
                  _updateTotal();
                });
                Navigator.pop(context);
              }
            }

            return Dialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              child: RawKeyboardListener(
                focusNode: dialogFocusNode,
                autofocus: true,
                onKey: (event) {
                  if (event is RawKeyDownEvent) {
                    final String? character = event.character;
                    if (character != null && RegExp(r'[0-9.]').hasMatch(character)) {
                      onDigitPress(character);
                    } else if (event.logicalKey == LogicalKeyboardKey.backspace) {
                      onDelete();
                    } else if (event.logicalKey == LogicalKeyboardKey.enter) {
                      onConfirm();
                    }
                  }
                },
                child: Container(
                  width: 320,
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        "Bonusdan İstifadə",
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.purple.shade800),
                      ),
                      Text(
                        selectedCustomerName ?? "",
                        style: TextStyle(fontSize: 14, color: Colors.grey.shade600),
                      ),
                      const SizedBox(height: 16),

                      // Displey
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
                        decoration: BoxDecoration(
                          color: Colors.purple.withOpacity(0.05),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.purple.shade200, width: 2.w),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              currentInput.isEmpty ? "0" : currentInput,
                              style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w900, letterSpacing: 1.2, color: Colors.purple),
                              textAlign: TextAlign.right,
                            ),
                            Text(
                              "Maksimum istifadə: ${customerBonustoManatBalance.toStringAsFixed(2)} ₼",
                              style: TextStyle(fontSize: 11, color: Colors.purple.shade400),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),

                      // Rəqəmsal Klaviatura
                      GridView.count(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        crossAxisCount: 3,
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10,
                        childAspectRatio: 1.4,
                        children: [
                          for (var i = 1; i <= 9; i++)
                            _calcBtn("$i", () => onDigitPress("$i")),
                          _calcBtn(".", () {
                            setDialogState(() {
                              if (isFirstEntry) { currentInput = "0."; isFirstEntry = false; }
                              else if (!currentInput.contains(".")) { currentInput += "."; }
                            });
                          }),
                          _calcBtn("0", () => onDigitPress("0")),
                          _calcBtn("⌫", () => onDelete(), color: Colors.orange.shade50, textColor: Colors.orange.shade900),
                        ],
                      ),
                      const SizedBox(height: 24),

                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => Navigator.pop(context),
                              child: const Text("Ləğv et"),
                            ),
                          ),
                          SizedBox(width: 12.w),
                          Expanded(
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.purple.shade700,
                                foregroundColor: Colors.white,
                                elevation: 0,
                              ),
                              onPressed: onConfirm,
                              child: const Text("Təsdiqlə"),
                            ),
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

  void _completeSale() {
    // 🛑 Satış icra olunursa VƏ YA hər hansı dialoq açıqdırsa, dərhal İMTİNA et
    if (isProcessingSale || _isDialogOpen) return;

    if (activeCashierId == null || activeCashierId == 0) {
      _showError("Kassir girişi edin!");
      _showCashierLoginDialog();
      return;
    }

    if (cart.isEmpty) {
      _showError("Səbət boşdur!");
      return;
    }

    double nagd = double.tryParse(nagdController.text) ?? 0.0;
    double kart = double.tryParse(kartController.text) ?? 0.0;
    double bonus = double.tryParse(bonusPaymentController.text) ?? 0.0;
    double odenilenCemi = nagd + kart + bonus;

    if (odenilenCemi == 0) {
      _showShortageDialog(total, isFirstPayment: true);
      return;
    }

    if (odenilenCemi < total) {
      double diff = total - odenilenCemi;
      _showShortageDialog(diff);
      return;
    }

    _executeFinalSale();
  }

  Future<void> _showShortageDialog(double amount, {bool isFirstPayment = false}) async {
    // 🛑 Əgər artıq bir dialoq açıqdırsa, yenisini açma!
    if (_isDialogOpen) return;

    setState(() {
      _isDialogOpen = true;
    });

    try {
      await showDialog(
        context: context,
        barrierDismissible: false, // Kassir mütləq seçim etməlidir
        builder: (context) => Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          child: Container(
            padding: const EdgeInsets.all(24),
            width: 350,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.blue.withOpacity(0.1),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.account_balance_wallet_rounded,
                    color: Colors.blue.shade700,
                    size: 40,
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  isFirstPayment ? "Ödəniş Metodu" : "Ödəniş Çatışmır",
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                RichText(
                  textAlign: TextAlign.center,
                  text: TextSpan(
                    style: const TextStyle(color: Colors.black54, fontSize: 15),
                    children: [
                      const TextSpan(text: "Ödənilməli olan məbləğ: "),
                      TextSpan(
                        text: "${amount.toStringAsFixed(2)} ₼",
                        style: TextStyle(
                          color: Colors.blue.shade800,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 30),

                // Seçim Düymələri

                _buildDialogOption(
                  label: "NAĞD ÖDƏNİŞ",
                  icon: Icons.payments_rounded,
                  color: const Color(0xFF059669),
                  onTap: () {
                    double current = double.tryParse(nagdController.text) ?? 0.0;
                    setState(() {
                      nagdController.text = (current + amount).toStringAsFixed(2);
                      _updateTotal();
                    });
                    Navigator.pop(context);
                    _executeFinalSale(); // Məbləğ tamamlandığı üçün birbaşa bitiririk
                  },
                ),

                const SizedBox(height: 12),

                _buildDialogOption(
                  label: "KART ÖDƏNİŞİ",
                  icon: Icons.credit_card_rounded,
                  color: const Color(0xFF2563EB),
                  onTap: () {
                    double current = double.tryParse(kartController.text) ?? 0.0;
                    setState(() {
                      kartController.text = (current + amount).toStringAsFixed(2);
                      _updateTotal();
                    });
                    Navigator.pop(context);
                    _executeFinalSale();
                  },
                ),
                const SizedBox(height: 20),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(
                    "Ləğv et",
                    style: TextStyle(color: Colors.grey.shade600),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } finally {
      // 🛑 Dialoq bağlandıqda (və ya xəta verərsə) kilidi açırıq
      if (mounted) {
        setState(() {
          _isDialogOpen = false;
        });
      }
    }
  }
// Dialoq daxilindəki düymələr üçün xüsusi dizayn
  Widget _buildDialogOption({
    required String label,
    required IconData icon,
    required Color color,
    required VoidCallback onTap
  }) {
    return SizedBox(
      width: double.infinity,
      height: 55,
      child: ElevatedButton.icon(
        icon: Icon(icon, color: Colors.white),
        label: Text(label, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        onPressed: onTap,
      ),
    );
  }

  Map<String, dynamic>? lastNbaInfoData;

  Future<void> _executeFinalSale() async {
    if (isProcessingSale) return;

    if (mounted) {
      setState(() {
        isProcessingSale = true;
        isLoading = true;
      });
    }

    try {
      int newIdn = await _getNextSaleIdn();
      lastsaleidn.text = newIdn.toString();

      double nagd = double.tryParse(nagdController.text) ?? 0.0;
      double kart = double.tryParse(kartController.text) ?? 0.0;
      double bonus = double.tryParse(bonusPaymentController.text) ?? 0.0;

      // Əgər bonus sahəsinə bal/xal daxil edilibsə və AZN-ə çevrilməsi lazımdırsa,
      // burada bonusPaymentController artıq AZN məbləğidirsə olduğu kimi saxlanır.
      double paidTotal = nagd + kart + bonus;

      Map<String, dynamic> historyData = {
        'idn': newIdn,
        'date': DateTime.now().toString(),
        'kassa': int.tryParse(cashierNo.text) ?? 0,
        'cashier_id': activeCashierId,
        'cashier_name': activeCashierName ?? "Naməlum Kassir",
        'customer_id': activeCustomerId,
        'discount_card_id': activediscountId,
        'customer_name': selectedCustomerName ?? "Adsız Müştəri",
        'total': total,
        'nagd': nagd,
        'kart': kart,
        'bonus_paid': bonus,
        'paid': paidTotal,
        'items': List.from(cart),
        'status': 'completed',
        'is_synced': false,
        'local_saved_at': DateTime.now().toIso8601String(),
      };

      // Provayder seçilməyibsə offline rejimdə tamamlamaq
      if (selectedProvider == "Seçilməyib") {
        historyData['fiscal_code'] = "OFFLINE";
        historyData['document_id'] = "";
        historyData['receipt_number'] = "N/A";
        historyData['short_document_id'] = "OFFLINE";

        await _finalizeSaleProcess(historyData, isOffline: true);
        return;
      }

      int totalQepik = toQepik(total);
      int nagdQepik = toQepik(nagd);
      int kartQepik = toQepik(kart);
      int bonusQepik = toQepik(bonus);
      int paymentQepik = nagdQepik + kartQepik + bonusQepik;

      // Heç bir ödəniş yazılmayıbsa və ya ümumi ödəniş çek məbləğindən azdırsa, fərqi kart/nağda tamamla
      if (paymentQepik < totalQepik) {
        int ferq = totalQepik - paymentQepik;
        if (kartQepik > 0 || (nagdQepik == 0 && bonusQepik == 0)) {
          kartQepik += ferq;
        } else {
          nagdQepik += ferq;
        }
      }

      nagd = fromQepik(nagdQepik);
      kart = fromQepik(kartQepik);
      bonus = fromQepik(bonusQepik);

      // Çekdə "Ödənilib nağd" və "Qalıq qaytarılıb nağd" düzgün düşməsi üçün
      // faktiki verilən nağd məbləği nagdController-dən oxuyuruq;
      // əgər istifadəçi nağd ödənişdə çekin qalan hissəsini veribsə, uyğunlaşdırırıq.
      final double enteredNagd = double.tryParse(nagdController.text) ?? nagd;
      final double effectiveCashPaid = enteredNagd > 0 ? enteredNagd : nagd;
      final double totalCoveredByCardAndBonus = kart + bonus;

      // Əgər nağd + kart + bonus cəmi çekdən çoxdursa, qalıq nağd ödəniş üzərindən hesablanır
      final double rawChange = (effectiveCashPaid + totalCoveredByCardAndBonus) - total;
      final double changeAmount =
      (effectiveCashPaid > 0 && rawChange > 0) ? roundPrice(rawChange) : 0.0;

      historyData['nagd'] = nagd;
      historyData['kart'] = kart;
      historyData['bonus_paid'] = bonus;
      historyData['paid'] = effectiveCashPaid;
      historyData['cash_paid_amount'] = effectiveCashPaid;
      historyData['change_amount'] = changeAmount;

      final ip = terminalIp.text.trim();
      final prt = terminalPort.text.trim();
      final url = Uri.parse("http://$ip:$prt");

      Map<String, dynamic> saleRequestData;

      if (selectedProvider == "NBA") {
        String token = _nbaAccessToken?.trim() ?? "";
        if (token.isEmpty) {
          token = (await loginAndGetToken())?.trim() ?? "";
        }
        if (token.isEmpty) {
          await _logError("NBA access_token alınmadı, satış fiskallaşdırıla bilmədi.");
          await _saveOfflineFallback(historyData, "NBA token alınmadı (Offline rejim)");
          return;
        }

        // Əvvəlki sənəd nömrəsini (prev_doc_number) al
        int prevDocNo = nbaLastDocNumber;
        if (prevDocNo <= 0) {
          final info = lastNbaInfoData ?? await getNbaInfo();
          prevDocNo = int.tryParse(info?["last_doc_number"]?.toString() ?? "0") ?? 0;
        }

        final double sumAzn = roundPrice(total);
        final double cashSumAzn = roundPrice(nagd);
        final double cashlessSumAzn = roundPrice(kart);
        final double bonusSumAzn = roundPrice(bonus);
        final double incomingSumAzn = roundPrice(effectiveCashPaid);
        final double changeSumAzn = roundPrice(changeAmount);

        // Əmtəə siyahısı və ƏDV qrupları (vatAmounts)
        final Map<double, double> vatGroupSums = {};
        final List nbaItems = cart.map((item) {
    final double qty = roundQty(item['qty'] ?? 1);
    final double price = roundPrice(
    hasDiscountCard
    ? (item['endsatis'] ?? item['price'] ?? 0)
        : (item['price'] ?? 0),
    );
    final double itemSum = roundPrice(qty * price);
    final double vatPercent =
    double.tryParse(item['vatPercent']?.toString() ?? item['vatType']?.toString() ?? "18.0") ?? 18.0;

    vatGroupSums[vatPercent] = roundPrice((vatGroupSums[vatPercent] ?? 0.0) + itemSum);

    final String rawCode = (item['barcode'] ?? item['code'] ?? "").toString().trim();
    final int codeType = (item['itemCodeType'] is int)
    ? item['itemCodeType'] as int
        : (rawCode.length == 13 ? 1 : 1);

    return {
    "itemName": (item['name'] ?? "").toString(),
    "itemCodeType": codeType,
    "itemCode": rawCode,
    "itemQuantityType": (item['itemQuantityType'] is int) ? item['itemQuantityType'] as int : 0,
    "itemQuantity": qty,
    "itemPrice": price,
    "itemSum": itemSum,
    "itemVatPercent": vatPercent,
    };
    }).toList();

    final List vatAmounts = vatGroupSums.entries
        .map((e) => {
    "vatSum": e.value,
    "vatPercent": e.key,
    })
        .toList();

    final Map<String, dynamic> docData = {
    "cashier": activeCashierName ?? "Naməlum Kassir",
    "currency": "AZN",
    "items": nbaItems,
    "sum": sumAzn,
    "cashSum": cashSumAzn,
    "cashlessSum": cashlessSumAzn,
    "prepaymentSum": 0.0,
    "creditSum": 0.0,
    "bonusSum": bonusSumAzn,
    "incomingSum": incomingSumAzn,
    "changeSum": changeSumAzn,
    "vatAmounts": vatAmounts,
    };

    // Nağdsız ödəniş varsa və RRN mövcuddursa əlavə et
    if (cashlessSumAzn > 0 &&
    historyData['rrn'] != null &&
    historyData['rrn'].toString().trim().isNotEmpty) {
    docData["rrn"] = historyData['rrn'].toString().trim();
    }

    saleRequestData = {
    "parameters": {
    "access_token": token,
    "doc_type": "sale",
    "prev_doc_number": prevDocNo,
    "data": docData,
    },
    "operationId": "createDocument",
    "version": 1,
    };
    } else {
    saleRequestData = {
    "operation": "sale",
    "username": username.text.trim(),
    "password": password.text.trim(),
    "data": {
    "external_id": lastsaleidn.text,
    "cashPayment": nagd,
    "cardPayment": kart,
    "bonusPayment": bonus,
    "discount": 0.0,
    "cashierName": activeCashierName ?? "Naməlum Kassir",
    "currency": "AZN",
    "items": cart.map((item) => {
    "name": item['name'],
    "code": item['barcode'] ?? item['code'],
    "quantity": roundQty(item['qty']),
    "salePrice": roundPrice(
    hasDiscountCard
    ? (item['endsatis'] ?? item['price'])
        : item['price'],
    ),
    "vatType": item['vatType'],
    }).toList(),
    }
    };
    }

    try {
    final encoded = jsonEncode(saleRequestData);
    debugPrint("➡️ SALE REQUEST: $encoded");

    final response = await http.post(
    url,
    headers: {"Content-Type": "application/json"},
    body: encoded,
    ).timeout(const Duration(seconds: 15));

    debugPrint("⬅️ SALE RESPONSE (${response.statusCode}): ${response.body}");

    if (response.statusCode == 200) {
    final resBody = jsonDecode(utf8.decode(response.bodyBytes));

    if (resBody['code'] == "0" || resBody['code'] == 0) {
    final fiscal = resBody['data'] ?? {};

    historyData['fiscal_code'] = fiscal['short_document_id'] ?? "";
    historyData['short_document_id'] = fiscal['short_document_id'] ?? "";
    historyData['document_id'] = fiscal['document_id'] ?? "";
    historyData['receipt_number'] = fiscal['receipt_number']?.toString() ??
    fiscal['document_number']?.toString() ??
    "";
    historyData['document_number'] = fiscal['document_number']?.toString() ?? "";
    historyData['shift_document_number'] =
    fiscal['shift_document_number']?.toString() ?? "";

    final int? newDocNum = int.tryParse(fiscal['document_number']?.toString() ?? "");
    if (newDocNum != null && newDocNum > 0) {
    nbaLastDocNumber = newDocNum;
    }

    await _finalizeSaleProcess(historyData, isOffline: false);
    } else {
    await _logError("Terminal Xətası: ${resBody['message']} - $saleRequestData");
    await _saveOfflineFallback(historyData, "Terminal Xətası: ${resBody['message']}");
    }
    } else {
    await _logError("Terminal HTTP Xətası (${response.statusCode})");
    await _saveOfflineFallback(historyData, "Terminal ilə bağlantı qurulmadı (${response.statusCode})");
    }
    } catch (networkError) {
    await _logError("Şəbəkə/Terminal Əlaqə Xətası: $networkError");
    await _saveOfflineFallback(historyData, "E-kassa terminalı ilə əlaqə kəsilib (Offline rejim)");
    }
    } catch (e) {
    await _logError("Gözlənilməz satış xətası: $e");
    if (mounted) _showError("Gözlənilməz xəta: $e");
    } finally {
    if (mounted) {
    setState(() {
    isProcessingSale = false;
    isLoading = false;
    hasDiscountCard = false;
    });
    }
    }
  }

  Future<void> _saveOfflineFallback(Map<String, dynamic> historyData, String warningMsg) async {
    historyData['fiscal_code'] = "OFFLINE";
    historyData['short_document_id'] = "OFFLINE";
    historyData['document_id'] = "";
    historyData['receipt_number'] = "N/A";
    historyData['document_number'] = "N/A";

    await _finalizeSaleProcess(historyData, isOffline: true, customMessage: warningMsg);
  }



// Fayla xəta yazmaq üçün köməkçi funksiya
  Future<void> _logError(String message) async {
    try {
      final directory = await getApplicationDocumentsDirectory();
      final String dateSuffix = DateFormat('yyyy_MM_dd').format(DateTime.now());
      final file = File('${directory.path}/Logs/sales_error_$dateSuffix.txt');
      await file.writeAsString("[${DateTime.now().toIso8601String()}] $message\n", mode: FileMode.append, flush: true);
    } catch (e) {
      debugPrint("Loq yazma xətası: $e");
    }
  }





// Baza yazılması və UI yenilənməsi
  Future<void> _finalizeSaleProcess(
      Map<String, dynamic> historyData, {
        bool isOffline = false,
        String? customMessage,
      }) async {
    final db = await DBHelper.initDb();

    await db.insert('sales_history', {
      'idn': historyData['idn'],
      'date': historyData['date'],
      'kassa': int.tryParse(cashierNo.text) ?? 0,
      'cashier_id': activeCashierId,
      'cashier_name': historyData['cashier_name'],
      'customer_id': historyData['customer_id'],
      'discount_card_id': historyData['discount_card_id'],
      'customer_name': historyData['customer_name'],
      'total': historyData['total'],
      'nagd': historyData['nagd'],
      'kart': historyData['kart'],
      'bonus_paid': historyData['bonus_paid'],
      'paid': historyData['paid'],
      'fiscal_code': historyData['fiscal_code'] ?? "",
      'document_id': historyData['document_id'] ?? "",
      'document_number': historyData['document_number'] ?? "",
      'short_document_id': historyData['short_document_id'] ?? "",
      'receipt_number': historyData['receipt_number'] ?? "",
      'items': jsonEncode(historyData['items']),
      'status': historyData['status'],
      'is_synced': historyData['is_synced'] ? 1 : 0,
      'local_saved_at': historyData['local_saved_at'],
    });

    if (mounted) {
      setState(() {
        allSales.insert(0, historyData);
        currentGlobalIdn = historyData['idn'].toString();
      });
    }

    _printReceipt(historyData).catchError((e) => debugPrint("Çap xətası: $e"));

    if (mounted) {
      if (isOffline) {
        _showSuccess(customMessage ?? "Satış OFFLINE rejimdə bazaya yazıldı!\nQaimə No: ${historyData['idn']}");
      } else {
        _showSuccess("Satış tamamlandı!\nQaimə No: ${historyData['idn']}");
      }
    }

    _resetForm();
  }
  Future<void> _printReceipt(Map<String, dynamic> saleData) async {
    storeInfo = await loadStoreInfo();
    await _loadLogo();

    final bool isNba = selectedProvider == "NBA";
    Map<String, dynamic>? nbaInfo;
    if (isNba) {
      nbaInfo = lastNbaInfoData ?? await getNbaInfo();
      if (nbaInfo != null) {
        lastNbaInfoData = nbaInfo;
      }
    }
    final font = cachedRegularFont ?? await PdfGoogleFonts.notoSansRegular();
    final boldFont = cachedBoldFont ?? await PdfGoogleFonts.notoSansBold();

    final pdf = pw.Document();
    final textStyle = pw.TextStyle(font: font, fontSize: 8);
    final boldStyle = pw.TextStyle(font: boldFont, fontSize: 9);

    final items = saleData['items'] as List;

    final String fiscalId = (saleData['fiscal_code']?.toString().trim().isNotEmpty == true)
        ? saleData['fiscal_code'].toString().trim()
        : (saleData['short_document_id']?.toString().trim() ?? "");

    final String nbaQrBase = nbaInfo?['qr_code_url']?.toString().trim() ?? "";
    final String qrLink = isNba
        ? (nbaQrBase.isNotEmpty
        ? "$nbaQrBase$fiscalId"
        : "https://monitoring.e-kassa.az/#/index?doc=$fiscalId")
        : "https://monitoring.e-kassa.gov.az/#/index?doc=$fiscalId";

    final String headerName = (isNba && nbaInfo?['object_name']?.toString().trim().isNotEmpty == true)
        ? nbaInfo!['object_name'].toString().trim()
        : (storeInfo?.name ?? "");

    final String headerAddress = (isNba && nbaInfo?['object_address']?.toString().trim().isNotEmpty == true)
        ? nbaInfo!['object_address'].toString().trim()
        : (storeInfo?.address ?? "");

    final String headerObjectCode = (isNba && nbaInfo?['object_tax_number']?.toString().trim().isNotEmpty == true)
        ? nbaInfo!['object_tax_number'].toString().trim()
        : (storeInfo?.objectCode ?? "");

    final String headerTaxpayerName = (isNba && nbaInfo?['company_name']?.toString().trim().isNotEmpty == true)
        ? nbaInfo!['company_name'].toString().trim()
        : (storeInfo?.taxpayerName ?? "");

    final String headerVoen = (isNba && nbaInfo?['company_tax_number']?.toString().trim().isNotEmpty == true)
        ? nbaInfo!['company_tax_number'].toString().trim()
        : (storeInfo?.voen ?? "");

    final String checkNumberStr = (isNba &&
        (saleData['document_number']?.toString().trim().isNotEmpty == true ||
            saleData['shift_document_number']?.toString().trim().isNotEmpty == true))
        ? (saleData['document_number']?.toString().trim().isNotEmpty == true
        ? saleData['document_number'].toString().trim()
        : saleData['shift_document_number'].toString().trim())
        : "${saleData['idn']}";

    final String dateRaw = saleData['date']?.toString() ?? DateTime.now().toIso8601String();
    final DateTime? parsedDate = DateTime.tryParse(dateRaw);
    final String formattedDate = parsedDate != null
        ? DateFormat("dd.MM.yyyy").format(parsedDate.toLocal())
        : (dateRaw.length >= 10 ? dateRaw.substring(0, 10) : dateRaw);
    final String formattedTime = parsedDate != null
        ? DateFormat("HH:mm:ss").format(parsedDate.toLocal())
        : (dateRaw.length >= 19 ? dateRaw.substring(11, 19) : (dateRaw.length >= 16 ? dateRaw.substring(11, 16) : ""));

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
            double unitPrice = hasDiscountCard
                ? (double.tryParse(item['endsatis'].toString()) ?? 0.0)
                : (double.tryParse(item['price'].toString()) ?? 0.0);

            double itemTotal = (double.tryParse(item['qty'].toString()) ?? 0) * unitPrice;
            if (item['vatType'].toString() == "1") {
              edv18Total += itemTotal;
            } else {
              edvAzadTotal += itemTotal;
            }
          }

          // Toplam vergi (18% olan məbləğin içindəki vergi: məbləğ - (məbləğ / 1.18))
          double totalTax = edv18Total - (edv18Total / 1.18);

          final double totalAmount = double.tryParse(saleData['total']?.toString() ?? "0") ?? 0.0;
          final double nagdsizSum = double.tryParse(saleData['kart']?.toString() ?? "0") ?? 0.0;
          final double nagdSum = double.tryParse(saleData['nagd']?.toString() ?? "0") ?? 0.0;
          final double bonusSum = double.tryParse(saleData['bonus_paid']?.toString() ?? "0") ?? 0.0;
          final double avansSum = double.tryParse(saleData['prepayment_sum']?.toString() ?? "0") ?? 0.0;
          final double nisyeSum = double.tryParse(saleData['credit_sum']?.toString() ?? "0") ?? 0.0;

          final double odenilibNagd = saleData['cash_paid_amount'] != null
              ? (double.tryParse(saleData['cash_paid_amount'].toString()) ?? nagdSum)
              : (double.tryParse(saleData['paid']?.toString() ?? "0") ?? nagdSum);

          final double qaliq = saleData['change_amount'] != null
              ? (double.tryParse(saleData['change_amount'].toString()) ?? 0.0)
              : ((odenilibNagd + nagdsizSum + bonusSum) > totalAmount
              ? ((odenilibNagd + nagdsizSum + bonusSum) - totalAmount)
              : 0.0);

          final String shiftDocCountStr =
          saleData['shift_document_number']?.toString().trim().isNotEmpty == true
              ? saleData['shift_document_number'].toString().trim()
              : (nbaInfo?['last_doc_number']?.toString().trim() ?? "");

          final String nkaModel = nbaInfo?['cashregister_model']?.toString().trim() ?? "";
          final String nkaSerial = nbaInfo?['cashregister_factory_number']?.toString().trim() ??
              nbaCashRegisterFactoryNumber;
          final String nmqRegNo = nbaInfo?['cashbox_tax_number']?.toString().trim() ?? "";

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

              if (isNba) ...[
                pw.Center(
                  child: pw.Text(
                    "Obyektin adı: $headerName",
                    style: pw.TextStyle(font: boldFont, fontSize: 7),
                    textAlign: pw.TextAlign.center,
                  ),
                ),
                pw.Center(
                  child: pw.Text(
                    "Obyektin ünvanı: $headerAddress",
                    style: pw.TextStyle(font: boldFont, fontSize: 7),
                    textAlign: pw.TextAlign.center,
                  ),
                ),
                pw.Center(
                  child: pw.Text(
                    "Obyektin kodu: $headerObjectCode",
                    style: pw.TextStyle(font: boldFont, fontSize: 7),
                    textAlign: pw.TextAlign.center,
                  ),
                ),
                pw.Center(
                  child: pw.Text(
                    "Vergi ödəyicisinin adı: $headerTaxpayerName",
                    style: pw.TextStyle(font: boldFont, fontSize: 7),
                    textAlign: pw.TextAlign.center,
                  ),
                ),
                pw.Center(
                  child: pw.Text(
                    "VÖEN: $headerVoen",
                    style: pw.TextStyle(font: boldFont, fontSize: 7),
                    textAlign: pw.TextAlign.center,
                  ),
                ),
              ] else ...[
                pw.Center(
                  child: pw.Text(
                    headerName,
                    style: pw.TextStyle(font: boldFont, fontSize: 7),
                    textAlign: pw.TextAlign.center,
                  ),
                ),
                pw.Center(
                  child: pw.Text(
                    headerAddress,
                    style: pw.TextStyle(font: boldFont, fontSize: 7),
                    textAlign: pw.TextAlign.center,
                  ),
                ),
                pw.Center(
                  child: pw.Text(
                    headerObjectCode,
                    style: pw.TextStyle(font: boldFont, fontSize: 7),
                    textAlign: pw.TextAlign.center,
                  ),
                ),
                pw.Center(
                  child: pw.Text(
                    headerTaxpayerName,
                    style: pw.TextStyle(font: boldFont, fontSize: 7),
                    textAlign: pw.TextAlign.center,
                  ),
                ),
                pw.Center(
                  child: pw.Text(
                    headerVoen,
                    style: pw.TextStyle(font: boldFont, fontSize: 7),
                    textAlign: pw.TextAlign.center,
                  ),
                ),
              ],

              pw.SizedBox(height: 5),
              pw.Center(child: pw.Text("Satış çeki № $checkNumberStr", style: boldStyle)),
              pw.Divider(),

              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text("Kassir: ${saleData['cashier_name']}", style: textStyle),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text("Tarix: $formattedDate", style: textStyle),
                      pw.Text("Vaxt: $formattedTime", style: textStyle),
                    ],
                  ),
                ],
              ),
              pw.Text("*********************************************", style: textStyle),

              /// ================= TABLE HEADER =================
              pw.Row(
                children: [
                  pw.Expanded(flex: 4, child: pw.Text("Məhsulun adı", style: pw.TextStyle(font: boldFont, fontSize: 7))),
                  pw.Expanded(child: pw.Text("Say", style: pw.TextStyle(font: boldFont, fontSize: 7), textAlign: pw.TextAlign.right)),
                  pw.Expanded(child: pw.Text("Qiymət", style: pw.TextStyle(font: boldFont, fontSize: 7), textAlign: pw.TextAlign.right)),
                  pw.Expanded(child: pw.Text("Cəmi", style: pw.TextStyle(font: boldFont, fontSize: 7), textAlign: pw.TextAlign.right)),
                ],
              ),
              pw.Divider(borderStyle: pw.BorderStyle.dashed),

              /// ================= ITEMS =================
              ...items.map((item) {
                final int vatType = int.tryParse(item['vatType'].toString()) ?? 0;

                debugPrint(
                    "Məhsul: ${item['name']}  vatType=${item['vatType']}  type=${item['vatType'].runtimeType}");
                final qty = double.tryParse(item['qty'].toString()) ?? 0;
                final price = hasDiscountCard
                    ? (double.tryParse(item['endsatis'].toString()) ?? 0.0)
                    : (double.tryParse(item['price'].toString()) ?? 0.0);
                final itemSum = qty * price;
                final String unitLabel = item['unit']?.toString().trim().isNotEmpty == true
                    ? "(${item['unit']})"
                    : "(ədəd)";

                return pw.Column(
                  children: [
                    pw.Row(
                      children: [
                        pw.Expanded(
                          flex: 4,
                          child: pw.Column(
                            children: [
                              if (!isNba && item['barcode'] != null && item['barcode'].toString().isNotEmpty)
                                pw.Align(
                                  alignment: pw.Alignment.centerLeft,
                                  child: pw.Text("${item['barcode']}", style: textStyle.copyWith(fontSize: 7)),
                                ),
                              pw.Align(
                                alignment: pw.Alignment.centerLeft,
                                child: pw.Text(
                                  isNba ? "${item['name'] ?? ""}   $unitLabel" : "${item['name'] ?? ""}",
                                  style: textStyle.copyWith(fontSize: 7),
                                ),
                              ),
                            ],
                          ),
                        ),
                        pw.Expanded(child: pw.Text(qty.toStringAsFixed(isNba ? 0 : 2), style: textStyle, textAlign: pw.TextAlign.right)),
                        pw.Expanded(child: pw.Text(price.toStringAsFixed(2), style: textStyle, textAlign: pw.TextAlign.right)),
                        pw.Expanded(child: pw.Text(itemSum.toStringAsFixed(2), style: textStyle, textAlign: pw.TextAlign.right)),
                      ],
                    ),
                    pw.Align(
                      alignment: pw.Alignment.centerLeft,
                      child: pw.Text(
                        vatType == 1 ? "*ƏDV: 18%" : "*ƏDV-dən azad",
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
                  pw.Text(totalAmount.toStringAsFixed(2), style: boldStyle),
                ],
              ),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text("*ƏDV 18% = ${totalTax.toStringAsFixed(2)}", style: textStyle),
                  pw.Text(edv18Total.toStringAsFixed(2), style: textStyle),
                ],
              ),
              if (!isNba)
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text("*ƏDV-dən azad", style: textStyle),
                    pw.Text(edvAzadTotal.toStringAsFixed(2), style: textStyle),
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
              if (isNba) ...[
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text("Nağdsız:", style: textStyle),
                    pw.Text(nagdsizSum.toStringAsFixed(2), style: textStyle),
                  ],
                ),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text("Nağd:", style: textStyle),
                    pw.Text(nagdSum.toStringAsFixed(2), style: textStyle),
                  ],
                ),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text("* Ödənilib nağd:", style: textStyle),
                    pw.Text(odenilibNagd.toStringAsFixed(2), style: textStyle),
                  ],
                ),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text("* Qalıq qaytarılıb nağd:", style: textStyle),
                    pw.Text(qaliq.toStringAsFixed(2), style: textStyle),
                  ],
                ),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text("Bonus:", style: textStyle),
                    pw.Text(bonusSum.toStringAsFixed(2), style: textStyle),
                  ],
                ),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text("Avans (beh):", style: textStyle),
                    pw.Text(avansSum.toStringAsFixed(2), style: textStyle),
                  ],
                ),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text("Nisyə:", style: textStyle),
                    pw.Text(nisyeSum.toStringAsFixed(2), style: textStyle),
                  ],
                ),
              ] else ...[
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text("Kart (Nağdsız):", style: textStyle),
                    pw.Text(nagdsizSum.toStringAsFixed(2), style: textStyle),
                  ],
                ),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text("Nağd:", style: textStyle),
                    pw.Text(nagdSum.toStringAsFixed(2), style: textStyle),
                  ],
                ),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text("Ödənilən (Nağd):", style: textStyle),
                    pw.Text(odenilibNagd.toStringAsFixed(2), style: textStyle),
                  ],
                ),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text("Qalıq:", style: boldStyle),
                    pw.Text(qaliq.toStringAsFixed(2), style: boldStyle),
                  ],
                ),
              ],

              pw.Divider(),
              if (Bonuskartimusteriadi != "") ...[
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text("Müştəri:", style: textStyle),
                    pw.Text(Bonuskartimusteriadi.toString(), style: boldStyle.copyWith(fontSize: 8)),
                  ],
                ),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text("Qazandığı bonus:", style: textStyle),
                    pw.Text(Bonuskartimusteribonusu.toStringAsFixed(2), style: textStyle),
                  ],
                ),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text("Bonus AZN:", style: textStyle),
                    pw.Text((Bonuskartimusteribonusu / 10).toStringAsFixed(2), style: textStyle),
                  ],
                ),
                pw.Divider(borderStyle: pw.BorderStyle.dashed),
              ],

              /// ================= FOOTER & QR =================
              if (isNba) ...[
                pw.Text("*********************************************", style: textStyle),
                pw.Align(
                  alignment: pw.Alignment.centerLeft,
                  child: pw.Text("Növbə ərzində vurulmuş çek sayı: $shiftDocCountStr", style: textStyle),
                ),
                pw.Align(
                  alignment: pw.Alignment.centerLeft,
                  child: pw.Text("NKA-nın modeli: $nkaModel", style: textStyle),
                ),
                pw.Align(
                  alignment: pw.Alignment.centerLeft,
                  child: pw.Text("NKA-nın zavod nömrəsi: $nkaSerial", style: textStyle),
                ),
                pw.Align(
                  alignment: pw.Alignment.centerLeft,
                  child: pw.Text("Fiskal İD: ${fiscalId.isEmpty ? 'OFFLINE' : fiscalId}", style: textStyle),
                ),
                pw.Align(
                  alignment: pw.Alignment.centerLeft,
                  child: pw.Text("NMQ-nin qeydiyyat nömrəsi: $nmqRegNo", style: textStyle),
                ),
                pw.SizedBox(height: 10),
                pw.Center(
                  child: pw.Column(
                    children: [
                      pw.BarcodeWidget(
                        barcode: pw.Barcode.qrCode(),
                        data: qrLink,
                        width: 65,
                        height: 65,
                      ),
                      pw.SizedBox(height: 6),
                      pw.Text("www.e-kassa.az", style: textStyle.copyWith(fontSize: 7)),
                    ],
                  ),
                ),
              ] else ...[
                pw.Center(
                  child: pw.Text(
                    storeInfo?.taxName ?? "",
                    style: pw.TextStyle(font: boldFont, fontSize: 7),
                    textAlign: pw.TextAlign.center,
                  ),
                ),
                pw.Text("Fiskal ID: ${fiscalId.isEmpty ? 'OFFLINE' : fiscalId}", style: textStyle),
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
                        pw.Text(
                          "Çeki yoxlamaq üçün sayt\n    www.e-kassa.gov.az",
                          style: textStyle.copyWith(fontSize: 6),
                        ),
                      ],
                    ),
                  ),
                pw.SizedBox(height: 10),
                pw.Center(child: pw.Text("TƏŞƏKKÜR EDİRİK!", style: boldStyle)),
              ],
            ],
          );
        },
      ),
    );

    final pdfBytes = await pdf.save();

    // 1. Qoşulu printerləri alırıq
    final printers = await Printing.listPrinters();

    // 2. Printeri tapırıq
    Printer? defaultPrinter;

    try {
      // Siyahıda axtarış edirik
      defaultPrinter = printers.firstWhere(
            (p) => p.isDefault, // Siyahı boş deyilsə birincini götürür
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

    Bonuskartimusteriadi = "";
    Bonuskartimusteribonusu = 0.0;
  }


  void _resetForm() {
    setState(() {
      cart.clear();
      nagdController.clear();
      kartController.clear();
      bonusPaymentController.text = "0.00";
      bonusCardController.clear();
      bonusController.clear();
      endirimController.clear();
      selectedCustomerName = null;
      customerBonusBalance = 0.0;
      customerBonustoManatBalance = 0.0;
      activeCustomerId=0;
      activediscountId=0;
      _updateTotal();
    });
    barcodeFocusNode.requestFocus();

  }





  Future<void> _fetchProducts() async {
    try {
      final url = Uri.parse("http://${serverIp.text}:${port.text}/product?db=${database.text}");
      final res = await http.get(url).timeout(const Duration(seconds: 10));

      if (res.statusCode == 200) {
        final List<dynamic> decodedData = jsonDecode(utf8.decode(res.bodyBytes));
        final List<Map<String, dynamic>> fetchedList = List<Map<String, dynamic>>.from(decodedData);

        final db = await DBHelper.initDb();
        await db.transaction((txn) async {
          // 🔥 Əvvəlcə bütün products cədvəlini silirik
          await txn.delete('products');

          // 🔥 Sonra API nəticəsini yazırıq
          for (var item in fetchedList) {
            await txn.insert(
              'products',
              {
                'idn': item['idn']?.toString() ?? "",
                'barcode': item['barcode']?.toString() ?? "",
                'name': item['name'] ?? "",
                'price': item['price'] ?? 0.0,
                'endsatis': item['endsatis'] ?? 0.0,
                'vatType': item['vatType']?.toString() ?? "",
                'alis': item['alis'] ?? 0.0,
                'plu': item['plu']?.toString() ?? "",
                'prefeks': item['prefeks']?.toString() ?? "",
              },
            );
          }
        });

        debugPrint("✅ Məhsullar DB‑yə yazıldı: ${fetchedList.length} ədəd");

        // 🔥 Yazma bitdikdən sonra DB‑dən oxu
        await _loadProductsFromDb();
      }
    } catch (e) {
      debugPrint("❌ Məhsul API xətası: $e");
      if (allProducts.isEmpty) {
        await _loadProductsFromDb();
      }
    }
  }




  Future<void> _syncProductHistory() async {
    try {
      final url = Uri.parse("http://${serverIp.text}:${port.text}/product_history?db=${database.text}");
      final res = await http.get(url).timeout(const Duration(seconds: 10));

      if (res.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        final serverLastProductIdn = decoded["last_product_idn"].toString();

        final db = await DBHelper.initDb();
        final rows = await db.query('settings');
        final localLastProductIdn = rows.isNotEmpty ? rows.first['last_product_idn']?.toString() : "";

        if (localLastProductIdn != serverLastProductIdn) {
          await _fetchProducts();

          if (rows.isNotEmpty) {
            await db.update(
              'settings',
              {"last_product_idn": serverLastProductIdn},
              where: 'id = ?',
              whereArgs: [rows.first['id']],
            );
          } else {
            await db.insert('settings', {"last_product_idn": serverLastProductIdn});
          }

          debugPrint("✅ Məhsul history sync edildi: $serverLastProductIdn");
        } else {
          debugPrint("ℹ️ Məhsullarda dəyişiklik yoxdur.");
        }

      }
    } catch (e) {
      debugPrint("❌ Product history sync xətası: $e");
    }
  }




  Future<void> _loadProductsFromDb() async {
    final db = await DBHelper.initDb();
    final rows = await db.query('products');

    if (!mounted) return;
    setState(() {
      allProducts = rows;
      productsFromApi = rows;
    });

    debugPrint("📦 DB‑dən ${allProducts.length} məhsul gətirildi.");

    // Əgər DB boşdursa → API çağır
    if (rows.isEmpty) {
      await _fetchProducts();
    } else {
      // Əks halda API‑ni background‑da çağır, UI bloklanmasın
      _syncProductHistory();
    }
  }



  void _playInstantSound(bool isSuccess) {
    final player = isSuccess ? _successPlayer : _errorPlayer;

    // .then və ya await istifadə etmədən birbaşa əmr veririk
    // Səsi dərhal sıfıra çəkirik və başladırıq
    player.stop().then((_) {
      player.resume();
    });
  }

  String Bonuskartimusteriadi="";

  double Bonuskartimusteribonusu= 0.0;


  Future<void> _checkCustomerBonus(String code) async {
    // Əvvəlcə DB-dən oxu


    if (code.trim().isEmpty) {
      setState(() {

        bonusPaymentController.text = "0.00";
        bonusCardController.clear();
        bonusController.clear();
        selectedCustomerName = null;
        Bonuskartimusteriadi ="";
        Bonuskartimusteribonusu = 0.0;
        customerBonusBalance = 0.0;
        customerBonustoManatBalance = 0.0;
        activeCustomerId=0;

      });
      bonusController.clear();
      return;
    }

    if (allBonuses.isEmpty) {
      await _loadBonusesFromDb();
    }

    // DB-dən oxunan siyahıda müştəri axtar
    final customer = allBonuses.firstWhere(
          (c) => c['kod'].toString().trim() == code.trim(),
      orElse: () => {},
    );

    if (customer.isNotEmpty) {
      if (!mounted) return;

      setState(() {
        selectedCustomerName = customer['kontragent']?.toString() ?? "";
        customerBonusBalance =
            double.tryParse(customer['bonus'].toString()) ?? 0.0;
        customerBonustoManatBalance =
            double.tryParse(customer['bonusmanat'].toString()) ?? 0.0;
        activeCustomerId =
            int.tryParse(customer['idn'].toString()) ?? 0;
        Bonuskartimusteriadi = customer['kontragent']?.toString() ?? "";
        Bonuskartimusteribonusu =  double.tryParse(customer['bonus'].toString()) ?? 0.0;
      });



      _showSuccess("Müştəri: $selectedCustomerName");
    } else {
      setState(() {
        activeCustomerId = 0;
        selectedCustomerName = null;
        customerBonusBalance = 0.0;
        customerBonustoManatBalance = 0.0;
        bonusPaymentController.text = "0.00";
        bonusCardController.clear();
        bonusController.clear();

        Bonuskartimusteriadi ="";
        Bonuskartimusteribonusu = 0.0;

      });

      _playInstantSound(false);
      _showError("Müştəri tapılmadı!");

    }
  }


  Future<void> _fetchBonuses() async {
    try {
      if (serverIp.text.isEmpty || port.text.isEmpty || database.text.isEmpty) {
        debugPrint("❌ Bonus API çağırışı dayandırıldı: konfiqurasiya boşdur.");
        return;
      }

      final url = Uri.parse("http://${serverIp.text}:${port.text}/bonus?db=${database.text}");
      final res = await http.get(url).timeout(const Duration(seconds: 10));

      if (res.statusCode == 200) {
        final List<dynamic> decodedData = jsonDecode(utf8.decode(res.bodyBytes));
        final List<Map<String, dynamic>> fetchedList = List<Map<String, dynamic>>.from(decodedData);

        final db = await DBHelper.initDb();
        await db.transaction((txn) async {
          await txn.delete('bonuses');
          for (var item in fetchedList) {
            await txn.insert('bonuses', {
              'idn': item['idn'],
              'kod': item['kod']?.toString() ?? "",
              'kontragent': item['kontragent'] ?? "",
              'bonus': item['bonus'] ?? 0,
              'bonusmanat': item['bonusmanat'] ?? 0,
            });
          }
        });

        debugPrint("✅ API-dən ${fetchedList.length} müştəri bonusu yeniləndi.");

        // 🔥 DB-dən oxu
        await _loadBonusesFromDb();
      }
    } catch (e) {
      debugPrint("❌ Bonus API xətası2: $e");
      if (allBonuses.isEmpty) {
        await _loadBonusesFromDb();
      }
    }

  }




  Future<void> _loadBonusesFromDb() async {
    try {
      final db = await DBHelper.initDb();
      final rows = await db.query('bonuses');

      if (!mounted) return;
      setState(() {
        allBonuses = rows;
      });

      debugPrint("📂 Bonuslar DB-dən yükləndi: ${allBonuses.length}");
    } catch (e) {
      debugPrint("❌ Bonusları DB-dən oxuma xətası: $e");
    }
  }


  void _startPolling() {
    _timer?.cancel();

    _timer = Timer.periodic(const Duration(minutes: 2), (timer) {
      _syncProductHistory();
      _syncSelectedProductHistory();
      _fetchBonuses();
      _syncDiscountCardHistory();
      _checkAndSyncSales();
      _checkAndSyncRefunds();
      _checkAndSyncDeletedHistory();
    });
  }


  bool _isSyncRunning = false;

  Future<void> _checkAndSyncSales() async {
    if (_isSyncRunning) return;
    _isSyncRunning = true;

    try {
      final db = await DBHelper.initDb();
      final rows = await db.query('sales_history', where: 'is_synced = ?', whereArgs: [0]);
      final unsyncedSales = rows.map((row) => Map<String, dynamic>.from(row)).toList();

      if (unsyncedSales.isEmpty) {
        _isSyncRunning = false;
        return;
      }

      for (var sale in unsyncedSales) {
        var items = sale['items'];
        if (items is String) {
          try {
            items = jsonDecode(items);
          } catch (_) {
            items = [];
          }
        }

        bool success = await _processServerSync(sale, items);
        if (success) {
          sale['is_synced'] = 1;
          await db.update(
            'sales_history',
            {'is_synced': 1},
            where: 'idn = ?',
            whereArgs: [sale['idn']],
          );
        }
      }

      if (mounted) {
        setState(() {
          allSales = unsyncedSales;
        });
      }
    } catch (e) {
      print("🚨 Sync xətası: $e");
    } finally {
      _isSyncRunning = false;
    }
  }

  Future<Map<String, dynamic>?> findEndirimKarti(
      String kod,
      ) async {
    final kartlar =
    await _loadEndirimKartlariFromDb();

    try {
      return kartlar.firstWhere(
            (e) => e["kod"].toString() == kod,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _checkAndSyncRefunds() async {
    print("🔄 Refund sinxronizasiyası yoxlanılır...");
    try {
      final db = await DBHelper.initDb();

      bool hasUpdate = false;

      // 1. Tam refundları yoxla
      final salesRows = await db.query('sales_history', orderBy: 'date DESC');
      final salesHistory = salesRows.map((row) => Map<String, dynamic>.from(row)).toList();

      for (var sale in salesHistory) {
        var items = sale['items'];
        if (items is String) {
          try {
            items = jsonDecode(items);
            sale['items'] = items;
          } catch (_) {
            items = [];
          }
        }

        if (sale['status'] == 'returned' &&
            (sale['is_refund_synced'] == null || sale['is_refund_synced'] == false)) {
          print("📤 Tam refund serverə göndərilir: IDN ${sale['idn']}");
          bool success = await _syncRefundToServer(sale, items, true);
          if (success) {
            sale['is_refund_synced'] = true;
            hasUpdate = true;
            await db.update(
              'sales_history',
              {
                'is_refund_synced': 1,
                'items': jsonEncode(sale['items']),
              },
              where: 'idn = ?',
              whereArgs: [sale['idn']],
            );
            debugPrint("✅ Tam refund təsdiqləndi: ${sale['idn']}");
          }
        }
      }

      // 2. Hissə-hissə refundları yoxla
      final refundRows = await db.query('refund_history', where: 'synced = 0');
      final refundHistory = refundRows.map((row) => Map<String, dynamic>.from(row)).toList();

      for (var refund in refundHistory) {
        print("📤 Məhsul refund serverə göndərilir: ${refund['item_code']} (Sale IDN ${refund['sale_idn']})");

        // Burada sadəcə bir item göndəririk
        bool success = await _syncRefundToServer({
          'idn': refund['sale_idn'],
          'cashier_id': refund['cashier_id'],
        }, [refund], false);

        if (success) {
          hasUpdate = true;
          await db.update(
            'refund_history',
            {'synced': 1},
            where: 'id = ?',
            whereArgs: [refund['id']],
          );
          debugPrint("✅ Məhsul refund təsdiqləndi: ${refund['item_code']}");
        }
      }

      if (hasUpdate) {
        print("💾 Refund statusları yeniləndi.");
        if (mounted) {
          setState(() {
            allSales = salesHistory;
          });
        }
      }
    } catch (e) {
      print("🚨 Refund sync xətası: $e");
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
          setState(() => isOnline = true);
          return true;
        }
        return false;
      } else {
        print("❌ Server Xətası: ${response.statusCode}");
        setState(() => isOnline = false);
        return false;
      }
    } catch (e) {
      print("❌ SYNC ERROR: $e");
      setState(() => isOnline = false);
      return false;
    }
  }


  Future<int> _getNextSaleIdn() async {
    final db = await DBHelper.initDb();
    final rows = await db.query('settings', limit: 1);
    int lastIdn = 100000000; // başlanğıc baza IDN
    if (rows.isNotEmpty && rows.first['last_sale_idn'] != null) {
      lastIdn = int.tryParse(rows.first['last_sale_idn'].toString()) ?? lastIdn;
    }
    final nextIdn = lastIdn + 1;
    // settings yenilə
    if (rows.isNotEmpty) {
      await db.update(
        'settings',
        {'last_sale_idn': nextIdn.toString()},
        where: 'id = ?',
        whereArgs: [rows.first['id']],
      );
    } else {
      await db.insert('settings', {'last_sale_idn': nextIdn.toString()});
    }

    return nextIdn;
  }





  Future<void> _syncSelectedProductHistory() async {
    try {
      final url = Uri.parse("http://${serverIp.text}:${port.text}/product_history?db=${database.text}");
      final res = await http.get(url).timeout(const Duration(seconds: 30));

      if (res.statusCode == 200) {
        final decoded = jsonDecode(utf8.decode(res.bodyBytes));
        final serverLastSelectedIdn = decoded["last_product_idn"].toString();

        final db = await DBHelper.initDb();
        final rows = await db.query('settings');
        final localLastSelectedIdn = rows.isNotEmpty ? rows.first['last_product_idn']?.toString() : "";

        if (localLastSelectedIdn != serverLastSelectedIdn) {
          // 🔥 dəyişiklik var → seçilmiş məhsulları yenidən çəkirik
          await _fetchSelectedProducts(serverLastSelectedIdn);
        } else {
          debugPrint("ℹ️ Seçilmiş məhsullarda dəyişiklik yoxdur.");
        }
      }
    } catch (e) {
      debugPrint("❌ Seçilmiş məhsul history sync xətası: $e");
    }
  }


  Future<void> _fetchSelectedProducts(String serverLastSelectedIdn) async {
    try {
      if (serverIp.text.isEmpty || port.text.isEmpty || database.text.isEmpty) {
        debugPrint("❌ Seçilmiş məhsul API çağırışı dayandırıldı: konfiqurasiya boşdur.");
        return;
      }

      final url = Uri.parse("http://${serverIp.text}:${port.text}/productselected?db=${database.text}");
      final res = await http.get(url).timeout(const Duration(seconds: 60));

      if (res.statusCode == 200) {
        final List<dynamic> decodedData = jsonDecode(utf8.decode(res.bodyBytes));
        final List<Map<String, dynamic>> fetchedList = List<Map<String, dynamic>>.from(decodedData);

        final db = await DBHelper.initDb();
        await db.transaction((txn) async {
          await txn.delete('selected_products');
          for (var item in fetchedList) {
            await txn.insert('selected_products', {
              'idn': item['idn']?.toString() ?? "",
              'barcode': item['barcode']?.toString() ?? "",
              'name': item['name'] ?? "",
              'price': item['price'] ?? 0.0,
              'endsatis': item['endsatis'] ?? 0.0,
              'vatType': item['vatType']?.toString() ?? "",
              'alis': item['alis'] ?? 0.0,
              'plu': item['plu']?.toString() ?? "",
              'prefeks': item['prefeks']?.toString() ?? "",
              'type_id': int.tryParse(item['type_id']?.toString() ?? "") ?? 0,
              'type_name': item['type_name'] ?? "",
            });
          }
        });

        final rows = await db.query('settings');
        if (rows.isNotEmpty) {
          await db.update(
            'settings',
            {"last_product_idn": serverLastSelectedIdn},
            where: 'id = ?',
            whereArgs: [rows.first['id']],
          );
        }

        if (!mounted) return;
        setState(() {
          allSelectedProducts = fetchedList;
        });
        _refreshTypesFromSelected(fetchedList);


        debugPrint("✅ Seçilmiş məhsullar DB‑yə yazıldı: ${allSelectedProducts.length} ədəd");
      }
    } catch (e) {
      debugPrint("❌ Seçilmiş məhsul API xətası: $e");
      if (allSelectedProducts.isEmpty) {
        await _loadSelectedProductsFromDb();
      }
    }
  }


  Future<void> _loadSelectedProductsFromDb() async {
    try {
      final db = await DBHelper.initDb();
      final rows = await db.query('selected_products');

      if (!mounted) return;
      setState(() {
        allSelectedProducts = rows;
        selectedproductsFromApi = rows;
      });
      _refreshTypesFromSelected(rows);
      debugPrint("📂 Seçilmişlər DB‑dən yükləndi: ${rows.length}");
    } catch (e) {
      debugPrint("❌ Seçilmişləri DB‑dən oxuma xətası: $e");
    }
  }

  void _refreshTypesFromSelected(List<Map<String, dynamic>> data) {
    final uniqueTypes = <int, String>{};
    for (var p in data) {
      int? tId = int.tryParse(p['type_id']?.toString() ?? "");
      if (tId != null) {
        uniqueTypes[tId] = p['type_name'] ?? "Kateqoriya $tId";
      }
    }

    setState(() {
      types = uniqueTypes.entries
          .map((e) => {"id": e.key, "name": e.value})
          .toList();
      // ❌ Burada selectedTypeId = types.first['id']; yazma
    });
  }




  Future<void> _syncDiscountCardHistory() async {
    try {
      final url = Uri.parse("http://${serverIp.text}:${port.text}/discount_card_history?db=${database.text}");
      final res = await http.get(url).timeout(const Duration(seconds: 10));

      if (res.statusCode == 200) {
        final data = jsonDecode(utf8.decode(res.bodyBytes));
        final db = await DBHelper.initDb();

        final rows = await db.query('settings');
        final lastDiscountCardIdn = rows.isNotEmpty ? rows.first['last_discount_card_idn']?.toString() ?? "" : "";
        final apiMaxIdn = data['last_discount_card_idn'].toString();

        if (apiMaxIdn != lastDiscountCardIdn) {
          // 🔥 dəyişiklik var → endirim kartlarını yenidən çəkirik
          await _syncEndirimKartlariWithApi();
          await db.update('settings', {'last_discount_card_idn': apiMaxIdn});
        } else {
          debugPrint("ℹ️ Endirim kartlarında dəyişiklik yoxdur.");
        }
      }
    } catch (e) {
      debugPrint("❌ Endirim kart history sync xətası: $e");
    }
  }


  Future<void> _syncEndirimKartlariWithApi() async {
    try {
      final url = Uri.parse(
        "http://${serverIp.text}:${port.text}/endirimkartlari?db=${database.text}",
      );

      final res = await http.get(url).timeout(const Duration(seconds: 10));

      if (res.statusCode == 200) {
        final List<dynamic> decodedData = jsonDecode(utf8.decode(res.bodyBytes));
        List<Map<String, dynamic>> fetchedList = List<Map<String, dynamic>>.from(decodedData);

        final db = await DBHelper.initDb();

        // 🔥 Transaction içində yazırıq ki, kilidlənmə olmasın
        await db.transaction((txn) async {
          await txn.delete('discount_cards');
          for (var item in fetchedList) {
            await txn.insert('discount_cards', {
              'idn': item['idn']?.toString() ?? "",
              'kod': item['kod']?.toString() ?? "",
              'kontragent': item['kontragent'] ?? "",
            });
          }
        });

        debugPrint("✅ Endirim kartları DB‑yə yazıldı: ${fetchedList.length}");
      }
    } catch (e) {
      debugPrint("❌ Endirim kartları sync xətası: $e");
    }
  }



  Future<List<Map<String, dynamic>>> _loadEndirimKartlariFromDb() async {
    try {
      final db = await DBHelper.initDb();
      final rows = await db.query('discount_cards');

      debugPrint("📂 Endirim kartları DB‑dən yükləndi: ${rows.length}");
      return rows;
    } catch (e) {
      debugPrint("❌ Endirim kartları DB‑dən oxunmadı: $e");
      return [];
    }
  }

  Future<void> _connect() async {
    if (!mounted || isLoadingProducts) return;

    setState(() {
      isLoadingProducts = true;
      isOnline = false;
    });

    try {
      await Future.wait([
        _fetchBonuses(),
        _syncProductHistory(),
        _syncSelectedProductHistory(),
        _syncDiscountCardHistory(),
        _checkAndSyncSales(),
        _checkAndSyncRefunds(),
        _checkAndSyncDeletedHistory(),
      ]);

      if (!mounted) return;
      setState(() {
        isOnline = true;
      });
    } catch (e) {
      debugPrint("❌ Sync error: $e");
      if (!mounted) return;
      setState(() {
        isOnline = false;
      });
    } finally {
      if (mounted) {
        setState(() {
          isLoadingProducts = false;
        });
        // 🔑 Xəta olsa belə background polling-i mütləq başlatırıq
        _startPolling();
      }
    }
  }

  String nbaCashRegisterFactoryNumber = "";

  Future<Map<String, dynamic>?> sendRequest(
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

      final url = Uri.parse("http://$ip:$port");

      final Map<String, dynamic> payloadData = {
        ...?extraData,
      };

      final Object requestBody;

      if (selectedProvider == "NBA" && method == "getInfo") {
        requestBody = {
          "parameters": {},
          "operationId": "getInfo",
          "version": 1,
        };
      } else if (selectedProvider == "NBA" && method == "login") {
        final String pinValue = password.text.trim();

        final String factoryNumber =
        (payloadData["cashregister_factory_number"]?.toString().trim().isNotEmpty == true)
            ? payloadData["cashregister_factory_number"].toString().trim()
            : nbaCashRegisterFactoryNumber.trim();

        requestBody = {
          "parameters": {
            "pin": pinValue,
            "role": "user",
            "cashregister_factory_number": factoryNumber,
          },
          "operationId": "toLogin",
          "version": 1,
        };
      } else if (selectedProvider == "NBA" && method == "logout") {
    final String tokenValue =
    (payloadData["access_token"]?.toString().trim().isNotEmpty == true)
    ? payloadData["access_token"].toString().trim()
        : (_nbaAccessToken?.trim() ?? "");

    requestBody = {
    "parameters": {
    "access_token": tokenValue,
    },
    "operationId": "toLogout",
    "version": 1,
    };

    } else if (selectedProvider == "NBA" && method == "controlTape") {
    final String tokenValue =
    (payloadData["access_token"]?.toString().trim().isNotEmpty == true)
    ? payloadData["access_token"].toString().trim()
        : (_nbaAccessToken?.trim() ?? "");

    requestBody = {
    "parameters": {
    "access_token": tokenValue,
    },
    "operationId": "getControlTape",
    "version": 1,
    };
    }

      else {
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

  void _showError(String msg) {
    // Əvvəlki mesajı dərhal sil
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
    // Əvvəlki mesajı dərhal sil
    messengerKey.currentState?.removeCurrentSnackBar();

    messengerKey.currentState?.showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: Colors.green,
        duration: const Duration(milliseconds: 800), // Uğur mesajı daha tez itsin
      ),
    );
  }
  void _showErroryellow(String msg) {
    messengerKey.currentState?.removeCurrentSnackBar();
    messengerKey.currentState?.showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(color: Colors.black)),
        backgroundColor: Colors.yellowAccent,
        duration: const Duration(seconds: 2),
      ),
    );
  }



  void _handleBarcodeSubmit(String value) {
    if (value.isEmpty) {
      barcodeFocusNode.requestFocus();
      return;
    }



    String target = value.trim();

    try {
      Map<String, dynamic>? product;
      double weight = 1.0;

      // 2️⃣ Məhsul axtar
      try {
        product = allProducts.firstWhere(
              (p) => p['barcode'].toString().trim() == target,
        );
      } catch (e) {
        // 3️⃣ Əgər məhsul da tapılmadısa → tərəzi məntiqi
        if ((target.startsWith(ededperfeks.text) || target.startsWith(cekiperfeks.text)) &&
            target.length == 13) {
          String rawPlu = target.substring(2, 7);
          String pluCode = int.parse(rawPlu).toString();
          String weightPart = target.substring(7, 12);

          if (target.startsWith(ededperfeks.text)) {
            weight = double.tryParse(weightPart) ?? 1.0;
          } else {
            weight = (double.tryParse(weightPart) ?? 0.0) / 1000;
          }

          product = allProducts.firstWhere(
                (p) =>
            p['barcode'].toString() == pluCode ||
                p['plu'].toString() == pluCode ||
                p['barcode'].toString() == rawPlu,
            orElse: () => throw Exception("Məhsul tapılmadı"),
          );
        } else {
          rethrow;
        }
      }

      // 4️⃣ Məhsul tapılıbsa səbətə əlavə et
      if (product != null) {
        double price = hasDiscountCard
            ? double.tryParse(product['endsatis']?.toString() ?? "0") ?? 0.0
            : double.tryParse(product['price']?.toString() ?? "0") ?? 0.0;

        if (price <= 0) {
          _playInstantSound(false);
          barcodeController.clear();
          barcodeFocusNode.requestFocus();
          return;
        }

        _addToCart({
          "barcode": product['barcode'],
          "name": product['name'],
          "price": price,
          "endsatis": product['endsatis'] ?? product['price'] ?? 0.0,
          "qty": weight,
          'vatType': product['vatType'],
          "amount": roundTo2(price * weight),
          "prefeks": product['prefeks'] ?? "",
        });

        setState(() {
          lastAddedBarcode = product?['barcode'].toString();
        });

        Future.delayed(const Duration(seconds: 200), () {
          if (mounted) {
            setState(() {
              lastAddedBarcode = null;
            });
          }
        });

        _playInstantSound(true);
      }
    } catch (e) {
      _playInstantSound(false);
      _showError("Məhsul tapılmadı: $target");
      debugPrint("⚠️ Məhsul tapılmadı: $target");
    }

    barcodeController.clear();
    barcodeFocusNode.requestFocus();
  }



  Future<void> _saveClearHistory(List<dynamic> cartItems) async {
    try {
      final db = await DBHelper.initDb();

      for (var item in cartItems) {
        await db.insert('deleted_history', {
          'cashier_id': activeCashierId,
          'kassa': int.tryParse(cashierNo.text) ?? 0,
          'item_code': item['barcode'] ?? '',
          'qty': item['qty'] ?? 0,
          'price': item['price'] ?? 0,
          'deleted_date': DateTime.now().toIso8601String(),
          'synced': 0, // default olaraq unsynced
        });
      }

      debugPrint("✅ deleted_history cədvəlinə ${cartItems.length} məhsul yazıldı");
    } catch (e) {
      debugPrint("🚨 deleted_history DB-yə yazılma xətası: $e");
    }
  }


  String normalizeMethod(String input) {
    switch (input.toLowerCase()) {
      case "openshift":
        return "openShift";
      case "closeshift":
        return "closeShift";
      case "getshiftstatus":
        return "getShiftStatus";
      case "sale":
        return "sale";
      case "moneyback":
        return "moneyBack";
      default:
        return input;
    }
  }

  Future<void> sendcommand() async {
    String method = normalizeMethod(commandController.text.trim());

    final res = await sendRequest(method);

    if (res == null) return;

    String code = res["code"]?.toString() ?? "";
    String message = res["message"] ?? "Cavab yoxdur";

    if (code == "0") {
      _showSuccess("Uğurlu əməliyyat");
    } else if (code == "999") {
      _showErroryellow(message);
    } else {
      _showError(message);
    }
  }



// Login

  Future<String?> loginAndGetToken() async {
    try {
      final Map<String, dynamic> payload = {
        "username": username.text.trim(),
        "password": password.text.trim(),
      };


      final res = await sendRequest("login", extraData: payload);


      if (res == null) {
        if (mounted) {
          _showError("NBA terminaldan cavab alınmadı (bağlantı və ya parametr xətası).");
        }
        return null;
      }

      final String code = res["code"]?.toString().trim() ?? "";
      final dynamic dataObj = res["data"];

      final String? token = (res["access_token"]?.toString().isNotEmpty == true
          ? res["access_token"]?.toString()
          : null) ??
          (dataObj is Map
              ? dataObj["access_token"]?.toString()
              : null);

      if (code == "0") {
        if (token != null && token.isNotEmpty) {
          _nbaAccessToken = token;
          return token;
        } else {
          if (mounted) {
            _showError("Login uğurlu göründü, amma access_token boş gəldi.");
          }
          return null;
        }
      } else {
        final String errMsg = res["message"]?.toString().trim().isNotEmpty == true
            ? res["message"].toString()
            : "Login xətası (code: $code)";
        if (mounted) {
          _showError(errMsg);
        }
        return null;
      }
    } catch (e, stack) {
      debugPrint("❌ loginAndGetToken xətası: $e");
      debugPrint("$stack");
      if (mounted) {
        _showError("Token alınarkən xəta baş verdi: $e");
      }
      return null;
    }
  }


  Future<void> _saveData() async {
    final db = await DBHelper.initDb();

    try {
      await db.transaction((txn) async {
        final batch = txn.batch();

        // 1. Cart səbəti
        batch.delete('cart_items');
        for (final item in cart) {
          batch.insert('cart_items', {
            "barcode": item['barcode'],
            "name": item['name'],
            "price": item['price'],
            "qty": item['qty'],
            "vatType": item['vatType'],
            "amount": item['amount'],
          });
        }

        // 2. Pending Sales
        // 1. Əvvəlcə cədvəldəki bütün aktiv satışları "silinmiş" (is_deleted = 1) kimi işarələyirik
        batch.update(
          'pending_sales',
          {'is_deleted': 1},
          where: 'is_deleted = 0', // Yalnız hələ silinməmiş olanları 1 edirik
        );

// 2. Hazırda siyahıda olan satışları daxil edirik və ya yeniləyirik (is_deleted = 0)
        for (final sale in pendingSales) {
          batch.insert(
            'pending_sales',
            {
              "sale_idn": int.tryParse(sale["idn"].toString()) ?? 0,
              "sale_data": jsonEncode(sale),
              "is_deleted": 0, // Aktiv olduğunu bildiririk
            },
            conflictAlgorithm: ConflictAlgorithm.replace, // eyni sale_idn varsa üzərinə yazar
          );
        }

        // Bütün əməliyyatları tək bir disk sorğusu ilə icra edirik
        await batch.commit(noResult: true);
      });

      debugPrint("✅ Cart və PendingSales təhlükəsiz şəkildə DB-yə yazıldı");
    } catch (e) {
      debugPrint("❌ DB-yə yazarkən xəta baş verdi (Məlumatlar qorundu): $e");
    }
  }





  Future<void> _loadData() async {
    final db = await DBHelper.initDb();

    final cartRows = await db.query("cart_items");
    //final pendingRows = await db.query("pending_sales");
    final pendingRows = await db.query(
      "pending_sales",
      where: "is_deleted = 0",
    );

    setState(() {
      // 🔹 Cart səbəti DB-dən oxuyuruq
      cart = cartRows.map((e) => Map<String, dynamic>.from(e)).toList();

      // 🔹 Pending satışları DB-dən oxuyuruq
      pendingSales = pendingRows.map((e) =>
      Map<String, dynamic>.from(jsonDecode(e["sale_data"].toString()))
      ).toList();
      _updateTotal();
    });

    debugPrint("📂 Cart və PendingSales DB-dən oxundu");
  }

  void _updateTotal() {
    int totalQepik = 0;

    for (var item in cart) {
      double qty = roundQty(item['qty']);

      // 1. Əsas/Kart qiyməti (Endirim kartı varsa `endsatis`, yoxdursa `price`)
      double baseUnitPrice = hasDiscountCard
          ? (double.tryParse(item['endsatis'].toString()) ?? 0.0)
          : (double.tryParse(item['price'].toString()) ?? 0.0);

      // 2. Tətbiq edilən faiz endiriminə görə bir vahidin endirimli qiyməti
      double discountedUnitPrice = baseUnitPrice * (1 - (globalDiscountPercent / 100));

      // Qəpik yuvarlaqlaşdırması (Dəqiq maliyyə hesabatı üçün)
      int priceQepik = toQepik(roundPrice(discountedUnitPrice));
      int itemTotalQepik = (qty * priceQepik).round();

      // Məhsulun ümumi məbləği və vahid endirim məbləği
      item['discount_percent'] = globalDiscountPercent;
      item['unit_discount'] = baseUnitPrice - discountedUnitPrice; // Vahid məhsula düşən endirim
      item['amount'] = fromQepik(itemTotalQepik);

      totalQepik += itemTotalQepik;
    }

    setState(() {
      total = fromQepik(totalQepik);
      _calculateChange();
      _saveData();
    });
  }

  void _calculateChange() {

    int nagdQepik = toQepik(
      double.tryParse(nagdController.text) ?? 0,
    );

    int kartQepik = toQepik(
      double.tryParse(kartController.text) ?? 0,
    );

    int totalQepik = toQepik(total);

    int paidQepik =
        nagdQepik + kartQepik;

    int qaytarilanQepik =
        paidQepik - totalQepik;
    setState(() {

      qaytarilan =
      qaytarilanQepik > 0
          ? fromQepik(qaytarilanQepik)
          : 0;
    });
  }


  void _scrollToIndex(int index) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {

        double itemHeight = 80.0;
        double targetOffset = index * itemHeight;

        // Əgər hədəf çox aşağıdadırsa, oraya sürüşdür
        _scrollController.animateTo(
          targetOffset,
          duration: const Duration(milliseconds: 500),
          curve: Curves.easeInOut,
        );
      }
    });
  }

  Future<void> _showPercentDiscountDialog() async {
    // 🛑 Əgər artıq dialoq açıqdırsa, təkrar açılmasına icazə vermirik
    if (_isDialogOpen) return;

    setState(() {
      _isDialogOpen = true;
    });

    try {
      String currentInput = globalDiscountPercent > 0
          ? globalDiscountPercent.toStringAsFixed(0)
          : "";
      bool isFirstEntry = true;

      // Fiziki klaviaturanı dinləmək üçün fokus nodu
      final FocusNode dialogFocusNode = FocusNode();

      await showDialog(
        context: context,
        builder: (context) {
          return StatefulBuilder(
            builder: (context, setDialogState) {

              // Rəqəm düymələrinə basıldıqda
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

              // Silmə (Backspace) düyməsi
              void onDelete() {
                setDialogState(() {
                  if (currentInput.isNotEmpty) {
                    currentInput = currentInput.substring(0, currentInput.length - 1);
                  }
                });
              }

              // Təsdiqləmə funksiyası
              void onConfirm() {
                double enteredPercent = double.tryParse(currentInput) ?? 0.0;

                if (enteredPercent > 100) {
                  _showError("Endirim faizi 100%-dən çox ola bilməz!");
                  return;
                }

                setState(() {
                  globalDiscountPercent = enteredPercent;
                  _updateTotal();
                });
                Navigator.pop(context);
              }

              // Endirimi tam sıfırlamaq üçün
              void onReset() {
                setState(() {
                  globalDiscountPercent = 0.0;
                  _updateTotal();
                });
                Navigator.pop(context);
              }

              return Dialog(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: RawKeyboardListener( // Fiziki klaviatura dinləyicisi
                  focusNode: dialogFocusNode,
                  autofocus: true,
                  onKey: (event) {
                    if (event is RawKeyDownEvent) {
                      final String? character = event.character;

                      // Rəqəmlər və nöqtə
                      if (character != null && RegExp(r'[0-9.]').hasMatch(character)) {
                        onDigitPress(character);
                      }
                      // Silmə düyməsi (Backspace)
                      else if (event.logicalKey == LogicalKeyboardKey.backspace) {
                        onDelete();
                      }
                      // Enter düyməsi ilə təsdiqləmə
                      else if (event.logicalKey == LogicalKeyboardKey.enter || event.logicalKey == LogicalKeyboardKey.numpadEnter) {
                        onConfirm();
                      }
                    }
                  },
                  child: Container(
                    width: 320,
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.percent_rounded, color: Colors.orange.shade800, size: 24),
                            const SizedBox(width: 8),
                            Text(
                              "Faiz Endirimi",
                              style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.blueGrey.shade800
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),

                        // Displey Hissəsi
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
                          decoration: BoxDecoration(
                            color: Colors.orange.shade50.withOpacity(0.5),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.orange.shade200, width: 2),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                "Endirim:",
                                style: TextStyle(fontSize: 14, color: Colors.orange.shade900, fontWeight: FontWeight.bold),
                              ),
                              Text(
                                "${currentInput.isEmpty ? "0" : currentInput} %",
                                style: TextStyle(
                                    fontSize: 32,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 1.2,
                                    color: Colors.orange.shade900
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),

                        // Rəqəmsal Klaviatura (Kalkulyator)
                        GridView.count(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          crossAxisCount: 3,
                          mainAxisSpacing: 10,
                          crossAxisSpacing: 10,
                          childAspectRatio: 1.4,
                          children: [
                            for (var i = 1; i <= 9; i++)
                              _calcBtn("$i", () => onDigitPress("$i")),
                            _calcBtn(".", () {
                              setDialogState(() {
                                if (isFirstEntry) { currentInput = "0."; isFirstEntry = false; }
                                else if (!currentInput.contains(".")) { currentInput += "."; }
                              });
                            }),
                            _calcBtn("0", () => onDigitPress("0")),
                            _calcBtn("⌫", () => onDelete(), color: Colors.orange.shade50, textColor: Colors.orange.shade900),
                          ],
                        ),
                        const SizedBox(height: 24),

                        // Alt Aməliyyat Düymələri
                        Row(
                          children: [
                            // 1. LƏĞV ET DÜYMƏSİ
                            Expanded(
                              child: OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 4), // Daxili boşluğu azaldırıq
                                  side: BorderSide(color: Colors.grey.shade400),
                                ),
                                onPressed: () => Navigator.pop(context),
                                child: const FittedBox(
                                  fit: BoxFit.scaleDown, // Mətn sığmazsa ölçüsünü kiçildir
                                  child: Text(
                                    "Ləğv et",
                                    maxLines: 1,
                                    style: TextStyle(color: Colors.black87),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),

                            // 2. SIFIRLA DÜYMƏSİ
                            Expanded(
                              child: OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 4),
                                  side: const BorderSide(color: Colors.redAccent),
                                  foregroundColor: Colors.red,
                                ),
                                onPressed: onReset,
                                child: const FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    "Sıfırla",
                                    maxLines: 1,
                                    style: TextStyle(fontWeight: FontWeight.bold),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),

                            // 3. TƏSDİQLƏ DÜYMƏSİ
                            Expanded(
                              child: ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 4),
                                  backgroundColor: Colors.orange.shade700,
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                ),
                                onPressed: onConfirm,
                                child: const FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    "Təsdiqlə",
                                    maxLines: 1,
                                    style: TextStyle(fontWeight: FontWeight.bold),
                                  ),
                                ),
                              ),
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
    } finally {
      // 🛑 Dialoq bağlandıqda (və ya xəta baş verdikdə) kilidi dərhal açırıq
      if (mounted) {
        setState(() {
          _isDialogOpen = false;
        });
      }
    }
  }

  Future<void> _addToCart(Map<String, dynamic> newItem) async {
    setState(() {
      int index = cart.indexWhere(
            (item) => item['barcode'] == newItem['barcode'],
      );

      // Qiyməti seçmək üçün endirim kartı yoxlaması
      double selectedPrice;
      if (hasDiscountCard) {
        selectedPrice = roundPrice(newItem['endsatis'] ?? newItem['price']);
      } else {
        selectedPrice = roundPrice(newItem['price']);
      }




      if (index != -1 && newItem['prefeks'] != 'çəki' || newItem['plu'] != null) {
        // Miqdarı artır
        cart[index]['qty'] += newItem['qty'];

        // ROUND QTY
        double qty = roundQty(cart[index]['qty']);

        // ROUND PRICE
        double price = roundPrice(cart[index]['price']);

        // Əgər endirim kartı aktivdirsə, səbətdəki qiyməti də dəyiş
        if (hasDiscountCard) {
          price = roundPrice(cart[index]['endsatis'] ?? cart[index]['price']);
          cart[index]['price'] = price;
        }

        // QƏPİK HESABLAMA
        int amountQepik = (qty * toQepik(price)).round();

        // YEKUN MƏBLƏĞ
        cart[index]['amount'] = fromQepik(amountQepik);

        // Fokus
        _scrollToIndex(index);
      } else {
        // Yeni məhsul
        double qty = roundQty(newItem['qty']);

        int amountQepik = (qty * toQepik(selectedPrice)).round();

        newItem['price'] = selectedPrice; // 🔥 Qiyməti endirimli saxla
        newItem['amount'] = fromQepik(amountQepik);

        cart.insert(0, newItem);

        _scrollToIndex(0);
      }

      lastAddedBarcode = newItem['barcode'].toString();
      _updateTotal();
    });
  }


  Future<void> _showPaymentInput(String label, TextEditingController controller) async {

    // 🛑 Əgər artıq dialoq açıqdırsa, təkrar açma!
    if (_isDialogOpen) return;

    setState(() {
      _isDialogOpen = true;
    });

    try
    {
      String currentInput = controller.text == "0.00" ? "" : controller.text;
      bool isFirstEntry = true;
      // Fiziki klaviaturanı dinləmək üçün fokus
      final FocusNode dialogFocusNode = FocusNode();

      await showDialog(
        context: context,
        builder: (context) {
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
                  }
                });
              }

              return Dialog(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                child: RawKeyboardListener( // Fiziki klaviaturanı dinləyirik
                  focusNode: dialogFocusNode,
                  autofocus: true,
                  onKey: (event) {
                    if (event is RawKeyDownEvent) {
                      final String? character = event.character;
                      // Rəqəmlər və nöqtə
                      if (character != null && RegExp(r'[0-9.]').hasMatch(character)) {
                        onDigitPress(character);
                      }
                      // Silmə düyməsi (Backspace)
                      else if (event.logicalKey == LogicalKeyboardKey.backspace) {
                        onDelete();
                      }
                      // Enter düyməsi ilə təsdiq
                      else if (event.logicalKey == LogicalKeyboardKey.enter) {
                        setState(() {
                          controller.text = currentInput.isEmpty ? "0.00" : currentInput;
                          _updateTotal();
                        });
                        Navigator.pop(context);
                      }
                    }
                  },
                  child: Container(
                    width: 320,
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          label,
                          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.blueGrey.shade800),
                        ),
                        const SizedBox(height: 16),

                        // Displey
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
                          decoration: BoxDecoration(
                            color: Colors.grey.shade100,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.blue.shade200, width: 2),
                          ),
                          child: Text(
                            currentInput.isEmpty ? "0" : currentInput,
                            style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w900, letterSpacing: 1.2),
                            textAlign: TextAlign.right,
                          ),
                        ),
                        const SizedBox(height: 20),

                        // Klaviatura düymələri
                        GridView.count(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          crossAxisCount: 3,
                          mainAxisSpacing: 10,
                          crossAxisSpacing: 10,
                          childAspectRatio: 1.4,
                          children: [
                            for (var i = 1; i <= 9; i++)
                              _calcBtn("$i", () => onDigitPress("$i")),
                            _calcBtn(".", () {
                              setDialogState(() {
                                if (isFirstEntry) { currentInput = "0."; isFirstEntry = false; }
                                else if (!currentInput.contains(".")) { currentInput += "."; }
                              });
                            }),
                            _calcBtn("0", () => onDigitPress("0")),
                            _calcBtn("⌫", () => onDelete(), color: Colors.orange.shade50, textColor: Colors.orange.shade900),
                          ],
                        ),
                        const SizedBox(height: 24),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () => Navigator.pop(context),
                                child: const Text("Ləğv et"),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: ElevatedButton(
                                style: ElevatedButton.styleFrom(backgroundColor: Colors.blue.shade700, foregroundColor: Colors.white),
                                onPressed: () {
                                  setState(() {
                                    controller.text = currentInput.isEmpty ? "0.00" : currentInput;
                                    _updateTotal();
                                  });
                                  Navigator.pop(context);
                                },
                                child: const Text("Təsdiqlə"),
                              ),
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
    } finally {
      // 🛑 Dialoq bağlandıqda (və ya xəta baş verdikdə) kilidi açırıq
      if (mounted) {
        setState(() {
          _isDialogOpen = false;
        });
      }
    }

  }

  void _holdCurrentSale() {
    if (cart.isEmpty) return;

    setState(() {
      pendingSales.add({
        "idn": DateTime.now().millisecondsSinceEpoch,
        "items": List<Map<String, dynamic>>.from(cart),
      });

      cart.clear();
      nagdController.clear();
      kartController.clear();
      bonusController.clear();
      bonusPaymentController.clear();

      _updateTotal();
    });

    _saveData();
  }

  Widget _buildProductListSection() {
    final query = searchController.text.trim().toLowerCase();
    final pluQuery = pluSearchController.text.trim();

    // 1. Axtarış xanaları boşdursa BÜTÜN məhsulları göstər, doldurulubsa filtrlə
    final displayList = allProducts.where((p) {
      final name    = p['name']?.toString().toLowerCase() ?? "";
      final barcode = p['barcode']?.toString() ?? "";
      final plu     = p['plu']?.toString() ?? "";

      bool matchesQuery = true;
      if (query.isNotEmpty) {
        matchesQuery = name.contains(query) || barcode.contains(query);
      }

      bool matchesPlu = true;
      if (pluQuery.isNotEmpty) {
        matchesPlu = plu.contains(pluQuery);
      }

      return matchesQuery && matchesPlu;
    }).toList();

    return displayList.isEmpty
        ? const Center(child: Text("Məhsul tapılmadı"))
        : _buildProductGrid(displayList);
  }

  void _restoreSale(int index) {
    if (cart.isNotEmpty) return;

    setState(() {
      cart = List<Map<String, dynamic>>.from(
        pendingSales[index]["items"],
      );

      pendingSales.removeAt(index);

      _updateTotal();
    });

    _saveData();
    Navigator.pop(context);
  }

  bool isBonusAvailable = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _pageFocusNode,
      autofocus: true,
      onKeyEvent: (FocusNode node, KeyEvent event) {
        // Proses davam edərkən F düymələri və digər qısayollar işləməsin.
        if (isLoadingProducts) return KeyEventResult.handled;

        if (event is KeyDownEvent) {
          String pressedCombo = _getPressedKeyString(event);
          _handleShortcutTrigger(pressedCombo);
        }
        return KeyEventResult.ignored;
      },
      child: Stack(
        children: [
          // Satış səhifəsinin mövcud məzmunu
          Container(
            color: const Color(0xFFF1F5F9), // Soft Slate background
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: Column(
                    children: [
                      _buildSearchHeader(),
                      const SizedBox(height: 10),
                      Expanded(
                        child: TabBarView(
                          controller: _tabController,
                          children: [
                            _buildProductListSection(),
                            _buildShortcuts(),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(flex: 5, child: _buildCartSection()),
                const SizedBox(width: 16),
                Expanded(flex: 3, child: _buildPaymentSection()),
              ],
            ),
          ),

          // Qoşulma/sinxronizasiya bitənə qədər bütün səhifəni blokla.
          if (isLoadingProducts)
            Positioned.fill(
              child: AbsorbPointer(
                absorbing: true,
                child: Container(
                  color: Colors.black.withOpacity(0.22),
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 28,
                        vertical: 22,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.15),
                            blurRadius: 18,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(
                            width: 38,
                            height: 38,
                            child: CircularProgressIndicator(strokeWidth: 3),
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            "Məlumatlar yenilənir...",
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            "Zəhmət olmasa, prosesin bitməsini gözləyin",
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey.shade600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPaymentSection() {
    isBonusAvailable = selectedCustomerName != null;
    return Container(
      padding: const EdgeInsets.all(20), // Daha geniş boşluq
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24), // Daha yumşaq künclər
        boxShadow: [
          BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 20, offset: const Offset(0, 4)),
        ],
      ),

      child: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Ödəniş Metodları Düymələri
                  _buildPaymentTrigger(
                    "Nağd (${shortcuts['shortcash'] ?? 'F5'})",
                    Icons.payments_rounded,
                    nagdController,
                    const Color(0xFF10B981), // Emerald
                    context, // <-- context əlavə edildi
                  ),
                  const SizedBox(height: 12),
                  _buildPaymentTrigger(
                    "Kart (${shortcuts['shortcard'] ?? 'F6'})",
                    Icons.credit_card_rounded,
                    kartController,
                    const Color(0xFF3B82F6), // Vibrant Blue
                    context, // <-- context əlavə edildi
                  ),

                  // Bonus Bölməsi
                  if (isBonusEnabled) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.purple.withOpacity(0.03),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Colors.purple.withOpacity(0.1)),
                      ),
                      child: Column(
                        children: [
                          TextField(
                            controller: bonusController,
                            style: const TextStyle(fontSize: 14),
                            decoration: InputDecoration(
                              isDense: true,
                              hintText: "Bonus Kartı",
                              prefixIcon: const Icon(Icons.qr_code_scanner_rounded, color: Colors.purple, size: 20),
                              suffixIcon: IconButton(
                                icon: const Icon(Icons.arrow_forward_rounded, color: Colors.purple),
                                onPressed: () => _checkCustomerBonus(bonusController.text),
                              ),
                              filled: true,
                              fillColor: Colors.white,
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: Colors.grey.shade200)),
                            ),
                            onSubmitted: (value) => _checkCustomerBonus(value),
                          ),
                          if (isBonusAvailable) ...[
                            const SizedBox(height: 10),
                            InkWell(
                              onTap: () => _showNumericCalcForBonus(),
                              borderRadius: BorderRadius.circular(12),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                decoration: BoxDecoration(
                                  color: Colors.purple.shade700,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.stars_rounded, color: Colors.white, size: 20),
                                    SizedBox(width: 8),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(selectedCustomerName ?? "",
                                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),

                                          Text("Bonus: $customerBonusBalance | Balans: ${roundTo2(customerBonustoManatBalance)} ₼",
                                              style: TextStyle(color: Colors.purple.shade100, fontSize: 11)),
                                        ],
                                      ),
                                    ),
                                    Text("${bonusPaymentController.text} ₼",
                                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),

                  ],
                  if (isDiscountEnabled) ...[
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.purple.withOpacity(0.03),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Colors.purple.withOpacity(0.1)),
                      ),
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        children: [
                          TextField(
                            controller: endirimController,
                            style: const TextStyle(fontSize: 14),
                            decoration: InputDecoration(
                              isDense: true,
                              hintText: "Endirim Kartı",
                              prefixIcon: const Icon(Icons.qr_code_scanner_rounded, color: Colors.blue, size: 20),
                              suffixIcon: IconButton(
                                icon: const Icon(Icons.arrow_forward_rounded, color: Colors.blue),
                                onPressed: () => _checkDiscountCard(endirimController.text),
                              ),
                              filled: true,
                              fillColor: Colors.white,
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                              enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(color: Colors.grey.shade200)),
                            ),
                            onSubmitted: (value) => _checkDiscountCard(value),
                          ),

                          if (hasDiscountCard==true) ...[
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              decoration: BoxDecoration(
                                color: Colors.blue.shade700,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.person, color: Colors.white, size: 20),
                                  SizedBox(width: 8.w),
                                  Expanded(
                                    child: Text(
                                      "Müştəri: ${discountcardname}",
                                      style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  // Müştəri Siyahısı
                  if (isClientList) ...[
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.blue.withOpacity(0.03),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Colors.blue.withOpacity(0.1)),
                      ),
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // 1. MÜŞTƏRİ SEÇ DÜYMƏSİ
                          ElevatedButton.icon(
                            onPressed: _showCustomerSelectionDialog,
                            icon: const Icon(Icons.person_search_rounded, color: Colors.white, size: 20),
                            label: Text(
                              hasDiscountCard ? "Müştərini Dəyiş (${shortcuts['shortclient'] ?? 'F7'})" : "Müştəri Seç (${shortcuts['shortclient'] ?? 'F7'})",
                              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.blue.shade600,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              elevation: 0,
                            ),
                          ),

                          // 2. SEÇİLMİŞ MÜŞTƏRİ MƏLUMAT PANENİ
                          if (hasDiscountCard) ...[
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(
                                color: Colors.blue.shade700,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.person_pin_rounded, color: Colors.white, size: 22),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        const Text(
                                          "Seçilmiş Müştəri:",
                                          style: TextStyle(color: Colors.white70, fontSize: 10),
                                        ),
                                        Text(
                                          discountcardname!,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  ),
                                  // Müştərini ləğv etmək (silmək) üçün icon
                                  IconButton(
                                    icon: const Icon(Icons.close_rounded, color: Colors.white, size: 18),
                                    onPressed: _removeSelectedCustomer,
                                    tooltip: "Müştərini Sil",
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),

                  ],
                ],
              ),
            ),
          ),

          const Divider(thickness: 1),
          _buildDisplayCard("Qaytarılan Məbləğ", qaytarilan, Colors.red.shade700),
          const Divider(thickness: 1),

          Row(
            children: [
              Expanded(
                child: _buildSmallActionButton(
                  "GÖZLƏT (${shortcuts['shortwait'] ?? 'F2'})",
                  Icons.pause_circle_filled_rounded,
                  const Color(0xFFF59E0B),
                  _holdCurrentSale,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildSmallActionButton(
                  "ÇIXIŞ (${shortcuts['shortexit'] ?? 'ESC'})",
                  Icons.power_settings_new_rounded,
                  const Color(0xFF64748B),
                  _showCashierLoginDialog,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton.icon(
              icon: const Icon(Icons.check_circle_rounded, size: 22),
              label: Text(
                "SATIŞI TAMAMLA (${shortcuts['shortsale'] ?? 'F1'})",
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15, letterSpacing: 0.5),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF10B981),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                elevation: 4,
                shadowColor: const Color(0xFF10B981).withOpacity(0.4),
              ),
              onPressed: isProcessingSale
                  ? null
                  : () {
                if (cart.isEmpty) return;
                _completeSale();
              },
            ),
          ),
          const SizedBox(height: 10),

          Center(child: _buildConnectionStatus()),
          const SizedBox(height: 8),

          if (selectedProvider != "Seçilməyib")
            Container(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
              decoration: BoxDecoration(
                color: isShiftOpen ? const Color(0xFF064E3B).withOpacity(0.4) : const Color(0xFF881337).withOpacity(0.4),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isShiftOpen ? const Color(0xFF10B981).withOpacity(0.5) : const Color(0xFFF43F5E).withOpacity(0.5),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    isShiftOpen ? Icons.check_circle_outline_rounded : Icons.error_outline_rounded,
                    color: isShiftOpen ? const Color(0xFF34D399) : const Color(0xFFFB7185),
                    size: 18,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isShiftOpen ? "Növbə açıqdır" : "Növbə bağlıdır",
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                            color: isShiftOpen ? const Color(0xFF34D399) : const Color(0xFFFB7185),
                          ),
                        ),
                        if (isShiftOpen && shiftOpenTime.isNotEmpty)
                          Text(
                            "Açılış: $shiftOpenTime",
                            style: const TextStyle(fontSize: 10, color: Color(0xFFA7F3D0)),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    constraints: const BoxConstraints(),
                    padding: EdgeInsets.zero,
                    icon: Icon(
                      Icons.refresh_rounded,
                      color: isShiftOpen ? const Color(0xFF34D399) : const Color(0xFFFB7185),
                      size: 20,
                    ),
                    onPressed: () async => await getShiftStatus(),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSearchHeader() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          // Barkod sahəsi
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: barcodeController,
                  focusNode: barcodeFocusNode,
                  autofocus: true,
                  onSubmitted: _handleBarcodeSubmit,
                  decoration: InputDecoration(
                    labelText: "Barkod...",
                    prefixIcon: const Icon(Icons.qr_code),
                    filled: true,
                    fillColor: Colors.grey.shade50,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _buildPendingBadge(),
            ],
          ),
          const SizedBox(height: 10),
          TabBar(
            controller: _tabController,
            indicatorColor: Colors.transparent,
            dividerColor: Colors.transparent,
            labelPadding: const EdgeInsets.symmetric(horizontal: 3),
            tabs: [
              // Məhsullar Tab-ı (Yaşıl)
              Tab(
                child: Container(
                  decoration: BoxDecoration(
                    color: _tabController.index == 0
                        ? const Color(0xFF10B981)
                        : const Color(0xFF10B981).withOpacity(0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: _tabController.index == 0
                          ? Colors.transparent
                          : const Color(0xFF10B981).withOpacity(0.3),
                    ),
                    boxShadow: _tabController.index == 0
                        ? [
                      BoxShadow(
                        color: const Color(0xFF10B981).withOpacity(0.3),
                        blurRadius: 6,
                      ),
                    ]
                        : [],
                  ),
                  child: Center(
                    child: Text(
                      "Məhsullar (${shortcuts['shortfind'] ?? 'F3'})",
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: _tabController.index == 0
                            ? Colors.white
                            : const Color(0xFF10B981),
                      ),
                    ),
                  ),
                ),
              ),

              // Kateqoriyalar Tab-ı (Bənövşəyi)
              Tab(
                child: Container(
                  decoration: BoxDecoration(
                    color: _tabController.index == 1
                        ? const Color(0xFF6366F1)
                        : const Color(0xFF6366F1).withOpacity(0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: _tabController.index == 1
                          ? Colors.transparent
                          : const Color(0xFF6366F1).withOpacity(0.3),
                    ),
                    boxShadow: _tabController.index == 1
                        ? [
                      BoxShadow(
                        color: const Color(0xFF6366F1).withOpacity(0.3),
                        blurRadius: 6,
                      ),
                    ]
                        : [],
                  ),
                  child: Center(
                    child: Text(
                      "Qısayollar (${shortcuts['shortcut'] ?? 'F4'})",
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: _tabController.index == 1
                            ? Colors.white
                            : const Color(0xFF6366F1),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_tabController.index == 0) ...[
            _buildCustomTextField(
              "Məhsul axtar...",
              Icons.search,
              searchController,
              onChanged: (v) => setState(() {}),
            ),
            const SizedBox(height: 8),
            _buildCustomTextField(
              "PLU ilə axtar...",
              Icons.numbers,
              pluSearchController,
              onChanged: (v) => setState(() {}),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPendingBadge() {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          decoration: BoxDecoration(
            color: const Color(0xFFFEF3C7),
            borderRadius: BorderRadius.circular(10),
          ),
          child: IconButton(
            onPressed: _showPendingSalesDialog,
            icon: const Icon(Icons.pause_presentation_rounded, color: Color(0xFFD97706)),
          ),
        ),
        if (pendingSales.isNotEmpty)
          Positioned(
            right: -4,
            top: -4,
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: const BoxDecoration(
                color: Color(0xFFEF4444),
                shape: BoxShape.circle,
              ),
              constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
              child: Text(
                pendingSales.length.toString(),
                style: const TextStyle(fontSize: 10, color: Colors.white, fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildShortcuts() {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border(bottom: BorderSide(color: Colors.grey.shade200)),
          ),
          child: Row(
            children: [
              if (selectedTypeId != null)
                IconButton(
                  icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Color(0xFF2563EB)),
                  onPressed: () => setState(() => selectedTypeId = null),
                ),
              Text(
                selectedTypeId == null
                    ? "KATEQORİYALAR"
                    : types.firstWhere((t) => t['id'] == selectedTypeId)['name']
                    .toString()
                    .toUpperCase(),
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, letterSpacing: 1),
              ),

              const Spacer(),
              if (selectedTypeId == null)
                Icon(Icons.grid_view_rounded, color: Colors.grey.shade400)
              else
                Text("${filteredProducts.length} məhsul", style: TextStyle(color: Colors.grey.shade500)),
            ],
          ),
        ),

        // 🔹 ƏSAS KONTENT (Kateqoriya Grid-i və ya Məhsul Grid-i)
        Expanded(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            child: selectedTypeId == null
                ? _buildCategoryGrid() // Kateqoriyalar Grid-i
                : _buildProductGrid(filteredProducts), // Məhsullar Grid-i
          ),
        ),
      ],
    );
  }



  Widget _buildCategoryGrid() {
    return GridView.builder(
      key: const ValueKey("category_grid"), // Animasiya üçün vacibdir
      padding: const EdgeInsets.all(16),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2, // Bir sırada 4 kateqoriya
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        childAspectRatio: 1.3, // Düymələrin en-hündürlük nisbəti
      ),
      itemCount: types.length,
      itemBuilder: (context, index) {
        final type = types[index];

        // Hər kateqoriya üçün məhsul sayını hesablamaq
        int count = allSelectedProducts.where((p) {
          final pType =
          int.tryParse((p['type_id'] ?? p['class'] ?? p['tip']).toString());

          final typeId = int.tryParse(type['id'].toString());

          return pType == typeId;
        }).length;

        return InkWell(
          onTap: () {
            setState(() => selectedTypeId = type['id']);
            _filterSelected();
          },
          borderRadius: BorderRadius.circular(20),
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.grey.shade200, width: 1.5),
              boxShadow: [
                BoxShadow(color: Colors.black.withOpacity(0.03), blurRadius: 10, offset: const Offset(0, 4)),
              ],
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF2563EB).withOpacity(0.1),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.folder_open_rounded, color: Color(0xFF2563EB), size: 19),
                ),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    type['name'].toString(),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                /* const SizedBox(height: 4),
                Text(
                  "$count məhsul",
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
                ),
                */
              ],
            ),
          ),
        );
      },
    );
  }


  Widget _buildProductGrid(List<Map<String, dynamic>> items) {
    return GridView.builder(
      padding: const EdgeInsets.all(8),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        childAspectRatio: 1.5,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
      ),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];

        return InkWell(
          // 🔥 BURADA: Məhsula klikləyəndə səbətə əlavə edirik
          onTap: () {
            double price;
            if (hasDiscountCard) {
              price = double.tryParse(item['endsatis'].toString()) ?? 0.0;
            } else {
              price = double.tryParse(item['price'].toString()) ?? 0.0;
            }
            _addToCart({
              "barcode": item['barcode'],
              "name": item['name'],
              "price": price,
              "endsatis": item['endsatis'] ?? item['price'] ?? 0.0,
              "qty": 1,
              'vatType': item['vatType'],
              "perfeks": item['perfeks'],
              "amount": price,
            });



            searchController.clear();
            pluSearchController.clear();
            FocusScope.of(context).requestFocus(barcodeFocusNode);

            Future.delayed(const Duration(seconds: 200), () {
              if (mounted) {
                setState(() {
                  lastAddedBarcode = null;
                });
              }
            });
            _playInstantSound(true); // Uğur səsi
          },
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 4)],
              border: Border.all(color: Colors.grey.shade200),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [Text(
                "${item['barcode']}",
                style: const TextStyle(color: Colors.blue, fontWeight: FontWeight.bold, fontSize: 11),
              ),
                const SizedBox(height: 5),
                Text(
                  item['name'] ?? "Adsız",
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 5),

                Text(
                  "${item['price']} ₼",
                  style: const TextStyle(color: Colors.blue, fontWeight: FontWeight.bold),
                ),
              ],
            ),
          ),
        );
      },
    );
  }




  Widget _buildCartSection() {
    return Container(
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.grey.shade200)
      ),
      child: Column(
        children: [
          // BAŞLIQ HISSƏSİ
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            color: Colors.grey.shade50,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Row(
                  children: [
                    Icon(Icons.shopping_basket, color: Colors.blueAccent),
                    SizedBox(width: 10),
                    Text("Satış", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  ],
                ),
                Row(
                  children: [
                    // FAİZ ENDİRİMİ DÜYMƏSİ
                    if (cart.isNotEmpty && isEndirim)
                      ActionChip(
                        avatar: Icon(
                            Icons.percent,
                            size: 16,
                            color: globalDiscountPercent > 0 ? Colors.white : Colors.orange.shade800
                        ),
                        label: Text(
                          globalDiscountPercent > 0 ? "-${globalDiscountPercent.toStringAsFixed(0)}%" : "Endirim %",
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: globalDiscountPercent > 0 ? Colors.white : Colors.orange.shade800,
                          ),
                        ),
                        backgroundColor: globalDiscountPercent > 0 ? Colors.orange : Colors.orange.shade50,
                        side: BorderSide(color: Colors.orange.shade200),
                        onPressed: _showPercentDiscountDialog,
                      ),
                    const SizedBox(width: 6),

                    // SƏBƏTİ TƏMİZLƏ DÜYMƏSİ
                    if (cart.isNotEmpty && isAdmin)
                      IconButton(
                        onPressed: () {
                          showDialog(
                            context: context,
                            builder: (BuildContext context) {
                              return AlertDialog(
                                title: const Text("Səbəti təmizlə?"),
                                content: const Text("Səbətdəki bütün məhsullar silinəcək. Əminsiniz?"),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(context),
                                    child: const Text("Xeyr"),
                                  ),
                                  TextButton(
                                    onPressed: () async {
                                      Navigator.pop(context);
                                      await _saveClearHistory(List.from(cart));
                                      setState(() {
                                        cart.clear();
                                        globalDiscountPercent = 0.0; // Faiz sıfırlanır
                                        _updateTotal();
                                        endirimController.clear();
                                        hasDiscountCard = false;
                                      });
                                    },
                                    child: const Text("Bəli, təmizlə", style: TextStyle(color: Colors.red)),
                                  ),
                                ],
                              );
                            },
                          );
                        },
                        icon: const Icon(Icons.delete_outline, color: Colors.red),
                      )
                    else if (cart.isNotEmpty && !isAdmin)
                      const Icon(Icons.lock_outline, size: 20, color: Colors.grey),
                  ],
                ),
              ],
            ),
          ),

          // SİYAHI HİSSƏSİ
          Expanded(
            child: ListView.separated(
              controller: _scrollController,
              itemCount: cart.length,
              separatorBuilder: (c, i) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final item = cart[index];
                final bool isNew = item['barcode'].toString() == lastAddedBarcode;
                final bool isSelected = index == selectedCartIndex;

                // Qiymətlərin hesablanması
                double baseUnitPrice = hasDiscountCard
                    ? (double.tryParse(item['endsatis'].toString()) ?? 0.0)
                    : (double.tryParse(item['price'].toString()) ?? 0.0);

                double discountAmountPerUnit = baseUnitPrice * (globalDiscountPercent / 100);
                double finalUnitPrice = baseUnitPrice - discountAmountPerUnit;

                return AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  decoration: BoxDecoration(
                    color: isNew
                        ? Colors.blue.withOpacity(0.15)
                        : isSelected
                        ? Colors.orange.withOpacity(0.1)
                        : Colors.transparent,
                    border: Border(
                      left: BorderSide(
                        color: isSelected ? Colors.orange : (isNew ? Colors.blue : Colors.transparent),
                        width: 4,
                      ),
                      bottom: BorderSide(color: Colors.grey.shade200, width: 0.5),
                    ),
                  ),
                  child: ListTile(
                    onTap: () => _showNumericCalc(index),
                    leading: isNew
                        ? const Icon(Icons.star, color: Colors.blueAccent, size: 20)
                        : null,
                    title: Text(
                      item['name'],
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: isNew ? Colors.blue.shade900 : Colors.black,
                      ),
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 4),
                        Text(
                          item['barcode'] ?? "Barkod yoxdur",
                          style: const TextStyle(color: Colors.blue, fontSize: 11, fontFamily: 'monospace'),
                        ),
                        const SizedBox(height: 4),

                        // DƏQİQ QİYMƏT VƏ ENDİRİM VİZUALİZASİYASI
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              "${item['qty']} ${item['prefeks'] == 'çəki' ? 'kq' : 'ədəd'} x ",
                              style: const TextStyle(color: Colors.black87, fontSize: 12, fontWeight: FontWeight.w500),
                            ),

                            // Faiz endirimi varsa köhnə qiyməti göstərib üstündən xətt çəkirik
                            if (globalDiscountPercent > 0) ...[
                              Text(
                                "${baseUnitPrice.toStringAsFixed(2)} ₼",
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Colors.grey,
                                  decoration: TextDecoration.lineThrough,
                                ),
                              ),
                              const SizedBox(width: 4),
                            ],

                            // Son Satış Qiyməti
                            Text(
                              "${finalUnitPrice.toStringAsFixed(2)} ₼",
                              style: TextStyle(
                                color: globalDiscountPercent > 0 ? Colors.red.shade700 : Colors.black,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),

                            // Endirim detalları
                            if (globalDiscountPercent > 0) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                decoration: BoxDecoration(
                                  color: Colors.red.shade50,
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(color: Colors.red.shade100),
                                ),
                                child: Text(
                                  "Endirim: ${(discountAmountPerUnit * item['qty']).toStringAsFixed(2)} ₼ (-${globalDiscountPercent.toStringAsFixed(0)}%)",
                                  style: const TextStyle(fontSize: 10, color: Colors.red, fontWeight: FontWeight.bold),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                    isThreeLine: true,
                    trailing: Text(
                      "${(item['amount'] ?? 0.0).toStringAsFixed(2)} ₼",
                      style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          color: Colors.blueAccent
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          _buildTotalBanner(),
        ],
      ),
    );
  }
  void _updateItemQty(int index, dynamic newQty) {
    double qty = double.tryParse(newQty.toString()) ?? 0;

    setState(() {
      if (qty <= 0) {
        cart.removeAt(index); // Miqdar 0 olsa, məhsulu sil
      } else {
        cart[index]['qty'] = qty;
        //cart[index]['amount'] = cart[index]['qty'] * cart[index]['price'];
        cart[index]['amount'] = cart[index]['qty'] * (hasDiscountCard
            ? (cart[index]['endsatis'] ?? 0)
            : (cart[index]['price'] ?? 0));

      }
      _updateTotal();
    });
  }

  void _applyDiscountToCart() {
    setState(() {
      for (var item in cart) {
        double unitPrice = hasDiscountCard
            ? (double.tryParse(item['endsatis'].toString()) ?? 0.0)
            : (double.tryParse(item['price'].toString()) ?? 0.0);

        double qty = double.tryParse(item['qty'].toString()) ?? 0.0;
        item['amount'] = qty * unitPrice;
      }

      // 🔑 Burada total yenilənir
      _updateTotal();
    });
  }

  Future<void> _showCustomerSelectionDialog() async {
    // 🛑 Əgər artıq bir dialoq açıqdırsa, yenisini açma!
    if (_isDialogOpen) return;

    setState(() {
      _isDialogOpen = true;
    });

    try {
      // Bazadan siyahı yüklənməyibsə yükləyirik
      if (endirimKartlari.isEmpty) {
        endirimKartlari = await _loadEndirimKartlariFromDb();
      }

      if (!mounted) return;

      List<Map<String, dynamic>>? filteredList = List.from(endirimKartlari);
      final TextEditingController searchController = TextEditingController();

      await showDialog(
        context: context,
        builder: (context) {
          return StatefulBuilder(
            builder: (context, setDialogState) {
              return AlertDialog(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                title: const Text("Müştəri Seçin", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                content: SizedBox(
                  width: double.maxFinite,
                  height: 400,
                  child: Column(
                    children: [
                      // Axtarış Input-u
                      TextField(
                        controller: searchController,
                        decoration: InputDecoration(
                          hintText: "Müştəri adı və ya kod ilə axtar...",
                          prefixIcon: const Icon(Icons.search),
                          isDense: true,
                          filled: true,
                          fillColor: Colors.grey.shade100,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide.none,
                          ),
                        ),
                        onChanged: (query) {
                          setDialogState(() {
                            filteredList = endirimKartlari.where((card) {
                              final name = card['kontragent']?.toString().toLowerCase() ?? "";
                              final code = card['kod']?.toString().toLowerCase() ?? "";
                              final q = query.toLowerCase().trim();
                              return name.contains(q) || code.contains(q);
                            }).cast<Map<String, dynamic>>().toList();
                          });
                        },
                      ),
                      const SizedBox(height: 12),

                      // Müştərilər Siyahısı
                      Expanded(
                        child: filteredList!.isEmpty
                            ? const Center(child: Text("Müştəri tapılmadı"))
                            : ListView.separated(
                          itemCount: filteredList!.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (context, index) {
                            final card = filteredList?[index];
                            final name = card?['kontragent']?.toString() ?? "Ad göstərilməyib";
                            final code = card?['kod']?.toString() ?? "";

                            return ListTile(
                              dense: true,
                              title: Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
                              subtitle: code.isNotEmpty ? Text("Kod: $code") : null,
                              leading: const CircleAvatar(
                                radius: 16,
                                backgroundColor: Colors.blueAccent,
                                child: Icon(Icons.person, size: 18, color: Colors.blue),
                              ),
                              onTap: () {
                                Navigator.pop(context); // Dialoqu bağlayırıq
                                if (card != null) {
                                  _selectCustomer(card); // Müştərini seçirik
                                }
                              },
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text("Ləğv et", style: TextStyle(color: Colors.grey)),
                  ),
                ],
              );
            },
          );
        },
      );
    } finally {
      // 🛑 Dialoq bağlandıqda (və ya xəta baş verdikdə) kilidi açırıq
      if (mounted) {
        setState(() {
          _isDialogOpen = false;
        });
      }
    }
  }

// Müştəri seçildikdə dövr edən köməkçi metod
  void _selectCustomer(Map<String, dynamic> card) {
    setState(() {
      activediscountId = int.tryParse(card['idn'].toString()) ?? 0;
      hasDiscountCard = true;
      discountcardname = card['kontragent']?.toString() ?? "";
    });

    _playInstantSound(true);
    _applyDiscountToCart();

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text("Müştəri seçildi: $discountcardname")),
    );
  }

// Müştəri seçimini sıfırlamaq (silmək) üçün metod
  void _removeSelectedCustomer() {
    setState(() {
      activediscountId = 0;
      hasDiscountCard = false;
      discountcardname = "";
    });

    _applyDiscountToCart();
  }


  void _showNumericCalc(int index) {
    double initialQty = double.tryParse(cart[index]['qty'].toString()) ?? 1.0;
    String currentInput = initialQty.toString().replaceAll(RegExp(r"([.]*0)(?!.*\d)"), "");
    bool isFirstEntry = true;

    showDialog(
      context: context,
      builder: (BuildContext context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {

            // Daxili funksiyalar (həm düymə, həm klaviatura üçün)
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
              if (!isAdmin && enteredQty < initialQty) {
                _showError("Miqdarı azaltmaq olmaz!");
              } else {
                _updateItemQty(index, currentInput);
                Navigator.pop(context);
              }
            }

            // Fiziki klaviatura hadisələrini tutan hissə
            return KeyboardListener(
              focusNode: FocusNode()..requestFocus(), // Fokus dialoqda olsun
              onKeyEvent: (KeyEvent event) {
                if (event is KeyDownEvent) {
                  final logicalKey = event.logicalKey;

                  // Rəqəmlər (Həm üst, həm Numpad)
                  if (logicalKey.keyLabel.contains(RegExp(r'[0-9]'))) {
                    onDigitPress(logicalKey.keyLabel.replaceAll(RegExp(r'[^0-9]'), ''));
                  }
                  // Nöqtə və ya Vergül
                  else if (logicalKey == LogicalKeyboardKey.period || logicalKey == LogicalKeyboardKey.comma || logicalKey == LogicalKeyboardKey.numpadDecimal) {
                    setDialogState(() {
                      if (isFirstEntry) { currentInput = "0."; isFirstEntry = false; }
                      else if (!currentInput.contains(".")) { currentInput += "."; }
                    });
                  }
                  // Silmək (Backspace)
                  else if (logicalKey == LogicalKeyboardKey.backspace) {
                    onDelete();
                  }
                  // Təsdiqləmək (Enter)
                  else if (logicalKey == LogicalKeyboardKey.enter || logicalKey == LogicalKeyboardKey.numpadEnter) {
                    onConfirm();
                  }
                  // Çıxış (Escape)
                  else if (logicalKey == LogicalKeyboardKey.escape) {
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
                        cart[index]['name'],
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.blueGrey.shade800),
                      ),
                      const SizedBox(height: 16),

                      // Displey
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade100,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.blue.shade200, width: 2),
                        ),
                        child: Text(
                          currentInput.isEmpty ? "0" : currentInput,
                          style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900, letterSpacing: 1.2),
                          textAlign: TextAlign.right,
                        ),
                      ),
                      const SizedBox(height: 20),

                      // Klaviatura vidjeti (Ekranda görünən)
                      GridView.count(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        crossAxisCount: 3,
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                        childAspectRatio: 1.3,
                        children: [
                          for (var i = 1; i <= 9; i++)
                            _calcBtn("$i", () => onDigitPress("$i")),
                          _calcBtn(".", () {
                            setDialogState(() {
                              if (isFirstEntry) { currentInput = "0."; isFirstEntry = false; }
                              else if (!currentInput.contains(".")) { currentInput += "."; }
                            });
                          }),
                          _calcBtn("0", () => onDigitPress("0")),
                          _calcBtn("⌫", () => onDelete(), color: Colors.orange.shade50, textColor: Colors.orange.shade900),
                        ],
                      ),
                      const SizedBox(height: 20),

                      Row(
                        children: [
                          if (isAdmin)
                            IconButton(
                              onPressed: () {
                                showDialog(
                                  context: context,
                                  builder: (BuildContext context) {
                                    return AlertDialog(
                                      title: const Text("Silməyə əminsiniz?"),
                                      content: const Text("Bu məhsul səbətdən silinəcək."),
                                      actions: [
                                        TextButton(
                                          onPressed: () => Navigator.pop(context), // İmtina
                                          child: const Text("Xeyr"),
                                        ),
                                        TextButton(
                                          onPressed: () async {
                                            // Əvvəlcə dialoqu bağlayırıq
                                            Navigator.pop(context);
                                            Navigator.pop(context);

                                            Future.microtask(() async {
                                              final db = await DBHelper.initDb();

                                              final item = cart[index];
                                              await db.insert('deleted_history', {
                                                'cashier_id': activeCashierId,
                                                'kassa':  int.tryParse(cashierNo.text) ?? 0,
                                                'item_code': item['barcode'] ?? '',
                                                'qty': item['qty'] ?? 0,
                                                'price': item['price'] ?? 0,
                                                'deleted_date': DateTime.now().toIso8601String(),
                                                'synced': 0,
                                              });

                                              setState(() {
                                                cart.removeAt(index);
                                                _updateTotal();
                                              });

                                              debugPrint("✅ deleted_history cədvəlinə silinmiş məhsul yazıldı");
                                            });
                                          },
                                          child: const Text("Bəli", style: TextStyle(color: Colors.red)),
                                        ),

                                      ],
                                    );
                                  },
                                );
                              },
                              icon: const Icon(Icons.delete_outline, color: Colors.red),
                            ),
                          const Spacer(),
                          TextButton(
                            onPressed: () => Navigator.pop(context),
                            child: const Text("Ləğv et", style: TextStyle(color: Colors.grey)),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.blue.shade700,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            ),
                            onPressed: () => onConfirm(),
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

// Professional Düymə Vidjeti
  Widget _calcBtn(String label, VoidCallback onTap, {Color? color, Color? textColor}) {
    return Material(
      color: color ?? Colors.grey.shade100,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.grey.shade300, width: 0.5),
          ),
          child: Text(
            label,
            style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: textColor ?? Colors.blueGrey.shade900
            ),
          ),
        ),
      ),
    );
  }






  Widget _buildTotalBanner() {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: const BoxDecoration(color: Color(0x00ffffff), borderRadius: BorderRadius.vertical(bottom: Radius.circular(16))),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          const Text("YEKUN:", style: TextStyle(color: Colors.black54,fontSize: 48, fontWeight: FontWeight.bold)),
          Text("${total.toStringAsFixed(2)} ₼", style: const TextStyle(color: Colors.black87, fontSize: 80, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }



  String? discountcardname="";

  Future<void> _checkDiscountCard(String code) async {

    if (code.trim().isEmpty) {
      setState(() {
        discountcardname = "";
        activediscountId = 0;
        hasDiscountCard = false;
      });
      endirimController.clear();
      return;
    }

    if (endirimKartlari.isEmpty) {
      endirimKartlari = await _loadEndirimKartlariFromDb();
    }


    Map<String, dynamic>? card;
    try {
      card = endirimKartlari.firstWhere(
            (c) => c['kod'].toString().trim() == code.trim(),
      );
    } catch (_) {
      card = null;
    }


    if (card != null) {
      if (!mounted) return;
      setState(() {
        activediscountId = int.tryParse(card!['idn'].toString()) ?? 0;
        hasDiscountCard = true;
        discountcardname = card['kontragent']?.toString() ?? "";
      });
      _playInstantSound(true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Endirim kartı seçildi: ${card['kontragent']}")),
      );
    }
    else
    {
      if (!mounted) return;
      setState(() {
        activediscountId = 0;
        hasDiscountCard = false;
        discountcardname = "";
        endirimController.clear();
      });
      _playInstantSound(false);
      _showError("Endirim kartı tapılmadı!");
    }
    _applyDiscountToCart();
  }

  void _exitApp() {
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      exit(0);
    } else {
      SystemNavigator.pop();
    }
  }

  Future<List<Cashier>> _loadCashiersFromDb() async {
    try {
      final db = await DBHelper.initDb();
      final rows = await db.query('cashiers');

      return rows.map((row) => Cashier.fromJson(row)).toList();
    } catch (e) {
      debugPrint("❌ SalesPage Kassirlər DB-dən oxunmadı: $e");
      return [];
    }
  }


  Future<void> _showCashierLoginDialog() async {
    if (!mounted || _isCashierDialogOpen) return;

    _isCashierDialogOpen = true;

    List<Cashier> cashiers = [];

    try {
      cashiers = await _loadCashiersFromDb();

      if (cashiers.isEmpty) {
        final url = Uri.parse(
          "http://${serverIp.text}:${port.text}/cashier?db=${database.text}",
        );

        final res = await http.get(url).timeout(const Duration(seconds: 5));

        if (res.statusCode == 200) {
          final List<dynamic> data = jsonDecode(utf8.decode(res.bodyBytes));

          cashiers = data.map((item) => Cashier.fromJson(item)).toList();

          await _saveCashiersToDb(data);
        } else {
          if (mounted) {
            _showError("Kassir siyahısı yüklənə bilmədi!");
          }
          return;
        }
      }
    } catch (e) {
      debugPrint("KASSIR YÜKLƏMƏ XƏTASI: $e");

      if (mounted) {
        _showError("Kassir siyahısı yüklənə bilmədi!");
      }
      return;
    }

    if (!mounted) return;

    if (cashiers.isEmpty) {
      _showError("Kassir siyahısı boşdur!");
      return;
    }

    Cashier? selectedCashier;
    final TextEditingController pinController = TextEditingController();
    bool isDialogOpen = true;

    try {
      final result = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          bool isLoggingIn = false;

          return PopScope(
            canPop: false,
            child: StatefulBuilder(
              builder: (context, setDialogState) {
                Future<void> login() async {
                  if (isLoggingIn || !isDialogOpen) return;

                  if (selectedCashier == null) {
                    _showError("Zəhmət olmasa kassir seçin!");
                    return;
                  }

                  final pin = pinController.text.trim();

                  if (pin.isEmpty) {
                    _showError("Şifrəni daxil edin!");
                    return;
                  }

                  setDialogState(() {
                    isLoggingIn = true;
                  });

                  try {
                    final success = await _handleLogin(selectedCashier, pin);

                    if (!success) {
                      if (dialogContext.mounted && isDialogOpen) {
                        setDialogState(() {
                          isLoggingIn = false;
                        });
                      }
                      return;
                    }

                    // Əvvəlcə dialoqun bağlanmasına icazə veririk.
                    isDialogOpen = false;

                    if (dialogContext.mounted) {
                      Navigator.of(dialogContext).pop("success");
                    }
                  } catch (e, stack) {
                    debugPrint("KASSİR GİRİŞ XƏTASI: $e");
                    debugPrint("$stack");

                    if (dialogContext.mounted && isDialogOpen) {
                      setDialogState(() {
                        isLoggingIn = false;
                      });

                      _showError("Giriş zamanı xəta baş verdi!");
                    }
                  }
                }

                return AlertDialog(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                  title: Row(
                    children: [
                      const Icon(
                        Icons.lock_outline,
                        color: Colors.blue,
                      ),
                      SizedBox(width: 10.w),
                      const Text("Kassir Girişi"),
                    ],
                  ),
                  content: SizedBox(
                    width: 360,
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          DropdownButtonFormField<Cashier>(
                            decoration: const InputDecoration(
                              border: OutlineInputBorder(),
                              labelText: "Kassir seçin",
                            ),
                            value: selectedCashier,
                            isExpanded: true,
                            items: cashiers.map((c) {
                              return DropdownMenuItem<Cashier>(
                                value: c,
                                child: Text(c.name),
                              );
                            }).toList(),
                            onChanged: isLoggingIn
                                ? null
                                : (val) {
                              setDialogState(() {
                                selectedCashier = val;
                              });
                            },
                          ),
                          const SizedBox(height: 15),
                          TextField(
                            controller: pinController,
                            obscureText: true,
                            keyboardType: TextInputType.number,
                            enabled: !isLoggingIn,
                            decoration: const InputDecoration(
                              border: OutlineInputBorder(),
                              labelText: "Şifrə",
                            ),
                            onSubmitted: (_) => login(),
                          ),
                          if (isLoggingIn) ...[
                            const SizedBox(height: 15),
                            const LinearProgressIndicator(),
                            const SizedBox(height: 8),
                            const Text(
                              "Giriş yoxlanılır...",
                              style: TextStyle(fontSize: 12),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: isLoggingIn
                          ? null
                          : () {
                        isDialogOpen = false;
                        Navigator.of(dialogContext).pop("settings");
                      },
                      child: const Text("Ayarlar"),
                    ),
                    ElevatedButton(
                      onPressed: isLoggingIn ? null : login,
                      child: isLoggingIn
                          ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                          : const Text("Daxil ol"),
                    ),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.red,
                      ),
                      onPressed: isLoggingIn
                          ? null
                          : () async {
                        if (selectedProvider == "NBA") {
                          await logoutNbaToken();
                        }
                        _exitApp();
                      },
                      child: const Text("Çıxış"),
                    )
                  ],
                );
              },
            ),
          );
        },
      );

      isDialogOpen = false;

      if (!mounted) return;

      if (result == "settings") {
        setState(() {
          selectedIndex = isAdmin ? 2 : 1;
        });

        widget.onGoSettings();
      }
    } finally {
      isDialogOpen = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => pinController.dispose());
      _isCashierDialogOpen = false;
    }
  }

  Future<void> logoutNbaToken() async {
    final String token = _nbaAccessToken?.trim() ?? "";
    if (token.isEmpty) {
      debugPrint("ℹ️ NBA access_token yoxdur, toLogout buraxıldı.");
      return;
    }

    try {
      final res = await sendRequest(
        "logout",
        extraData: {"access_token": token},
      ).timeout(const Duration(seconds: 5));

      debugPrint("🚪 NBA toLogout cavabı: $res");
      _nbaAccessToken = null;
    } catch (e) {
      debugPrint("⚠️ NBA toLogout xətası (çıxış davam edir): $e");
      _nbaAccessToken = null;
    }
  }
  String? nbaLastOnlineTime;

  Future<Map<String, dynamic>?> getNbaInfo() async {
    try {
      final res = await sendRequest("getInfo");

      if (res == null) return null;

      final String code = res["code"]?.toString().trim() ?? "";
      final dynamic dataObj = res["data"];

      if (code == "0" && dataObj is Map) {
        final factoryNum =
            dataObj["cashregister_factory_number"]?.toString().trim() ?? "";
        if (factoryNum.isNotEmpty) {
          nbaCashRegisterFactoryNumber = factoryNum;
        }

        final lastOnline = dataObj["last_online_time"]?.toString().trim();
        nbaLastOnlineTime = lastOnline;

        // Kassa offline müddətini yoxla (7 gün limitinə xəbərdarlıq)
        if (lastOnline != null && lastOnline.isNotEmpty) {
          final parsed = DateTime.tryParse(lastOnline);
          if (parsed != null) {
            final diffDays = DateTime.now().toUtc().difference(parsed.toUtc()).inDays;
            if (diffDays >= 1 && mounted) {
              _showError(
                "Kassa $diffDays gündür onlayn olmayıb! (7 gündən sonra bloklana bilər)",
              );
            }
          }
        }

        return Map<String, dynamic>.from(dataObj);
      } else {
        final errMsg = res["message"]?.toString().trim().isNotEmpty == true
            ? res["message"].toString()
            : "getInfo xətası (code: $code)";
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

  Future<bool> _handleLogin(Cashier? cashier, String pin) async {
    if (cashier == null || pin != cashier.kod) {
      _showError("Şifrə yanlışdır!");
      return false;
    }

    if (!mounted) return false;

    widget.onLogin(cashier);

    setState(() {
      isAdmin = cashier.admin == 1;
      activeCashierId = int.tryParse(cashier.idn.toString());
      activeCashierName = cashier.name;
      selectedIndex = 0;
    });

    await Future.delayed(const Duration(seconds: 2));

    if (!mounted) return false;

    if (selectedProvider != "Seçilməyib") {
      if (selectedProvider == "NBA") {
        final infoData = await getNbaInfo();
        if (!mounted) return false;

        if (infoData == null) {
          _showError("NBA terminaldan getInfo məlumatı alına bilmədi!");
        }

        final token = await loginAndGetToken();
        if (!mounted) return false;

        if (token != null) {
          await getShiftStatus();
        } else {
          _showError(
            "NBA Terminal ilə əlaqə quruldu, lakin TOKEN alına bilmədi!",
          );
        }
      } else {
        getShiftStatus();
      }
    }

    _connect();

    _showSuccess("Xoş gəldiniz, ${cashier.name}");

    return true;
  }

  Widget _buildSmallActionButton(String label, IconData icon, Color color, VoidCallback onTap) {
    return SizedBox(
      height: 50,
      child: OutlinedButton.icon(
        icon: Icon(icon, size: 18, color: color),
        label: Text(label, style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 12)),
        style: OutlinedButton.styleFrom(
          side: BorderSide(color: color.withOpacity(0.5)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          backgroundColor: color.withOpacity(0.05),
        ),
        onPressed: onTap,
      ),
    );
  }
  Widget _buildPaymentTrigger(String label, IconData icon, TextEditingController controller, Color color, BuildContext context) {
    return InkWell(
      onTap: () => _showPaymentInput(label, controller),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: color.withOpacity(0.1),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withOpacity(0.3)),
        ),
        child: Row(
          children: [
            Icon(icon, color: color),
            SizedBox(width: 10.w),
            Text(label, style: const TextStyle(fontWeight: FontWeight.bold)),
            const Spacer(),
            Text("${controller.text.isEmpty ? '0.00' : controller.text} ₼", style: TextStyle(fontSize: 25,fontWeight: FontWeight.bold, color: color)),
          ],
        ),
      ),
    );
  }
  void _showPendingSalesDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Gözləyən Satışlar"),
        content: SizedBox(
          width: 350,
          child: pendingSales.isEmpty
              ? const Text("Gözləyən satış yoxdur")
              : ListView.builder(
              shrinkWrap: true,
              itemCount: pendingSales.length,
              itemBuilder: (context, index) {
                final items = List<Map<String, dynamic>>.from(
                  pendingSales[index]["items"],
                );
                double amt = items.fold<double>(
                  0,
                      (sum, item) =>
                  sum + ((item["amount"] ?? 0) as num).toDouble(),
                );
                return Card(
                  child: ListTile(
                    title: Text("Satış #${index + 1}"),
                    subtitle: Text(
                      "${items.length} məhsul | ${amt.toStringAsFixed(2)} ₼",
                    ),
                    onTap: () => _restoreSale(index),
                  ),
                );
              }
          ),
        ),
      ),
    );
  }
  Widget _buildCustomTextField(String l, IconData i, TextEditingController c, {Function(String)? onChanged}) {
    return TextField(
      controller: c,
      onChanged: onChanged,
      decoration: InputDecoration(labelText: l, prefixIcon: Icon(i), filled: true, fillColor: Colors.grey.shade50, border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none)),
    );
  }
  Widget _buildDisplayCard(String l, double v, Color c) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: c.withOpacity(0.1), borderRadius: BorderRadius.circular(12)),
      child: Column(children: [Text(l, style: TextStyle(color: c, fontWeight: FontWeight.bold)), Text("${v.toStringAsFixed(2)} ₼", style: TextStyle(color: c, fontSize: 22, fontWeight: FontWeight.bold))]),
    );
  }
  Widget _buildConnectionStatus() {
    final Color statusColor = isLoadingProducts
        ? Colors.orange
        : (isOnline ? Colors.green : Colors.red);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: statusColor.withOpacity(0.08),
        border: Border(
          top: BorderSide(color: Colors.grey.shade300),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (isLoadingProducts)
            SizedBox(
              width: 17,
              height: 17,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                valueColor: AlwaysStoppedAnimation<Color>(statusColor),
              ),
            )
          else
            Icon(
              isOnline ? Icons.cloud_done : Icons.cloud_off,
              color: statusColor,
            ),
          const SizedBox(width: 10),
          Text(
            isLoadingProducts
                ? "Sinxronizasiya gedir..."
                : (isOnline ? "Online" : "Offline"),
            style: TextStyle(
              color: statusColor,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}




