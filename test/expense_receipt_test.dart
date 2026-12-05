import 'package:festival_de_barrio/features/expenses/expense_receipt.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:pdf/widgets.dart' as pw;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting('es_ES'));

  final data = ExpenseReceiptData(
    receiptNumber: 'A1B2C3D4',
    editionTitle: 'Feria del Caballo 2027',
    expenseTitle: 'Material de decoración',
    category: 'decoration',
    expenseDate: '2027-04-23',
    memberName: 'Noely Galicia',
    payerName: 'Laura Garcia',
    shareCents: 5000,
    payments: [
      ReceiptPayment(
        amountCents: 3000,
        paidAt: DateTime(2026, 12, 5, 18, 30),
        reference: 'pi_123',
      ),
      ReceiptPayment(amountCents: 2000, paidAt: DateTime(2026, 12, 5, 19)),
    ],
  );

  test('El recibo suma los pagos de la persona', () {
    expect(data.paidCents, 5000);
  });

  test('El recibo se genera como PDF con las fuentes básicas', () async {
    final bytes = await buildExpenseReceiptPdf(
      data,
      regular: pw.Font.helvetica(),
      bold: pw.Font.helveticaBold(),
      unicodeFonts: false,
    );
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });

  test('El recibo usa la letra Nunito incluida en la app', () async {
    final bytes = await buildExpenseReceiptPdf(data);
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    expect(String.fromCharCodes(bytes), contains('Nunito'));
  });

  test('El nombre del archivo no lleva tildes ni espacios', () {
    expect(
      receiptFileName('Material de decoración'),
      'recibo-material-de-decoracion.pdf',
    );
    expect(receiptFileName('¡¡!!'), 'recibo-gasto.pdf');
  });
}
