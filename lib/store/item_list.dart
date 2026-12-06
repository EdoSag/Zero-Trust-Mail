import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

/// A small list of things the user keeps (templates, rules, snoozes):
/// in the vault, end-to-end encrypted and synced to the account's other
/// devices. Tests use [MemoryItemList].
abstract interface class ItemList<T> {
  Future<List<T>> all();
  Future<void> save(T item);
  Future<void> delete(String id);
  Stream<List<T>> watch();
}

class VaultItemList<T extends Object> implements ItemList<T> {
  VaultItemList(this._ref, this._collection);
  final Ref _ref;
  final ZtCollection<T?> _collection;

  SyncController get _sync => _ref.read(ztSyncControllerProvider.notifier);
  Future<LocalItemStore> get _store => _ref.read(ztLocalStoreProvider.future);

  @override
  Future<List<T>> all() async =>
      (await _collection.list(await _store)).whereType<T>().toList();

  @override
  Future<void> save(T item) async =>
      _collection.save(_sync, await _store, item);

  @override
  Future<void> delete(String id) => _collection.delete(_sync, id);

  @override
  Stream<List<T>> watch() async* {
    final store = await _store;
    if (store is ZtLocalStore) {
      yield* _collection.watch(store).map((all) => all.whereType<T>().toList());
    } else {
      yield await all();
    }
  }
}

class MemoryItemList<T> implements ItemList<T> {
  MemoryItemList(this._idOf, [Iterable<T> items = const []]) {
    for (final i in items) {
      _items[_idOf(i)] = i;
    }
  }

  final String Function(T item) _idOf;
  final _items = <String, T>{};
  final _changes = StreamController<void>.broadcast();

  @override
  Future<List<T>> all() async => _items.values.toList();

  @override
  Future<void> save(T item) async {
    _items[_idOf(item)] = item;
    _changes.add(null);
  }

  @override
  Future<void> delete(String id) async {
    _items.remove(id);
    _changes.add(null);
  }

  @override
  Stream<List<T>> watch() async* {
    yield await all();
    await for (final _ in _changes.stream) {
      yield await all();
    }
  }
}
