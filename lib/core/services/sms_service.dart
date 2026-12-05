import 'dart:convert';
import 'package:flutter/widgets.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:telephony/telephony.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import '../../firebase_options.dart';
import '../models/transaction_model.dart';
import '../models/ignored_transaction_model.dart';
import '../utils/sms_parser.dart';
import 'local_database_helper.dart';
import 'notification_service.dart';

class SmsService {
  final Telephony telephony = Telephony.instance;

  Future<bool> requestPermissions() async {
    var status = await Permission.sms.request();
    return status.isGranted;
  }

  /// Called when the app starts or comes to foreground to process
  /// any SMS that the native receiver caught while the app was killed.
  Future<void> processPendingNativeSms(String userId) async {
    Database? db;
    try {
      final dbPath = await getDatabasesPath();
      final path = p.join(dbPath, 'pending_sms.db');

      // Open the db
      db = await openDatabase(
        path,
        version: 1,
        onCreate: (db, version) async {
          await db.execute(
            "CREATE TABLE IF NOT EXISTS pending_sms (id INTEGER PRIMARY KEY AUTOINCREMENT, sender TEXT, body TEXT, timestamp INTEGER)",
          );
        },
      );

      final List<Map<String, dynamic>> pendingRows = await db.query(
        'pending_sms',
      );
      if (pendingRows.isEmpty) {
        return;
      }

      print('Found ${pendingRows.length} pending SMS from native receiver');

      // Load user preferences
      final prefs = await SharedPreferences.getInstance();
      final consented = prefs.getBool('sms_disclosure_consented') ?? false;

      if (!consented) {
        print('Skipping native pending SMS: User consent not granted.');
        // Clean up anyway to avoid building up a massive backlog without consent
        await db.delete('pending_sms');
        return;
      }

      bool savedAny = false;
      for (var row in pendingRows) {
        final id = row['id'];
        final sender = row['sender'] as String? ?? '';
        final body = row['body'] as String? ?? '';
        final timestamp = row['timestamp'] as int? ?? 0;

        final normalizedBody = body
            .trim()
            .replaceAll(RegExp(r'\s+'), ' ')
            .toLowerCase();
        final isFinancial = RegExp(
          r'(?<![a-z])(?:rs|inr|amt)(?![a-z])|₹',
        ).hasMatch(normalizedBody);

        if (isFinancial) {
          final date = DateTime.fromMillisecondsSinceEpoch(timestamp);
          final transaction = await SmsParser.parse(body, sender, date: date);

          if (transaction != null) {
            final mappedTransaction = await applySmartCategoryMapping(
              userId,
              transaction,
            );
            final isEdited = await _isTransactionEditedLocally(
              userId,
              mappedTransaction.id,
            );
            if (!isEdited) {
              final docRef = FirebaseFirestore.instance
                  .collection('users')
                  .doc(userId)
                  .collection('transactions')
                  .doc(mappedTransaction.id);

              await docRef.set(mappedTransaction.toMap());

              // Save locally for instant UI update and remove the native temporary placeholder
              await LocalDatabaseHelper.instance.saveTransaction(
                userId,
                mappedTransaction,
              );
              final tempId = 'temp_native_$timestamp';
              await LocalDatabaseHelper.instance.deleteTransaction(
                userId,
                tempId,
              );

              print(
                'Native Background Transaction Saved: ${mappedTransaction.merchant} - ${mappedTransaction.amount}',
              );
              savedAny = true;
            }
          } else {
            // Even if Dart AI parser rejects it (e.g. fake sender or spam),
            // we MUST clean up the Kotlin temporary placeholder so it doesn't get stuck in the UI!
            final tempId = 'temp_native_$timestamp';
            await LocalDatabaseHelper.instance.deleteTransaction(
              userId,
              tempId,
            );
          }
        }

        // Delete the processed row
        await db.delete('pending_sms', where: 'id = ?', whereArgs: [id]);
      }

      if (savedAny) {
        await NotificationService.refreshTodayDailyReminder(userId);
      }
    } catch (e) {
      print('Error processing pending native SMS: $e');
    } finally {
      if (db != null && db.isOpen) {
        try {
          await db.close();
        } catch (_) {}
      }
    }
  }

  Future<List<TransactionModel>> fetchRecentTransactions(String userId) {
    return fetchTransactionsForDate(userId, DateTime.now());
  }

  Future<List<TransactionModel>> fetchTransactionsForDate(
    String userId,
    DateTime targetDate,
  ) async {
    bool granted = await requestPermissions();
    if (!granted) return [];

    final target = DateTime(targetDate.year, targetDate.month, targetDate.day);
    final targetEnd = DateTime(
      targetDate.year,
      targetDate.month,
      targetDate.day,
      23,
      59,
      59,
      999,
    );

    // Filter directly at the Android ContentResolver SQL layer instead of reading the entire SMS inbox
    final smsFilter = SmsFilter.where(SmsColumn.DATE)
        .greaterThanOrEqualTo(
          target.subtract(const Duration(seconds: 1)).millisecondsSinceEpoch.toString(),
        )
        .and(SmsColumn.DATE)
        .lessThanOrEqualTo(
          targetEnd.add(const Duration(seconds: 1)).millisecondsSinceEpoch.toString(),
        );

    // Fetch messages from inbox filtered by target date
    List<SmsMessage> messages = await telephony.getInboxSms(
      columns: [SmsColumn.ADDRESS, SmsColumn.BODY, SmsColumn.DATE],
      filter: smsFilter,
      sortOrder: [OrderBy(SmsColumn.DATE, sort: Sort.DESC)],
    );

    final existingTxns = await LocalDatabaseHelper.instance
        .getTransactionsInDateRange(userId, target, targetEnd);
    final ignoredTxns = await LocalDatabaseHelper.instance
        .getIgnoredTransactions(userId);
    final ignoredAsTxns = _extractIgnoredAsTransactions(ignoredTxns);

    final existingSmsSet = {
      ...existingTxns.map((t) => t.rawSms),
      ...ignoredTxns.map((t) {
        if (t.rawSms.startsWith('BackupJson: ') ||
            t.rawSms.startsWith('ManualJson: ')) {
          try {
            final jsonStr = t.rawSms.substring(t.rawSms.indexOf(': ') + 2);
            final map = jsonDecode(jsonStr);
            return map['rawSms'] as String? ?? t.rawSms;
          } catch (e) {
            return t.rawSms;
          }
        }
        return t.rawSms;
      }),
    };

    // Filter ONLY for target date's messages first
    final targetMessages = messages.where((m) {
      if (m.date == null) return false;
      final msgDate = DateTime.fromMillisecondsSinceEpoch(m.date!);
      return msgDate.year == target.year &&
          msgDate.month == target.month &&
          msgDate.day == target.day;
    }).toList();

    List<TransactionModel> transactions = [];

    // Keywords specifically for EXPENSES/DEBITS
    final debitKeywords = [
      'debited',
      'spent',
      'paid',
      'payed',
      'sent',
      'transferred',
      'transfer',
      'withdrawn',
      'txn',
      'payment',
      'payee',
      'dr',
      'withdrawal',
      'purchase',
      'pos',
      'ecom',
      'upi',
      'imps',
      'neft',
      'rtgs',
    ];

    // Keywords for INCOME/CREDITS
    final creditKeywords = [
      'credited',
      'received',
      'added',
      'deposited',
      'cashback',
      'refund',
      'cr',
    ];

    print("TARGET MESSAGES (Recent): ${targetMessages.length}");

    // Filter messages that look like transactions and have an AMOUNT (Rs/INR/₹)
    final potentialTransactions = targetMessages.where((m) {
      if (m.body == null) return false;
      if (existingSmsSet.contains(m.body!))
        return false; // Skip already processed SMS

      final body = m.body!.toLowerCase();

      // Must have an amount indicator (rs, inr, amt, ₹) not buried inside an English word (like "offers")
      bool hasAmount = RegExp(
        r'(?<![a-z])(?:rs|inr|amt)(?![a-z])|₹',
      ).hasMatch(body);
      if (!hasAmount) return false;

      // Must be either a debit or a credit
      bool isDebit = debitKeywords.any((kw) => body.contains(kw));
      bool isCredit = creditKeywords.any((kw) => body.contains(kw));

      return isDebit || isCredit;
    }).toList();

    // Process potential transactions sequentially
    final transactionsToProcess = potentialTransactions.toList();

    for (var message in transactionsToProcess) {
      try {
        final date = message.date != null
            ? DateTime.fromMillisecondsSinceEpoch(message.date!)
            : null;

        // Pass to parser which uses AI for refined extraction
        final transaction = await SmsParser.parse(
          message.body!,
          message.address ?? '',
          date: date,
        );

        if (transaction != null) {
          final mappedTransaction = await applySmartCategoryMapping(
            userId,
            transaction,
          );
          if (_isProximityDuplicateOfAny(mappedTransaction, existingTxns) ||
              _isProximityDuplicateOfAny(mappedTransaction, ignoredAsTxns)) {
            print(
              "Skipping proximate duplicate of existing/ignored transaction: ${mappedTransaction.amount} - ${mappedTransaction.merchant}",
            );
            continue;
          }
          transactions.add(mappedTransaction);
        }
      } catch (e) {
        print('Error processing message for target date: $e');
      }
    }

    // Proximity Deduplication
    List<TransactionModel> deduplicated = [];
    for (var t in transactions) {
      bool isDuplicate = false;
      for (int i = 0; i < deduplicated.length; i++) {
        final existing = deduplicated[i];
        if (existing.amount == t.amount && existing.type == t.type) {
          if (existing.date != null && t.date != null) {
            if (existing.date!.difference(t.date!).abs().inMinutes <= 2) {
              bool refsOverlap = false;
              String ref1 = existing.reference?.trim() ?? '';
              String ref2 = t.reference?.trim() ?? '';

              if (ref1.isEmpty || ref2.isEmpty) {
                refsOverlap = true; // One is missing, assume duplicate
              } else if (ref1.contains(ref2) || ref2.contains(ref1)) {
                refsOverlap = true; // Substring match
              }

              if (refsOverlap) {
                isDuplicate = true;
                if ((t.reference?.length ?? 0) >
                    (existing.reference?.length ?? 0)) {
                  deduplicated[i] = t;
                }
                break;
              }
            }
          }
        }
      }
      if (!isDuplicate) {
        deduplicated.add(t);
      }
    }

    return deduplicated;
  }

  Future<List<TransactionModel>> fetchTransactionsForDateRange(
    String userId,
    DateTime start,
    DateTime end,
  ) async {
    bool granted = await requestPermissions();
    if (!granted) return [];

    final targetStart = DateTime(start.year, start.month, start.day);
    final targetEnd = DateTime(end.year, end.month, end.day, 23, 59, 59, 999);

    // Filter directly at the Android ContentResolver SQL layer instead of reading the entire SMS inbox
    final smsFilter = SmsFilter.where(SmsColumn.DATE)
        .greaterThanOrEqualTo(
          targetStart.subtract(const Duration(seconds: 1)).millisecondsSinceEpoch.toString(),
        )
        .and(SmsColumn.DATE)
        .lessThanOrEqualTo(
          targetEnd.add(const Duration(seconds: 1)).millisecondsSinceEpoch.toString(),
        );

    // Fetch messages from inbox filtered by date range
    List<SmsMessage> messages = await telephony.getInboxSms(
      columns: [SmsColumn.ADDRESS, SmsColumn.BODY, SmsColumn.DATE],
      filter: smsFilter,
      sortOrder: [OrderBy(SmsColumn.DATE, sort: Sort.DESC)],
    );

    final existingTxns = await LocalDatabaseHelper.instance
        .getTransactionsInDateRange(userId, targetStart, targetEnd);
    final ignoredTxns = await LocalDatabaseHelper.instance
        .getIgnoredTransactions(userId);
    final ignoredAsTxns = _extractIgnoredAsTransactions(ignoredTxns);

    final existingSmsSet = {
      ...existingTxns.map((t) => t.rawSms),
      ...ignoredTxns.map((t) {
        if (t.rawSms.startsWith('BackupJson: ') ||
            t.rawSms.startsWith('ManualJson: ')) {
          try {
            final jsonStr = t.rawSms.substring(t.rawSms.indexOf(': ') + 2);
            final map = jsonDecode(jsonStr);
            return map['rawSms'] as String? ?? t.rawSms;
          } catch (e) {
            return t.rawSms;
          }
        }
        return t.rawSms;
      }),
    };

    final targetMessages = messages.where((m) {
      if (m.date == null) return false;
      final msgDate = DateTime.fromMillisecondsSinceEpoch(m.date!);
      return msgDate.isAfter(
            targetStart.subtract(const Duration(seconds: 1)),
          ) &&
          msgDate.isBefore(targetEnd.add(const Duration(seconds: 1)));
    }).toList();

    List<TransactionModel> transactions = [];

    final debitKeywords = [
      'debited',
      'spent',
      'paid',
      'payed',
      'sent',
      'transferred',
      'transfer',
      'withdrawn',
      'txn',
      'payment',
      'payee',
      'dr',
      'withdrawal',
      'purchase',
      'pos',
      'ecom',
      'upi',
      'imps',
      'neft',
      'rtgs',
    ];
    final creditKeywords = [
      'credited',
      'received',
      'added',
      'deposited',
      'cashback',
      'refund',
      'cr',
    ];

    final potentialTransactions = targetMessages.where((m) {
      if (m.body == null) return false;
      if (existingSmsSet.contains(m.body!)) return false;

      final body = m.body!.toLowerCase();
      // Must have an amount indicator not buried inside an English word
      bool hasAmount = RegExp(
        r'(?<![a-z])(?:rs|inr|amt)(?![a-z])|₹',
      ).hasMatch(body);
      if (!hasAmount) return false;

      bool isDebit = debitKeywords.any((kw) => body.contains(kw));
      bool isCredit = creditKeywords.any((kw) => body.contains(kw));
      return isDebit || isCredit;
    }).toList();

    // Process potential transactions sequentially
    final transactionsToProcess = potentialTransactions.toList();

    for (var message in transactionsToProcess) {
      try {
        final date = message.date != null
            ? DateTime.fromMillisecondsSinceEpoch(message.date!)
            : null;
        final transaction = await SmsParser.parse(
          message.body!,
          message.address ?? '',
          date: date,
        );

        if (transaction != null) {
          final mappedTransaction = await applySmartCategoryMapping(
            userId,
            transaction,
          );
          if (_isProximityDuplicateOfAny(mappedTransaction, existingTxns) ||
              _isProximityDuplicateOfAny(mappedTransaction, ignoredAsTxns)) {
            print(
              "SCAN LOG | Date: $date | Proximate duplicate of existing/ignored, skipped | SMS: ${message.body}",
            );
            continue;
          }
          print(
            "SCAN LOG | Date: $date | Txn #: ${mappedTransaction.reference} | SMS: ${message.body}",
          );
          transactions.add(mappedTransaction);
        } else {
          print(
            "SCAN LOG | Date: $date | Txn #: FAILED TO PARSE | SMS: ${message.body}",
          );
        }
      } catch (e) {
        print('Error processing message for range: $e');
      }
    }

    // Proximity Deduplication: Banks often send 2 different SMS for the same transaction.
    // If we see the exact same amount and type within 2 minutes, merge them.
    List<TransactionModel> deduplicated = [];
    for (var t in transactions) {
      bool isDuplicate = false;
      for (int i = 0; i < deduplicated.length; i++) {
        final existing = deduplicated[i];
        if (existing.amount == t.amount && existing.type == t.type) {
          if (existing.date != null && t.date != null) {
            if (existing.date!.difference(t.date!).abs().inMinutes <= 2) {
              bool refsOverlap = false;
              String ref1 = existing.reference?.trim() ?? '';
              String ref2 = t.reference?.trim() ?? '';

              if (ref1.isEmpty || ref2.isEmpty) {
                refsOverlap = true; // One is missing, assume duplicate
              } else if (ref1.contains(ref2) || ref2.contains(ref1)) {
                refsOverlap = true; // Substring match
              }

              if (refsOverlap) {
                isDuplicate = true;
                // Keep the one with the better/longer reference number
                if ((t.reference?.length ?? 0) >
                    (existing.reference?.length ?? 0)) {
                  deduplicated[i] = t;
                }
                break;
              }
            }
          }
        }
      }
      if (!isDuplicate) {
        deduplicated.add(t);
      }
    }

    return deduplicated;
  }

  bool _isProximityDuplicateOfAny(
    TransactionModel candidate,
    List<TransactionModel> existingList,
  ) {
    for (final existing in existingList) {
      if (candidate.amount == existing.amount &&
          candidate.type == existing.type) {
        if (candidate.date.difference(existing.date).abs().inMinutes <= 2) {
          final ref1 = existing.reference?.trim().toUpperCase() ?? '';
          final ref2 = candidate.reference?.trim().toUpperCase() ?? '';

          if (ref1.isEmpty || ref2.isEmpty) {
            return true; // Missing reference, assume duplicate in proximate window
          } else if (ref1.contains(ref2) || ref2.contains(ref1)) {
            return true; // Overlapping/matching reference
          }
        }
      }
    }
    return false;
  }

  List<TransactionModel> _extractIgnoredAsTransactions(
    List<IgnoredTransactionModel> ignoredList,
  ) {
    final List<TransactionModel> result = [];
    for (final item in ignoredList) {
      if (item.rawSms.startsWith('BackupJson: ') ||
          item.rawSms.startsWith('ManualJson: ')) {
        try {
          final jsonStr = item.rawSms.substring(item.rawSms.indexOf(': ') + 2);
          final map = jsonDecode(jsonStr);
          result.add(TransactionModel.fromMap(map));
          continue;
        } catch (_) {}
      }
      result.add(
        TransactionModel(
          id: item.id,
          amount: item.amount,
          merchant: item.merchant,
          date: item.date,
          type: TransactionType.debit,
          rawSms: item.rawSms,
          category: '',
        ),
      );
    }
    return result;
  }

  // To listen for incoming SMS in real-time
  void listenToIncomingSms(
    Function(TransactionModel) onTransactionDetected,
  ) async {
    bool granted = await requestPermissions();
    if (!granted) return;

    telephony.listenIncomingSms(
      onNewMessage: (SmsMessage message) async {
        if (message.body == null) return;

        final normalizedBody = message.body!
            .trim()
            .replaceAll(RegExp(r'\s+'), ' ')
            .toLowerCase();
        final isFinancial = RegExp(
          r'(?<![a-z])(?:rs|inr|amt)(?![a-z])|₹',
        ).hasMatch(normalizedBody);

        if (!isFinancial) {
          return;
        }

        final date = message.date != null
            ? DateTime.fromMillisecondsSinceEpoch(message.date!)
            : null;

        final transaction = await SmsParser.parse(
          message.body!,
          message.address ?? '',
          date: date,
        );

        if (transaction != null) {
          final prefs = await SharedPreferences.getInstance();
          final savedUid = prefs.getString('current_user_uid');
          final mappedTransaction = savedUid != null
              ? await applySmartCategoryMapping(savedUid, transaction)
              : transaction;

          onTransactionDetected(mappedTransaction);
        }
      },
      onBackgroundMessage: backgroundMessageHandler,
      listenInBackground: true,
    );
  }
}

Future<bool> _isTransactionEditedLocally(String uid, String txnId) async {
  try {
    final dbPath = await getDatabasesPath();
    final path = p.join(dbPath, 'transactions_$uid.db');
    final db = await openDatabase(path, readOnly: true);
    final List<Map<String, dynamic>> result = await db.query(
      'transactions',
      columns: ['isEdited'],
      where: 'id = ?',
      whereArgs: [txnId],
    );
    await db.close();
    if (result.isNotEmpty) {
      return (result.first['isEdited'] as int) == 1;
    }
  } catch (e) {
    print('Background SMS: Error checking local SQLite DB: $e');
  }
  return false;
}

@pragma('vm:entry-point')
Future<void> backgroundMessageHandler(SmsMessage message) async {
  // Note: This runs in a separate isolate
  WidgetsFlutterBinding.ensureInitialized();

  if (message.body == null) return;

  // FAST LOCAL FILTER: Exit immediately if the incoming message is clearly not a financial transaction.
  // This avoids initializing heavy SharedPreferences and Firebase app instances for 95% of spam/OTPs.
  final normalizedBody = message.body!
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ')
      .toLowerCase();
  final isFinancial = RegExp(
    r'(?<![a-z])(?:rs|inr|amt)(?![a-z])|₹',
  ).hasMatch(normalizedBody);
  if (!isFinancial) {
    return; // Exit instantly at 0 computational/battery cost!
  }

  try {
    // Google Play Policy compliance check: Ensure user consent has been explicitly granted
    // BEFORE starting background SMS parsing or initializing Firebase/Firestore.
    final prefs = await SharedPreferences.getInstance();
    final consented = prefs.getBool('sms_disclosure_consented') ?? false;

    if (!consented) {
      print(
        'Background SMS processing skipped: Explicit user consent is not granted.',
      );
      return;
    }

    final date = message.date != null
        ? DateTime.fromMillisecondsSinceEpoch(message.date!)
        : null;

    final transaction = await SmsParser.parse(
      message.body!,
      message.address ?? '',
      date: date,
    );

    if (transaction != null) {
      final savedUid = prefs.getString('current_user_uid');
      TransactionModel mappedTransaction = transaction;
      if (savedUid != null) {
        mappedTransaction = await applySmartCategoryMapping(
          savedUid,
          transaction,
        );
        final isEdited = await _isTransactionEditedLocally(
          savedUid,
          mappedTransaction.id,
        );
        if (isEdited) {
          print(
            'Background SMS: Skip saving to protect manually edited local transaction.',
          );
          return;
        }
      }

      // Initialize Firebase in the background isolate
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );

      final user = FirebaseAuth.instance.currentUser;
      final uid = user?.uid ?? savedUid;
      if (uid != null && uid.isNotEmpty) {
        final docRef = FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .collection('transactions')
            .doc(mappedTransaction.id);

        await docRef.set(mappedTransaction.toMap());
        await LocalDatabaseHelper.instance.saveTransaction(
          uid,
          mappedTransaction,
        );

        print(
          'Background Transaction Saved: ${mappedTransaction.merchant} - ${mappedTransaction.amount} (${mappedTransaction.category})',
        );

        await NotificationService.showBackgroundTransactionNotification(
          mappedTransaction,
        );
        await NotificationService.refreshTodayDailyReminder(uid);
      }
    }
  } catch (e) {
    print('Error in background SMS handling: $e');
  }
}

Future<TransactionModel> applySmartCategoryMapping(
  String userId,
  TransactionModel transaction,
) async {
  if (transaction.merchant.trim().isEmpty || transaction.merchant == '-') {
    return transaction;
  }

  try {
    final pastTxn = await LocalDatabaseHelper.instance
        .getMostRecentTransactionByMerchant(
          userId,
          transaction.merchant,
          excludeId: transaction.id,
        );
    if (pastTxn != null &&
        pastTxn.category.trim().isNotEmpty &&
        pastTxn.category.toLowerCase() != 'unknown' &&
        pastTxn.category.toLowerCase() != 'other') {
      return transaction.copyWith(
        category: pastTxn.category,
        subcategory: 'General',
      );
    }
  } catch (e) {
    print('Error applying smart category mapping: $e');
  }

  return transaction;
}
