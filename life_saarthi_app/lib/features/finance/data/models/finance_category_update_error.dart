enum FinanceCategoryUpdateIssue {
  missing,
  archived,
  stale,
  immutableType,
  immutableSystemFlag,
  archiveStatus,
}

class FinanceCategoryUpdateError extends StateError {
  FinanceCategoryUpdateError(this.issue)
    : super(switch (issue) {
        FinanceCategoryUpdateIssue.missing =>
          'Finance category does not exist.',
        FinanceCategoryUpdateIssue.archived =>
          'Restore the archived category before editing it.',
        FinanceCategoryUpdateIssue.stale =>
          'Category has changed. Reload it before trying again.',
        FinanceCategoryUpdateIssue.immutableType =>
          'Category type cannot be changed.',
        FinanceCategoryUpdateIssue.immutableSystemFlag =>
          'Category system status cannot be changed.',
        FinanceCategoryUpdateIssue.archiveStatus =>
          'Use archiveCategory or restoreCategory to change archive status.',
      });

  final FinanceCategoryUpdateIssue issue;
}
