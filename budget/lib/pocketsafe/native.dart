// PocketSafe additions (not in Cashew). Talks to android/app/src/main/kotlin/.../MainActivity.kt.
import 'dart:convert';

import 'package:flutter/services.dart';

const MethodChannel pocketSafeChannel = MethodChannel("pocketsafe/native");

/** A payment caught from a notification (see CatchStore.kt for the states). */
class Caught {
  Caught(this.json);
  final Map<String, dynamic> json;
  int get id => (json["id"] as num).toInt();
  String get pkg => json["pkg"] ?? "";
  String get text => json["text"] ?? "";
  int get cents => (json["cents"] as num?)?.toInt() ?? 0;
  String get merchant => json["merchant"] ?? "";
  bool get named => json["named"] ?? true; // false: the merchant is only the app's title ("novobanco")
  DateTime get time => DateTime.fromMillisecondsSinceEpoch((json["time"] as num).toInt());
  String get state => json["state"] ?? "";
}

class CatchApp {
  CatchApp(this.pkg, this.label, this.known, this.on);
  final String pkg, label;
  final bool known, on;
}

Future<List<Caught>> nativeCaught() async {
  try {
    final String s = await pocketSafeChannel.invokeMethod("caught") ?? "[]";
    return (jsonDecode(s) as List).map((e) => Caught(Map<String, dynamic>.from(e))).toList();
  } catch (e) {
    return [];
  }
}

Future setCaughtState(int id, String state) =>
    pocketSafeChannel.invokeMethod("setCaught", {"id": id, "state": state});

Future<bool> catchEnabled() async =>
    (await pocketSafeChannel.invokeMethod<bool>("catchEnabled")) ?? false;

Future<List<CatchApp>> catchApps() async {
  final String s = await pocketSafeChannel.invokeMethod("apps") ?? "[]";
  return (jsonDecode(s) as List)
      .map((e) => CatchApp(e["pkg"], e["label"], e["known"] == true, e["on"] == true))
      .toList();
}

Future setCatchApp(String pkg, bool on) =>
    pocketSafeChannel.invokeMethod("setApp", {"pkg": pkg, "on": on});

Future<int?> takeCaughtEdit() async =>
    (await pocketSafeChannel.invokeMethod<num>("takeEdit"))?.toInt();
