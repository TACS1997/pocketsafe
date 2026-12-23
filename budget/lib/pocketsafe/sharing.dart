// PocketSafe: sharing with another person through the owner's own Firebase project (pocketsafe-518317).
// Firestore: shares/{id} = {type, name, colour, currency, decimals, owner, members[emails], created}
//            shares/{id}/items/{itemId} = one transaction {title, note, amount, income, date, category{...}, by, updated, deleted}
// Share types: wallet (an account), goal, loan (mode "between": the partner sees it flipped, or "joint"), budget.
// Goal/loan/budget shares keep their settings in shares/{id}.meta. Items are kept as the owner sees them.
// Locally a share is linked in psShareLinks {shareId: localPk} and psShareTypes {shareId: wallet|goal|loan|loan-flip|budget};
// each shared transaction carries sharedKey = itemId (Cashew's old shared-budget column, unused otherwise).
// Lines that are only the other person's (their goal/loan/budget lines) go in a local "Shared" account.
import 'package:budget/pocketsafe/features.dart' show applyPartnerInTotals;
import 'dart:async';

import 'package:budget/colors.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/pocketsafe/people.dart' show saveShareMembers, shareMembers, personLabel;
import 'package:budget/pocketsafe/splitSync.dart' show splitLines, mergeSplitLines;
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/accountAndBackup.dart';
import 'package:cloud_firestore/cloud_firestore.dart' hide Transaction;
import 'package:easy_localization/easy_localization.dart';
import 'package:drift/drift.dart' hide Column;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

Map<String, String> shareLinks() => Map<String, String>.from(appStateSettings["psShareLinks"] ?? {});
Future saveShareLinks(Map<String, String> m) => updateSettings("psShareLinks", m, updateGlobalState: false);
String? shareIdOfWallet(String walletPk) =>
    shareLinks().entries.where((e) => e.value == walletPk && shareType(e.key) == "wallet").map((e) => e.key).firstOrNull;

Map<String, String> shareTypes() => Map<String, String>.from(appStateSettings["psShareTypes"] ?? {});
String shareType(String shareId) => shareTypes()[shareId] ?? "wallet"; // v1 shares were all accounts
Future _link(String shareId, String localPk, String type) async {
  await saveShareLinks({...shareLinks(), shareId: localPk});
  await updateSettings("psShareTypes", {...shareTypes(), shareId: type}, updateGlobalState: false);
}

/// Whether [t] belongs to the share of [type] linked to [pk].
bool _belongs(String type, String pk, Transaction t) => switch (type) {
      "wallet" => t.walletFk == pk,
      "goal" => t.objectiveFk == pk,
      "loan" || "loan-flip" => t.objectiveLoanFk == pk,
      "budget" => t.sharedReferenceBudgetPk == pk,
      _ => false,
    };

/// Shares a transaction belongs to.
List<String> _sharesOf(Transaction t) =>
    shareLinks().entries.where((e) => _belongs(shareType(e.key), e.value, t)).map((e) => e.key).toList();

/// Local account for lines that are only the other person's (their goal, loan or budget lines).
Future<String> _partnerWallet() async {
  final String? pk = appStateSettings["psPartnerWallet"];
  if (pk != null && await database.getWalletInstanceOrNull(pk) != null) return pk;
  final TransactionWallet? main = await database.getWalletInstanceOrNull(appStateSettings["selectedWalletPk"] ?? "0");
  final int rowId = await database.createOrUpdateWallet(
    insert: true,
    TransactionWallet(
      walletPk: "-1",
      name: "ps-share-partner-wallet".tr(),
      colour: null,
      dateCreated: DateTime.now(),
      order: await database.getAmountOfWallets(),
      currency: main?.currency,
      decimals: main?.decimals ?? 2,
    ),
  );
  final w = await database.getWalletFromRowId(rowId);
  await updateSettings("psPartnerWallet", w.walletPk, updateGlobalState: false);
  await applyPartnerInTotals(appStateSettings["psPartnerInTotals"] == true); // not in totals unless chosen
  return w.walletPk;
}

String? get myEmail =>
    Firebase.apps.isEmpty ? null : FirebaseAuth.instance.currentUser?.email?.toLowerCase();

/// Firebase + Google sign-in. [interactive]: may show the Google account picker.
/// The last sign-in error, shown on the Sharing page so a failure can be reported.
String? shareLastError;

Future<FirebaseFirestore?> shareDb({BuildContext? context, bool interactive = false}) async {
  try {
    if (Firebase.apps.isEmpty) await Firebase.initializeApp(); // config comes from google-services.json
    if (FirebaseAuth.instance.currentUser != null) return FirebaseFirestore.instance;
    if (googleUser == null) {
      if (!interactive) await signInGoogle(silentSignIn: true);
      if (googleUser == null && interactive) await signInGoogle(context: context, waitForCompletion: true);
    }
    final auth = await googleUser?.authentication;
    if (auth?.idToken == null) {
      shareLastError = googleUser == null ? "Google sign-in cancelled or failed" : "Google gave no ID token";
      return null;
    }
    await FirebaseAuth.instance
        .signInWithCredential(GoogleAuthProvider.credential(accessToken: auth!.accessToken, idToken: auth.idToken));
    return FirebaseFirestore.instance;
  } catch (e) {
    print("PocketSafe sharing sign-in failed: $e");
    shareLastError = "$e";
    return null;
  }
}

// ---------- Local transaction <-> item ----------

bool _applyingRemote = false;

Future<Map<String, dynamic>> _itemOf(Transaction t, {bool flip = false}) async {
  final TransactionCategory? c = await database.getCategoryInstanceOrNull(t.categoryFk);
  return {
    "title": t.name,
    "note": t.note,
    "amount": flip ? -t.amount : t.amount,
    "income": flip ? !t.income : t.income,
    "date": t.dateCreated.millisecondsSinceEpoch,
    "category": c == null
        ? null
        : {"name": c.name, "icon": c.iconName, "emoji": c.emojiIconName, "colour": c.colour, "income": c.income},
    "by": myEmail,
    "updated": DateTime.now().millisecondsSinceEpoch,
    "deleted": false,
  };
}

/// Called by the database before a transaction is written: gives shared transactions an item id.
Transaction psTagSharedTransaction(Transaction t) {
  if (_applyingRemote || t.sharedKey != null || _sharesOf(t).isEmpty) return t;
  return t.copyWith(
      sharedKey: Value(Uuid().v4()), transactionOwnerEmail: Value(myEmail));
}

/// Called by the database after a transaction was written: uploads it to every share it belongs to, and
/// marks it deleted in the shares it was taken out of ([before] = the row as it was).
Future psAfterTransactionSaved(Transaction t, {Transaction? before}) async {
  if (_applyingRemote || t.sharedKey == null) return;
  final shares = _sharesOf(t);
  final left = before == null ? <String>[] : _sharesOf(before).where((s) => !shares.contains(s)).toList();
  if (shares.isEmpty && left.isEmpty) return;
  final db = await shareDb();
  for (final shareId in shares) {
    await db?.collection("shares").doc(shareId).collection("items").doc(t.sharedKey)
        .set(await _itemOf(t, flip: shareType(shareId) == "loan-flip"));
  }
  for (final shareId in left) {
    await db?.collection("shares").doc(shareId).collection("items").doc(t.sharedKey).set(
        {"deleted": true, "updated": DateTime.now().millisecondsSinceEpoch, "by": myEmail}, SetOptions(merge: true));
  }
}

/// Called by the database before transactions are deleted.
Future psBeforeTransactionsDeleted(List<String> pks) async {
  if (_applyingRemote || shareLinks().isEmpty) return;
  for (final pk in pks) {
    final Transaction? t = await (database.select(database.transactions)..where((x) => x.transactionPk.equals(pk)))
        .getSingleOrNull();
    if (t?.sharedKey == null) continue;
    for (final shareId in _sharesOf(t!)) {
      final db = await shareDb();
      await db?.collection("shares").doc(shareId).collection("items").doc(t.sharedKey).set(
          {"deleted": true, "updated": DateTime.now().millisecondsSinceEpoch, "by": myEmail}, SetOptions(merge: true));
    }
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

Future _applyItem(String shareId, String itemId, Map<String, dynamic> d) async {
  final String type = shareType(shareId);
  final String? pk = shareLinks()[shareId];
  if (pk == null) return;
  final bool flip = type == "loan-flip";
  final Transaction? local = await (database.select(database.transactions)..where((x) => x.sharedKey.equals(itemId)))
      .getSingleOrNull();
  _applyingRemote = true;
  try {
    if (d["deleted"] == true) {
      if (local != null) await database.deleteTransaction(local.transactionPk);
      return;
    }
    final double amount = (d["amount"] as num).toDouble() * (flip ? -1 : 1);
    final bool income = (d["income"] == true) != flip;
    final DateTime date = DateTime.fromMillisecondsSinceEpoch(d["date"]);
    if (local != null &&
        _belongs(type, pk, local) &&
        local.name == d["title"] &&
        local.amount == amount &&
        local.income == income &&
        local.note == (d["note"] ?? "") &&
        local.dateCreated.millisecondsSinceEpoch == date.millisecondsSinceEpoch) return; // our own echo
    final String categoryPk = await _categoryFor(d["category"], income);
    final base = local ??
        Transaction(
          transactionPk: "-1",
          name: "",
          note: "",
          amount: 0,
          categoryFk: categoryPk,
          walletFk: type == "wallet" ? pk : await _partnerWallet(),
          dateCreated: date,
          income: income,
          paid: true,
          skipPaid: false,
        );
    await database.createOrUpdateTransaction(
      insert: local == null,
      base.copyWith(
        name: d["title"] ?? "",
        note: d["note"] ?? "",
        amount: amount,
        categoryFk: categoryPk,
        walletFk: type == "wallet" ? pk : base.walletFk,
        dateCreated: date,
        income: income,
        sharedKey: Value(itemId),
        transactionOwnerEmail: Value(d["by"]),
        objectiveFk: type == "goal" ? Value(pk) : Value(base.objectiveFk),
        objectiveLoanFk: type.startsWith("loan") ? Value(pk) : Value(base.objectiveLoanFk),
        sharedReferenceBudgetPk: type == "budget" ? Value(pk) : Value(base.sharedReferenceBudgetPk),
      ),
      updateSharedEntry: false,
    );
  } finally {
    _applyingRemote = false;
  }
}

// ---------- Live sync ----------

final Map<String, List<StreamSubscription>> _listeners = {};

/// Starts listening to every linked share (app start/resume). Quiet if not signed in.
Future startSharingSync() async {
  if (shareLinks().isEmpty) return;
  final db = await shareDb();
  if (db == null) return;
  for (final e in shareLinks().entries) {
    if (_listeners.containsKey(e.key)) continue;
    final doc = db.collection("shares").doc(e.key);
    _listeners[e.key] = [
      doc.collection("items").snapshots().listen((snap) async {
        for (final ch in snap.docChanges) {
          if (ch.doc.data() != null) await _applyItem(e.key, ch.doc.id, ch.doc.data()!);
        }
      }, onError: (err) => print("PocketSafe sharing listen error: $err")),
      if (shareType(e.key) != "wallet")
        doc.snapshots().listen((snap) {
          _applyMeta(e.key, snap.data()?["meta"]);
          final pk = shareLinks()[e.key];
          if (pk != null && snap.data()?["lines"] is List) mergeSplitLines(pk, snap.data()!["lines"]);
        },
            onError: (err) => print("PocketSafe sharing listen error: $err")),
    ];
  }
}

// ---------- Share / invite / accept ----------

// ---------- Goal / loan / budget settings (meta) ----------

// Fields that only make sense on one phone.
const _localOnly = {
  "objectivePk", "budgetPk", "walletFk", "walletFks", "categoryFks", "categoryFksExclude", "order", "pinned",
  "archived", "dateTimeModified", "sharedKey", "sharedOwnerMember", "sharedDateUpdated", "sharedMembers",
  "sharedAllMembersEver", "budgetTransactionFilters", "memberTransactionFilters", "addedTransactionsOnly",
};

Map<String, dynamic> _metaOf(Map<String, dynamic> json, {bool flip = false}) {
  final m = Map<String, dynamic>.from(json)..removeWhere((k, _) => _localOnly.contains(k));
  if (flip && m["income"] is bool) m["income"] = !m["income"];
  return m;
}

String? _shareIdOf(String pk, bool Function(String type) typeOk) =>
    shareLinks().entries.where((e) => e.value == pk && typeOk(shareType(e.key))).map((e) => e.key).firstOrNull;

/// The share an account/goal/loan/budget on this phone belongs to (type: wallet | goal | loan | budget).
String? shareIdFor(String pk, String type) => _shareIdOf(pk, (t) => t.startsWith(type));

Future _uploadMeta(String? shareId, Map<String, dynamic> json) async {
  if (_applyingRemote || shareId == null) return;
  final db = await shareDb();
  await db?.collection("shares").doc(shareId).update({"meta": _metaOf(json, flip: shareType(shareId) == "loan-flip")});
}

/// Called by the database after a goal or loan was saved.
Future psAfterObjectiveSaved(Objective o) =>
    _uploadMeta(_shareIdOf(o.objectivePk, (t) => t == "goal" || t.startsWith("loan")), o.toJson());

/// Called by the database after a budget was saved.
Future psAfterBudgetSaved(Budget b) => _uploadMeta(_shareIdOf(b.budgetPk, (t) => t == "budget"), b.toJson());

Future _applyMeta(String shareId, Map<String, dynamic>? meta) async {
  final String? pk = shareLinks()[shareId];
  if (meta == null || pk == null) return;
  final m = _metaOf(meta, flip: shareType(shareId) == "loan-flip");
  if (shareType(shareId).startsWith("loan")) m.remove("name"); // each side names the loan after the other person
  _applyingRemote = true;
  try {
    if (shareType(shareId) == "budget") {
      final Budget? b = await (database.select(database.budgets)..where((x) => x.budgetPk.equals(pk))).getSingleOrNull();
      if (b != null) await database.createOrUpdateBudget(Budget.fromJson({...b.toJson(), ...m}), updateSharedEntry: false);
    } else {
      final Objective? o =
          await (database.select(database.objectives)..where((x) => x.objectivePk.equals(pk))).getSingleOrNull();
      if (o != null) await database.createOrUpdateObjective(Objective.fromJson({...o.toJson(), ...m}));
    }
  } finally {
    _applyingRemote = false;
  }
}

// ---------- Share / invite / accept ----------

/// Shares an account, goal, loan or budget with [email] and uploads its lines. Returns null or an error text.
/// [type]: wallet | goal | loan | budget; [between]: for loans, the other person sees it the other way round.
Future<String?> shareThing(BuildContext context,
    {required String type,
    required String pk,
    required String name,
    String? colour,
    String? currency,
    int? decimals,
    Map<String, dynamic>? meta,
    bool between = false,
    required String email}) async {
  final db = await shareDb(context: context, interactive: true);
  if (db == null || myEmail == null) return "sign-in";
  String? shareId = _shareIdOf(pk, (t) => t.startsWith(type));
  if (shareId == null) {
    final doc = await db.collection("shares").add({
      "type": type,
      if (type == "loan") "mode": between ? "between" : "joint",
      "name": name,
      "colour": colour,
      "currency": currency,
      "decimals": decimals,
      if (meta != null) "meta": _metaOf(meta),
      if (type == "loan") "lines": splitLines(pk),
      "owner": myEmail,
      "members": [myEmail, email.trim().toLowerCase()],
      "created": DateTime.now().millisecondsSinceEpoch,
    });
    shareId = doc.id;
    await _link(shareId, pk, type);
    await saveShareMembers(shareId, [email.trim().toLowerCase()]);
    final txs = (await database.select(database.transactions).get()).where((t) => _belongs(type, pk, t));
    for (final t in txs) {
      // gives it an item id; the save uploads it via psAfterTransactionSaved
      await database.createOrUpdateTransaction(psTagSharedTransaction(t), updateSharedEntry: false);
    }
  } else {
    await db.collection("shares").doc(shareId).update({
      "members": FieldValue.arrayUnion([email.trim().toLowerCase()])
    });
    await saveShareMembers(shareId, {...?shareMembers()[shareId], email.trim().toLowerCase()}.toList());
  }
  startSharingSync();
  return null;
}

Future<String?> shareWallet(BuildContext context, TransactionWallet w, String email) => shareThing(context,
    type: "wallet", pk: w.walletPk, name: w.name, colour: w.colour, currency: w.currency, decimals: w.decimals, email: email);

/// Shares where I'm a member, for the Sharing page (linked = already on this phone).
Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> myShares(BuildContext context) async {
  final db = await shareDb(context: context, interactive: true);
  if (db == null || myEmail == null) return [];
  return (await db.collection("shares").where("members", arrayContains: myEmail).get()).docs;
}

/// Accepting an invite: makes the local account, goal, loan or budget and fills it from the share.
Future acceptShare(QueryDocumentSnapshot<Map<String, dynamic>> s) async {
  final d = s.data();
  await saveShareMembers(s.id, List<String>.from(d["members"] ?? [])..remove(myEmail));
  final String type = d["type"] ?? "wallet";
  if (type == "wallet") {
    final int rowId = await database.createOrUpdateWallet(
      insert: true,
      TransactionWallet(
        walletPk: "-1",
        name: d["name"] ?? "ps-share-partner-wallet".tr(),
        colour: d["colour"],
        dateCreated: DateTime.now(),
        order: await database.getAmountOfWallets(),
        currency: d["currency"],
        decimals: d["decimals"] ?? 2,
      ),
    );
    await _link(s.id, (await database.getWalletFromRowId(rowId)).walletPk, "wallet");
  } else {
    final String localType = type == "loan" && d["mode"] == "between" ? "loan-flip" : type;
    final m = _metaOf(Map<String, dynamic>.from(d["meta"] ?? {}), flip: localType == "loan-flip");
    final local = {"walletFk": await _partnerWallet(), "pinned": true, "archived": false};
    if (type == "budget") {
      final int rowId = await database.createOrUpdateBudget(
          insert: true,
          updateSharedEntry: false,
          Budget.fromJson({
            ...m, ...local, "budgetPk": "-1", "order": await database.getAmountOfBudgets(),
            "addedTransactionsOnly": true, // owner's choice: a shared budget counts only lines added to it
          }));
      await _link(s.id, (await database.getBudgetFromRowId(rowId)).budgetPk, "budget");
    } else {
      final Objective o = Objective.fromJson({
        ...m, ...local, "objectivePk": "-1", "order": (await database.getAllObjectivesWithoutType()).length,
        // "between us": on this phone the loan is named after who shared it
        if (localType == "loan-flip") "name": personLabel(d["owner"] ?? "").split("@").first,
      });
      final int rowId = await database.createOrUpdateObjective(insert: true, o);
      final Objective saved = await database.getObjectiveFromRowId(rowId);
      // a new loan is saved with offset 0: put the shared amount back
      if (saved.amount != o.amount) await database.createOrUpdateObjective(saved.copyWith(amount: o.amount));
      await _link(s.id, saved.objectivePk, localType);
      if (d["lines"] is List) await mergeSplitLines(saved.objectivePk, d["lines"]);
    }
  }
  await startSharingSync();
}

/// Stops sharing on this phone (the account and its transactions stay).
Future leaveShare(String shareId) async {
  for (final l in _listeners.remove(shareId) ?? []) await l.cancel();
  final db = await shareDb();
  final ref = db?.collection("shares").doc(shareId);
  try {
    final snap = await ref?.get();
    if (snap?.data()?["owner"] == myEmail) {
      // the owner stopping ends the share for everyone (each phone keeps its own copy)
      for (final item in (await ref!.collection("items").get()).docs) await item.reference.delete();
      await ref.delete();
    } else if (myEmail != null) {
      await ref?.update({"members": FieldValue.arrayRemove([myEmail])});
    }
  } catch (e) {
    print("PocketSafe leave share failed: $e");
  }
  await saveShareLinks(shareLinks()..remove(shareId));
  await saveShareMembers(shareId, null);
  await updateSettings("psShareTypes", shareTypes()..remove(shareId), updateGlobalState: false);
}

Color shareColour(Map d) => d["colour"] == null ? Colors.grey : HexColor(d["colour"]);

/// Whether [t] is part of the share [shareId] (for the household view).
bool psInShare(String shareId, Transaction t) {
  final pk = shareLinks()[shareId];
  return pk != null && _belongs(shareType(shareId), pk, t);
}
