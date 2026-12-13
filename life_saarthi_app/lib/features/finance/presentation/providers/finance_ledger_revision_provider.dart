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
    state = (
      all: state.all + 1,
      expenses:
          state.expenses + (type == FinanceTransactionType.expense ? 1 : 0),
    );
  }
}
