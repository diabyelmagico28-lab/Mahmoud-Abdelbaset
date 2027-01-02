import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'app_strings.dart';

class NotificationService {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  static const String payloadIncomingCall = 'incoming_teacher_call';
  static const String payloadReminder = 'study_reminder';

  static const String _reminderChannelId = 'dm_reminders_v1';
  static const String _callChannelId = 'dm_teacher_call_v1';

  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  void Function(String? payload)? _onTap;

  /// Shifts any local DateTime into [startHour, endHour) so notifications never disturb at night.
  /// - 12h guilt reminders: startHour = 10, endHour = 22 (10 AM - 10 PM)
  /// - 24h teacher call:    startHour = 12, endHour = 22 (12 PM - 10 PM)
  static DateTime shiftIntoWindow(DateTime raw, {required int startHour, required int endHour}) {
    if (raw.hour < startHour) {
      return DateTime(raw.year, raw.month, raw.day, startHour, 0);
    }
    if (raw.hour >= endHour) {
      final nextDay = raw.add(const Duration(days: 1));
      return DateTime(nextDay.year, nextDay.month, nextDay.day, startHour, 0);
    }
    return raw;
  }

  Future<void> init({void Function(String? payload)? onTapNotification}) async {
    _onTap = onTapNotification;
    if (_initialized || (!Platform.isAndroid && !Platform.isIOS)) return;
    try {
      tzdata.initializeTimeZones();
      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const iosInit = DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: true,
        requestSoundPermission: true,
      );
      const settings = InitializationSettings(android: androidInit, iOS: iosInit);
      await _plugin.initialize(
        settings,
        onDidReceiveNotificationResponse: (resp) {
          _onTap?.call(resp.payload);
        },
      );

      // Request Android 13+ notification permission gracefully
      if (Platform.isAndroid) {
        final androidPlugin = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
        await androidPlugin?.requestNotificationsPermission();
      }

      // Check if app was launched from a notification tap (e.g. Android Full-Screen Call)
      final launchDetails = await _plugin.getNotificationAppLaunchDetails();
      if (launchDetails != null && launchDetails.didNotificationLaunchApp) {
        final p = launchDetails.notificationResponse?.payload;
        if (p != null) {
          Future.delayed(const Duration(milliseconds: 500), () => _onTap?.call(p));
        }
      }
      _initialized = true;
    } catch (e) {
      debugPrint('NotificationService init error: $e');
    }
  }

  NotificationDetails _reminderDetails() {
    return NotificationDetails(
      android: AndroidNotificationDetails(
        _reminderChannelId,
        trUi('تذكيرات المذاكرة (كل 12 ساعة)'),
        channelDescription: trUi('رسائل تذكير ومعاتبة ودودة بين 10 صباحاً و10 مساءً'),
        importance: Importance.high,
        priority: Priority.high,
      ),
      iOS: DarwinNotificationDetails(presentAlert: true, presentBadge: true, presentSound: true),
    );
  }

  NotificationDetails _incomingCallDetails() {
    return NotificationDetails(
      android: AndroidNotificationDetails(
        _callChannelId,
        trUi('مكالمة المدرس الشخصي (بعد غياب 24 ساعة)'),
        channelDescription: trUi('تنبيه مكالمة واردة من المدرس الشخصي بين 12 ظهراً و10 مساءً'),
        importance: Importance.high,
        priority: Priority.high,
        category: AndroidNotificationCategory.reminder,
        visibility: NotificationVisibility.public,
      ),
      iOS: DarwinNotificationDetails(
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
        interruptionLevel: InterruptionLevel.timeSensitive,
      ),
    );
  }

  Future<void> rescheduleAll({
    required bool remindersEnabled,
    required bool absenceCallEnabled,
    String nativeLanguage = 'ar',
  }) async {
    try {
      if (!_initialized) await init(onTapNotification: _onTap);
      if (!_initialized) return;
      await _plugin.cancelAll();
      final now = DateTime.now();
      final remindersList = AppStrings.guiltReminders(nativeLanguage);
      final callText = AppStrings.incomingCallNotif(nativeLanguage);

      // 1. Friendly guilt-trip reminders every 12h (10 AM - 10 PM)
      if (remindersEnabled) {
        const offsetsHours = [12, 24, 36, 48, 72, 96];
        DateTime? lastScheduled;
        for (int i = 0; i < offsetsHours.length; i++) {
          DateTime target = shiftIntoWindow(
            now.add(Duration(hours: offsetsHours[i])),
            startHour: 10,
            endHour: 22,
          );
          if (lastScheduled != null && !target.isAfter(lastScheduled.add(const Duration(hours: 6)))) {
            target = shiftIntoWindow(lastScheduled.add(const Duration(hours: 12)), startHour: 10, endHour: 22);
          }
          lastScheduled = target;
          final delay = target.difference(now);
          if (delay.inSeconds < 10) continue;
          final tzTarget = tz.TZDateTime.now(tz.UTC).add(delay);
          final msg = remindersList[i % remindersList.length];
          await _plugin.zonedSchedule(
            100 + i,
            msg['title'],
            msg['body'],
            tzTarget,
            _reminderDetails(),
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
            payload: payloadReminder,
          );
        }
      }

      // 2. Incoming Teacher Call reminder after 24h+ absence (12 PM - 10 PM; normal heads-up notification)
      if (absenceCallEnabled) {
        final callTarget = shiftIntoWindow(
          now.add(const Duration(hours: 24)),
          startHour: 12,
          endHour: 22,
        );
        final delay = callTarget.difference(now);
        if (delay.inSeconds >= 10) {
          final tzTarget = tz.TZDateTime.now(tz.UTC).add(delay);
          await _plugin.zonedSchedule(
            900,
            callText['title'],
            callText['body'],
            tzTarget,
            _incomingCallDetails(),
            androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
            uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
            payload: payloadIncomingCall,
          );
        }
      }
    } catch (e) {
      debugPrint('NotificationService rescheduleAll error: $e');
    }
  }

  Future<void> scheduleTestIn5Seconds({required bool asCall}) async {
    try {
      if (!_initialized) await init(onTapNotification: _onTap);
      if (!_initialized) return;
      final tzTarget = tz.TZDateTime.now(tz.UTC).add(const Duration(seconds: 5));
      await _plugin.zonedSchedule(
        asCall ? 999 : 998,
        asCall ? trUi('📞 مكالمة واردة من المدرس الشخصي...') : trUi('وحشتنا يا بطل! 🥺🇩🇪'),
        asCall
            ? trUi('المدرس بيتصل بيك يطمن عليك! اضغط للرد وبدء 3 دقايق ألماني.')
            : trUi('ألماني إيه اللي سبتني ومشيت؟ 3 دقايق بس نراجع سوا!'),
        tzTarget,
        asCall ? _incomingCallDetails() : _reminderDetails(),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
        payload: asCall ? payloadIncomingCall : payloadReminder,
      );
    } catch (e) {
      debugPrint('NotificationService test error: $e');
    }
  }
}
