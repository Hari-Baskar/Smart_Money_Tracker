import 'dart:developer';
import 'package:notification_listener_service/notification_listener_service.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../firebase_options.dart';
import '../models/transaction_model.dart';
import '../utils/sms_parser.dart';
import '../constants/app_colors.dart';
import 'local_database_helper.dart';
import 'sms_service.dart';

class NotificationService {
  static final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  static const String transactionChannelId = 'transaction_channel_id';
  static const String dailySummaryChannelId = 'daily_summary_channel_id';

  // List of package names for common payment/banking apps in India/Globally
  static const List<String> _paymentApps = [
    'com.smart_money_tracker', // App itself for developer test notifications
    'com.android.shell', // ADB testing
    'com.google.android.apps.nbu.paisa.user', // Google Pay
    'com.phonepe.app', // PhonePe
    'net.one97.paytm', // Paytm
    'in.amazon.mShop.android.shopping', // Amazon Pay
    'com.csam.icici.bank.imobile', // iMobile
    'com.sbi.YONO', // YONO SBI
  ];

  static Future<void> initialize({bool forceRequest = false}) async {
    try {
      // Initialize timezone database
      tz.initializeTimeZones();
      try {
        tz.setLocalLocation(tz.getLocation('Asia/Kolkata'));
      } catch (e) {
        log('Error setting local timezone location: $e');
      }

      // Initialize local notifications plugin
      const AndroidInitializationSettings initializationSettingsAndroid =
          AndroidInitializationSettings('@mipmap/launcher_icon');
      const InitializationSettings initializationSettings =
          InitializationSettings(android: initializationSettingsAndroid);
      await _localNotifications.initialize(settings: initializationSettings);

      // Create and register distinct notification channels on Android
      await createChannels();

      // Check user preferences: Stop if disabled by user settings
      final prefs = await SharedPreferences.getInstance();
      final isListenerEnabled =
          prefs.getBool('notification_listener_enabled') ?? false;
      if (!isListenerEnabled) {
        log(
          'Notification Listener is disabled in settings. Skipping initialization.',
        );
        return;
      }

      // Check Notification Listener Permission (special permission)
      bool listenerStatus =
          await NotificationListenerService.isPermissionGranted();
      if (!listenerStatus && forceRequest) {
        log('Notification Listener Permission not granted, requesting...');
        listenerStatus = await NotificationListenerService.requestPermission();
      }

      if (listenerStatus) {
        log('Notification Listener Started');
        NotificationListenerService.notificationsStream.listen((event) {
          _handleNotification(event);
        });
      } else {
        log('Notification Listener Permission not granted/denied.');
      }
    } catch (e) {
      log('Error initializing Notification Service: $e');
    }
  }

  static Future<void> _handleNotification(dynamic event) async {
    try {
      // Check user preferences before processing payment app notification events
      final prefs = await SharedPreferences.getInstance();
      final isListenerEnabled =
          prefs.getBool('notification_listener_enabled') ?? false;
      if (!isListenerEnabled) {
        log('Notification Listener event skipped: disabled in settings.');
        return;
      }
      final packageName = event.packageName ?? '';

      // Only process notifications from known payment apps
      if (!_paymentApps.contains(packageName)) return;

      final title = event.title ?? '';
      final content = event.content ?? '';

      // We combine title and content to mimic an SMS for our parser
      final fullText = '$title $content';

      // Simple initial filter to ensure it's a transactional message
      final lowerText = fullText.toLowerCase();
      final hasPaymentKeyword = [
        'paid',
        'sent',
        'debited',
        'transferred',
        'towards',
        'paying',
        'payment',
        'txn',
        'spent',
        'transaction',
        'credited',
        'received',
        'deposited',
        'added',
      ].any((kw) => lowerText.contains(kw));

      if (!hasPaymentKeyword &&
          !lowerText.contains('₹') &&
          !lowerText.contains('rs.')) {
        log('Notification filtered out (not transactional): $fullText');
        return;
      }

      log('Payment App Notification Detected: $fullText');

      // Use the existing SmsParser to extract details
      final transaction = await SmsParser.parse(
        fullText,
        packageName,
        date: DateTime.now(),
      );

      if (transaction != null) {
        // Since this might run in a background context, ensure Firebase is ready
        try {
          if (Firebase.apps.isEmpty) {
            await Firebase.initializeApp(
              options: DefaultFirebaseOptions.currentPlatform,
            );
          }
        } catch (_) {}

        final user = FirebaseAuth.instance.currentUser;
        final uid = user?.uid ?? prefs.getString('current_user_uid');
        if (uid != null && uid.isNotEmpty) {
          final mappedTxn = await applySmartCategoryMapping(
            uid,
            transaction,
          );

          final docRef = FirebaseFirestore.instance
              .collection('users')
              .doc(uid)
              .collection('transactions')
              .doc(mappedTxn.id);

          await docRef.set(mappedTxn.toMap());
          await LocalDatabaseHelper.instance.saveTransaction(
            uid,
            mappedTxn,
          );

          log(
            'Transaction saved from Payment App Notification: ${mappedTxn.amount} ${mappedTxn.merchant} (${mappedTxn.category})',
          );
          await showBackgroundTransactionNotification(mappedTxn);
          await refreshTodayDailyReminder(uid);
        }
      }
    } catch (e) {
      log('Error processing payment notification: $e');
    }
  }

  static Future<void> showBackgroundTransactionNotification(
    TransactionModel transaction,
  ) async {
    try {
      final isCredit = transaction.type == TransactionType.credit;
      final amountStr = AppColors.formatShortAmount(transaction.amount);
      final title = isCredit ? 'Income Added' : 'Expense Recorded';
      final merchantName =
          transaction.merchant.isNotEmpty && transaction.merchant != '-'
              ? transaction.merchant
              : (isCredit ? 'Sender' : 'Merchant');
      final body = isCredit
          ? '₹$amountStr received from $merchantName'
          : '₹$amountStr spent at $merchantName';

      const AndroidNotificationDetails androidNotificationDetails =
          AndroidNotificationDetails(
            'transaction_channel_id',
            'Transactions',
            channelDescription: 'Notifications for tracked transactions',
            importance: Importance.max,
            priority: Priority.high,
          );
      const NotificationDetails notificationDetails = NotificationDetails(
        android: androidNotificationDetails,
      );

      final notifId = (transaction.id.hashCode & 0x7FFFFFFF);

      await _localNotifications.show(
        id: notifId,
        title: title,
        body: body,
        notificationDetails: notificationDetails,
      );
      log('Transaction notification shown: $title - $body');
    } catch (e) {
      log('Error showing transaction notification: $e');
    }
  }

  static Future<void> sendTestNotification() async {
    try {
      const AndroidNotificationDetails androidNotificationDetails =
          AndroidNotificationDetails(
            'test_notification_channel_id',
            'Test Notifications',
            channelDescription: 'Channel for testing foreground notifications',
            importance: Importance.max,
            priority: Priority.high,
            ticker: 'ticker',
          );
      const NotificationDetails notificationDetails = NotificationDetails(
        android: androidNotificationDetails,
      );
      await _localNotifications.show(
        id: 0,
        title: 'Test Notification',
        body: 'This is a test foreground notification from the app.',
        notificationDetails: notificationDetails,
      );
      log('Test foreground notification sent successfully');
    } catch (e) {
      log('Error sending test foreground notification: $e');
    }
  }

  static Future<void> sendTestBackgroundNotification() async {
    try {
      const AndroidNotificationDetails androidNotificationDetails =
          AndroidNotificationDetails(
            'test_bg_notification_channel_id',
            'Background Notifications',
            channelDescription: 'Channel for background system notifications',
            importance: Importance.max,
            priority: Priority.high,
            ticker: 'ticker',
          );
      const NotificationDetails notificationDetails = NotificationDetails(
        android: androidNotificationDetails,
      );
      await _localNotifications.show(
        id: 1,
        title: 'Background Sync',
        body: 'This is a test notification from the background service.',
        notificationDetails: notificationDetails,
      );
      log('Test background notification sent successfully');
    } catch (e) {
      log('Error sending test background notification: $e');
    }
  }

  static Future<void> refreshTodayDailyReminder([String? userId]) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final isEnabled = prefs.getBool('is_daily_reminder_enabled') ?? true;
      if (!isEnabled) {
        await cancelDailyReminder();
        return;
      }

      if (Platform.isAndroid) {
        await _clearLegacyFlutterDailyReminderIfPending();
        try {
          await const MethodChannel('com.smart_money_tracker/daily_summary')
              .invokeMethod('scheduleDailySummary');
        } catch (_) {}
        return;
      }

      String? effectiveUid = userId;
      if (effectiveUid == null || effectiveUid.isEmpty) {
        final user = FirebaseAuth.instance.currentUser;
        effectiveUid = user?.uid ?? prefs.getString('current_user_uid');
      }

      double totalIncome = 0.0;
      double totalExpense = 0.0;

      if (effectiveUid != null && effectiveUid.isNotEmpty) {
        final now = DateTime.now();
        final startOfToday = DateTime(now.year, now.month, now.day);
        final endOfToday = DateTime(now.year, now.month, now.day, 23, 59, 59, 999);

        final todayTransactions =
            await LocalDatabaseHelper.instance.getTransactionsInDateRange(
              effectiveUid,
              startOfToday,
              endOfToday,
            );

        for (final t in todayTransactions) {
          if (t.type == TransactionType.credit) {
            totalIncome += t.amount;
          } else {
            totalExpense += t.amount;
          }
        }
      }

      await updateDailyReminderState(
        totalIncome: totalIncome,
        totalExpense: totalExpense,
      );
    } catch (e) {
      log('Error refreshing today daily reminder: $e');
    }
  }

  static Future<void> _clearLegacyFlutterDailyReminderIfPending() async {
    try {
      final pending = await _localNotifications.pendingNotificationRequests();
      if (pending.any((req) => req.id == 100)) {
        await _localNotifications.cancel(id: 100);
        log('Cleared legacy Flutter local notification id 100');
      }
    } catch (_) {}
  }

  static Future<void> updateDailyReminderState({
    double totalIncome = 0.0,
    double totalExpense = 0.0,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final isEnabled = prefs.getBool('is_daily_reminder_enabled') ?? true;

      if (!isEnabled) {
        await cancelDailyReminder();
        log('Daily summary notification is disabled in settings.');
        return;
      }

      // On Android, DailySummaryReceiver + DailySummaryWorker is the single source of truth
      // and queries live SQLite totals right at 9:30 PM. Avoid scheduling a duplicate/conflicting
      // Flutter one-shot alarm on ID 100.
      if (Platform.isAndroid) {
        await _clearLegacyFlutterDailyReminderIfPending();
        try {
          await const MethodChannel('com.smart_money_tracker/daily_summary')
              .invokeMethod('scheduleDailySummary');
        } catch (_) {}
        log('Native daily summary alarm & watchdog scheduled for 9:30 PM');
        return;
      }

      // Cancel existing reminder first on non-Android platforms
      await _localNotifications.cancel(id: 100);

      const int hour = 21; // 9:30 PM
      const int minute = 30;

      final now = DateTime.now();
      final todayScheduled = DateTime(
        now.year,
        now.month,
        now.day,
        hour,
        minute,
      );

      final bool isPastTodayTarget = now.isAfter(todayScheduled);
      
      // If 9:30 PM already passed today, schedule for tomorrow 9:30 PM with zeroed/neutral figures
      // so today's figures aren't wrongly displayed tomorrow
      final DateTime targetTime = isPastTodayTarget
          ? todayScheduled.add(const Duration(days: 1))
          : todayScheduled;

      final double effectiveIncome = isPastTodayTarget ? 0.0 : totalIncome;
      final double effectiveExpense = isPastTodayTarget ? 0.0 : totalExpense;

      String title = 'Daily Summary';
      String body;

      final String formattedIncome = AppColors.formatShortAmount(effectiveIncome);
      final String formattedExpense = AppColors.formatShortAmount(effectiveExpense);

      if (effectiveIncome > 0 && effectiveExpense > 0) {
        body =
            'Today\'s Total: Income ₹$formattedIncome • Expense ₹$formattedExpense';
      } else if (effectiveExpense > 0) {
        body = 'Today\'s Total Expense: ₹$formattedExpense';
      } else if (effectiveIncome > 0) {
        body = 'Today\'s Total Income: ₹$formattedIncome';
      } else {
        title = 'Did you spend anything today?';
        body = 'No transactions recorded today. Tap to add your expenses!';
      }

      const AndroidNotificationDetails androidNotificationDetails =
          AndroidNotificationDetails(
            'daily_summary_channel_id',
            'Daily Summary',
            channelDescription: 'Channel for daily income and expense summaries',
            importance: Importance.max,
            priority: Priority.high,
          );

      const NotificationDetails notificationDetails = NotificationDetails(
        android: androidNotificationDetails,
      );

      // Use local timezone location for accurate scheduling
      final tz.TZDateTime scheduledDate = tz.TZDateTime.from(targetTime, tz.local);

      // Schedule one-shot exact notification (not repeating with stale text)
      await _localNotifications.zonedSchedule(
        id: 100, // ID for daily summary
        title: title,
        body: body,
        scheduledDate: scheduledDate,
        notificationDetails: notificationDetails,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      );

      log(
        'Local daily summary scheduled for $targetTime ($title: $body)',
      );
    } catch (e) {
      log('Error updating local daily summary state: $e');
    }
  }

  static Future<void> cancelDailyReminder() async {
    try {
      await _localNotifications.cancel(id: 100);
      if (Platform.isAndroid) {
        try {
          await const MethodChannel('com.smart_money_tracker/daily_summary')
              .invokeMethod('cancelDailySummary');
        } catch (_) {}
      }
      log('Cancelled local daily summary notification');
    } catch (e) {
      log('Error cancelling local daily summary notification: $e');
    }
  }

  static Future<void> createChannels() async {
    try {
      if (Platform.isAndroid) {
        final androidPlugin = _localNotifications
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        if (androidPlugin != null) {
          // Delete old/duplicate legacy channels from Android OS Settings
          try {
            await androidPlugin.deleteNotificationChannel(channelId: 'finzo_transaction_channel');
            await androidPlugin.deleteNotificationChannel(channelId: 'test_notification_channel_id');
            await androidPlugin.deleteNotificationChannel(channelId: 'test_bg_notification_channel_id');
          } catch (_) {}

          await androidPlugin.createNotificationChannel(
            const AndroidNotificationChannel(
              transactionChannelId,
              'Transactions',
              description: 'Notifications for tracked transactions',
              importance: Importance.max,
            ),
          );
          await androidPlugin.createNotificationChannel(
            const AndroidNotificationChannel(
              dailySummaryChannelId,
              'Daily Summary',
              description:
                  'Channel for daily income and expense summaries',
              importance: Importance.max,
            ),
          );
        }
      }
    } catch (e) {
      log('Error creating notification channels: $e');
    }
  }

  /// Checks the actual OS settings for overall notifications and specific channels.
  static Future<({
    bool isGranted,
    bool isMasterGranted,
    bool isTransactionEnabled,
    bool isDailySummaryEnabled,
  })> checkOsNotificationStatus() async {
    try {
      if (!Platform.isAndroid) {
        final granted = await Permission.notification.isGranted;
        return (
          isGranted: granted,
          isMasterGranted: granted,
          isTransactionEnabled: granted,
          isDailySummaryEnabled: granted,
        );
      }

      final androidPlugin = _localNotifications
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      final areAllEnabled =
          await androidPlugin?.areNotificationsEnabled() ?? false;
      if (!areAllEnabled) {
        return (
          isGranted: false,
          isMasterGranted: false,
          isTransactionEnabled: false,
          isDailySummaryEnabled: false,
        );
      }

      final channels = await androidPlugin?.getNotificationChannels();
      bool isTxnEnabled = true;
      bool isDailyEnabled = true;

      if (channels != null && channels.isNotEmpty) {
        final txnChannel =
            channels.where((c) => c.id == transactionChannelId).firstOrNull;
        if (txnChannel != null) {
          isTxnEnabled = txnChannel.importance != Importance.none;
        }

        final dailyChannel =
            channels.where((c) => c.id == dailySummaryChannelId).firstOrNull;
        if (dailyChannel != null) {
          isDailyEnabled = dailyChannel.importance != Importance.none;
        }
      }

      final overall = areAllEnabled && isTxnEnabled && isDailyEnabled;
      return (
        isGranted: overall,
        isMasterGranted: areAllEnabled,
        isTransactionEnabled: isTxnEnabled,
        isDailySummaryEnabled: isDailyEnabled,
      );
    } catch (e) {
      log('Error checking OS notification status: $e');
      final granted = await Permission.notification.isGranted;
      return (
        isGranted: granted,
        isMasterGranted: granted,
        isTransactionEnabled: granted,
        isDailySummaryEnabled: granted,
      );
    }
  }
}
