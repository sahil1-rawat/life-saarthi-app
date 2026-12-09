import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/session/user_session_lifecycle.dart';
import '../../../../core/utils/date_time_utils.dart';
import '../../../../core/widgets/layout/responsive_alert_dialog.dart';
import '../../data/models/finance_account.dart';
import '../../data/models/finance_account_update_error.dart';
import '../../data/models/finance_account_validation_error.dart';
import '../../data/models/finance_enums.dart';
import '../../utils/finance_date_utils.dart';
import '../../utils/money_utils.dart';
import '../providers/finance_account_notifier.dart';
import '../providers/finance_account_repository_provider.dart';
import '../widgets/finance_account_form_colors.dart';
import '../widgets/finance_account_preview.dart';
import '../widgets/finance_account_type_tile.dart';

enum _OpeningAccess { checking, editable, protected, unavailable }

class FinanceAccountFormScreen extends ConsumerStatefulWidget {
  const FinanceAccountFormScreen.create({super.key}) : accountId = null;

  const FinanceAccountFormScreen.edit({
    super.key,
    required String this.accountId,
  });

  final String? accountId;

  @override
  ConsumerState<FinanceAccountFormScreen> createState() =>
      _FinanceAccountFormScreenState();
}

class _FinanceAccountFormScreenState
    extends ConsumerState<FinanceAccountFormScreen> {
  var _formKey = GlobalKey<FormState>();
  var _nameKey = GlobalKey<FormFieldState<String>>();
  var _dateKey = GlobalKey<FormFieldState<DateTime>>();
  var _digitsKey = GlobalKey<FormFieldState<String>>();
  final _noticeKey = GlobalKey();
  final _name = TextEditingController();
  final _balance = TextEditingController(text: '0');
  final _bank = TextEditingController();
  final _digits = TextEditingController();
  late final _bankChanges = Listenable.merge([_bank, _digits]);
  late final _previewChanges = Listenable.merge([
    _name,
    _balance,
    _bankChanges,
  ]);
  static final _lastFourPattern = RegExp(r'^[0-9]{4}$');
  FinanceAccountType? _type;
  late DateTime _openingDate;
  FinanceAccount? _original;
  FinanceAccountUpdateIssue? _updateIssue;
  _OpeningAccess _openingAccess = _OpeningAccess.checking;
  int _historyRequest = 0;
  bool _loadingAccount = false;
  bool _loadFailed = false;
  bool _confirming = false;
  String? _duplicateError;
  String? _dateError;
  bool _isSaving = false;
  bool _saveFailed = false;
  bool _bankExpanded = false;

  bool get _isEditing => widget.accountId != null;

  bool get _canEditOpening =>
      !_isEditing || _openingAccess == _OpeningAccess.editable;

  int? get _draftBalance =>
      MoneyUtils.tryParseRupees(_balance.text, allowNegative: true);

  bool get _openingChanged {
    final original = _original;
    return original != null &&
        (_draftBalance != original.openingBalancePaise ||
            _openingDate != original.openingBalanceDate);
  }

  bool get _hasChanges {
    final original = _original;
    return original != null &&
        (_name.text.trim() != original.name ||
            _type != original.type ||
            _openingChanged ||
            _bankValue != original.bankName ||
            _digitsValue != original.lastFourDigits);
  }

  String? get _bankValue => _draftOptional(_bank.text, _original?.bankName);
  String? get _digitsValue =>
      _draftOptional(_digits.text, _original?.lastFourDigits);

  bool get _canCommitDraft =>
      _hasChanges &&
      _updateIssue == null &&
      (_canEditOpening || !_openingChanged);

  bool get _canSaveEdit =>
      _canCommitDraft &&
      _duplicateError == null &&
      _dateError == null &&
      _validateName(_name.text) == null &&
      _draftBalance != null &&
      _validateOpeningDate(_openingDate) == null &&
      _validateDigits(_digits.text) == null;

  DateTime _now() => ref.read(financeAccountClockProvider)();

  static const _futureDateMessage =
      'Opening balance date cannot be in the future.';

  @override
  void initState() {
    super.initState();
    _openingDate = FinanceDateUtils.localDate(_now());
    if (_isEditing) {
      _previewChanges.addListener(_onDraftChanged);
      unawaited(_loadAccount());
    }
  }

  @override
  void dispose() {
    if (_isEditing) _previewChanges.removeListener(_onDraftChanged);
    _name.dispose();
    _balance.dispose();
    _bank.dispose();
    _digits.dispose();
    super.dispose();
  }

  void _onDraftChanged() {
    if (mounted && !_loadingAccount) setState(() {});
  }

  Future<void> _loadAccount() async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (lifecycle.isClosing || _loadingAccount || _isSaving) return;
    setState(() {
      _loadingAccount = true;
      _loadFailed = false;
    });

    final notifier = ref.read(financeAccountNotifierProvider.notifier);
    try {
      final account = await notifier.getAccountById(widget.accountId!);
      if (!mounted || lifecycle.isClosing) return;
      if (account == null || account.isArchived) {
        setState(() {
          ++_historyRequest;
          _updateIssue = account == null
              ? FinanceAccountUpdateIssue.missing
              : FinanceAccountUpdateIssue.archived;
        });
        return;
      }

      setState(() {
        _original = account;
        _name.text = account.name;
        _type = account.type;
        _balance.text = MoneyUtils.toPlainRupees(account.openingBalancePaise);
        _openingDate = account.openingBalanceDate;
        _bank.text = account.bankName ?? '';
        _digits.text = account.lastFourDigits ?? '';
        _duplicateError = null;
        _dateError = null;
        _updateIssue = null;
        _saveFailed = false;
        _openingAccess = _OpeningAccess.checking;
        _formKey = GlobalKey<FormState>();
        _nameKey = GlobalKey<FormFieldState<String>>();
        _dateKey = GlobalKey<FormFieldState<DateTime>>();
        _digitsKey = GlobalKey<FormFieldState<String>>();
      });
      unawaited(_checkHistory());
    } catch (_) {
      if (mounted && !lifecycle.isClosing) setState(() => _loadFailed = true);
    } finally {
      if (mounted && !lifecycle.isClosing) {
        setState(() => _loadingAccount = false);
      }
    }
  }

  Future<void> _checkHistory() async {
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (lifecycle.isClosing || _isSaving) return;
    final request = ++_historyRequest;
    setState(() => _openingAccess = _OpeningAccess.checking);
    final notifier = ref.read(financeAccountNotifierProvider.notifier);
    try {
      final history = await notifier.hasTransactions(widget.accountId!);
      if (!mounted || lifecycle.isClosing || request != _historyRequest) return;
      setState(() {
        _openingAccess = history
            ? _OpeningAccess.protected
            : _OpeningAccess.editable;
      });
    } on FinanceAccountUpdateError catch (error) {
      if (!mounted || lifecycle.isClosing || request != _historyRequest) return;
      setState(() {
        _openingAccess = _OpeningAccess.unavailable;
        if (error.issue == FinanceAccountUpdateIssue.missing) {
          _updateIssue = error.issue;
        }
      });
    } catch (_) {
      if (!mounted || lifecycle.isClosing || request != _historyRequest) return;
      setState(() => _openingAccess = _OpeningAccess.unavailable);
    }
  }

  Future<bool> _confirmDiscard({required bool reload}) async {
    if (_confirming || _isSaving) return false;
    if (!_hasChanges) return true;
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (lifecycle.isClosing) return false;
    _confirming = true;
    FocusScope.of(context).unfocus();
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        useRootNavigator: false,
        builder: (dialogContext) => ResponsiveAlertDialog(
          title: Text(reload ? 'Reload account?' : 'Discard changes?'),
          content: Text(
            reload
                ? 'Reload the latest account and discard your unsaved changes.'
                : 'Your unsaved account changes will be lost.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Keep editing'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(reload ? 'Discard and reload' : 'Discard changes'),
            ),
          ],
        ),
      );
      return mounted && !lifecycle.isClosing && confirmed == true;
    } finally {
      _confirming = false;
    }
  }

  Future<void> _onBack(bool didPop, bool? result) async {
    if (didPop || _isSaving || !_hasChanges) return;
    if (await _confirmDiscard(reload: false) && mounted) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _reload() async {
    if (await _confirmDiscard(reload: true) && mounted) await _loadAccount();
  }

  String? _optionalValue(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  String? _draftOptional(String value, String? stored) {
    if (value == stored) return stored;
    final normalized = _optionalValue(value);
    if (normalized == null) return null;
    return normalized == _optionalValue(stored) ? stored : normalized;
  }

  String? _validateName(String? name) =>
      _optionalValue(name) == null ? 'Enter an account name.' : null;

  String? _validateOpeningDate(DateTime? date) {
    if (date == null) return 'Choose an opening balance date.';
    if (date == _original?.openingBalanceDate) return null;
    return FinanceDateUtils.isAfterLocalToday(date, _now())
        ? _futureDateMessage
        : null;
  }

  String? _validateBalance(String? value) {
    if (_optionalValue(value) == null) return 'Enter an opening balance.';
    try {
      MoneyUtils.parseRupees(value!, allowNegative: true);
      return null;
    } on FormatException catch (error) {
      return error.message;
    }
  }

  String? _validateDigits(String? value) {
    final digits = _optionalValue(value);
    return digits == null || _lastFourPattern.hasMatch(digits)
        ? null
        : 'Enter exactly four digits (0–9).';
  }

  Future<void> _pickDate(FormFieldState<DateTime> field) async {
    if (!mounted) return;
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (lifecycle.isClosing || _isSaving || !_canEditOpening) return;
    FocusScope.of(context).unfocus();
    final today = FinanceDateUtils.localDate(_now());
    final current = field.value ?? today;
    final selected = await showDatePicker(
      context: context,
      useRootNavigator: false,
      helpText: 'Choose opening balance date',
      initialDate: current.isAfter(today) ? today : current,
      currentDate: today,
      firstDate: DateTime(1),
      lastDate: today,
    );
    if (!mounted || !field.mounted || lifecycle.isClosing || selected == null) {
      return;
    }
    final date = FinanceDateUtils.dateOnly(selected);
    field.didChange(date);
    final hadForcedError = _dateError != null;
    setState(() {
      _openingDate = date;
      _dateError = null;
    });
    if (!hadForcedError && field.hasError) {
      field.validate();
    }
  }

  Future<void> _submit() async {
    if (!mounted) return;
    final lifecycle = ref.read(userSessionLifecycleProvider);
    if (_isSaving ||
        _loadingAccount ||
        (_isEditing && !_canCommitDraft) ||
        lifecycle.isClosing ||
        ref.read(financeAccountNotifierProvider).isMutating) {
      return;
    }
    FocusScope.of(context).unfocus();
    final invalid = _formKey.currentState!.validateGranularly();
    if (invalid.isNotEmpty) {
      if (_isEditing) {
        setState(() => _dateError = _validateOpeningDate(_openingDate));
      }
      if (!_bankExpanded && _digitsKey.currentState?.hasError == true) {
        setState(() => _bankExpanded = true);
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted || lifecycle.isClosing) return;
      }
      final field = invalid.first;
      if (!field.mounted) return;
      await Scrollable.ensureVisible(field.context, alignment: 0.15);
      return;
    }

    setState(() {
      _isSaving = true;
      _saveFailed = false;
    });

    try {
      final notifier = ref.read(financeAccountNotifierProvider.notifier);
      final original = _original;
      if (original == null) {
        final now = _now().toUtc();
        await notifier.createAccount(
          FinanceAccount(
            id: const Uuid().v4(),
            name: _name.text,
            type: _type!,
            openingBalancePaise: _draftBalance!,
            openingBalanceDate: _openingDate,
            createdAt: now,
            updatedAt: now,
            bankName: _bankValue,
            lastFourDigits: _digitsValue,
          ),
        );
      } else {
        await notifier.updateAccount(
          original.copyWith(
            name: _name.text,
            type: _type,
            openingBalancePaise: _draftBalance!,
            openingBalanceDate: _openingDate,
            bankName: _bankValue,
            lastFourDigits: _digitsValue,
          ),
        );
      }
    } on FinanceAccountValidationError catch (error) {
      if (!mounted || lifecycle.isClosing) return;
      final isDateError =
          error == FinanceAccountValidationError.futureOpeningBalanceDate;
      setState(() {
        _isSaving = false;
        if (isDateError) {
          _dateError = _futureDateMessage;
        } else {
          _duplicateError =
              error ==
                  FinanceAccountValidationError.archivedDuplicateNameAndType
              ? 'An archived account has this name and type. Restore it or choose a different name or type.'
              : 'An account with this name and type already exists.';
        }
      });
      final fieldContext = isDateError
          ? _dateKey.currentContext
          : _nameKey.currentContext;
      if (fieldContext != null && fieldContext.mounted) {
        await Scrollable.ensureVisible(fieldContext, alignment: 0.15);
      }
      return;
    } on FinanceAccountUpdateError catch (error) {
      if (!mounted || lifecycle.isClosing) return;
      setState(() {
        _isSaving = false;
        if (error.issue == FinanceAccountUpdateIssue.openingProtected) {
          ++_historyRequest;
          _openingAccess = _OpeningAccess.protected;
        } else {
          _updateIssue = error.issue;
        }
      });
      await _revealNotice(lifecycle);
      return;
    } catch (_) {
      if (!mounted || lifecycle.isClosing) return;
      setState(() {
        _isSaving = false;
        _saveFailed = true;
      });
      if (_isEditing) await _revealNotice(lifecycle);
      return;
    }

    if (!mounted || lifecycle.isClosing) return;
    Navigator.of(context).pop(true);
  }

  Future<void> _revealNotice(UserSessionLifecycle lifecycle) async {
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || lifecycle.isClosing) return;
    final notice = _noticeKey.currentContext;
    if (notice != null && notice.mounted) {
      await Scrollable.ensureVisible(notice, alignment: 0.12);
    }
  }

  InputDecoration _decoration(
    String label, {
    Widget? prefixIcon,
    Widget? suffixIcon,
  }) {
    final colors = FinanceAccountFormColors.of(context);
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide.none,
    );
    return InputDecoration(
      labelText: label,
      labelStyle: TextStyle(color: colors.detail),
      filled: true,
      fillColor: colors.page,
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(
        borderSide: BorderSide(color: colors.accent),
      ),
      errorMaxLines: 4,
      prefixIcon: prefixIcon,
      suffixIcon: suffixIcon,
    );
  }

  Widget _buildTypePicker(bool canEdit) {
    return FormField<FinanceAccountType>(
      initialValue: _type,
      validator: (value) => value == null ? 'Select an account type.' : null,
      builder: (field) {
        final theme = Theme.of(field.context);
        final colors = FinanceAccountFormColors.of(field.context);
        final error = field.errorText;
        final scaledLabelSize = MediaQuery.textScalerOf(
          field.context,
        ).scale(14);
        final minTileWidth = scaledLabelSize > 20 ? 132.0 : 82.0;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Account type',
                style: theme.textTheme.titleSmall?.copyWith(color: colors.text),
              ),
            ),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, constraints) {
                const gap = 8.0;
                final fittingColumns =
                    ((constraints.maxWidth + gap) / (minTileWidth + gap))
                        .floor()
                        .clamp(1, FinanceAccountType.values.length);
                final columns = fittingColumns == 4 ? 3 : fittingColumns;
                final width =
                    (constraints.maxWidth - (columns - 1) * gap) / columns;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final type in FinanceAccountType.values)
                      SizedBox(
                        width: width,
                        child: FinanceAccountTypeTile(
                          type: type,
                          selected: field.value == type,
                          onTap: canEdit
                              ? () {
                                  if (_type == type) return;
                                  field.didChange(type);
                                  // Clear the required-field error after selection.
                                  if (field.hasError) field.validate();
                                  setState(() {
                                    _type = type;
                                    _duplicateError = null;
                                  });
                                }
                              : null,
                        ),
                      ),
                  ],
                );
              },
            ),
            if (error != null) ...[
              const SizedBox(height: 4),
              Semantics(
                liveRegion: true,
                child: Text(
                  error,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _buildDateField(bool canEdit) {
    final locked = _isEditing && !_canEditOpening;
    return FormField<DateTime>(
      key: _dateKey,
      initialValue: _openingDate,
      forceErrorText: _dateError,
      validator: _validateOpeningDate,
      builder: (field) {
        final theme = Theme.of(field.context);
        final colors = FinanceAccountFormColors.of(field.context);
        final error = field.errorText;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextButton(
              onPressed: canEdit ? () => _pickDate(field) : null,
              style: TextButton.styleFrom(
                backgroundColor: colors.page,
                disabledBackgroundColor: colors.page,
                foregroundColor: colors.text,
                disabledForegroundColor: colors.detail,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: Row(
                children: [
                  const Icon(Icons.calendar_today_outlined, size: 20),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Opening balance date: ${DateTimeUtils.formatDate(field.value!)}',
                    ),
                  ),
                  if (locked)
                    const Icon(
                      Icons.lock_outline_rounded,
                      size: 18,
                      semanticLabel: 'Opening balance date locked',
                    )
                  else
                    const Icon(Icons.chevron_right_rounded, size: 20),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Semantics(
              liveRegion: error != null,
              child: Text(
                error ??
                    (locked ? 'Read only' : 'Choose today or an earlier date.'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: error == null
                      ? colors.detail
                      : theme.colorScheme.error,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildHeader() {
    final theme = Theme.of(context);
    final colors = FinanceAccountFormColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 12),
      child: Row(
        children: [
          IconButton.filled(
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: _isSaving
                ? null
                : () => Navigator.of(context).maybePop(),
            style: IconButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              backgroundColor: colors.surface,
              foregroundColor: colors.text,
            ),
            icon: const BackButtonIcon(),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    _isEditing ? 'Edit Account' : 'New Account',
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: colors.text,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  _isEditing
                      ? 'Update your account details.'
                      : 'Set up an account in Finance.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.detail,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBankDetails(bool canEdit) {
    final theme = Theme.of(context);
    final colors = FinanceAccountFormColors.of(context);
    final radius = BorderRadius.circular(18);

    return Material(
      color: colors.surface,
      borderRadius: radius,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: _bankExpanded,
            child: InkWell(
              borderRadius: radius,
              onTap: canEdit
                  ? () {
                      if (_isEditing &&
                          _bankExpanded &&
                          _validateDigits(_digits.text) != null) {
                        _digitsKey.currentState?.validate();
                        return;
                      }
                      if (_bankExpanded) FocusScope.of(context).unfocus();
                      setState(() => _bankExpanded = !_bankExpanded);
                    }
                  : null,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Icon(
                      Icons.account_balance_outlined,
                      size: 20,
                      color: colors.accent,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Bank details',
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: colors.text,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (!_bankExpanded)
                            ListenableBuilder(
                              listenable: _bankChanges,
                              builder: (context, _) {
                                final bank = _optionalValue(_bank.text);
                                final digits = _optionalValue(_digits.text);
                                final details = [
                                  ?bank,
                                  if (digits != null &&
                                      _lastFourPattern.hasMatch(digits))
                                    '•••• $digits',
                                ];
                                final error =
                                    _digitsKey.currentState?.errorText;
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      details.isEmpty
                                          ? 'Optional'
                                          : details.join(' · '),
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(color: colors.detail),
                                    ),
                                    if (error != null)
                                      Semantics(
                                        liveRegion: true,
                                        child: Text(
                                          error,
                                          style: TextStyle(
                                            color: theme.colorScheme.error,
                                          ),
                                        ),
                                      ),
                                  ],
                                );
                              },
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    AnimatedRotation(
                      turns: _bankExpanded ? 0.5 : 0,
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 140),
                      child: Icon(
                        Icons.expand_more_rounded,
                        color: colors.detail,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          // Keep fields registered with the Form while excluding hidden inputs from focus.
          Offstage(
            offstage: !_bankExpanded,
            child: ExcludeFocus(
              excluding: !_bankExpanded,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                child: Column(
                  children: [
                    TextFormField(
                      controller: _bank,
                      enabled: canEdit,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.next,
                      decoration: _decoration('Bank name (optional)'),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      key: _digitsKey,
                      controller: _digits,
                      enabled: canEdit,
                      keyboardType: TextInputType.number,
                      maxLength: 4,
                      // Preserve overlong input so validation can reject it.
                      maxLengthEnforcement: MaxLengthEnforcement.none,
                      decoration: _decoration('Last four digits (optional)'),
                      autovalidateMode: _isEditing
                          ? AutovalidateMode.onUserInteraction
                          : AutovalidateMode.disabled,
                      validator: _validateDigits,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _restoreOpeningDetails() {
    final original = _original!;
    _dateKey.currentState?.didChange(original.openingBalanceDate);
    setState(() {
      _balance.text = MoneyUtils.toPlainRupees(original.openingBalancePaise);
      _openingDate = original.openingBalanceDate;
      _dateError = null;
    });
  }

  Widget _buildLoadNotices(bool canInteract) {
    final issue = _updateIssue;
    final (title, message) = switch (issue) {
      FinanceAccountUpdateIssue.stale => (
        'Account changed',
        'A newer version was saved. Your changes are still here. Reload to edit the latest version.',
      ),
      FinanceAccountUpdateIssue.archived => (
        'Account archived',
        'Restore this account before editing.',
      ),
      FinanceAccountUpdateIssue.missing => (
        'Account unavailable',
        'This account could not be found.',
      ),
      _ => ('', ''),
    };
    return Column(
      key: issue == null ? null : _noticeKey,
      spacing: 12,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_loadingAccount)
          const LinearProgressIndicator(semanticsLabel: 'Loading account'),
        if (issue != null)
          _buildNotice(
            title,
            message,
            actionLabel: 'Reload account',
            onAction: canInteract ? _reload : null,
          ),
        if (_loadFailed)
          _buildNotice(
            'Unable to load account',
            'Try loading the account again.',
            actionLabel: 'Try again',
            onAction: canInteract ? _reload : null,
          ),
      ],
    );
  }

  Widget _buildOpeningNotice(bool canEdit) {
    switch (_openingAccess) {
      case _OpeningAccess.checking:
        return _buildNotice(
          'Checking transaction history',
          'Opening balance and date stay locked during this check.',
        );
      case _OpeningAccess.unavailable:
        return _buildNotice(
          'Unable to check transaction history',
          'Opening balance and date stay locked until the check succeeds.',
          actionLabel: 'Retry history check',
          onAction: canEdit ? _checkHistory : null,
        );
      case _OpeningAccess.protected:
        return KeyedSubtree(
          key: _updateIssue == null && !_saveFailed ? _noticeKey : null,
          child: _buildNotice(
            'Opening balance protected',
            _openingChanged
                ? 'This account now has transactions. Use the saved opening balance and date to keep editing its other details.'
                : 'This account has transactions. Its opening balance and date are locked.',
            actionLabel: _openingChanged ? 'Use saved opening details' : null,
            onAction: canEdit ? _restoreOpeningDetails : null,
          ),
        );
      case _OpeningAccess.editable:
        return const SizedBox.shrink();
    }
  }

  Widget _buildNotice(
    String title,
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    final colors = FinanceAccountFormColors.of(context);
    return _AccountFormSection(
      title: title,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(message, style: TextStyle(color: colors.detail)),
        ),
        if (actionLabel != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(onPressed: onAction, child: Text(actionLabel)),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = FinanceAccountFormColors.of(context);
    final isMutating = ref.watch(
      financeAccountNotifierProvider.select((state) => state.isMutating),
    );
    final canInteract = !_isSaving && !_loadingAccount && !isMutating;
    final canEdit =
        canInteract &&
        _updateIssue != FinanceAccountUpdateIssue.archived &&
        _updateIssue != FinanceAccountUpdateIssue.missing;
    final hasForm = !_isEditing || _original != null;
    final canSave = canEdit && (!_isEditing || _canSaveEdit);

    return PopScope<bool>(
      canPop: !_isSaving && !_hasChanges,
      onPopInvokedWithResult: _onBack,
      child: Scaffold(
        backgroundColor: colors.page,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final inlineAction = constraints.maxHeight < 144;
              final scrollView = Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Form(
                    key: _formKey,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildHeader(),
                          if (_loadingAccount ||
                              _loadFailed ||
                              _updateIssue != null) ...[
                            _buildLoadNotices(canInteract),
                            const SizedBox(height: 14),
                          ],
                          if (_isEditing && _saveFailed) ...[
                            KeyedSubtree(
                              key: _updateIssue == null ? _noticeKey : null,
                              child: _buildNotice(
                                'Unable to save account changes',
                                'Your entries are still here. Try saving again.',
                              ),
                            ),
                            const SizedBox(height: 14),
                          ],
                          if (hasForm) ..._buildFormFields(canEdit),
                          if (hasForm && inlineAction) _buildFooter(canSave),
                        ],
                      ),
                    ),
                  ),
                ),
              );
              if (!hasForm || inlineAction) return scrollView;
              return Column(
                children: [
                  Expanded(child: scrollView),
                  _buildFooter(canSave),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  List<Widget> _buildFormFields(bool canEdit) {
    final theme = Theme.of(context);
    final colors = FinanceAccountFormColors.of(context);
    final editOpening = canEdit && _canEditOpening;
    final useInlineValidation = _isEditing
        ? AutovalidateMode.onUserInteraction
        : AutovalidateMode.disabled;
    return [
      ListenableBuilder(
        listenable: _previewChanges,
        builder: (context, _) {
          final digits = _optionalValue(_digits.text);
          return FinanceAccountPreview(
            name: _name.text.trim(),
            type: _type,
            balancePaise: _draftBalance,
            bankName: _optionalValue(_bank.text),
            lastFourDigits: digits != null && _lastFourPattern.hasMatch(digits)
                ? digits
                : null,
          );
        },
      ),
      const SizedBox(height: 14),
      _buildTypePicker(canEdit),
      const SizedBox(height: 14),
      _AccountFormSection(
        title: 'Account details',
        children: [
          TextFormField(
            key: _nameKey,
            controller: _name,
            forceErrorText: _duplicateError,
            onChanged: (_) {
              if (_duplicateError != null) {
                setState(() => _duplicateError = null);
              }
            },
            enabled: canEdit,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            decoration: _decoration('Account name'),
            autovalidateMode: useInlineValidation,
            validator: _validateName,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _balance,
            enabled: editOpening,
            style: theme.textTheme.titleLarge?.copyWith(
              color: colors.text,
              fontWeight: FontWeight.w700,
            ),
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
              signed: true,
            ),
            textInputAction: TextInputAction.next,
            decoration: _decoration(
              'Opening balance',
              prefixIcon: Icon(Icons.currency_rupee, color: colors.accent),
              suffixIcon: _canEditOpening
                  ? null
                  : const Icon(
                      Icons.lock_outline_rounded,
                      size: 18,
                      semanticLabel: 'Opening balance locked',
                    ),
            ),
            autovalidateMode: useInlineValidation,
            validator: _validateBalance,
          ),
          const SizedBox(height: 12),
          _buildDateField(editOpening),
        ],
      ),
      if (_isEditing && !_canEditOpening) ...[
        const SizedBox(height: 12),
        _buildOpeningNotice(canEdit),
      ],
      const SizedBox(height: 12),
      _buildBankDetails(canEdit),
    ];
  }

  Widget _buildFooter(bool canSave) {
    final theme = Theme.of(context);
    final colors = FinanceAccountFormColors.of(context);
    final actionLabel = _isSaving
        ? 'Saving account…'
        : _isEditing
        ? 'Save Changes'
        : 'Create Account';
    return DecoratedBox(
      decoration: BoxDecoration(color: colors.surface),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!_isEditing && _saveFailed) ...[
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      'Unable to save the account. Check your entries and try again.',
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                SizedBox(
                  height: 2,
                  child: _isSaving
                      ? LinearProgressIndicator(
                          color: colors.accent,
                          semanticsLabel: 'Saving account',
                        )
                      : null,
                ),
                const SizedBox(height: 6),
                FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 52),
                    backgroundColor: colors.accent,
                    foregroundColor: colors.onAccent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  onPressed: canSave ? _submit : null,
                  child: AnimatedSwitcher(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 140),
                    child: Row(
                      key: ValueKey(actionLabel),
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(actionLabel, textAlign: TextAlign.center),
                        ),
                        if (!_isSaving) ...[
                          const SizedBox(width: 8),
                          const Icon(Icons.arrow_forward_rounded, size: 18),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AccountFormSection extends StatelessWidget {
  const _AccountFormSection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceAccountFormColors.of(context);
    return Card(
      color: colors.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: colors.text,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 14),
            ...children,
          ],
        ),
      ),
    );
  }
}
