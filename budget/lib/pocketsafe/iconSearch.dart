import 'package:budget/struct/iconObjects.dart';

/// Cashew's icon tags are English; Portuguese words are turned into the English tag words first.
const Map<String, String> _ptToEn = {
  "comida": "food", "refeic": "food", "restaura": "restaurant", "cafe": "coffee", "bebida": "drink", "cerveja": "beer",
  "vinho": "wine", "pao": "bread", "padaria": "bread", "doce": "candy", "bolo": "cake", "supermercado": "grocer",
  "mercearia": "grocer", "compras": "shopping", "loja": "shop", "roupa": "cloth", "sapato": "shoe", "casa": "house",
  "lar": "home", "renda": "rent", "luz": "electric", "eletricidade": "electric", "agua": "water", "gas": "gas",
  "telefone": "phone", "telemovel": "phone", "internet": "wifi", "carro": "car", "combustivel": "fuel",
  "gasolina": "fuel", "transporte": "transport", "autocarro": "bus", "comboio": "train", "aviao": "plane",
  "viagem": "travel", "ferias": "travel", "praia": "beach", "hotel": "hotel", "bicicleta": "bicycle", "saude": "health",
  "medico": "medical", "farmacia": "medic", "hospital": "hospital", "dentista": "tooth", "ginasio": "gym",
  "desporto": "sport", "futebol": "soccer", "musica": "music", "jogo": "game", "cinema": "movie", "filme": "movie",
  "livro": "book", "escola": "school", "educac": "education", "trabalho": "work", "salario": "money",
  "dinheiro": "money", "poupanc": "saving", "banco": "bank", "conta": "bill", "fatura": "bill", "seguro": "insurance",
  "imposto": "tax", "presente": "gift", "prenda": "gift", "beleza": "beauty", "cabelo": "hair", "bebe": "baby",
  "crianc": "child", "animal": "pet", "animais": "pet", "cao": "dog", "gato": "cat", "planta": "plant",
  "jardim": "garden", "ferramenta": "tool", "assinatura": "subscription", "festa": "party", "tecnologia": "computer",
  "computador": "computer", "rendimento": "income", "investimento": "invest", "emprestimo": "loan",
};

String _plain(String s) => s.toLowerCase()
    .replaceAll(RegExp("[áàâã]"), "a").replaceAll(RegExp("[éê]"), "e").replaceAll("í", "i")
    .replaceAll(RegExp("[óôõ]"), "o").replaceAll("ú", "u").replaceAll("ç", "c").trim();

/// Icons whose tags match any word of [term] (English or Portuguese), best matches first.
List<IconForCategory> searchIcons(String term) {
  final words = _plain(term).split(RegExp(r"\s+")).where((w) => w.length >= 3).map((w) {
    for (final e in _ptToEn.entries) {
      if (w.startsWith(e.key)) return e.value;
    }
    return w;
  }).toList();
  if (words.isEmpty) return [];
  // a tag word must start with the search word ("pet" finds "pets", not "competition")
  int score(IconForCategory i) => words
      .where((w) => i.tags.any((t) => t.toLowerCase().split(RegExp(r"[\s-]+")).any((tw) => tw.startsWith(w))))
      .length;
  // rank: icon file named after the word, then a tag that is exactly the word, then any match
  int rank(IconForCategory i) => score(i) * 4 +
      words.where((w) => i.icon.startsWith(w)).length * 2 +
      words.where((w) => i.tags.any((t) => t.toLowerCase() == w)).length;
  final found = iconObjects.where((i) => score(i) > 0).toList();
  found.sort((a, b) => rank(b) - rank(a));
  return found;
}
