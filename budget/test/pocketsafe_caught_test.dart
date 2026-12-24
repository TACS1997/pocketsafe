import 'package:budget/pocketsafe/caughtInfo.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('card digits', () {
    expect(caughtCard("Movimento de 6,29 EUR no Cartão 1111 22** **** 3344 em 2026-12-24 10:55."), "3344");
    expect(caughtCard("€12,40 com Visa •••• 1234"), "1234");
    expect(caughtCard("Compra de 12,40 EUR em CONTINENTE com o cartão ****977"), "977");
    expect(caughtCard("Pagamento de 5,00 € a Loja X"), null);
  });

  test('time in the text', () {
    final posted = DateTime(2026, 12, 24, 10, 57);
    expect(caughtTime("Movimento de 6,29 EUR no Cartão 1111 22** **** 3344 em 2026-12-24 10:55.", posted), DateTime(2026, 12, 24, 10, 55));
    expect(caughtTime("Compra a 24/12/2026 às 10h55", posted), DateTime(2026, 12, 24, 10, 55));
    expect(caughtTime("Compra de 5,00 €", posted), posted);
    expect(caughtTime("Movimento em 2025-01-01 10:00", posted), posted); // too far: not this payment's time
  });

  test('shop names', () {
    expect(tidyShop("LOJA EXEMPLO LISBOA"), "Loja Exemplo Lisboa");
    expect(tidyShop("CASA DO PÃO E DAS NATAS"), "Casa do Pão e das Natas");
    expect(tidyShop("Continente"), "Continente");
    expect(tidyShop("novobanco"), "novobanco");
    expect(caughtKey("  LOJA  Exemplo "), "loja exemplo");
  });
}
