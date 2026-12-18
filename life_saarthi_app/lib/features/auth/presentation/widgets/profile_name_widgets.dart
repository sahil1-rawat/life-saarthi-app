import 'package:flutter/material.dart';
import 'package:life_saarthi_app/core/widgets/layout/responsive_alert_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../utils/auth_error_mapper.dart';
import '../../utils/profile_name.dart';
import '../providers/auth_providers.dart';
import '../providers/profile_providers.dart';

class ProfileGreeting extends ConsumerWidget {
  const ProfileGreeting({super.key, this.style});

  final TextStyle? style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileAccountProvider).asData?.value;
    return Text(
      '${ProfileName.greeting(profile?.displayName)} 👋',
      style: style,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

class ProfileNameCard extends ConsumerWidget {
  const ProfileNameCard({super.key, this.enabled = true});

  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(profileAccountProvider);
    final account = state.asData?.value;
    final name = ProfileName.normalize(account?.displayName);
    final hasName = ProfileName.validate(name) == null;
    return Card(
      child: ListTile(
        leading: const Icon(Icons.badge_outlined),
        title: Text(hasName ? name : 'Set your name'),
        subtitle: Text(
          state.isLoading
              ? 'Loading profile…'
              : state.hasError
              ? 'Unable to load profile'
              : 'Edit Profile',
        ),
        trailing: state.hasError
            ? IconButton(
                tooltip: 'Retry profile',
                onPressed: () => ref.invalidate(profileAccountProvider),
                icon: const Icon(Icons.refresh),
              )
            : const Icon(Icons.edit_outlined),
        onTap: !enabled || account == null
            ? null
            : () async {
                final repository = ref.read(authRepositoryProvider);
                final expectedUid = ref.read(profileSessionUidProvider);
                if (account.uid != expectedUid) {
                  return;
                }
                await showDialog<void>(
                  context: context,
                  useRootNavigator: false,
                  barrierDismissible: false,
                  builder: (_) => ProfileNameEditor(
                    initialName: name,
                    onSave: (value) => repository.updateDisplayName(
                      expectedUid: expectedUid,
                      fullName: value,
                    ),
                  ),
                );
                // Firebase userChanges updates the name; a fresh subscription also
                // covers delayed events. Never access a disposed session's ref.
                if (context.mounted) {
                  ref.invalidate(profileAccountProvider);
                }
              },
      ),
    );
  }
}

/// Standalone, injectable form; no Firebase instance is needed in widget tests.
class ProfileNameEditor extends StatefulWidget {
  const ProfileNameEditor({
    super.key,
    required this.initialName,
    required this.onSave,
  });

  final String initialName;
  final Future<void> Function(String) onSave;

  @override
  State<ProfileNameEditor> createState() => _ProfileNameEditorState();
}

class _ProfileNameEditorState extends State<ProfileNameEditor> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _controller;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    final value = ProfileName.requireValid(_controller.text);
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(value);
      if (!mounted) {
        return;
      }
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _saving = false;
        _error = AuthErrorMapper.getMessage(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: !_saving,
      child: ResponsiveAlertDialog(
        title: const Text('Edit Profile'),
        content: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextFormField(
                key: const Key('profile-full-name'),
                controller: _controller,
                enabled: !_saving,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.name],
                decoration: const InputDecoration(labelText: 'Full name'),
                autovalidateMode: AutovalidateMode.onUserInteractionIfError,
                validator: ProfileName.validate,
                onFieldSubmitted: (_) => _save(),
              ),
              const SizedBox(height: 12),
              const Text('Your first name will appear on Home.'),
              if (_saving) const LinearProgressIndicator(),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Saving…' : 'Save name'),
          ),
        ],
      ),
    );
  }
}
