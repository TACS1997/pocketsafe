// PocketSafe: feedback and bug reports become issues on the PRIVATE repo TACS1997/pocketsafe-private (so reports
// with notification texts never become public). The token is built in with --dart-define=FEEDBACK_TOKEN=... and
// can only create issues there (fine-grained, Issues read/write on that repo only).
import 'dart:convert';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

const String feedbackToken = String.fromEnvironment("FEEDBACK_TOKEN");
const String feedbackRepo = "TACS1997/pocketsafe-private";
bool get feedbackReady => feedbackToken.isNotEmpty;

/** True when GitHub accepted it. [bug] = a problem, else an idea; [extra] is attached as a collapsed block. */
Future<bool> sendFeedback(String text, {required bool bug, String? extra, int? stars}) async {
  if (!feedbackReady || text.trim().isEmpty && extra == null) return false;
  try {
    final info = await PackageInfo.fromPlatform();
    String device = "";
    if (Platform.isAndroid) {
      final a = await DeviceInfoPlugin().androidInfo;
      device = "Android ${a.version.release} · ${a.manufacturer} ${a.model}";
    }
    final String firstLine = text.trim().split("\n").first;
    final String head = firstLine.isEmpty ? "Notification not understood" : firstLine;
    final String title = (bug ? "[Bug] " : "[Idea] ") + (head.length > 70 ? head.substring(0, 70) : head);
    final String body = text +
        (stars != null ? "\n\nRating: ${stars}/5" : "") +
        (extra != null ? "\n\n<details><summary>Details</summary>\n\n```\n$extra\n```\n</details>" : "") +
        "\n\n---\nPocketSafe ${info.version} (${info.buildNumber}) · $device";
    final r = await http.post(
      Uri.parse("https://api.github.com/repos/$feedbackRepo/issues"),
      headers: {
        "Authorization": "Bearer $feedbackToken",
        "Accept": "application/vnd.github+json",
        "Content-Type": "application/json",
      },
      body: jsonEncode({"title": title, "body": body, "labels": [bug ? "bug" : "idea"]}),
    ).timeout(Duration(seconds: 20));
    return r.statusCode >= 200 && r.statusCode < 300;
  } catch (e) {
    return false;
  }
}
