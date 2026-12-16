import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

class FormDraftKey {
  const FormDraftKey({
    required this.userId,
    required this.companyId,
    required this.entity,
    this.recordId,
  });

  final String userId;
  final String companyId;
  final String entity;
  final String? recordId;

  String get _storageKey =>
      'agronova.formDraft.v1.${jsonEncode([userId, companyId, entity, recordId])}';
}

/// Store only fields from a specific form. Keep credentials and tokens out.
class FormDraft {
  const FormDraft({required this.id, this.version, required this.values})
    : _revision = null;

  const FormDraft._stored(this.id, this.version, this.values, this._revision);

  final String id;
  final int? version;
  final Map<String, dynamic> values;
  final String? _revision;
}

abstract interface class FormDraftStorage {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> remove(String key);
}

class _PreferencesDraftStorage implements FormDraftStorage {
  final _preferences = SharedPreferencesAsync();

  @override
  Future<String?> read(String key) => _preferences.getString(key);

  @override
  Future<void> write(String key, String value) =>
      _preferences.setString(key, value);

  @override
  Future<void> remove(String key) => _preferences.remove(key);
}

class FormDraftStore {
  FormDraftStore(this._storage, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  static final _default = FormDraftStore(_PreferencesDraftStorage());
  static FormDraftStore get instance => testInstance ?? _default;

  @visibleForTesting
  static FormDraftStore? testInstance;
  static const _retention = Duration(days: 7);

  final FormDraftStorage _storage;
  final DateTime Function() _now;
  final _pending = <String, Future<void>>{};

  Future<T> _serialize<T>(
    FormDraftKey address,
    Future<T> Function(String key) action,
  ) {
    final key = address._storageKey;
    final previous = _pending[key] ?? Future<void>.value();
    final result = previous.then((_) => action(key));
    final tail = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    _pending[key] = tail;
    tail.whenComplete(() {
      if (identical(_pending[key], tail)) _pending.remove(key);
    });
    return result;
  }

  Future<FormDraft?> _load(String key) async {
    final raw = await _storage.read(key);
    if (raw == null) return null;
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      await _storage.remove(key);
      return null;
    }
    if (decoded is! Map<String, dynamic>) {
      await _storage.remove(key);
      return null;
    }
    final expiry = decoded['expires'];
    final id = decoded['id'];
    final version = decoded['version'];
    final values = decoded['values'];
    final revision = decoded['revision'];
    if (expiry is! int ||
        expiry <= _now().millisecondsSinceEpoch ||
        id is! String ||
        (version != null && version is! int) ||
        values is! Map<String, dynamic> ||
        revision is! String) {
      await _storage.remove(key);
      return null;
    }
    return FormDraft._stored(id, version as int?, values, revision);
  }

  Future<String> _write(String key, FormDraft draft) async {
    final revision = const Uuid().v4();
    await _storage.write(
      key,
      jsonEncode({
        'expires': _now().add(_retention).millisecondsSinceEpoch,
        'id': draft.id,
        'version': draft.version,
        'values': draft.values,
        'revision': revision,
      }),
    );
    return revision;
  }

  Future<FormDraft?> read(FormDraftKey key) => _serialize(key, _load);

  Future<void> write(FormDraftKey key, FormDraft draft) =>
      _serialize(key, (key) async => _write(key, draft));

  Future<void> remove(FormDraftKey key) => _serialize(key, _storage.remove);

  Future<void> _replace(
    FormDraftKey key,
    String? Function() expectedRevision,
    FormDraft? draft,
    ValueChanged<String?> onCommit,
  ) => _serialize(key, (key) async {
    final current = await _load(key);
    if (current?._revision != expectedRevision()) {
      throw StateError('The local form draft changed elsewhere.');
    }
    if (draft != null) {
      onCommit(await _write(key, draft));
      return;
    }
    if (current != null) await _storage.remove(key);
    onCommit(null);
  });
}

enum FormDraftStatus { loading, empty, restored, saving, saved, unavailable }

/// Writers share a revision check. Each local session also serializes rapid input.
class FormDraftAutosave extends ValueNotifier<FormDraftStatus> {
  FormDraftAutosave(this.key, {FormDraftStore? store})
    : _store = store ?? FormDraftStore.instance,
      super(FormDraftStatus.loading);

  final FormDraftKey? key;
  final FormDraftStore _store;
  String? _revision;
  String? _lastSnapshot;
  Future<void> _queue = Future<void>.value();
  bool _disposed = false;

  Future<FormDraft?> restore() async {
    try {
      final address = key;
      if (address == null) throw StateError('Missing local draft scope.');
      final draft = await _store.read(address);
      _revision = draft?._revision;
      _lastSnapshot = _snapshot(draft);
      _status(draft == null ? FormDraftStatus.empty : FormDraftStatus.restored);
      return draft;
    } catch (_) {
      _status(FormDraftStatus.unavailable);
      return null;
    }
  }

  String? _snapshot(FormDraft? draft) => draft == null
      ? null
      : jsonEncode([draft.id, draft.version, draft.values]);

  void _status(FormDraftStatus status) {
    if (!_disposed) value = status;
  }

  /// Avoid persisting untouched values during selection or focus changes.
  void rememberInitial(FormDraft draft) {
    _lastSnapshot ??= _snapshot(draft);
  }

  void stage(FormDraft draft) {
    final snapshot = _snapshot(draft);
    if (_lastSnapshot == snapshot) return;
    _lastSnapshot = snapshot;
    final address = key;
    if (address == null) return;
    _status(FormDraftStatus.saving);
    _queue = _store
        ._replace(
          address,
          () => _revision,
          draft,
          (revision) => _revision = revision,
        )
        .then(
          (_) {
            if (_lastSnapshot == snapshot) _status(FormDraftStatus.saved);
          },
          onError: (Object _, StackTrace _) {
            if (_lastSnapshot == snapshot) {
              _lastSnapshot = null;
              _status(FormDraftStatus.unavailable);
            }
          },
        );
  }

  Future<bool> flush() async {
    await _queue;
    return switch (value) {
      FormDraftStatus.empty ||
      FormDraftStatus.restored ||
      FormDraftStatus.saved => true,
      _ => false,
    };
  }

  Future<bool> clear() async {
    await _queue;
    try {
      final address = key;
      if (address == null) return false;
      await _store._replace(
        address,
        () => _revision,
        null,
        (revision) => _revision = revision,
      );
      _lastSnapshot = null;
      _status(FormDraftStatus.empty);
      return true;
    } catch (_) {
      _status(FormDraftStatus.unavailable);
      return false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
