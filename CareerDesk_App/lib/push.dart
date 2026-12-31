import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'api.dart';

class PushService {
  final Api api;
  PushService(this.api);
  static const storage = FlutterSecureStorage();
  FirebaseMessaging? messaging;
  StreamSubscription<String>? tokenListener;
  StreamSubscription<RemoteMessage>? messageListener, openListener;
  String _key(String user) => 'careerdesk_push_$user';
  Future<String> installation() async {
    var id = await storage.read(key: 'careerdesk_installation');
    if (id == null) {
      id = newId();
      await storage.write(key: 'careerdesk_installation', value: id);
    }
    return id;
  }

  Future<bool> enabled() async =>
      await storage.read(key: _key(api.userId)) == 'true';
  Future<void> initialize(
    void Function() refresh, {
    void Function()? notify,
  }) async {
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp();
      messaging = FirebaseMessaging.instance;
      if (Platform.isIOS)
        await messaging!.setForegroundNotificationPresentationOptions(
          alert: true,
          badge: true,
          sound: true,
        );
      messageListener = FirebaseMessaging.onMessage.listen((_) {
        refresh();
        notify?.call();
      });
      openListener = FirebaseMessaging.onMessageOpenedApp.listen(
        (_) => refresh(),
      );
      tokenListener = messaging!.onTokenRefresh.listen((_) async {
        try {
          if (await enabled()) await register(request: false);
        } catch (_) {}
      });
      if (await enabled()) await register(request: false);
    } catch (_) {}
  }

  Future<void> register({bool request = true}) async {
    if (messaging == null)
      throw Exception(
        'Configure Firebase for this app before enabling notifications.',
      );
    final permission = request
        ? await messaging!.requestPermission()
        : await messaging!.getNotificationSettings();
    if (permission.authorizationStatus != AuthorizationStatus.authorized &&
        permission.authorizationStatus != AuthorizationStatus.provisional)
      throw Exception('Allow notifications in device settings.');
    final token = Platform.isIOS
        ? await messaging!.getAPNSToken()
        : await messaging!.getToken();
    if (token == null)
      throw Exception(
        'Notification token is not ready. Try again on your device.',
      );
    final id = api.userId;
    await api.client.from('mobile_notification_devices').upsert({
      'user_id': id,
      'installation_id': await installation(),
      'token': token,
      'platform': Platform.isIOS ? 'ios' : 'android',
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }, onConflict: 'user_id,installation_id');
    await storage.write(key: _key(id), value: 'true');
  }

  Future<void> disable() async {
    final id = api.userId;
    await api.client
        .from('mobile_notification_devices')
        .delete()
        .eq('user_id', id)
        .eq('installation_id', await installation());
    await storage.delete(key: _key(id));
    try {
      await messaging?.deleteToken();
    } catch (_) {}
  }

  Future<void> signOut() async {
    if (await enabled()) {
      try {
        await disable();
      } catch (_) {
        try {
          await messaging?.deleteToken();
        } catch (_) {}
        await storage.delete(key: _key(api.userId));
      }
    }
  }

  void dispose() {
    tokenListener?.cancel();
    messageListener?.cancel();
    openListener?.cancel();
  }
}
