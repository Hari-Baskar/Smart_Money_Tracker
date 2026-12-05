import 'dart:async';
import 'dart:convert';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import 'package:smart_money_tracker/core/models/transaction_model.dart';
import 'package:smart_money_tracker/core/models/ignored_transaction_model.dart';
import 'package:smart_money_tracker/core/models/budget_model.dart';
import 'package:smart_money_tracker/core/models/budget_instance_model.dart';
import 'package:smart_money_tracker/core/models/custom_asset_model.dart';

class LocalDatabaseHelper {
  static final LocalDatabaseHelper instance = LocalDatabaseHelper._init();
  Database? _database;
  String? _currentUid;
  Completer<Database>? _dbInitCompleter;

  LocalDatabaseHelper._init();

  // Stream controller to notify repository of any updates/writes to transactions or subcategories
  final _changeController = StreamController<void>.broadcast();
  Stream<void> get onChange => _changeController.stream;

  Future<Database> getDatabase(String uid) async {
    // If the database is already open for the correct user uid, return it
    if (_database != null && _database!.isOpen && _currentUid == uid) {
      return _database!;
    }

    // Prevent concurrent initialization race conditions
    if (_dbInitCompleter != null) {
      return await _dbInitCompleter!.future;
    }

    _dbInitCompleter = Completer<Database>();

    try {
      // If a database is open for a different user uid or is closed/stale, clean it up
      if (_database != null) {
        try {
          if (_database!.isOpen) {
            await _database!.close();
          }
        } catch (_) {}
        _database = null;
      }

      _currentUid = uid;
      // Uses the Firebase Auth uid for the SQLite database filename
      _database = await _initDB('transactions_$uid.db');
      final db = _database!;
      _dbInitCompleter!.complete(db);
      return db;
    } catch (e, stack) {
      _database = null;
      if (!(_dbInitCompleter?.isCompleted ?? true)) {
        _dbInitCompleter!.completeError(e, stack);
      }
      rethrow;
    } finally {
      _dbInitCompleter = null;
    }
  }

  /// Safely executes a database action with automatic reconnection retry if the OS closed the connection
  Future<T> _safeExecute<T>(
    String uid,
    Future<T> Function(Database db) action,
  ) async {
    try {
      final db = await getDatabase(uid);
      return await action(db);
    } catch (e) {
      final errStr = e.toString().toLowerCase();
      if (errStr.contains('database_closed') ||
          errStr.contains('database closed')) {
        _database = null;
        final db = await getDatabase(uid);
        return await action(db);
      }
      rethrow;
    }
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);

    return await openDatabase(
      path,
      version: 13,
      onCreate: _createDB,
      onUpgrade: _upgradeDB,
      onOpen: (db) async {
        try {
          final utcRows = await db.rawQuery(
            "SELECT id, date FROM transactions WHERE date LIKE '%Z'",
          );
          if (utcRows.isNotEmpty) {
            final batch = db.batch();
            for (final row in utcRows) {
              final id = row['id'] as String;
              final dateStr = row['date'] as String;
              final localIso = DateTime.parse(dateStr).toLocal().toIso8601String();
              batch.rawUpdate(
                'UPDATE transactions SET date = ? WHERE id = ?',
                [localIso, id],
              );
            }
            await batch.commit(noResult: true);
          }
        } catch (_) {}
      },
    );
  }

  Future<void> _createDB(Database db, int version) async {
    await db.execute('''
      CREATE TABLE transactions (
        id TEXT PRIMARY KEY,
        amount REAL NOT NULL,
        merchant TEXT NOT NULL,
        date TEXT NOT NULL,
        type TEXT NOT NULL,
        category TEXT NOT NULL,
        subcategory TEXT NOT NULL,
        rawSms TEXT NOT NULL,
        splits TEXT NOT NULL,
        isEdited INTEGER NOT NULL,
        reference TEXT,
        bankId TEXT,
        paymentMethodId TEXT
      )
    ''');

    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_transactions_date ON transactions(date)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_transactions_merchant ON transactions(merchant)',
    );

    await db.execute('''
      CREATE TABLE subcategories (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        parentCategory TEXT NOT NULL,
        isCustom INTEGER NOT NULL,
        isIncome INTEGER NOT NULL,
        isArchived INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE categories (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        isCustom INTEGER NOT NULL,
        isIncome INTEGER NOT NULL,
        isArchived INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE custom_assets (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        type TEXT NOT NULL,
        isArchived INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE ignored_transactions (
        id TEXT PRIMARY KEY,
        rawSms TEXT NOT NULL,
        date TEXT NOT NULL,
        amount REAL NOT NULL,
        merchant TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE budgets (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        amount REAL NOT NULL,
        categoryId TEXT,
        subcategoryId TEXT,
        period TEXT NOT NULL,
        startDate TEXT,
        endDate TEXT,
        isStopped INTEGER NOT NULL DEFAULT 0,
        isRecurring INTEGER NOT NULL DEFAULT 1,
        createdAt TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE budget_instances (
        id TEXT PRIMARY KEY,
        budgetId TEXT NOT NULL,
        amount REAL NOT NULL,
        startDate TEXT NOT NULL,
        endDate TEXT NOT NULL,
        isOverridden INTEGER NOT NULL DEFAULT 0,
        isStopped INTEGER NOT NULL DEFAULT 0,
        isDeleted INTEGER NOT NULL DEFAULT 0,
        createdAt TEXT NOT NULL
      )
    ''');
  }

  Future<void> _upgradeDB(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS subcategories (
          id TEXT PRIMARY KEY,
          name TEXT NOT NULL,
          parentCategory TEXT NOT NULL,
          isCustom INTEGER NOT NULL,
          isIncome INTEGER NOT NULL
        )
      ''');

      try {
        await db.execute('ALTER TABLE transactions ADD COLUMN bankId TEXT');
      } catch (e) {
        print('bankId column already exists or failed to add: $e');
      }

      try {
        await db.execute(
          'ALTER TABLE transactions ADD COLUMN paymentMethodId TEXT',
        );
      } catch (e) {
        print('paymentMethodId column already exists or failed to add: $e');
      }
    }
    if (oldVersion < 3) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS categories (
          id TEXT PRIMARY KEY,
          name TEXT NOT NULL,
          isCustom INTEGER NOT NULL,
          isIncome INTEGER NOT NULL
        )
      ''');

      await db.execute('''
        CREATE TABLE IF NOT EXISTS custom_assets (
          id TEXT PRIMARY KEY,
          name TEXT NOT NULL,
          type TEXT NOT NULL
        )
      ''');
    }
    if (oldVersion < 4) {
      try {
        await db.execute(
          'ALTER TABLE categories ADD COLUMN isArchived INTEGER NOT NULL DEFAULT 0',
        );
      } catch (e) {
        print(
          'categories.isArchived column already exists or failed to add: $e',
        );
      }
      try {
        await db.execute(
          'ALTER TABLE subcategories ADD COLUMN isArchived INTEGER NOT NULL DEFAULT 0',
        );
      } catch (e) {
        print(
          'subcategories.isArchived column already exists or failed to add: $e',
        );
      }
      try {
        await db.execute(
          'ALTER TABLE custom_assets ADD COLUMN isArchived INTEGER NOT NULL DEFAULT 0',
        );
      } catch (e) {
        print(
          'custom_assets.isArchived column already exists or failed to add: $e',
        );
      }
    }
    if (oldVersion < 5) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS ignored_transactions (
          id TEXT PRIMARY KEY,
          rawSms TEXT NOT NULL,
          date TEXT NOT NULL,
          amount REAL NOT NULL,
          merchant TEXT NOT NULL
        )
      ''');
    }
    if (oldVersion < 6) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS budgets (
          id TEXT PRIMARY KEY,
          name TEXT NOT NULL,
          amount REAL NOT NULL,
          categoryId TEXT,
          period TEXT NOT NULL,
          startDate TEXT,
          endDate TEXT
        )
      ''');
    }
    if (oldVersion < 7) {
      try {
        await db.execute('ALTER TABLE budgets ADD COLUMN startDate TEXT');
        await db.execute('ALTER TABLE budgets ADD COLUMN endDate TEXT');
      } catch (e) {
        print('budgets date columns already exist or failed to add: $e');
      }
    }
    if (oldVersion < 8) {
      try {
        await db.execute(
          'ALTER TABLE budgets ADD COLUMN isStopped INTEGER NOT NULL DEFAULT 0',
        );
      } catch (e) {
        print('budgets isStopped column already exists or failed to add: $e');
      }
    }
    if (oldVersion < 9) {
      try {
        await db.execute('ALTER TABLE budgets ADD COLUMN subcategoryId TEXT');
      } catch (e) {
        print(
          'budgets subcategoryId column already exists or failed to add: $e',
        );
      }
    }
    if (oldVersion < 10) {
      try {
        await db.execute(
          'ALTER TABLE budgets ADD COLUMN isRecurring INTEGER NOT NULL DEFAULT 1',
        );
      } catch (e) {
        print('budgets isRecurring column already exists or failed to add: $e');
      }
    }
    if (oldVersion < 11) {
      try {
        await db.execute('ALTER TABLE budgets ADD COLUMN createdAt TEXT');
      } catch (e) {
        print('budgets createdAt column already exists or failed to add: $e');
      }
      await db.execute('''
        CREATE TABLE IF NOT EXISTS budget_instances (
          id TEXT PRIMARY KEY,
          budgetId TEXT NOT NULL,
          amount REAL NOT NULL,
          startDate TEXT NOT NULL,
          endDate TEXT NOT NULL,
          isOverridden INTEGER NOT NULL DEFAULT 0,
          isStopped INTEGER NOT NULL DEFAULT 0,
          isDeleted INTEGER NOT NULL DEFAULT 0,
          createdAt TEXT NOT NULL
        )
      ''');
    }
    if (oldVersion < 12) {
      try {
        await db.execute(
          'ALTER TABLE budget_instances ADD COLUMN isDeleted INTEGER NOT NULL DEFAULT 0',
        );
      } catch (e) {
        print(
          'budget_instances isDeleted column already exists or failed to add: $e',
        );
      }
    }
    if (oldVersion < 13) {
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_transactions_date ON transactions(date)',
      );
      await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_transactions_merchant ON transactions(merchant)',
      );
    }
  }

  // ── TRANSACTION CRUD ──

  Future<void> saveTransaction(String uid, TransactionModel txn) async {
    final existing = await getTransactionById(uid, txn.id);
    final map = txn.toMap();
    final splitsJson = jsonEncode(map['splits'] ?? []);
    final existingSplitsJson =
        existing != null ? jsonEncode(existing.toMap()['splits'] ?? []) : '';

    if (existing != null &&
        existing.amount == txn.amount &&
        existing.merchant == txn.merchant &&
        existing.date == txn.date &&
        existing.category == txn.category &&
        existing.subcategory == txn.subcategory &&
        existing.type == txn.type &&
        existing.bankId == txn.bankId &&
        existing.paymentMethodId == txn.paymentMethodId &&
        existing.isEdited == txn.isEdited &&
        existing.reference == txn.reference &&
        existing.rawSms == txn.rawSms &&
        existingSplitsJson == splitsJson) {
      return;
    }

    await _safeExecute(uid, (db) async {
      await db.insert('transactions', {
        'id': txn.id,
        'amount': txn.amount,
        'merchant': txn.merchant,
        'date': txn.date.toIso8601String(),
        'type': txn.type.name,
        'category': txn.category,
        'subcategory': txn.subcategory,
        'rawSms': txn.rawSms,
        'splits': splitsJson,
        'isEdited': txn.isEdited ? 1 : 0,
        'reference': txn.reference,
        'bankId': txn.bankId,
        'paymentMethodId': txn.paymentMethodId,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });

    // Notify listeners of changes
    _changeController.add(null);
  }

  Future<void> saveTransactionsBatch(
    String uid,
    List<TransactionModel> txns,
  ) async {
    await _safeExecute(uid, (db) async {
      final batch = db.batch();

      for (final txn in txns) {
        final map = txn.toMap();
        final splitsJson = jsonEncode(map['splits'] ?? []);

        batch.insert('transactions', {
          'id': txn.id,
          'amount': txn.amount,
          'merchant': txn.merchant,
          'date': txn.date.toIso8601String(),
          'type': txn.type.name,
          'category': txn.category,
          'subcategory': txn.subcategory,
          'rawSms': txn.rawSms,
          'splits': splitsJson,
          'isEdited': txn.isEdited ? 1 : 0,
          'reference': txn.reference,
          'bankId': txn.bankId,
          'paymentMethodId': txn.paymentMethodId,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }

      await batch.commit(noResult: true);
    });
    _changeController.add(null);
  }

  Future<void> deleteTransaction(String uid, String id) async {
    await _safeExecute(uid, (db) async {
      await db.delete('transactions', where: 'id = ?', whereArgs: [id]);
    });
    _changeController.add(null);
  }

  Future<void> deleteAllTransactions(String uid) async {
    await _safeExecute(uid, (db) async {
      await db.delete('transactions');
    });
    _changeController.add(null);
  }

  Future<List<TransactionModel>> getTransactions(String uid) async {
    final result = await _safeExecute(
      uid,
      (db) => db.query('transactions', orderBy: 'date DESC'),
    );
    return result.map((json) => _mapToModel(json)).toList();
  }

  Future<TransactionModel?> getTransactionById(String uid, String id) async {
    final result = await _safeExecute(
      uid,
      (db) =>
          db.query('transactions', where: 'id = ?', whereArgs: [id], limit: 1),
    );
    if (result.isNotEmpty) {
      return _mapToModel(result.first);
    }
    return null;
  }

  Future<List<TransactionModel>> getTransactionsInDateRange(
    String uid,
    DateTime start,
    DateTime end,
  ) async {
    final result = await _safeExecute(
      uid,
      (db) => db.query(
        'transactions',
        where: 'date >= ? AND date <= ?',
        whereArgs: [start.toIso8601String(), end.toIso8601String()],
        orderBy: 'date DESC',
      ),
    );
    return result.map((json) => _mapToModel(json)).toList();
  }

  Future<int> getTransactionCount(String uid) async {
    final result = await _safeExecute(
      uid,
      (db) => db.rawQuery('SELECT COUNT(*) FROM transactions'),
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }

  Future<DateTime?> getOldestTransactionDate(String userId) async {
    final result = await _safeExecute(
      userId,
      (db) => db.rawQuery('SELECT MIN(date) as oldest FROM transactions'),
    );
    if (result.isNotEmpty && result.first['oldest'] != null) {
      return DateTime.parse(result.first['oldest'] as String).toLocal();
    }
    return null;
  }

  Future<DateTime?> getNewestTransactionDate(String userId) async {
    final result = await _safeExecute(
      userId,
      (db) => db.rawQuery('SELECT MAX(date) as newest FROM transactions'),
    );
    if (result.isNotEmpty && result.first['newest'] != null) {
      return DateTime.parse(result.first['newest'] as String).toLocal();
    }
    return null;
  }

  TransactionModel _mapToModel(Map<String, dynamic> json) {
    // Deserialize splits JSON
    final splitsList = jsonDecode(json['splits'] as String) as List;
    final typeStr = json['type'] as String;

    return TransactionModel(
      id: json['id'] as String,
      amount: (json['amount'] as num).toDouble(),
      merchant: json['merchant'] as String,
      date: DateTime.parse(json['date'] as String).toLocal(),
      type: TransactionType.values.firstWhere(
        (e) => e.name == typeStr,
        orElse: () => TransactionType.unknown,
      ),
      category: json['category'] as String,
      subcategory: json['subcategory'] as String,
      rawSms: json['rawSms'] as String,
      splits: splitsList
          .map((x) => TransactionSplit.fromMap(x as Map<String, dynamic>))
          .toList(),
      isEdited: (json['isEdited'] as int) == 1,
      reference: json['reference'] as String?,
      bankId: json['bankId'] as String?,
      paymentMethodId: json['paymentMethodId'] as String?,
    );
  }

  Future<TransactionModel?> getMostRecentTransactionByMerchant(
    String uid,
    String merchant, {
    String? excludeId,
  }) async {
    final result = await _safeExecute(
      uid,
      (db) => db.query(
        'transactions',
        where: excludeId != null
            ? 'merchant = ? AND id != ? AND category NOT IN (?, ?)'
            : 'merchant = ? AND category NOT IN (?, ?)',
        whereArgs: excludeId != null
            ? [merchant, excludeId, 'Other', 'Unknown']
            : [merchant, 'Other', 'Unknown'],
        orderBy: 'isEdited DESC, date DESC',
        limit: 1,
      ),
    );
    if (result.isNotEmpty) {
      return _mapToModel(result.first);
    }
    return null;
  }

  // ── SUBCATEGORY CRUD ──

  Future<void> saveSubcategory(String uid, SubcategoryModel subcategory) async {
    await _safeExecute(uid, (db) async {
      await db.insert('subcategories', {
        'id': subcategory.id,
        'name': subcategory.name,
        'parentCategory': subcategory.parentCategoryId,
        'isCustom': subcategory.isCustom ? 1 : 0,
        'isIncome': subcategory.isIncome ? 1 : 0,
        'isArchived': subcategory.isArchived ? 1 : 0,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
    _changeController.add(null);
  }

  Future<void> saveSubcategoriesBatch(
    String uid,
    List<SubcategoryModel> subcategories,
  ) async {
    await _safeExecute(uid, (db) async {
      final batch = db.batch();

      for (final sub in subcategories) {
        batch.insert('subcategories', {
          'id': sub.id,
          'name': sub.name,
          'parentCategory': sub.parentCategoryId,
          'isCustom': sub.isCustom ? 1 : 0,
          'isIncome': sub.isIncome ? 1 : 0,
          'isArchived': sub.isArchived ? 1 : 0,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await batch.commit(noResult: true);
    });
    _changeController.add(null);
  }

  Future<void> deleteSubcategory(String uid, String subcategoryId) async {
    await _safeExecute(uid, (db) async {
      await db.delete(
        'subcategories',
        where: 'id = ?',
        whereArgs: [subcategoryId],
      );
    });
    _changeController.add(null);
  }

  Future<List<SubcategoryModel>> getSubcategories(String uid) async {
    final result = await _safeExecute(uid, (db) => db.query('subcategories'));
    return result
        .map(
          (json) => SubcategoryModel(
            id: json['id'] as String,
            name: json['name'] as String,
            parentCategoryId: json['parentCategory'] as String,
            isCustom: (json['isCustom'] as int) == 1,
            isIncome: (json['isIncome'] as int) == 1,
            isArchived: (json['isArchived'] as int?) == 1,
          ),
        )
        .toList();
  }

  // ── CATEGORY CRUD ──

  Future<void> saveCategory(String uid, CategoryModel category) async {
    await _safeExecute(uid, (db) async {
      await db.insert('categories', {
        'id': category.id,
        'name': category.name,
        'isCustom': category.isCustom ? 1 : 0,
        'isIncome': category.isIncome ? 1 : 0,
        'isArchived': category.isArchived ? 1 : 0,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
    _changeController.add(null);
  }

  Future<void> saveCategoriesBatch(
    String uid,
    List<CategoryModel> categories,
  ) async {
    await _safeExecute(uid, (db) async {
      final batch = db.batch();
      for (final cat in categories) {
        batch.insert('categories', {
          'id': cat.id,
          'name': cat.name,
          'isCustom': cat.isCustom ? 1 : 0,
          'isIncome': cat.isIncome ? 1 : 0,
          'isArchived': cat.isArchived ? 1 : 0,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await batch.commit(noResult: true);
    });
    _changeController.add(null);
  }

  Future<void> deleteCategory(String uid, String categoryId) async {
    await _safeExecute(uid, (db) async {
      await db.delete('categories', where: 'id = ?', whereArgs: [categoryId]);
    });
    _changeController.add(null);
  }

  Future<List<CategoryModel>> getCategories(String uid) async {
    final result = await _safeExecute(uid, (db) => db.query('categories'));
    return result
        .map(
          (json) => CategoryModel(
            id: json['id'] as String,
            name: json['name'] as String,
            isCustom: (json['isCustom'] as int) == 1,
            isIncome: (json['isIncome'] as int) == 1,
            isArchived: (json['isArchived'] as int?) == 1,
          ),
        )
        .toList();
  }

  // ── CUSTOM ASSETS CRUD ──

  Future<void> saveCustomAsset(String uid, CustomAssetModel asset) async {
    await _safeExecute(uid, (db) async {
      await db.insert(
        'custom_assets',
        asset.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
    _changeController.add(null);
  }

  Future<void> deleteCustomAsset(String uid, String id) async {
    await _safeExecute(uid, (db) async {
      await db.delete('custom_assets', where: 'id = ?', whereArgs: [id]);
    });
    _changeController.add(null);
  }

  Future<List<CustomAssetModel>> getCustomAssets(String uid) async {
    final result = await _safeExecute(uid, (db) => db.query('custom_assets'));
    return result.map((json) => CustomAssetModel.fromMap(json)).toList();
  }

  Future<void> renameBankId(
    String uid,
    String oldBankId,
    String newBankId,
  ) async {
    await _safeExecute(uid, (db) async {
      await db.update(
        'transactions',
        {'bankId': newBankId},
        where: 'bankId = ?',
        whereArgs: [oldBankId],
      );
    });
    _changeController.add(null);
  }

  Future<void> deleteBankId(String uid, String bankId) async {
    await _safeExecute(uid, (db) async {
      await db.update(
        'transactions',
        {'bankId': null},
        where: 'bankId = ?',
        whereArgs: [bankId],
      );
    });
    _changeController.add(null);
  }

  Future<void> renamePaymentMethodId(
    String uid,
    String oldId,
    String newId,
  ) async {
    await _safeExecute(uid, (db) async {
      await db.update(
        'transactions',
        {'paymentMethodId': newId},
        where: 'paymentMethodId = ?',
        whereArgs: [oldId],
      );
    });
    _changeController.add(null);
  }

  Future<void> deletePaymentMethodId(String uid, String id) async {
    await _safeExecute(uid, (db) async {
      await db.update(
        'transactions',
        {'paymentMethodId': null},
        where: 'paymentMethodId = ?',
        whereArgs: [id],
      );
    });
    _changeController.add(null);
  }

  Future<void> clearDatabase(String uid) async {
    await _safeExecute(uid, (db) async {
      await db.execute('DELETE FROM transactions');
      await db.execute('DELETE FROM subcategories');
      await db.execute('DELETE FROM categories');
      await db.execute('DELETE FROM custom_assets');
      await db.execute('DELETE FROM ignored_transactions');
      await db.execute('DELETE FROM budgets');
    });
    _changeController.add(null);
  }

  // ── IGNORED TRANSACTIONS CRUD ──

  Future<void> saveIgnoredTransaction(
    String uid,
    IgnoredTransactionModel txn,
  ) async {
    await _safeExecute(uid, (db) async {
      await db.insert(
        'ignored_transactions',
        txn.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
    _changeController.add(null);
  }

  Future<void> saveIgnoredTransactionsBatch(
    String uid,
    List<IgnoredTransactionModel> txns,
  ) async {
    if (txns.isEmpty) return;
    await _safeExecute(uid, (db) async {
      final batch = db.batch();
      for (final txn in txns) {
        batch.insert(
          'ignored_transactions',
          txn.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
    _changeController.add(null);
  }

  Future<List<IgnoredTransactionModel>> getIgnoredTransactions(
    String uid,
  ) async {
    final result = await _safeExecute(
      uid,
      (db) => db.query('ignored_transactions', orderBy: 'date DESC'),
    );
    return result.map((json) => IgnoredTransactionModel.fromMap(json)).toList();
  }

  Future<void> deleteIgnoredTransaction(String uid, String id) async {
    await _safeExecute(uid, (db) async {
      await db.delete('ignored_transactions', where: 'id = ?', whereArgs: [id]);
    });
    _changeController.add(null);
  }

  // ── BUDGETS CRUD ──

  Future<void> saveBudget(String uid, BudgetModel budget) async {
    await _safeExecute(uid, (db) async {
      await db.insert(
        'budgets',
        budget.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
    _changeController.add(null);
  }

  Future<void> saveBudgets(String uid, List<BudgetModel> budgets) async {
    if (budgets.isEmpty) return;
    await _safeExecute(uid, (db) async {
      final batch = db.batch();
      for (var budget in budgets) {
        batch.insert(
          'budgets',
          budget.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
    _changeController.add(null);
  }

  Future<List<BudgetModel>> getBudgets(String uid) async {
    final result = await _safeExecute(
      uid,
      (db) => db.query('budgets', orderBy: 'createdAt DESC'),
    );
    return result.map((json) => BudgetModel.fromMap(json)).toList();
  }

  Future<void> deleteBudget(String uid, String id) async {
    await _safeExecute(uid, (db) async {
      await db.transaction((txn) async {
        await txn.delete(
          'budget_instances',
          where: 'budgetId = ?',
          whereArgs: [id],
        );
        await txn.delete('budgets', where: 'id = ?', whereArgs: [id]);
      });
    });
    _changeController.add(null);
  }

  // ── BUDGET INSTANCES CRUD ──

  Future<void> saveBudgetInstance(
    String uid,
    BudgetInstanceModel instance,
  ) async {
    await _safeExecute(uid, (db) async {
      await db.insert(
        'budget_instances',
        instance.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
    _changeController.add(null);
  }

  Future<void> saveBudgetInstances(
    String uid,
    List<BudgetInstanceModel> instances,
  ) async {
    if (instances.isEmpty) return;
    await _safeExecute(uid, (db) async {
      final batch = db.batch();
      for (var instance in instances) {
        batch.insert(
          'budget_instances',
          instance.toMap(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
    _changeController.add(null);
  }

  Future<List<BudgetInstanceModel>> getBudgetInstances(
    String uid, {
    String? budgetId,
  }) async {
    final List<Map<String, dynamic>> result = await _safeExecute(uid, (
      db,
    ) async {
      if (budgetId != null) {
        return await db.query(
          'budget_instances',
          where: 'budgetId = ?',
          whereArgs: [budgetId],
          orderBy: 'startDate DESC',
        );
      } else {
        return await db.query('budget_instances', orderBy: 'startDate DESC');
      }
    });
    return result.map((json) => BudgetInstanceModel.fromMap(json)).toList();
  }

  Future<void> deleteBudgetInstance(String uid, String id) async {
    await _safeExecute(uid, (db) async {
      await db.delete('budget_instances', where: 'id = ?', whereArgs: [id]);
    });
    _changeController.add(null);
  }

  Future<void> deleteBudgetInstancesForBudget(
    String uid,
    String budgetId,
  ) async {
    await _safeExecute(uid, (db) async {
      await db.delete(
        'budget_instances',
        where: 'budgetId = ?',
        whereArgs: [budgetId],
      );
    });
    _changeController.add(null);
  }

  Future<void> close() async {
    try {
      final db = _database;
      if (db != null && db.isOpen) {
        await db.close();
      }
    } catch (_) {}
    _database = null;
    _currentUid = null;
  }
}
