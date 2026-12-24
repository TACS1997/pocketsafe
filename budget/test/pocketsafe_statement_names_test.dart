import 'package:budget/pocketsafe/statementCsv.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('statement names lose the bank codes', () {
    expect(cleanStatementTitle("TPA-CAFE EXEMPLO        LOULE"), "CAFE EXEMPLO LOULE");
    expect(cleanStatementTitle("TPA-LJ12345-CENTRO      1000-001 LISBOA"), "LJ12345-CENTRO LISBOA");
    expect(cleanStatementTitle("TRANSF.009900001234567890123 2W000000001"), "Transferência");
    expect(cleanStatementTitle("TRANSF.009900001234567890123 2W000000001", pt: false), "Transfer");
    expect(cleanStatementTitle("PAG.PAG-ESTADO"), "PAG-ESTADO");
    expect(cleanStatementTitle("ANA M S COSTA"), "ANA M S COSTA");
    expect(cleanStatementTitle("Transf. 74JOAO SILVA"), "Transf. 74JOAO SILVA");
    expect(cleanStatementTitle("MANUTENÇÃO DE CONTA"), "MANUTENÇÃO DE CONTA");
    expect(cleanStatementTitle("Pagamento de Amort./Renda3882-001112"), "Pagamento de Amort./Renda3882-001112");
  });

  test('bank named in the file', () {
    expect(statementBank("Extrato Millennium BCP"), "millennium");
    expect(statementBank("Extrato Novo Banco"), "novo banco");
    expect(statementBank("Data;Descritivo;Montante"), null);
  });
}
