import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/finance_enums.dart';

typedef FinanceLedgerRevisionState = ({int all, int expenses});

final financeLedgerRevisionProvider =
    NotifierProvider<FinanceLedgerRevision, FinanceLedgerRevisionState>(
      FinanceLedgerRevision.new,
    );

class FinanceLedgerRevision extends Notifier<FinanceLedgerRevisionState> {
  @override
  FinanceLedgerRevisionState build() => (all: 0, expenses: 0);

  void recordChange(FinanceTransactionType type) {
    // Expense refunds reduce eligible spending (AT-06 sub-step 4, D13), so
    // budget consumers watching the expenses revision must refresh for them
    // too. Income reversals and transfers affect the all-revision only, as
    // before. Existing callers only pass ordinary/transfer types, so this
    // extension is behavior-preserving for them.
    final countsAsSpending =
        type == FinanceTransactionType.expense ||
        type == FinanceTransactionType.expenseRefund;
    state = (
      all: state.all + 1,
      expenses: state.expenses + (countsAsSpending ? 1 : 0),
    );
  }
}
