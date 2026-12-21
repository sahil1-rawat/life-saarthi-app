import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/session/user_session_lifecycle.dart';
import '../../utils/money_utils.dart';

const reviewSources = {
  'com.phonepe.app': 'PhonePe',
  'com.google.android.apps.nbu.paisa.user': 'Google Pay India',
  'com.sbi.lotusintouch': 'YONO SBI',
};

enum ReviewStatus { detected, reviewRequired, recorded, duplicate, ignored }

class ReviewAlert {
  ReviewAlert._(
    this.id,
    this.source,
    this.action,
    this.paise,
    this.posted,
    this.delivery,
    this.suffix,
    this.reference,
    this.party,
    this.eventTime,
  );
  final String id, source, action, delivery;
  final int paise;
  final DateTime posted;
  final String? suffix, reference, party;
  final DateTime? eventTime;
  DateTime get time => eventTime ?? posted;
  bool get credit => action == 'received' || action == 'credited';
  bool get ordinary => const {
    'paid',
    'sent',
    'received',
    'credited',
    'debited',
  }.contains(action);

  static ReviewAlert? fromMap(Map fields) {
    final source = fields['source'],
        action = fields['action'],
        amount = fields['amount'];
    final posted = fields['posted'], delivery = fields['delivery'];
    if (!reviewSources.containsKey(source) ||
        action is! String ||
        !const {
          'paid',
          'sent',
          'received',
          'debited',
          'credited',
          'refunded',
          'reversed',
          'transferred',
        }.contains(action) ||
        amount is! String ||
        posted is! int ||
        delivery is! String) {
      return null;
    }
    final paise = MoneyUtils.tryParseRupees(amount, allowZero: false);
    if (paise == null) return null;
    final rawTime = fields['eventTime'] as String?;
    final eventTime = rawTime == null
        ? null
        : DateTime.tryParse(rawTime)?.toUtc();
    if (rawTime != null &&
        (rawTime.length != 20 ||
            eventTime == null ||
            !eventTime.toIso8601String().startsWith(
              rawTime.substring(0, 19),
            ))) {
      return null;
    }
    return ReviewAlert._(
      const Uuid().v4(),
      source,
      action,
      paise,
      DateTime.fromMillisecondsSinceEpoch(posted, isUtc: true),
      delivery,
      fields['suffix'] as String?,
      fields['reference'] as String?,
      fields['party'] as String?,
      eventTime,
    );
  }
}

class ReviewItem {
  const ReviewItem(
    this.alert,
    this.status, {
    this.account,
    this.ledgerId,
    this.matches,
  });
  final ReviewAlert alert;
  final ReviewStatus status;
  final String? account, ledgerId, matches;
}

final reviewPilotProvider = NotifierProvider<ReviewPilot, List<ReviewItem>>(
  ReviewPilot.new,
);

class ReviewPilot extends Notifier<List<ReviewItem>> {
  static const control = MethodChannel(
    'com.lifesaarthi.app/notification-review',
  );
  String? _token, _source;
  MethodChannel? _events;
  bool clipped = false;
  bool synthetic = false;

  Future<void> preview(String source) async {
    if (_session.isClosing ||
        active ||
        state.isNotEmpty ||
        !reviewSources.containsKey(source)) {
      return;
    }
    final fields = await control.invokeListMethod<dynamic>('preview', {
      'source': source,
    });
    if (!ref.mounted ||
        _session.isClosing ||
        active ||
        state.isNotEmpty ||
        fields == null) {
      return;
    }
    synthetic = true;
    for (final value in fields) {
      final alert = ReviewAlert.fromMap(value as Map);
      if (alert != null) _admit(alert);
    }
  }

  bool get active => _token != null;
  String? get source => _source;
  final _mappings = <(String, String), String>{};
  late UserSessionLifecycle _session;

  @override
  List<ReviewItem> build() {
    _session = ref.read(userSessionLifecycleProvider);
    ref.onDispose(_detach);
    return [];
  }

  bool _current(String token) =>
      ref.mounted && !_session.isClosing && token == _token;

  Future<bool> start(String source) async {
    if (_session.isClosing ||
        active ||
        synthetic ||
        !reviewSources.containsKey(source)) {
      return false;
    }
    final token = const Uuid().v4();
    _token = token;
    _source = source;
    state = [...state];
    _events = MethodChannel('${control.name}/$token')
      ..setMethodCallHandler((call) async {
        if (!_current(token)) return;
        if (call.method == 'stopped') {
          stop();
          return;
        }
        if (call.method != 'available') return;
        try {
          final batch = await control.invokeMapMethod<String, dynamic>(
            'drain',
            {'token': token},
          );
          if (!_current(token)) return;
          if (batch == null) {
            stop();
            return;
          }
          clipped |= batch['overflow'] == true;
          for (final fields in batch['alerts'] as List) {
            final alert = ReviewAlert.fromMap(fields as Map);
            if (alert != null && alert.source == _source) _admit(alert);
          }
          state = [...state];
        } on PlatformException {
          if (_current(token)) stop();
        }
      });
    try {
      final ok = await control.invokeMethod<bool>('begin', {
        'token': token,
        'source': source,
      });
      if (!_current(token)) return false;
      if (ok == true) return true;
    } on PlatformException {
      /* Caller displays unavailable status. */
    }
    if (_current(token)) stop();
    return false;
  }

  void _admit(ReviewAlert alert) {
    if (state.length >= 100) {
      clipped = true;
      return;
    }
    final suffix = alert.suffix;
    final mapped = suffix == null ? null : _mappings[(alert.source, suffix)];
    ReviewItem? duplicate;
    bool conflict = false;
    for (final item in state) {
      final prior = item.alert;
      final sameDelivery =
          prior.source == alert.source && prior.delivery == alert.delivery;
      final sameEvent =
          prior.reference != null && prior.reference == alert.reference;
      if (!sameDelivery && !sameEvent) continue;
      final compatible =
          prior.paise == alert.paise &&
          prior.ordinary &&
          alert.ordinary &&
          prior.credit == alert.credit &&
          prior.suffix == suffix;
      if (compatible &&
          sameDelivery &&
          prior.reference == alert.reference &&
          (sameEvent || prior.posted == alert.posted)) {
        return;
      }
      if (sameEvent &&
          compatible &&
          suffix != null &&
          item.account != null &&
          item.account == mapped) {
        duplicate = item;
      } else {
        conflict = true;
      }
    }
    final status = conflict
        ? ReviewStatus.reviewRequired
        : duplicate != null
        ? ReviewStatus.duplicate
        : mapped != null && alert.ordinary
        ? ReviewStatus.detected
        : ReviewStatus.reviewRequired;
    state = [
      ReviewItem(
        alert,
        status,
        account: mapped,
        matches: conflict ? null : duplicate?.alert.id,
      ),
      ...state,
    ];
  }

  void mapAccount(String id, String account, {required bool reuse}) {
    if (_session.isClosing) return;
    final item = state.where((e) => e.alert.id == id).firstOrNull;
    if (item == null) return;
    final suffix = item.alert.suffix;
    if (suffix != null) {
      final key = (item.alert.source, suffix);
      if (reuse) {
        _mappings[key] = account;
      } else {
        _mappings.remove(key);
      }
    }
    final alert = item.alert;
    final related = state.where(
      (other) =>
          other.alert.id != id &&
          alert.reference != null &&
          other.alert.reference == alert.reference &&
          other.account == account,
    );
    final compatible =
        related.isNotEmpty &&
        related.every(
          (other) =>
              alert.ordinary &&
              other.alert.ordinary &&
              other.alert.credit == alert.credit &&
              other.alert.paise == alert.paise &&
              other.alert.suffix == alert.suffix,
        );
    _replace(
      id,
      ReviewItem(
        alert,
        compatible ? ReviewStatus.duplicate : ReviewStatus.reviewRequired,
        account: account,
        matches: compatible ? related.first.alert.id : null,
      ),
    );
  }

  void mark(String id, ReviewStatus status, {String? ledgerId}) {
    if (_session.isClosing) return;
    final item = state.where((e) => e.alert.id == id).firstOrNull;
    if (item == null ||
        (status == ReviewStatus.recorded &&
            (ledgerId == null || item.account == null))) {
      return;
    }
    _replace(
      id,
      ReviewItem(item.alert, status, account: item.account, ledgerId: ledgerId),
    );
  }

  void _replace(String id, ReviewItem next) {
    state = [
      for (final item in state)
        if (item.alert.id == id) next else item,
    ];
  }

  void _detach() {
    final token = _token;
    _token = null;
    _source = null;
    _events?.setMethodCallHandler(null);
    _events = null;
    if (token != null) {
      unawaited(
        control.invokeMethod<void>('stop', {'token': token}).onError((_, _) {}),
      );
    }
  }

  void stop() {
    _detach();
    if (ref.mounted) state = [...state];
  }

  void clear() {
    stop();
    _mappings.clear();
    clipped = false;
    synthetic = false;
    state = [];
  }
}
