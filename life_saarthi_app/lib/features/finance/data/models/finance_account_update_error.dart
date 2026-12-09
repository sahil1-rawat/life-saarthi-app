enum FinanceAccountUpdateIssue { missing, archived, stale, openingProtected }

class FinanceAccountUpdateError extends StateError {
  FinanceAccountUpdateError(this.issue)
    : super(switch (issue) {
        FinanceAccountUpdateIssue.missing => 'Finance account does not exist.',
        FinanceAccountUpdateIssue.archived =>
          'Restore the archived account before editing it.',
        FinanceAccountUpdateIssue.stale =>
          'Account has changed. Reload it before editing.',
        FinanceAccountUpdateIssue.openingProtected =>
          'Opening balance and date cannot be changed after transactions exist.',
      });

  final FinanceAccountUpdateIssue issue;
}
