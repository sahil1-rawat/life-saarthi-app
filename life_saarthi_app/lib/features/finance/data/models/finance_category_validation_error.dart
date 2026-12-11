enum FinanceCategoryValidationError implements Exception {
  duplicateId,
  duplicateNameAndType,
  archivedDuplicateNameAndType,
  archivedOnCreate,
  systemOnCreate,
  reservedId,
  blankIconKey,
}
