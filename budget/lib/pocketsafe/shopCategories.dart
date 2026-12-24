import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;
import 'package:budget/struct/settings.dart';
import 'package:budget/colors.dart';
import 'package:budget/pages/addWalletPage.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// Shop name words → Cashew default category pk ("1" dining … "11" income), or a new category for "health"/"pets".
/// Seeded as Cashew "associated titles", so the add screen, caught purchases and CSV import all suggest them;
/// whatever the user picks later for a shop is newer and wins.
const Map<String, List<String>> shopWords = {
  "2": ["Continente", "Pingo Doce", "Lidl", "Aldi", "Mercadona", "Intermarché", "Intermarche", "Minipreço", "Minipreco", "Auchan", "Spar", "Froiz", "Supermercado", "Mini Market"],
  "1": ["Restaurante", "Café", "Pastelaria", "Snack", "McDonald's", "McDonalds", "Burger King", "KFC", "Telepizza", "Pizza Hut", "Domino's", "Starbucks", "Glovo", "Uber Eats", "Bolt Food", "H3", "Padaria"],
  "4": ["Galp", "Repsol", "Prio", "Cepsa", "BP", "Uber", "Bolt", "Via Verde", "Metro", "Carris", "CP", "Comboios", "Flixbus", "Rede Expressos", "Estacionamento", "EMEL", "Portagem"],
  "3": ["Amazon", "Temu", "AliExpress", "Shein", "Worten", "Fnac", "IKEA", "Leroy Merlin", "Decathlon", "Primark", "Zara", "Pull&Bear", "Bershka", "H&M", "Radio Popular", "PCDiga", "Staples", "Sport Zone", "OLX", "Vinted"],
  "5": ["Netflix", "Spotify", "Disney", "HBO", "Max", "Prime Video", "YouTube", "Steam", "PlayStation", "Xbox", "Nintendo", "Cinema", "NOS Cinemas", "Ticketline", "BOL"],
  "6": ["EDP", "Endesa", "Goldenergy", "EPAL", "Águas", "MEO", "NOS", "Vodafone", "Digi", "NOWO", "Seguro", "Fidelidade", "Allianz", "Tranquilidade", "Zurich", "Ageas", "Comissão", "Imposto do Selo", "Condomínio", "Renda", "Ginásio", "Fitness Hut", "Solinca"],
  "8": ["Wells", "Sephora", "Perfumes & Companhia", "Douglas", "Cabeleireiro", "Barbearia", "Barbeiro"],
  "10": ["Booking", "Airbnb", "Ryanair", "TAP", "easyJet", "Hotel", "Hostel"],
  "health": ["Farmácia", "Farmacia", "Clínica", "Clinica", "Hospital", "Dentista", "CUF", "Lusíadas", "Luz Saúde", "Ótica", "Optica", "Multiópticas"],
  "pets": ["Kiwoko", "Zooplus", "Tiendanimal", "Veterinário", "Veterinario", "Pet Shop"],
};

/// The two kinds of shop Cashew has no category for: created on first run.
Map<String, TransactionCategory> _newCategories() => {
      "health": TransactionCategory(
        categoryPk: "-1",
        name: "ps-cat-health".tr(),
        colour: toHexString(Colors.red),
        iconName: "healthcare-and-medical.png",
        dateCreated: DateTime.now(),
        dateTimeModified: null,
        order: 0,
        income: false,
      ),
      "pets": TransactionCategory(
        categoryPk: "-1",
        name: "ps-cat-pets".tr(),
        colour: toHexString(Colors.brown),
        iconName: "dog.png",
        dateCreated: DateTime.now(),
        dateTimeModified: null,
        order: 0,
        income: false,
      ),
    };

/// Returns false (try again later) while the default categories don't exist yet, as during first-run setup.
Future<bool> seedShopCategories() async {
  final List<TransactionCategory> all = await database.getAllCategories();
  if (!all.any((c) => c.categoryPk == "1" || c.categoryPk == "2")) return false;
  await initializeBalanceCorrectionCategory(); // so "Balance correction" is always in the category list
  for (final entry in shopWords.entries) {
    TransactionCategory? category = all.where((c) => c.categoryPk == entry.key).firstOrNull;
    if (category == null && _newCategories().containsKey(entry.key)) {
      final TransactionCategory fresh = _newCategories()[entry.key]!;
      category = all.where((c) => c.name.toLowerCase() == fresh.name.toLowerCase()).firstOrNull;
      if (category == null) {
        await database.createOrUpdateCategory(fresh.copyWith(order: all.length), insert: true);
        category = await database.getCategoryInstanceGivenName(fresh.name);
      }
    }
    if (category == null) continue; // the user deleted that default category
    for (final String word in entry.value) {
      final existing = await database.getSimilarAssociatedTitles(title: word, limit: 5);
      if (existing.any((t) => t.title.title.toLowerCase() == word.toLowerCase())) continue;
      await database.createOrUpdateAssociatedTitle(
        insert: true,
        TransactionAssociatedTitle(
          associatedTitlePk: "-1",
          categoryFk: category.categoryPk,
          isExactMatch: false,
          title: word,
          dateCreated: DateTime.now(),
          dateTimeModified: null,
          order: 0, // lowest: anything the user picks for a shop comes first
        ),
      );
    }
  }
  return true;
}

/// Default category names (Cashew's and PocketSafe's), by translation key.
const List<String> _defaultCategoryKeys = [
  "default-category-dining", "default-category-groceries", "default-category-shopping", "default-category-transit",
  "default-category-entertainment", "default-category-bills-fees", "default-category-gifts", "default-category-beauty",
  "default-category-work", "default-category-travel", "default-category-income", "default-category-account-amount-balancing",
  "default-category-sports",
  "ps-cat-health", "ps-cat-pets",
];

/// Categories still called by a default name in another language ("Groceries" in Portuguese) get the name in the
/// app's language. Names the user typed are left alone. Off with the "translate category names" setting.
Future translateDefaultCategoryNames() async {
  if (appStateSettings["psTranslateCategories"] == false) return;
  // Every name each default category ever had, in every language (written by tools/pocketsafe_strings.py), so old
  // names like "Contas e taxas" (Cashew's Brazilian) or "Correção do equilíbrio" are recognised too.
  final Map aliases = jsonDecode(await rootBundle.loadString("assets/translations/generated/category_aliases.json"));
  final Map<String, Set<String>> known = {
    for (final k in _defaultCategoryKeys) k: {for (final n in (aliases[k] as List? ?? [])) n.toString()}
  };
  for (final c in await database.getAllCategories()) {
    final String name = c.name.trim().toLowerCase();
    for (final k in _defaultCategoryKeys) {
      final String wanted = k.tr();
      if (known[k]!.contains(name) && wanted.trim().toLowerCase() != name && wanted != k) {
        await database.createOrUpdateCategory(c.copyWith(name: wanted), updateSharedEntry: false);
        break;
      }
    }
  }
}
