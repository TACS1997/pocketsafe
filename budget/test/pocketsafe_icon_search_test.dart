import 'package:budget/pocketsafe/iconSearch.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test("Portuguese names find the right icon first", () {
    expect(searchIcons("Saúde").first.icon, "healthcare-and-medical.png");
    expect(searchIcons("Supermercado").first.icon, "groceries.png");
    expect(searchIcons("Carro").first.icon, startsWith("car"));
    expect(searchIcons("Animais").map((i) => i.icon), contains("dog.png"));
    expect(searchIcons("xyz"), isEmpty);
  });
}
