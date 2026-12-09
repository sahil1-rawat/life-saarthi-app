import 'package:flutter/widgets.dart';

import 'finance_account_form_screen.dart';

class EditFinanceAccountScreen extends StatelessWidget {
  const EditFinanceAccountScreen({super.key, required this.accountId});

  final String accountId;

  @override
  Widget build(BuildContext context) => FinanceAccountFormScreen.edit(
    key: ValueKey(accountId),
    accountId: accountId,
  );
}
