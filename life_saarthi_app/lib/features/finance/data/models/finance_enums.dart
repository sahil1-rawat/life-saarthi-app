enum FinanceAccountType { savings, current, cash, wallet, other }

enum FinanceCurrency { inr }

enum FinanceCategoryType { income, expense }

enum FinanceTransactionType {
  income,
  expense,
  transfer,
  expenseRefund,
  incomeReversal,
  balanceAdjustment,
}

enum BalanceAdjustmentDirection { increase, decrease }
