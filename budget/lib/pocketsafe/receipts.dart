import 'dart:io';
import 'dart:typed_data';

import 'package:budget/functions.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:path_provider/path_provider.dart';

/// PocketSafe: receipt photos are kept on the phone (and on Drive when signed in). A receipt kept only on the
/// phone gets a link of this form in the notes, so Cashew's link handling still finds it.
const String localReceiptPrefix = "https://pocketsafe.local/r/";

bool isReceiptLink(String link) => link.startsWith(localReceiptPrefix) || link.contains("drive.google.com");

/// The phone copy of a receipt, named after its link.
Future<File> receiptFile(String link) async {
  final dir = Directory((await getApplicationDocumentsDirectory()).path + "/receipts");
  await dir.create(recursive: true);
  final String safe = link.replaceAll(RegExp(r"[^A-Za-z0-9]"), "_");
  return File(dir.path + "/" + safe.substring(safe.length > 120 ? safe.length - 120 : 0) + ".jpg");
}

/// Free crop (no fixed shape). Null when the user backs out.
Future<String?> cropReceipt(String path) async {
  final cropped = await ImageCropper().cropImage(
    sourcePath: path,
    uiSettings: [
      AndroidUiSettings(toolbarTitle: "ps-crop".tr(), lockAspectRatio: false, initAspectRatio: CropAspectRatioPreset.original),
    ],
  );
  return cropped?.path;
}

/// Opens a receipt full screen (pinch to zoom, crop). Drive receipts are downloaded once and kept on the phone.
/// Anything that isn't a picture opens as a normal link.
Future openReceipt(BuildContext context, String link) async {
  final File file = await receiptFile(link);
  if (!await file.exists() && link.contains("drive.google.com")) {
    final List<int>? bytes = await getGoogleDriveFileImageData(link);
    if (bytes != null) await file.writeAsBytes(bytes);
  }
  if (!await file.exists()) {
    openUrl(link);
    return;
  }
  await pushRoute(context, ReceiptViewer(file: file));
}

class ReceiptViewer extends StatefulWidget {
  const ReceiptViewer({required this.file, super.key});
  final File file;
  @override
  State<ReceiptViewer> createState() => _ReceiptViewerState();
}

class _ReceiptViewerState extends State<ReceiptViewer> {
  late Future<Uint8List> bytes = widget.file.readAsBytes();

  Future crop() async {
    final String? cropped = await cropReceipt(widget.file.path);
    if (cropped == null) return;
    await File(cropped).copy(widget.file.path);
    setState(() => bytes = widget.file.readAsBytes());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        actions: [
          IconButton(tooltip: "ps-crop".tr(), icon: Icon(Icons.crop_rounded), onPressed: crop),
        ],
      ),
      body: FutureBuilder<Uint8List>(
        future: bytes,
        builder: (context, s) => s.data == null
            ? SizedBox.shrink()
            : InteractiveViewer(
                maxScale: 8,
                child: Center(child: Image.memory(s.data!, gaplessPlayback: true)),
              ),
      ),
    );
  }
}
