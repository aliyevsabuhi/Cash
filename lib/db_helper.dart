
import 'dart:async';
import 'dart:io';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class DBHelper {
  DBHelper._();

  static const int databaseVersion = 4;

  static const String databaseName = 'soffen_cash.db';

  static const List<String> allProviders = [
    'Seçilməyib',
    'CasPOS',
    'Omnitech',
    'NBA',
    'OneClick',
    'AzSmart',
  ];

  static const List<String> allOperations = [
    'login',
    'logout',
    'getInfo',
    'shiftStatus',
    'openShift',
    'closeShift',
    'sale',
    'refund',
    'xReport',
    'zReport',
    'controlTape',
  ];

  static bool _ffiInitialized = false;

  /// SQLite bazasını başladır.
  ///
  /// Windows və digər desktop platformalarda sqflite FFI istifadə olunur.
  static Future<Database> initDb() async {
    if (!_ffiInitialized &&
        (Platform.isWindows ||
            Platform.isLinux ||
            Platform.isMacOS)) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      _ffiInitialized = true;
    }

    final dbPath = await getDatabasesPath();
    final path = join(dbPath, databaseName);

    return openDatabase(
      path,
      version: databaseVersion,
      onCreate: (Database db, int version) async {
        await _createAllTables(db);
      },
      onUpgrade: (
          Database db,
          int oldVersion,
          int newVersion,
          ) async {
        await _upgradeDatabase(db, oldVersion, newVersion);
      },
      onOpen: (Database db) async {
        // Cədvəl mövcud deyilsə yaradılır.
        await _createProviderConfigsTable(db);

        final count = await getProviderSchemaCount(db);

        if (count == 0) {
          await _seedDefaultProviderConfigs(db);
        }

      },
    );
  }

  /// Bütün əsas cədvəlləri yaradır.
  static Future<void> _createAllTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sales_history (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        idn TEXT,
        date TEXT,
        kassa INTEGER,
        cashier_id INTEGER,
        cashier_name TEXT,
        discount_card_id INTEGER,
        customer_id INTEGER,
        customer_name TEXT,
        total REAL,
        nagd REAL,
        kart REAL,
        bonus_paid REAL,
        paid REAL,
        items TEXT,
        status TEXT,
        fiscal_code TEXT,
        document_id TEXT,
        document_number TEXT,
        short_document_id TEXT,
        receipt_number TEXT,
        is_synced INTEGER,
        is_refund_synced INTEGER DEFAULT 0,
        refunded_amount REAL DEFAULT 0,
        local_saved_at TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS refund_history (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sale_idn TEXT,
        idn TEXT,
        kassa INTEGER,
        cashier_id INTEGER,
        name TEXT,
        item_code TEXT,
        qty REAL,
        price REAL,
        refund_date TEXT,
        mebleg REAL,
        synced INTEGER DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS cart_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        barcode TEXT,
        name TEXT,
        price REAL,
        qty REAL,
        vatType TEXT,
        amount REAL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS pending_sales (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sale_idn INTEGER UNIQUE,
        sale_data TEXT,
        is_deleted INTEGER DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS deleted_history (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        cashier_id INTEGER,
        kassa INTEGER,
        item_code TEXT,
        qty REAL,
        price REAL,
        deleted_date TEXT,
        synced INTEGER DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS settings (
        id INTEGER PRIMARY KEY CHECK(id = 1),
        server_ip TEXT,
        port TEXT,
        db TEXT,
        ededperfeks TEXT,
        cekiperfeks TEXT,
        terminal_ip TEXT,
        terminal_port TEXT,
        username TEXT,
        password TEXT,
        shop_name TEXT,
        shop_address TEXT,
        shop_phone TEXT,
        cashier_no TEXT,
        cash_idn TEXT,
        work_hours TEXT,
        selectedProvider TEXT,
        showTerminal INTEGER,
        showServer INTEGER,
        logoPath TEXT,
        last_cashier_idn TEXT,
        last_product_idn TEXT,
        last_sale_idn TEXT,
        last_refund_idn TEXT,
        last_discount_card_idn TEXT,
        last_bonus_idn TEXT,
        miqyas TEXT,
        shortsale TEXT,
        shortwait TEXT,
        shortcut TEXT,
        shortfind TEXT,
        shortcard TEXT,
        shortcash TEXT,
        shortclient TEXT,
        shortexit TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS store_info (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT,
  voen TEXT,
  address TEXT,
  phone TEXT,
  object_code TEXT,
  taxpayer_name TEXT,
  tax_name TEXT,
  bonuscard INTEGER,
  endirimcard INTEGER,
  musterilist INTEGER
)
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS discount_cards (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        idn TEXT,
        kod TEXT,
        kontragent TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS bonuses (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        idn TEXT,
        kod TEXT,
        kontragent TEXT,
        bonus REAL,
        bonusmanat REAL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS cashiers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        idn TEXT,
        name TEXT,
        kod TEXT,
        admin INTEGER,
        endirim INTEGER
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS products (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        idn TEXT,
        barcode TEXT,
        name TEXT,
        price REAL,
        endsatis REAL,
        vatType TEXT,
        alis REAL,
        plu TEXT,
        prefeks TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS selected_products (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        idn TEXT,
        barcode TEXT,
        name TEXT,
        price REAL,
        endsatis REAL,
        vatType TEXT,
        alis REAL,
        plu TEXT,
        prefeks TEXT,
        type_id INTEGER,
        type_name TEXT
      )
    ''');

    await _createProviderConfigsTable(db);
    await _seedDefaultProviderConfigs(db);
  }

  /// Baza versiyaları arasında miqrasiya.
  static Future<void> _upgradeDatabase(
      Database db,
      int oldVersion,
      int newVersion,
      ) async {
    if (oldVersion < 2) {
      await _createProviderConfigsTable(db);
      await _seedDefaultProviderConfigs(db);
    }

    if (oldVersion < 3) {
      // 3-cü versiyada provider_configs cədvəlinin
      // mövcudluğu və standart konfiqurasiyalar təmin edilir.
      await _createProviderConfigsTable(db);
      await _seedDefaultProviderConfigs(db);
    }
    if (oldVersion < 4) {
      await db.execute('''
    CREATE INDEX IF NOT EXISTS idx_provider_operation
    ON provider_configs(provider_name, operation_type)
  ''');

      await db.execute('''
    CREATE INDEX IF NOT EXISTS idx_sales_idn
    ON sales_history(idn)
  ''');

      await db.execute('''
    CREATE INDEX IF NOT EXISTS idx_sales_date
    ON sales_history(date)
  ''');

      await db.execute('''
    CREATE INDEX IF NOT EXISTS idx_sales_fiscal
    ON sales_history(fiscal_code)
  ''');
    }
  }

  /// Provayder konfiqurasiyaları cədvəli.
  static Future<void> _createProviderConfigsTable(
      DatabaseExecutor db,
      ) async {
    await db.execute('''
    CREATE TABLE IF NOT EXISTS provider_configs (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      provider_name TEXT NOT NULL,
      operation_type TEXT NOT NULL,
      endpoint_path TEXT DEFAULT '',
      request_schema TEXT NOT NULL,
      response_schema TEXT NOT NULL,
      is_active INTEGER DEFAULT 1,
      updated_at TEXT,
      UNIQUE(provider_name, operation_type)
    )
  ''');

    await db.execute('''
    CREATE INDEX IF NOT EXISTS idx_provider_operation
    ON provider_configs(provider_name, operation_type)
  ''');
  }

  /// Standart provayder və əməliyyat konfiqurasiyalarını əlavə edir.
  ///
  /// ConflictAlgorithm.ignore istifadə olunur:
  /// istifadəçinin bazada dəyişdirdiyi konfiqurasiya
  /// yenidən standart konfiqurasiya ilə əvəz edilmir.
  static Future<void> _seedDefaultProviderConfigs(
      DatabaseExecutor db,
      ) async {
    final String nowStr = DateTime.now().toIso8601String();

    for (final String provider in allProviders) {
      for (final String op in allOperations) {
        final Map<String, String> config =
        _getDefaultProviderConfig(provider, op);

        await db.insert(
          'provider_configs',
          {
            'provider_name': provider,
            'operation_type': op,
            'endpoint_path': config['endpoint_path'] ?? '',
            'request_schema': config['request_schema'] ?? '{}',
            'response_schema': config['response_schema'] ?? '{}',
            'is_active': 1,
            'updated_at': nowStr,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    }
  }

  /// Provayder və əməliyyata uyğun standart JSON konfiqurasiyası.
  static Map<String, String> _getDefaultProviderConfig(
      String provider,
      String op,
      ) {
    String endpointPath = '';
    String requestSchema = '{}';
    String responseSchema = '{}';

    if (provider == 'NBA') {
      endpointPath = '/api/v1';

      switch (op) {
        case 'login':
          requestSchema =
          '{"operationId":"toLogin","version":1,"parameters":{"username":"{{username}}","password":"{{password}}"}}';

          responseSchema =
          '{"code":"code","message":"message","access_token":"data.access_token"}';
          break;

        case 'logout':
          requestSchema =
          '{"operationId":"toLogout","version":1,"parameters":{"access_token":"{{access_token}}"}}';

          responseSchema =
          '{"code":"code","message":"message"}';
          break;

        case 'getInfo':
          requestSchema =
          '{"operationId":"getInfo","version":1,"parameters":{"access_token":"{{access_token}}"}}';

          responseSchema =
          '{"code":"code","message":"message","data":"data","factory_number":"data.cashregister_factory_number","model":"data.cashregister_model","nmq":"data.cashbox_tax_number","qr_url":"data.qr_code_url"}';
          break;

        case 'shiftStatus':
          requestSchema =
          '{"operationId":"getShiftStatus","version":1,"parameters":{"access_token":"{{access_token}}"}}';

          responseSchema =
          '{"code":"code","message":"message","shift_open":"data.shift_open","shift_open_time":"data.shift_open_time"}';
          break;

        case 'openShift':
          requestSchema =
          '{"operationId":"openShift","version":1,"parameters":{"access_token":"{{access_token}}"}}';

          responseSchema =
          '{"code":"code","message":"message","data":"data"}';
          break;

        case 'closeShift':
          requestSchema =
          '{"operationId":"closeShift","version":1,"parameters":{"access_token":"{{access_token}}"}}';

          responseSchema =
          '{"code":"code","message":"message","report_number":"data.reportNumber","document_id":"data.document_id"}';
          break;

        case 'sale':
          requestSchema =
          '{"operationId":"createDocument","version":1,"parameters":{"access_token":"{{access_token}}","doc_type":"sale","prev_doc_number":"{{prev_doc_number}}","data":"{{doc_data}}"}}';

          responseSchema =
          '{"code":"code","message":"message","fiscal_code":"data.short_document_id","short_document_id":"data.short_document_id","document_id":"data.document_id","document_number":"data.document_number","shift_document_number":"data.shift_document_number"}';
          break;

        case 'refund':
          requestSchema =
          '{"operationId":"createDocument","version":1,"parameters":{"access_token":"{{access_token}}","doc_type":"money_back","prev_doc_number":"{{prev_doc_number}}","data":"{{doc_data}}"}}';

          responseSchema =
          '{"code":"code","message":"message","fiscal_code":"data.short_document_id","document_id":"data.document_id","document_number":"data.document_number"}';
          break;

        case 'xReport':
          requestSchema =
          '{"operationId":"getXReport","version":1,"parameters":{"access_token":"{{access_token}}"}}';

          responseSchema =
          '{"code":"code","message":"message","data":"data","currencies":"data.currencies","report_number":"data.reportNumber"}';
          break;

        case 'zReport':
          requestSchema =
          '{"operationId":"closeShift","version":1,"parameters":{"access_token":"{{access_token}}"}}';

          responseSchema =
          '{"code":"code","message":"message","data":"data","report_number":"data.reportNumber"}';
          break;

        case 'controlTape':
          requestSchema =
          '{"operationId":"getControlTape","version":1,"parameters":{"access_token":"{{access_token}}"}}';

          responseSchema =
          '{"code":"code","message":"message","data":"data","tape":"data.tape","shift_number":"data.shift_number"}';
          break;

        default:
          requestSchema =
          '{"operationId":"$op","version":1,"parameters":{"access_token":"{{access_token}}"}}';

          responseSchema =
          '{"code":"code","message":"message","data":"data"}';
      }
    } else if (provider == 'Seçilməyib') {
      requestSchema =
      '{"mode":"offline","operation":"$op"}';

      responseSchema =
      '{"code":0,"message":"offline"}';
    } else {
      requestSchema =
      '{"operation":"$op","provider":"$provider","username":"{{username}}","password":"{{password}}","data":"{{data}}"}';

      responseSchema =
      '{"code":"code","message":"message","fiscal_code":"data.fiscal_code","document_id":"data.document_id","receipt_number":"data.receipt_number"}';
    }

    return {
      'endpoint_path': endpointPath,
      'request_schema': requestSchema,
      'response_schema': responseSchema,
    };
  }

  /// Aktiv provayder əməliyyatının konfiqurasiyasını qaytarır.
  static Future<Map<String, Object?>?> getProviderSchema(
      Database db,
      String providerName,
      String operationType,
      ) async {
    final List<Map<String, Object?>> rows = await db.query(
      'provider_configs',
      where: '''
        provider_name = ?
        AND operation_type = ?
        AND is_active = 1
      ''',
      whereArgs: [
        providerName,
        operationType,
      ],
      limit: 1,
    );

    if (rows.isEmpty) {
      return null;
    }

    return rows.first;
  }

  /// Seçilmiş provayderin bütün konfiqurasiyalarını qaytarır.
  static Future<List<Map<String, Object?>>> getSchemasByProvider(
      Database db,
      String providerName,
      ) async {
    return db.query(
      'provider_configs',
      where: 'provider_name = ?',
      whereArgs: [
        providerName,
      ],
      orderBy: 'id ASC',
    );
  }

  /// Provayder konfiqurasiyasını əlavə edir və ya yeniləyir.
  static Future<int> upsertProviderSchema({
    required Database db,
    required String providerName,
    required String operationType,
    required String requestSchema,
    required String responseSchema,
    String endpointPath = '',
    int isActive = 1,
  }) async {
    return db.insert(
      'provider_configs',
      {
        'provider_name': providerName,
        'operation_type': operationType,
        'endpoint_path': endpointPath,
        'request_schema': requestSchema,
        'response_schema': responseSchema,
        'is_active': isActive,
        'updated_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Provayder əməliyyatını aktiv və ya deaktiv edir.
  static Future<int> updateProviderStatus({
    required Database db,
    required String providerName,
    required String operationType,
    required bool isActive,
  }) async {
    return db.update(
      'provider_configs',
      {
        'is_active': isActive ? 1 : 0,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'provider_name = ? AND operation_type = ?',
      whereArgs: [
        providerName,
        operationType,
      ],
    );
  }

  /// Provayderin bütün əməliyyatlarını aktiv edir.
  static Future<int> activateProvider({
    required Database db,
    required String providerName,
  }) async {
    return db.update(
      'provider_configs',
      {
        'is_active': 1,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'provider_name = ?',
      whereArgs: [
        providerName,
      ],
    );
  }

  /// Provayderin bütün əməliyyatlarını deaktiv edir.
  static Future<int> deactivateProvider({
    required Database db,
    required String providerName,
  }) async {
    return db.update(
      'provider_configs',
      {
        'is_active': 0,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'provider_name = ?',
      whereArgs: [
        providerName,
      ],
    );
  }

  /// Provayder konfiqurasiyasını silir.
  static Future<int> deleteProviderSchema({
    required Database db,
    required String providerName,
    required String operationType,
  }) async {
    return db.delete(
      'provider_configs',
      where: 'provider_name = ? AND operation_type = ?',
      whereArgs: [
        providerName,
        operationType,
      ],
    );
  }

  /// Bütün provayder konfiqurasiyalarını qaytarır.
  static Future<List<Map<String, Object?>>> getAllProviderSchemas(
      Database db,
      ) async {
    return db.query(
      'provider_configs',
      orderBy: 'provider_name ASC, operation_type ASC',
    );
  }

  /// Baza daxilində provayder konfiqurasiyalarının sayını qaytarır.
  static Future<int> getProviderSchemaCount(
      Database db,
      ) async {
    final List<Map<String, Object?>> result = await db.rawQuery(
      'SELECT COUNT(*) AS count FROM provider_configs',
    );

    return Sqflite.firstIntValue(result) ?? 0;
  }
}
