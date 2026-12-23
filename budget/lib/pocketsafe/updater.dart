import 'package:budget/widgets/navigationFramework.dart';
// PocketSafe: updates from the public GitHub releases (like Imaganizer/CavyLife). Nothing about the user is sent:
// a plain GET of the latest release of TACS1997/pocketsafe-releases.
import 'dart:convert';
import 'dart:io';

import 'package:budget/pocketsafe/native.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

const String releasesApi = "https://api.github.com/repos/TACS1997/pocketsafe-releases/releases/latest";

class Release {
  Release(this.tag, this.apkUrl, this.notes);
  final String tag, apkUrl, notes;
  String get version => tag.replaceFirst("v", "");
}

/** "v0.10" vs "0.9": dot-separated numbers, missing parts = 0; anything unparseable is never newer. */
bool isNewer(String remote, String local) {
  List<int>? parts(String v) {
    final p = v.replaceFirst("v", "").split(".").map(int.tryParse).toList();
    return p.contains(null) ? null : p.cast<int>();
  }
  final r = parts(remote), l = parts(local);
  if (r == null || l == null) return false;
  for (int i = 0; i < (r.length > l.length ? r.length : l.length); i++) {
    final a = i < r.length ? r[i] : 0, b = i < l.length ? l[i] : 0;
    if (a != b) return a > b;
  }
  return false;
}

/** The release notes in the phone's language: text before a "**Português**" line is English, after it Portuguese. */
String notesFor(String body, String lang) {
  final parts = body.split(RegExp(r"^\s*\*\*Português\*\*\s*$", multiLine: true));
  return (parts.length == 2 && lang == "pt" ? parts[1] : parts[0]).trim();
}

/** A newer release, or null (also when offline). 32-bit-only phones get the "-armv7" APK. */
Future<Release?> checkForUpdate() async {
  try {
    final r = await http.get(Uri.parse(releasesApi), headers: {"Accept": "application/vnd.github+json"}).timeout(Duration(seconds: 10));
    if (r.statusCode != 200) return null;
    final o = jsonDecode(r.body);
    final List assets = (o["assets"] as List).where((a) => (a["name"] as String).endsWith(".apk")).toList();
    final bool only32 = !(await _is64Bit());
    final a = assets.firstWhere((a) => (a["name"] as String).contains("armv7") == only32, orElse: () => assets.isEmpty ? null : assets.first);
    if (a == null) return null;
    final mine = (await PackageInfo.fromPlatform()).version;
    final rel = Release(o["tag_name"], a["browser_download_url"], o["body"] ?? "");
    return isNewer(rel.tag, mine) ? rel : null;
  } catch (e) {
    return null;
  }
}

/** Share text with a direct link to the newest APK by its versioned name, so a phone never reopens an old "PocketSafe.apk" from Downloads. Offline: the releases page. */
Future<String> shareAppText() async {
  String link = "https://github.com/TACS1997/pocketsafe-releases/releases/latest";
  try {
    final r = await http.get(Uri.parse(releasesApi), headers: {"Accept": "application/vnd.github+json"}).timeout(Duration(seconds: 5));
    final String tag = jsonDecode(r.body)["tag_name"];
    link = "https://github.com/TACS1997/pocketsafe-releases/releases/download/$tag/PocketSafe-${tag.replaceFirst("v", "")}.apk";
  } catch (e) {}
  return "ps-share-text".tr(namedArgs: {"link": link});
}

Future<bool> _is64Bit() async => (await pocketSafeChannel.invokeMethod<bool>("is64")) ?? true;

/** Downloads the APK and opens Android's installer. False if the download failed (or installs from PocketSafe aren't allowed yet). */
Future<bool> installUpdate(Release r, {ValueNotifier<String>? live}) async {
  try {
    final dir = Directory("${(await getTemporaryDirectory()).path}/updates")..createSync(recursive: true);
    final f = File("${dir.path}/PocketSafe.apk");
    // Streamed, so the progress bar moves (about 60 MB: it can take a while on mobile data)
    final res = await http.Client().send(http.Request("GET", Uri.parse(r.apkUrl))).timeout(Duration(minutes: 1));
    if (res.statusCode != 200) return false;
    final int total = res.contentLength ?? 0;
    int got = 0;
    final sink = f.openWrite();
    await for (final chunk in res.stream.timeout(Duration(minutes: 1))) {
      sink.add(chunk);
      got += chunk.length;
      if (total > 0) loadingProgressKey.currentState?.setProgressPercentage(got / total);
      if (total > 0 && live != null) live.value = "${(got * 100 ~/ total)}% · ${got ~/ 1048576}/${total ~/ 1048576} MB";
    }
    await sink.close();
    loadingProgressKey.currentState?.setProgressPercentage(0);
    if (total > 0 && got != total) return false;
    return (await pocketSafeChannel.invokeMethod<bool>("installApk", {"path": f.path})) ?? false;
  } catch (e) {
    loadingProgressKey.currentState?.setProgressPercentage(0);
    return false;
  }
}

String updateLabel(Release r) => "ps-update-available".tr(namedArgs: {"version": r.version});
