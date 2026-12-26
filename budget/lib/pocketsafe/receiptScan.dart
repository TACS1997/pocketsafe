// PocketSafe: scan a receipt (photo or gallery) → Portuguese fiscal QR for the total/date, ML Kit OCR for the lines.
// Everything is shown for checking first: untick what isn't yours, tap a line to fix it.
import 'package:budget/pocketsafe/features.dart' show psOn;
import 'package:budget/functions.dart' hide DateUtils;
import 'package:budget/pocketsafe/catchingPage.dart' show caughtMoney;
import 'package:budget/pocketsafe/receiptParse.dart';
import 'package:budget/pocketsafe/splitPage.dart' show askText, askAmount;
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/openPopup.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:budget/pocketsafe/psForm.dart';
import 'package:google_mlkit_barcode_scanning/google_mlkit_barcode_scanning.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';

class ScannedReceipt {
  ScannedReceipt(this.title, this.amount, this.date, this.note);
  final String? title;
  final double amount;
  final DateTime? date;
  final String note;
}

Future<ScannedReceipt?> scanReceipt(BuildContext context) async {
  ImageSource? source;
  await openBottomSheet(
    context,
    PopupFramework(
      title: "ps-scan-receipt".tr(),
      child: Column(children: [
        for (final s in [ImageSource.camera, ImageSource.gallery])
          SettingsContainer(
            title: (s == ImageSource.camera ? "take-photo" : "select-photo").tr(),
            icon: s == ImageSource.camera ? Icons.camera_alt_rounded : Icons.photo_library_rounded,
            onTap: () {
              source = s;
              Navigator.pop(context);
            },
          ),
      ]),
    ),
  );
  if (source == null) return null;
  final XFile? photo = await ImagePicker().pickImage(source: source!, imageQuality: 95);
  if (photo == null || !context.mounted) return null;

  openLoadingPopup(context);
  PtFiscalQr? qr;
  ReceiptRead read = ReceiptRead(items: []);
  final input = InputImage.fromFilePath(photo.path);
  if (psOn("receiptQr")) try {
    final scanner = BarcodeScanner(formats: [BarcodeFormat.qrCode]);
    qr = (await scanner.processImage(input)).map((b) => parsePtFiscalQr(b.rawValue ?? "")).nonNulls.firstOrNull;
    scanner.close();
  } catch (e) {
    print("PocketSafe receipt QR failed: $e");
  }
  try {
    final recognizer = TextRecognizer();
    final text = await recognizer.processImage(input);
    recognizer.close();
    read = parseReceipt(rowsOf([
      for (final b in text.blocks)
        for (final l in b.lines) OcrLine(l.text, l.boundingBox.top, l.boundingBox.bottom, l.boundingBox.left)
    ]));
  } catch (e) {
    print("PocketSafe receipt scan failed: $e");
  }
  if (!context.mounted) return null;
  popRoute(context);
  return await pushRoute(context, ReceiptReviewPage(read: read, qr: qr));
}

class ReceiptReviewPage extends StatefulWidget {
  const ReceiptReviewPage({required this.read, this.qr, super.key});
  final ReceiptRead read;
  final PtFiscalQr? qr;
  @override
  State<ReceiptReviewPage> createState() => _ReceiptReviewPageState();
}

class _ReceiptReviewPageState extends State<ReceiptReviewPage> {
  late String? shop = widget.read.shop;
  late final List<ReceiptItem> items = widget.read.items;
  double? totalOverride;

  /// All lines ticked → the receipt's own total (QR first, then the printed TOTAL); else the ticked lines.
  double get total {
    if (totalOverride != null) return totalOverride!;
    final double sum = items.where((i) => i.ticked).fold(0.0, (a, i) => a + i.price);
    final double? printed = widget.qr?.total ?? widget.read.total;
    if (printed != null && items.every((i) => i.ticked)) return printed;
    return double.parse(sum.toStringAsFixed(2));
  }

  String money(double v) => caughtMoney(context, (v * 100).round(), mask: false);

  Future editItem(ReceiptItem? item) async {
    final v = await psForm(context,
        title: "ps-scan-line".tr(),
        onDelete: item == null ? null : () => setState(() => items.remove(item)),
        fields: [
          PsField.text("name", "ps-scan-line-name".tr(), initial: item?.name, icon: Icons.title_rounded, required: true),
          PsField.money("price", "ps-scan-line-price".tr(), initial: item?.price, icon: Icons.euro_rounded, required: true),
        ]);
    if (v == null || !mounted) return;
    final String name = (v["name"] as String).trim();
    final double price = (v["price"] as num).toDouble();
    setState(() {
      totalOverride = null;
      if (item == null) {
        items.add(ReceiptItem(name, price.abs()));
      } else {
        item.name = name;
        item.price = price.abs();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final DateTime? q = widget.qr?.date, o = widget.read.date;
    // the QR has the day only; the printed date usually has the time too
    final DateTime? date = q != null && (o == null || !DateUtils.isSameDay(q, o)) ? q : o;
    return PageFramework(
      title: "ps-scan-review".tr(),
      dragDownToDismiss: true,
      listWidgets: [
        Padding(
          padding: const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 6),
          child: TextFont(
              text: (items.isEmpty ? "ps-scan-none" : "ps-scan-hint").tr(), fontSize: 15, maxLines: 5),
        ),
        SettingsContainer(
          title: shop ?? "ps-scan-shop".tr(),
          description: [
            if (date != null) DateFormat.yMMMd(context.locale.toString()).format(date),
            if (widget.qr != null) "ps-scan-qr".tr(),
          ].join(" · "),
          icon: Icons.storefront_rounded,
          onTap: () async {
            final String? s = await askText(context, "ps-scan-shop".tr(), initial: shop ?? "");
            if (s != null && s.isNotEmpty) setState(() => shop = s);
          },
        ),
        for (final i in items)
          SettingsContainer(
            title: i.name,
            icon: i.ticked ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
            afterWidget: TextFont(text: money(i.price), fontSize: 16),
            onTap: () => setState(() {
              i.ticked = !i.ticked;
              totalOverride = null;
            }),
            onLongPress: () => editItem(i),
          ),
        SettingsContainer(
          title: "ps-scan-add-line".tr(),
          icon: Icons.add_rounded,
          onTap: () => editItem(null),
        ),
        SettingsContainer(
          title: "ps-scan-total".tr(),
          icon: Icons.functions_rounded,
          afterWidget: TextFont(text: money(total), fontSize: 18, fontWeight: FontWeight.bold),
          onTap: () async {
            final double? v = await askAmount(context, "ps-scan-total".tr(), initial: total);
            if (v != null) setState(() => totalOverride = v.abs());
          },
        ),
        Padding(
          padding: const EdgeInsetsDirectional.all(18),
          child: FilledButton(
            onPressed: total <= 0
                ? null
                : () => Navigator.pop(
                    context,
                    ScannedReceipt(
                      shop,
                      total,
                      date,
                      [for (final i in items.where((i) => i.ticked)) "${i.name}  ${money(i.price)}"].join("\n"),
                    )),
            child: Text("ps-scan-use".tr()),
          ),
        ),
        SizedBox(height: 40),
      ],
    );
  }
}
