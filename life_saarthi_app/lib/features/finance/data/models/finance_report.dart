import 'finance_report_period.dart';

class FinanceReport {
  const FinanceReport({
    required this.period,
    required this.accountId,
    required this.accountCount,
    required this.openingBalancePaise,
    required this.openingCapitalPaise,
    required this.incomePaise,
    required this.expensePaise,
    required this.incomingTransfersPaise,
    required this.outgoingTransfersPaise,
    required this.closingBalancePaise,
    required this.expenseByCategory,
    required this.entryCount,
    required this.futureDatedEntries,
    required this.unsupportedEntries,
  });

  final FinanceReportPeriod period;
  final String? accountId;
  final int accountCount;
  final BigInt? openingBalancePaise;
  final BigInt openingCapitalPaise;
  final BigInt incomePaise;
  final BigInt expensePaise;
  final BigInt incomingTransfersPaise;
  final BigInt outgoingTransfersPaise;
  final BigInt? closingBalancePaise;
  final Map<String, BigInt> expenseByCategory;
  final int entryCount;
  final int futureDatedEntries;
  final int unsupportedEntries;

  BigInt get ordinarySurplusPaise => incomePaise - expensePaise;

  /// A display percentage in hundredths of a percent, truncated toward zero.
  BigInt? get savingsRateHundredths => incomePaise > BigInt.zero
      ? ordinarySurplusPaise * BigInt.from(10000) ~/ incomePaise
      : null;
}
