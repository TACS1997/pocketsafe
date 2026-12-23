// PocketSafe: a notification when someone shares something with you.
// Checked about every 15 min in the background (Android WorkManager; Android may delay it) and on every app open.
// Runs in a background isolate too, so it reads the stored settings directly and has its own EN/PT texts.
import 'dart:convert';
import 'dart:io';

import 'package:budget/struct/notificationsGlobal.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

const _notifiedKey = "psNotifiedShares"; // share ids already announced, kept outside userSettings

@pragma('vm:entry-point')
void psBackgroundDispatcher() {
  Workmanager().executeTask((task, _) async {
    WidgetsFlutterBinding.ensureInitialized();
    await flutterLocalNotificationsPlugin
        .initialize(InitializationSettings(android: AndroidInitializationSettings('notification_icon_android2')));
    await checkShareInvites();
    return true;
  });
}

/// Starts the background check (kept if already scheduled).
Future startShareInviteChecks() async {
  try {
    await Workmanager().initialize(psBackgroundDispatcher);
    await Workmanager().registerPeriodicTask("psShareInvites", "psShareInvites",
        frequency: Duration(minutes: 15),
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.keep);
  } catch (e) {
    print("PocketSafe invite checks not scheduled: $e");
  }
  await checkShareInvites();
}

/// Who/what, by language; [name] is the inviter's nickname if they're one of my people.
(String, String) inviteTexts(bool pt, String name, String thing) => pt
    ? ("$name partilhou algo consigo", "$thing: abra Definições → Partilha para aceitar")
    : ("$name shared something with you", "$thing: open Settings → Sharing to accept");

Future checkShareInvites() async {
  try {
    if (Firebase.apps.isEmpty) await Firebase.initializeApp();
    final String? me = (await FirebaseAuth.instance.authStateChanges().first)?.email?.toLowerCase(); // waits for the saved sign-in
    if (me == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload(); // the app may have changed them since this isolate started
    final Map settings = jsonDecode(prefs.getString("userSettings") ?? "{}");
    final Map links = settings["psShareLinks"] ?? {};
    final notified = prefs.getStringList(_notifiedKey) ?? [];
    final docs = (await FirebaseFirestore.instance.collection("shares").where("members", arrayContains: me).get()).docs;
    final String loc = settings["locale"] is String && settings["locale"] != "System" ? settings["locale"] : Platform.localeName;
    final List peopleList = settings["psPeople"] ?? [];
    for (final d in docs) {
      final owner = (d.data()["owner"] ?? "").toString().toLowerCase();
      if (links.containsKey(d.id) || notified.contains(d.id) || owner == me) continue;
      final String name = peopleList
              .where((p) => (p["email"] ?? "").toString().toLowerCase() == owner)
              .map((p) => p["name"].toString())
              .firstOrNull ??
          owner;
      final (title, body) = inviteTexts(loc.startsWith("pt"), name, (d.data()["name"] ?? "").toString());
      await flutterLocalNotificationsPlugin.show(
        72000 + d.id.hashCode % 1000,
        title,
        body,
        NotificationDetails(
            android: AndroidNotificationDetails("shareInvites", "Share invites",
                importance: Importance.high, priority: Priority.high)),
      );
      notified.add(d.id);
    }
    await prefs.setStringList(_notifiedKey, notified);
  } catch (e) {
    print("PocketSafe invite check failed: $e");
  }
}
