import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:flutter/services.dart' show rootBundle;
import 'package:printing/printing.dart';

import '../../shared/format.dart';

const _categoryLabels = {
  'equipment_rental': 'Alquiler de equipo',
  'posters': 'Cartelería',
  'decoration': 'Decoración',
  'workshop_supplies': 'Material de taller',
  'vendor': 'Proveedor',
  'transport': 'Transporte',
  'food': 'Comida',
  'other': 'Otros',
};

/// Un pago con Stripe que aparece en el recibo.
class ReceiptPayment {
  const ReceiptPayment({
    required this.amountCents,
    required this.paidAt,
    this.reference,
  });

  final int amountCents;
  final DateTime paidAt;

  /// Referencia del pago en Stripe (payment intent), si la hay.
  final String? reference;
}

/// Lo que se imprime en el recibo de un gasto pagado.
class ExpenseReceiptData {
  const ExpenseReceiptData({
    required this.receiptNumber,
    required this.editionTitle,
    required this.expenseTitle,
    required this.category,
    required this.expenseDate,
    required this.memberName,
    required this.payerName,
    required this.shareCents,
    required this.payments,
  });

  final String receiptNumber;
  final String editionTitle;
  final String expenseTitle;
  final String? category;
  final String? expenseDate;

  /// Quien paga su parte (la persona que descarga el recibo).
  final String memberName;

  /// Quien adelantó el gasto y recibe el dinero.
  final String payerName;
  final int shareCents;
  final List<ReceiptPayment> payments;

  int get paidCents =>
      payments.fold<int>(0, (sum, payment) => sum + payment.amountCents);
}

/// Nombre del archivo: «recibo-material-de-decoracion.pdf».
String receiptFileName(String expenseTitle) {
  const accents = {
    'á': 'a',
    'é': 'e',
    'í': 'i',
    'ó': 'o',
    'ú': 'u',
    'ü': 'u',
    'ñ': 'n',
  };
  final slug = expenseTitle
      .toLowerCase()
      .split('')
      .map((char) => accents[char] ?? char)
      .join()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  return 'recibo-${slug.isEmpty ? 'gasto' : slug}.pdf';
}

class _ReceiptFonts {
  const _ReceiptFonts(this.regular, this.bold, {required this.unicode});
  final pw.Font regular;
  final pw.Font bold;

  /// Las fuentes básicas del PDF no tienen «€»: entonces se escribe «EUR».
  final bool unicode;
}

Future<_ReceiptFonts> _loadFonts() async {
  try {
    // Nunito va dentro de la app (assets/fonts): no hace falta internet.
    return _ReceiptFonts(
      pw.Font.ttf(await rootBundle.load('assets/fonts/Nunito-Regular.ttf')),
      pw.Font.ttf(await rootBundle.load('assets/fonts/Nunito-ExtraBold.ttf')),
      unicode: true,
    );
  } catch (_) {
    // Si no se pudiera leer, el recibo sale igual con Helvetica.
    return _ReceiptFonts(
      pw.Font.helvetica(),
      pw.Font.helveticaBold(),
      unicode: false,
    );
  }
}

/// Crea el PDF del recibo. Las fuentes se pueden pasar (p. ej. en tests);
/// si no, se usa Nunito, la letra de la app. Con fuentes básicas del PDF
/// (Helvetica), [unicodeFonts] debe ser false.
Future<Uint8List> buildExpenseReceiptPdf(
  ExpenseReceiptData data, {
  pw.Font? regular,
  pw.Font? bold,
  bool unicodeFonts = true,
  DateTime? issuedAt,
}) async {
  final fonts = regular != null && bold != null
      ? _ReceiptFonts(regular, bold, unicode: unicodeFonts)
      : await _loadFonts();

  String text(String value) {
    if (fonts.unicode) return value;
    // Solo caracteres que caben en las fuentes básicas del PDF.
    return value
        .replaceAll('€', 'EUR')
        .replaceAll('·', '-')
        .replaceAll(' ', ' ')
        .runes
        .map((rune) => rune <= 0xff ? String.fromCharCode(rune) : '?')
        .join();
  }

  String money(int cents) => text(euro(cents));

  const green = PdfColor.fromInt(0xFF1F7A47);
  const greenSoft = PdfColor.fromInt(0xFFE9F7EC);
  const ink = PdfColor.fromInt(0xFF1E2A22);
  const muted = PdfColor.fromInt(0xFF66706A);
  const line = PdfColor.fromInt(0xFFDCE4DE);

  final dateTime = DateFormat("d MMM yyyy, HH:mm", 'es_ES');
  final issued = issuedAt ?? DateTime.now();
  final pendingCents = (data.shareCents - data.paidCents).clamp(
    0,
    data.shareCents,
  );
  final paidAll = pendingCents == 0;
  final category = _categoryLabels[data.category] ?? data.category;

  pw.TextStyle style({
    double size = 11,
    bool strong = false,
    PdfColor color = ink,
  }) => pw.TextStyle(
    font: strong ? fonts.bold : fonts.regular,
    fontSize: size,
    color: color,
  );

  pw.Widget detail(String label, String value) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 5),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.SizedBox(
          width: 150,
          child: pw.Text(text(label), style: style(color: muted)),
        ),
        pw.Expanded(child: pw.Text(text(value), style: style(strong: true))),
      ],
    ),
  );

  final document = pw.Document(
    title: text('Recibo · ${data.expenseTitle}'),
    author: 'Festival de Barrio',
  );
  document.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(44),
      build: (context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          // Cabecera verde, como las tarjetas de la app.
          pw.Container(
            padding: const pw.EdgeInsets.all(22),
            decoration: pw.BoxDecoration(
              color: green,
              borderRadius: pw.BorderRadius.circular(16),
            ),
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'Festival de Barrio',
                        style: style(size: 12, color: PdfColors.white),
                      ),
                      pw.SizedBox(height: 4),
                      pw.Text(
                        'Recibo de pago',
                        style: style(
                          size: 24,
                          strong: true,
                          color: PdfColors.white,
                        ),
                      ),
                      pw.SizedBox(height: 4),
                      pw.Text(
                        text(data.editionTitle),
                        style: style(size: 12, color: PdfColors.white),
                      ),
                    ],
                  ),
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(
                      text('Nº ${data.receiptNumber}'),
                      style: style(strong: true, color: PdfColors.white),
                    ),
                    pw.SizedBox(height: 4),
                    pw.Text(
                      text('Emitido el ${dateTime.format(issued)}'),
                      style: style(size: 10, color: PdfColors.white),
                    ),
                  ],
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 26),
          pw.Text('Gasto', style: style(size: 14, strong: true)),
          pw.Divider(color: line, thickness: 1, height: 14),
          detail('Concepto', data.expenseTitle),
          if (category != null && category.isNotEmpty)
            detail('Categoría', category),
          if (data.expenseDate != null && data.expenseDate!.isNotEmpty)
            detail('Fecha del gasto', dateLabel(data.expenseDate!)),
          detail('Pagado por adelantado', data.payerName),
          pw.SizedBox(height: 18),
          pw.Text('Tu parte', style: style(size: 14, strong: true)),
          pw.Divider(color: line, thickness: 1, height: 14),
          detail('Persona', data.memberName),
          detail('Le corresponde', euro(data.shareCents)),
          pw.SizedBox(height: 18),
          pw.Text('Pagos con Stripe', style: style(size: 14, strong: true)),
          pw.Divider(color: line, thickness: 1, height: 14),
          pw.Table(
            columnWidths: const {
              0: pw.FlexColumnWidth(3),
              1: pw.FlexColumnWidth(4),
              2: pw.FlexColumnWidth(2),
            },
            children: [
              pw.TableRow(
                children: [
                  for (final header in ['Fecha', 'Referencia', 'Importe'])
                    pw.Padding(
                      padding: const pw.EdgeInsets.only(bottom: 6),
                      child: pw.Text(
                        header,
                        textAlign: header == 'Importe'
                            ? pw.TextAlign.right
                            : pw.TextAlign.left,
                        style: style(size: 10, color: muted),
                      ),
                    ),
                ],
              ),
              for (final payment in data.payments)
                pw.TableRow(
                  children: [
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(vertical: 4),
                      child: pw.Text(
                        text(dateTime.format(payment.paidAt.toLocal())),
                        style: style(size: 10),
                      ),
                    ),
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(vertical: 4),
                      child: pw.Text(
                        text(payment.reference ?? '—'),
                        style: style(size: 10),
                      ),
                    ),
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(vertical: 4),
                      child: pw.Text(
                        money(payment.amountCents),
                        textAlign: pw.TextAlign.right,
                        style: style(size: 10, strong: true),
                      ),
                    ),
                  ],
                ),
            ],
          ),
          pw.SizedBox(height: 22),
          // Total pagado, en verde suave como la tarjeta «Te deben».
          pw.Container(
            padding: const pw.EdgeInsets.all(16),
            decoration: pw.BoxDecoration(
              color: greenSoft,
              border: pw.Border.all(color: green, width: 1),
              borderRadius: pw.BorderRadius.circular(12),
            ),
            child: pw.Row(
              children: [
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text('Total pagado', style: style(color: muted)),
                      pw.SizedBox(height: 2),
                      pw.Text(
                        paidAll
                            ? 'Tu parte está pagada'
                            : text('Faltan ${euro(pendingCents)}'),
                        style: style(strong: true, color: green),
                      ),
                    ],
                  ),
                ),
                pw.Text(
                  money(data.paidCents),
                  style: style(size: 22, strong: true, color: green),
                ),
              ],
            ),
          ),
          pw.Spacer(),
          pw.Text(
            text(
              'Recibo generado por Festival de Barrio. El cobro se hizo con '
              'Stripe; la referencia identifica cada pago.',
            ),
            textAlign: pw.TextAlign.center,
            style: style(size: 9, color: muted),
          ),
        ],
      ),
    ),
  );
  return document.save();
}

/// Crea el recibo y lo descarga (en la web) o lo comparte (en el móvil).
Future<void> downloadExpenseReceipt(ExpenseReceiptData data) async {
  Uint8List bytes;
  try {
    bytes = await buildExpenseReceiptPdf(data);
  } on Exception {
    // Algún carácter que Nunito no tiene: se repite con la letra básica.
    bytes = await buildExpenseReceiptPdf(
      data,
      regular: pw.Font.helvetica(),
      bold: pw.Font.helveticaBold(),
      unicodeFonts: false,
    );
  }
  await Printing.sharePdf(
    bytes: bytes,
    filename: receiptFileName(data.expenseTitle),
  );
}
