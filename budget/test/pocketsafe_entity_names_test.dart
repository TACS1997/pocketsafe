import 'package:budget/pocketsafe/entityNames.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('codes are not names', () {
    expect(psLooksLikeCode("TRANSF.009900001234567890123 2W000000001"), true);
    expect(psLooksLikeCode("2W00000000012345678"), true);
    expect(psLooksLikeCode("Loja Exemplo"), false);
    expect(psLooksLikeCode("LJ12345-CENTRO"), false);
    expect(psLooksLikeCode("Transf. 74JOAO SILVA"), false);
    expect(psLooksLikeCode("Worten 2650"), false);
  });

  test('similar names', () {
    expect(psSimilarName("Loja Exemplo Lisboa", ["Continente", "Loja Exemplo"]), "Loja Exemplo");
    expect(psSimilarName("LOJA EXEMPLO", ["Loja Exemplo Lisboa"]), "Loja Exemplo Lisboa");
    expect(psSimilarName("Loja Exemplo", ["loja exemplo"]), null); // same name, not "similar"
    expect(psSimilarName("Café Central", ["Cafe Central Lisboa"]), "Cafe Central Lisboa");
    expect(psSimilarName("Pingo Doce", ["Continente"]), null);
    expect(psSimilarName("Padaria Teste Lisboa", ["Teste"]), null); // a word in the middle is not the same shop
    expect(psSimilarName("A 2", ["A 2 B"]), null); // no real word
  });
}
