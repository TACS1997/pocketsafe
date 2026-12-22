// PocketSafe: "PocketSafe x.y is ready" when the app opens, and Settings → About → Check for updates.
import 'package:budget/pocketsafe/updater.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/navigationFramework.dart';
import 'package:budget/widgets/openSnackbar.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

bool _checked = false;

Future checkUpdateOnStart() async {
  if (_checked) return;
  _checked = true;
  await Future.delayed(Duration(seconds: 4)); // after the home screen is up
  final r = await checkForUpdate();
  if (r != null) {
    openSnackbar(SnackbarMessage(
      title: updateLabel(r),
      description: "ps-update-tap".tr(),
      icon: Icons.system_update_rounded,
      timeout: Duration(seconds: 10),
      onTap: () => showUpdateDialog(r),
    ));
  }
}

/** Settings → About: checks now and says so when there is nothing new. */
Future checkUpdateNow() async {
  final r = await checkForUpdate();
  if (r == null) {
    openSnackbar(SnackbarMessage(title: "ps-up-to-date".tr(), icon: Icons.check_circle_rounded));
  } else {
    showUpdateDialog(r);
  }
}

Future showUpdateDialog(Release r) async {
  final BuildContext? context = navigatorKey.currentContext;
  if (context == null) return;
  final bool? go = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text("ps-whats-new".tr(namedArgs: {"version": r.version})),
      content: SingleChildScrollView(child: Text(notesFor(r.notes, context.locale.languageCode))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text("ps-later".tr())),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text("ps-update".tr())),
      ],
    ),
  );
  if (go != true) return;
  // stays at the top until the download ends (swipe it up to hide it)
  final live = ValueNotifier<String>("0%");
  final msg = SnackbarMessage(
      title: "ps-downloading".tr(), icon: Icons.downloading_rounded, live: live, timeout: Duration(hours: 1));
  openSnackbar(msg);
  final bool ok = await installUpdate(r, live: live);
  if (snackbarKey.currentState?.currentMessage == msg) snackbarKey.currentState?.animateOut();
  if (!ok) {
    openSnackbar(SnackbarMessage(title: "ps-update-failed".tr(), icon: Icons.warning_rounded));
  }
}
