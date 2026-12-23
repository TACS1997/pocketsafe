// PocketSafe: wishlist (wait before buying, then it asks again) and warranties (receipt photo + reminder a
// month before the end). Settings: psWishlist = [{id,name,price,added,days,done}],
// psWarranties = [{id,name,price,bought,months,photo}].
import 'dart:io';

import 'package:budget/pocketsafe/analysisPages.dart' show psMoney;
import 'package:budget/pocketsafe/splitPage.dart' show askAmount, askText;
import 'package:budget/struct/notificationsGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:budget/pocketsafe/psForm.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:uuid/uuid.dart';

List<Map<String, dynamic>> _list(String key) =>
    [for (final x in (appStateSettings[key] ?? []) as List) Map<String, dynamic>.from(x)];
Future _save(String key, List<Map<String, dynamic>> l) => updateSettings(key, l, updateGlobalState: false);

Future _schedule(int id, String title, String body, DateTime when) async {
  if (!when.isAfter(DateTime.now())) return;
  try {
    await flutterLocalNotificationsPlugin.zonedSchedule(
      id,
      title,
      body,
      tz.TZDateTime.from(when, tz.local),
      NotificationDetails(android: AndroidNotificationDetails("psAlerts", "Alerts", importance: Importance.high)),
      androidAllowWhileIdle: true,
      uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
  } catch (e) {
    print("PocketSafe schedule failed: $e");
  }
}

int _nid(String id, int base) => base + id.hashCode.abs() % 900;

// ---------- Wishlist ----------

class WishlistPage extends StatefulWidget {
  const WishlistPage({super.key});
  @override
  State<WishlistPage> createState() => _WishlistPageState();
}

class _WishlistPageState extends State<WishlistPage> {
  /// One page for a new wish or for editing [item].
  Future _add([Map<String, dynamic>? item]) async {
    final v = await psForm(context,
        title: (item == null ? "ps-wish-add" : "ps-wish-edit").tr(),
        onDelete: item == null
            ? null
            : () async {
                await _save("psWishlist", _list("psWishlist")..removeWhere((x) => x["id"] == item["id"]));
                await flutterLocalNotificationsPlugin.cancel(_nid(item["id"], 77000));
                if (mounted) setState(() {});
              },
        fields: [
          PsField.text("name", "ps-wish-name".tr(), initial: item?["name"], icon: Icons.favorite_border_rounded, required: true),
          PsField.money("price", "ps-wish-price".tr(), initial: (item?["price"] as num?)?.toDouble(), icon: Icons.euro_rounded, required: true),
          PsField.choice("days", "ps-wish-wait".tr(),
              initial: item?["days"] ?? 7, options: [for (final (d, k) in [(1, "ps-wish-24h"), (7, "ps-wish-7d"), (30, "ps-wish-30d")]) (d, k.tr())]),
        ]);
    if (v == null || !mounted) return;
    final String name = (v["name"] as String).trim();
    final double price = (v["price"] as num).toDouble();
    final int days = v["days"];
    final id = item?["id"] ?? Uuid().v4();
    final added = item == null ? DateTime.now() : DateTime.fromMillisecondsSinceEpoch(item["added"]);
    final l = _list("psWishlist")..removeWhere((x) => x["id"] == id);
    await _save("psWishlist", [
      ...l,
      {...?item, "id": id, "name": name, "price": price, "added": added.millisecondsSinceEpoch, "days": days}
    ]);
    if (item?["done"] == null) {
      await flutterLocalNotificationsPlugin.cancel(_nid(id, 77000));
      final when = added.add(Duration(days: days));
      if (when.isAfter(DateTime.now()))
        await _schedule(_nid(id, 77000), "ps-wish-ready-title".tr(), "ps-wish-ready-body".tr(namedArgs: {"name": name}), when);
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final items = _list("psWishlist")..sort((a, b) => (a["done"] != null ? 1 : 0).compareTo(b["done"] != null ? 1 : 0));
    final saved = items.where((i) => i["done"] == "skipped").fold(0.0, (a, i) => a + (i["price"] as num));
    return PageFramework(
      title: "ps-f-wishlist".tr(),
      dragDownToDismiss: true,
      horizontalPaddingConstrained: true,
      actions: [IconButton(icon: Icon(Icons.add_rounded), onPressed: () => _add())],
      listWidgets: [
        Padding(padding: const EdgeInsetsDirectional.all(18), child: TextFont(text: "ps-wish-intro".tr(), fontSize: 15, maxLines: 5)),
        if (saved > 0)
          Padding(
            padding: const EdgeInsetsDirectional.symmetric(horizontal: 18),
            child: TextFont(text: "ps-wish-saved".tr(namedArgs: {"amount": psMoney(context, saved)}), fontSize: 16, fontWeight: FontWeight.bold, textColor: Colors.green),
          ),
        for (final i in items)
          Builder(builder: (context) {
            final ready = DateTime.fromMillisecondsSinceEpoch(i["added"]).add(Duration(days: i["days"]));
            final left = ready.difference(DateTime.now());
            final done = i["done"];
            return Opacity(
              opacity: done == null ? 1 : 0.5,
              child: ListTile(
                onTap: () => _add(i),
                leading: Icon(done == "bought" ? Icons.shopping_bag_rounded : done == "skipped" ? Icons.savings_rounded : left.isNegative ? Icons.notifications_active_rounded : Icons.hourglass_top_rounded),
                title: Text(i["name"]),
                subtitle: Text(done == "bought"
                    ? "ps-wish-bought".tr()
                    : done == "skipped"
                        ? "ps-wish-skipped".tr()
                        : left.isNegative
                            ? "ps-wish-still".tr()
                            : "ps-wish-left".tr(namedArgs: {"n": left.inHours < 48 ? "${left.inHours + 1} h" : "${left.inDays + 1} d"})),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(psMoney(context, (i["price"] as num).toDouble()), style: TextStyle(fontWeight: FontWeight.bold)),
                  PopupMenuButton<String>(
                    onSelected: (v) async {
                      if (v == "edit") return _add(i);
                      final l = _list("psWishlist");
                      if (v == "delete") {
                        l.removeWhere((x) => x["id"] == i["id"]);
                      } else {
                        for (final x in l) if (x["id"] == i["id"]) x["done"] = v;
                      }
                      await _save("psWishlist", l);
                      await flutterLocalNotificationsPlugin.cancel(_nid(i["id"], 77000));
                      setState(() {});
                    },
                    itemBuilder: (c) => [
                      PopupMenuItem(value: "edit", child: Text("edit".tr())),
                      if (done == null) PopupMenuItem(value: "bought", child: Text("ps-wish-mark-bought".tr())),
                      if (done == null) PopupMenuItem(value: "skipped", child: Text("ps-wish-mark-skipped".tr())),
                      PopupMenuItem(value: "delete", child: Text("delete".tr())),
                    ],
                  ),
                ]),
              ),
            );
          }),
        Padding(padding: const EdgeInsetsDirectional.all(18), child: FilledButton.icon(onPressed: () => _add(), icon: Icon(Icons.add_rounded), label: Text("ps-wish-add".tr()))),
      ],
    );
  }
}

// ---------- Warranties ----------

class WarrantyPage extends StatefulWidget {
  const WarrantyPage({super.key});
  @override
  State<WarrantyPage> createState() => _WarrantyPageState();
}

class _WarrantyPageState extends State<WarrantyPage> {
  Future _delete(Map<String, dynamic> i) async {
    await _save("psWarranties", _list("psWarranties")..removeWhere((x) => x["id"] == i["id"]));
    await flutterLocalNotificationsPlugin.cancel(_nid(i["id"], 78000));
    final photo = i["photo"] as String?;
    if (photo != null && File(photo).existsSync()) File(photo).deleteSync();
    if (mounted) setState(() {});
  }

  /// One page for a new warranty or for editing [item].
  Future _add([Map<String, dynamic>? item]) async {
    final String? oldPhoto = item?["photo"];
    final v = await psForm(context,
        title: (item == null ? "ps-war-add" : "ps-war-edit").tr(),
        onDelete: item == null ? null : () => _delete(item),
        fields: [
          PsField.text("name", "ps-war-name".tr(), initial: item?["name"], icon: Icons.inventory_2_rounded, required: true),
          PsField.date("bought", "ps-war-bought".tr(),
              initial: item == null ? DateTime.now() : DateTime.fromMillisecondsSinceEpoch(item["bought"]),
              first: DateTime(2000),
              last: DateTime.now(),
              icon: Icons.event_rounded,
              required: true),
          // 3 years for goods bought in Portugal since 2022
          PsField.number("months", "ps-war-months".tr(),
              initial: ((item?["months"] ?? 36) as num).toDouble(), suffix: " " + "ps-war-months-unit".tr(), icon: Icons.verified_user_rounded, required: true),
          PsField.pick("photo", "ps-war-photo".tr(),
              icon: Icons.photo_camera_rounded,
              initialLabel: (oldPhoto == null ? "ps-war-photo-none" : "ps-war-photo-taken").tr(),
              pick: (c) async {
                final XFile? x = await ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 80).catchError((_) => null);
                return x == null ? null : (x.path, "ps-war-photo-taken".tr());
              }),
        ]);
    if (v == null || !mounted) return;
    final String name = (v["name"] as String).trim();
    final DateTime bought = v["bought"];
    final int months = (v["months"] as num).round();
    final id = item?["id"] ?? Uuid().v4();
    String? photo = oldPhoto;
    final String? xPath = v["photo"];
    if (xPath != null) {
      final dir = Directory("${(await getApplicationDocumentsDirectory()).path}/warranties")..createSync(recursive: true);
      photo = (await File(xPath).copy("${dir.path}/$id.jpg")).path;
      imageCache.clear(); // same file name: show the new photo
    }
    final end = DateTime(bought.year, bought.month + months, bought.day);
    final l = _list("psWarranties")..removeWhere((x) => x["id"] == id);
    await _save("psWarranties", [
      ...l,
      {"id": id, "name": name, "bought": bought.millisecondsSinceEpoch, "months": months, "photo": photo}
    ]);
    await flutterLocalNotificationsPlugin.cancel(_nid(id, 78000));
    await _schedule(_nid(id, 78000), "ps-war-ending-title".tr(), "ps-war-ending-body".tr(namedArgs: {"name": name}),
        end.subtract(Duration(days: 30)));
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final items = _list("psWarranties");
    DateTime endOf(Map i) {
      final b = DateTime.fromMillisecondsSinceEpoch(i["bought"]);
      return DateTime(b.year, b.month + (i["months"] as int), b.day);
    }

    items.sort((a, b) => endOf(a).compareTo(endOf(b)));
    return PageFramework(
      title: "ps-f-warranty".tr(),
      dragDownToDismiss: true,
      horizontalPaddingConstrained: true,
      actions: [IconButton(icon: Icon(Icons.add_rounded), onPressed: () => _add())],
      listWidgets: [
        Padding(padding: const EdgeInsetsDirectional.all(18), child: TextFont(text: "ps-war-intro".tr(), fontSize: 15, maxLines: 5)),
        for (final i in items)
          Builder(builder: (context) {
            final end = endOf(i);
            final over = end.isBefore(DateTime.now());
            final photo = i["photo"] as String?;
            return ListTile(
              leading: photo != null && File(photo).existsSync()
                  ? ClipRRect(borderRadius: BorderRadius.circular(6), child: Image.file(File(photo), width: 44, height: 44, fit: BoxFit.cover))
                  : Icon(over ? Icons.gpp_bad_rounded : Icons.verified_user_rounded),
              title: Text(i["name"]),
              subtitle: Text((over ? "ps-war-ended" : "ps-war-until").tr(namedArgs: {"date": DateFormat.yMMMd(context.locale.toString()).format(end)}),
                  style: TextStyle(color: over ? Colors.redAccent : null)),
              onTap: photo == null || !File(photo).existsSync()
                  ? null
                  : () => showDialog(context: context, builder: (c) => Dialog(child: InteractiveViewer(child: Image.file(File(photo))))),
              trailing: IconButton(icon: Icon(Icons.edit_rounded), tooltip: "edit".tr(), onPressed: () => _add(i)),
            );
          }),
        Padding(padding: const EdgeInsetsDirectional.all(18), child: FilledButton.icon(onPressed: () => _add(), icon: Icon(Icons.add_rounded), label: Text("ps-war-add".tr()))),
      ],
    );
  }
}
