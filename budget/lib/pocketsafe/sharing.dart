// PocketSafe: sharing with another person through the owner's own Firebase project (pocketsafe-518317).
// Firestore: shares/{id} = {type, name, colour, currency, decimals, owner, members[emails], created}
//            shares/{id}/items/{itemId} = one transaction {title, note, amount, income, date, category{...}, by, updated, deleted}
// Locally a shared account is a normal account linked in the setting psShareLinks {shareId: walletPk};
// each of its transactions carries sharedKey = itemId (Cashew's shared-budget column, unused otherwise).
import 'dart:async';

import 'package:budget/colors.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/accountAndBackup.dart';
import 'package:cloud_firestore/cloud_firestore.dart' hide Transaction;
import 'package:drift/drift.dart' hide Column;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

Map<String, String> shareLinks() => Map<String, String>.from(appStateSettings["psShareLinks"] ?? {});
Future saveShareLinks(Map<String, String> m) => updateSettings("psShareLinks", m, updateGlobalState: false);
String? shareIdOfWallet(String walletPk) =>
    shareLinks().entries.where((e) => e.value == walletPk).map((e) => e.key).firstOrNull;

String? get myEmail =>
    Firebase.apps.isEmpty ? null : FirebaseAuth.instance.currentUser?.email?.toLowerCase();

/// Firebase + Google sign-in. [interactive]: may show the Google account picker.
Future<FirebaseFirestore?> shareDb({BuildContext? context, bool interactive = false}) async {
  try {
    if (Firebase.apps.isEmpty) await Firebase.initializeApp(); // config comes from google-services.json
    if (FirebaseAuth.instance.currentUser != null) return FirebaseFirestore.instance;
    if (googleUser == null) {
      if (!interactive) await signInGoogle(silentSignIn: true);
      if (googleUser == null && interactive) await signInGoogle(context: context, waitForCompletion: true);
    }
    final auth = await googleUser?.authentication;
    if (auth?.idToken == null) return null;
    await FirebaseAuth.instance
        .signInWithCredential(GoogleAuthProvider.credential(accessToken: auth!.accessToken, idToken: auth.idToken));
    return FirebaseFirestore.instance;
  } catch (e) {
    print("PocketSafe sharing sign-in failed: $e");
    return null;
  }
}

// ---------- Local transaction <-> item ----------

bool _applyingRemote = false;

Future<Map<String, dynamic>> _itemOf(Transaction t) async {
  final TransactionCategory? c = await database.getCategoryInstanceOrNull(t.categoryFk);
  return {
    "title": t.name,
    "note": t.note,
    "amount": t.amount,
    "income": t.income,
    "date": t.dateCreated.millisecondsSinceEpoch,
    "category": c == null
        ? null
        : {"name": c.name, "icon": c.iconName, "emoji": c.emojiIconName, "colour": c.colour, "income": c.income},
    "by": myEmail,
    "updated": DateTime.now().millisecondsSinceEpoch,
    "deleted": false,
  };
}

/// Called by the database before a transaction is written: gives transactions of shared accounts an item id.
Transaction psTagSharedTransaction(Transaction t) {
  if (_applyingRemote || t.sharedKey != null || shareIdOfWallet(t.walletFk) == null) return t;
  return t.copyWith(
      sharedKey: Value(Uuid().v4()), transactionOwnerEmail: Value(myEmail));
}

/// Called by the database after a transaction was written: uploads it if its account is shared.
Future psAfterTransactionSaved(Transaction t) async {
  if (_applyingRemote || t.sharedKey == null) return;
  final String? shareId = shareIdOfWallet(t.walletFk);
  if (shareId == null) return;
  final db = await shareDb();
  await db?.collection("shares").doc(shareId).collection("items").doc(t.sharedKey).set(await _itemOf(t));
}

/// Called by the database before transactions are deleted.
Future psBeforeTransactionsDeleted(List<String> pks) async {
  if (_applyingRemote || shareLinks().isEmpty) return;
  for (final pk in pks) {
    final Transaction? t = await (database.select(database.transactions)..where((x) => x.transactionPk.equals(pk)))
        .getSingleOrNull();
    final String? shareId = t == null ? null : shareIdOfWallet(t.walletFk);
    if (t?.sharedKey == null || shareId == null) continue;
    final db = await shareDb();
    await db?.collection("shares").doc(shareId).collection("items").doc(t!.sharedKey).set(
        {"deleted": true, "updated": DateTime.now().millisecondsSinceEpoch, "by": myEmail}, SetOptions(merge: true));
  }
}

Future<String> _categoryFor(Map? c, bool income) async {
  if (c == null) return "0";
  final all = await database.getAllCategories();
  final match = all.where((x) => x.mainCategoryPk == null && x.name.toLowerCase() == (c["name"] ?? "").toLowerCase());
  if (match.isNotEmpty) return match.first.categoryPk;
  await database.createOrUpdateCategory(
    insert: true,
    TransactionCategory(
      categoryPk: "-1",
      name: c["name"] ?? "?",
      dateCreated: DateTime.now(),
      dateTimeModified: null,
      income: c["income"] ?? income,
      order: await database.getAmountOfCategories(),
      colour: c["colour"],
      iconName: c["icon"],
      emojiIconName: c["emoji"],
    ),
  );
  return (await database.getAllCategories()).firstWhere((x) => x.name == c["name"]).categoryPk;
}

Future _applyItem(String walletPk, String itemId, Map<String, dynamic> d) async {
  final Transaction? local = await (database.select(database.transactions)..where((x) => x.sharedKey.equals(itemId)))
      .getSingleOrNull();
  _applyingRemote = true;
  try {
    if (d["deleted"] == true) {
      if (local != null) await database.deleteTransaction(local.transactionPk);
      return;
    }
    final double amount = (d["amount"] as num).toDouble();
    final DateTime date = DateTime.fromMillisecondsSinceEpoch(d["date"]);
    if (local != null &&
        local.name == d["title"] &&
        local.amount == amount &&
        local.note == (d["note"] ?? "") &&
        local.dateCreated.millisecondsSinceEpoch == date.millisecondsSinceEpoch) return; // our own echo
    final String categoryPk = await _categoryFor(d["category"], d["income"] == true);
    await database.createOrUpdateTransaction(
      insert: local == null,
      Transaction(
        transactionPk: local?.transactionPk ?? "-1",
        name: d["title"] ?? "",
        note: d["note"] ?? "",
        amount: amount,
        categoryFk: categoryPk,
        walletFk: walletPk,
        dateCreated: date,
        income: d["income"] == true,
        paid: true,
        skipPaid: false,
        sharedKey: itemId,
        transactionOwnerEmail: d["by"],
      ),
      updateSharedEntry: false,
    );
  } finally {
    _applyingRemote = false;
  }
}

// ---------- Live sync ----------

final Map<String, StreamSubscription> _listeners = {};

/// Starts listening to every linked share (app start/resume). Quiet if not signed in.
Future startSharingSync() async {
  if (shareLinks().isEmpty) return;
  final db = await shareDb();
  if (db == null) return;
  for (final e in shareLinks().entries) {
    if (_listeners.containsKey(e.key)) continue;
    _listeners[e.key] = db.collection("shares").doc(e.key).collection("items").snapshots().listen((snap) async {
      for (final ch in snap.docChanges) {
        if (ch.doc.data() != null) await _applyItem(e.value, ch.doc.id, ch.doc.data()!);
      }
    }, onError: (err) => print("PocketSafe sharing listen error: $err"));
  }
}

// ---------- Share / invite / accept ----------

/// Shares an existing account with [email]: uploads all its transactions. Returns null or an error text.
Future<String?> shareWallet(BuildContext context, TransactionWallet w, String email) async {
  final db = await shareDb(context: context, interactive: true);
  if (db == null || myEmail == null) return "sign-in";
  String? shareId = shareIdOfWallet(w.walletPk);
  if (shareId == null) {
    final doc = await db.collection("shares").add({
      "type": "wallet",
      "name": w.name,
      "colour": w.colour,
      "currency": w.currency,
      "decimals": w.decimals,
      "owner": myEmail,
      "members": [myEmail, email.trim().toLowerCase()],
      "created": DateTime.now().millisecondsSinceEpoch,
    });
    shareId = doc.id;
    await saveShareLinks({...shareLinks(), shareId: w.walletPk});
    final txs = await (database.select(database.transactions)..where((x) => x.walletFk.equals(w.walletPk))).get();
    for (final t in txs) {
      final tagged = psTagSharedTransaction(t); // gives it an item id
      await database.createOrUpdateTransaction(tagged, updateSharedEntry: false); // uploads via psAfterTransactionSaved
    }
  } else {
    await db.collection("shares").doc(shareId).update({
      "members": FieldValue.arrayUnion([email.trim().toLowerCase()])
    });
  }
  startSharingSync();
  return null;
}

/// Shares where I'm a member, for the Sharing page (linked = already on this phone).
Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> myShares(BuildContext context) async {
  final db = await shareDb(context: context, interactive: true);
  if (db == null || myEmail == null) return [];
  return (await db.collection("shares").where("members", arrayContains: myEmail).get()).docs;
}

/// Accepting an invite: makes a local account and fills it from the share.
Future acceptShare(QueryDocumentSnapshot<Map<String, dynamic>> s) async {
  final d = s.data();
  final int rowId = await database.createOrUpdateWallet(
    insert: true,
    TransactionWallet(
      walletPk: "-1",
      name: d["name"] ?? "Partilhada",
      colour: d["colour"],
      dateCreated: DateTime.now(),
      order: await database.getAmountOfWallets(),
      currency: d["currency"],
      decimals: d["decimals"] ?? 2,
    ),
  );
  final TransactionWallet w = await database.getWalletFromRowId(rowId);
  await saveShareLinks({...shareLinks(), s.id: w.walletPk});
  await startSharingSync();
}

/// Stops sharing on this phone (the account and its transactions stay).
Future leaveShare(String shareId) async {
  await _listeners.remove(shareId)?.cancel();
  final db = await shareDb();
  if (myEmail != null)
    await db?.collection("shares").doc(shareId).update({
      "members": FieldValue.arrayRemove([myEmail])
    }).catchError((_) {});
  await saveShareLinks(shareLinks()..remove(shareId));
}

Color shareColour(Map d) => d["colour"] == null ? Colors.grey : HexColor(d["colour"]);
