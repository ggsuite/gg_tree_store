// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'package:gg_json/gg_json.dart';
import 'package:gg_tree/gg_tree.dart';

import 'node_values.dart';

// #############################################################################
/// Builds the node of one entry of a document.
/// - [key] The key the node must have
/// - [values] The values of the node, e.g. to choose what to build. The store
///   writes them into the node itself.
/// - [children] The nodes below it, which are built already. What else the
///   builder puts below the node must have other keys.
typedef TreeNodeBuilder = Tree<Json> Function(
  String key,
  Json values,
  List<Tree<Json>> children,
);

// #############################################################################
/// Makes the saved part of the tree below [node] equal to [content].
///
/// - A child whose key [content] has at the same place stays the same object
/// - The new children of a parent are added before those that are gone are
///   removed. The saved ones then stand together in the order of [content],
///   where the first of them stood. The others keep their order.
/// - What can be checked is checked before anything changes. When something
///   throws later, all changes are taken back.
///
/// Returns each node that was built or kept, with its entry in [content].
/// - [content] The `values` and `nodes` of a document
/// - [create] Builds the nodes that are not there yet
/// - [within] The key or path the values of each node are kept below
/// - [isSaved] Tells if a child belongs to the document. All do without it.
List<(Tree<Json>, Json)> exchangeSubtree({
  required Tree<Json> node,
  required Json content,
  required TreeNodeBuilder create,
  required String within,
  bool Function(Tree<Json> node)? isSaved,
}) {
  final exchange = _Exchange(create, within, isSaved ?? (_) => true);
  final plan = exchange.plan(node, content);
  exchange.run(plan);
  return exchange.entries;
}

// #############################################################################
/// What is to be done with one node that stays
class _Plan {
  _Plan(this.node, this.values);

  final Tree<Json> node;

  /// The new values, or null when the node has them already
  final Json? values;

  /// The plans of the children that stay
  final List<_Plan> kept = [];

  /// The children that are new
  final List<Tree<Json>> added = [];

  /// The children that are not in the document any more
  final List<Tree<Json>> gone = [];

  /// The children in their new order
  final List<Tree<Json>> order = [];
}

// #############################################################################
class _Exchange {
  _Exchange(this.create, this.within, this.isSaved);

  final TreeNodeBuilder create;
  final String within;
  final bool Function(Tree<Json> node) isSaved;

  /// The nodes built or kept, with their entries
  final List<(Tree<Json>, Json)> entries = [];

  /// Takes back what was done, the last one first
  final List<void Function()> _undo = [];

  // ######################
  // Plan: changes nothing
  // ######################

  // ...........................................................................
  _Plan plan(Tree<Json> node, Json entry) {
    final values = entry['values'] as Json;
    final hasValues = _isSame(readValues(node, within), values);
    final plan = _Plan(node, hasValues ? null : values);
    if (!hasValues) {
      _throwWhenReadOnly(node);
    }

    final saved = <String, Tree<Json>>{};
    final others = <Tree<Json>>[];
    var othersBefore = 0;
    for (final child in node.children) {
      if (isSaved(child)) {
        saved[child.key] = child;
      } else {
        others.add(child);
        othersBefore += saved.isEmpty ? 1 : 0;
      }
    }

    for (final child in entry['nodes'] as List<Json>) {
      final key = child['key'] as String;
      final kept = saved.remove(key);
      if (kept != null) {
        entries.add((kept, child));
        plan.kept.add(this.plan(kept, child));
      } else {
        _throwWhenTaken(key, others);
        plan.added.add(_build(child));
      }
      plan.order.add(kept ?? plan.added.last);
    }

    plan.gone
      ..addAll(saved.values)
      ..forEach(_throwWhenReadOnly);
    plan.order
      ..insertAll(0, others.take(othersBefore))
      ..addAll(others.skip(othersBefore));
    return plan;
  }

  // ...........................................................................
  /// Builds the node of an [entry] with all nodes below it
  Tree<Json> _build(Json entry) {
    final key = entry['key'] as String;
    final values = entry['values'] as Json;
    final children = [
      for (final child in entry['nodes'] as List<Json>) _build(child),
    ];

    final node = create(key, values, children);
    if (node.key != key) {
      throw StateError('"$key" was asked for, but "${node.key}" was built');
    }
    _throwWhenReadOnly(node);
    node.originalKey = key;

    // A builder can forget them
    node.addChildren(children.where((child) => child.parent != node).toList());
    for (final (i, child) in children.indexed) {
      final childKey = (entry['nodes'] as List<Json>)[i]['key'];
      if (child.key != childKey) {
        throw StateError('"$key" was built with two nodes "$childKey"');
      }
    }
    writeValues(node, within, values);
    entries.add((node, entry));
    return node;
  }

  // ...........................................................................
  static void _throwWhenReadOnly(Tree<Json> node) {
    if (node.isReadOnly) {
      throw StateError('"${node.path}" is read only');
    }
  }

  // ...........................................................................
  /// The tree would rename both nodes without a word
  static void _throwWhenTaken(String key, List<Tree<Json>> others) {
    for (final other in others) {
      if (other.key == key || other.originalKey == key) {
        throw StateError(
          'The document has a node "$key", but "${other.path}", '
          'which is not saved, has that key',
        );
      }
    }
  }

  // ######################
  // Run: all or nothing
  // ######################

  // ...........................................................................
  void run(_Plan plan) {
    try {
      _run(plan);
    } catch (_) {
      for (final undo in _undo.reversed) {
        undo();
      }
      rethrow;
    }
  }

  // ...........................................................................
  void _run(_Plan plan) {
    final node = plan.node;
    if (plan.values case final values?) {
      _exchangeValues(node, values);
    }
    plan.kept.forEach(_run);
    [...plan.kept.map((e) => e.node), ...plan.gone].forEach(_fixKey);
    _add(node, plan.added);
    plan.gone.forEach(_remove);
    _sort(node, plan.order);
  }

  // ...........................................................................
  void _exchangeValues(Tree<Json> node, Json values) {
    final hadValues = node.getOrNull<Json>('./#$within') != null;
    final before = readValues(node, within);
    _undo.add(
      () => _evenIfReadOnly(
        node,
        () => hadValues
            ? writeValues(node, within, before)
            : node.remove('./#$within'),
      ),
    );
    writeValues(node, within, values);
  }

  // ...........................................................................
  /// The tree numbers siblings that were given the same key, by their order.
  /// It would do so again and exchange their keys when they are sorted.
  void _fixKey(Tree<Json> node) {
    final before = node.originalKey;
    _undo.add(() => node.originalKey = before);
    node.originalKey = node.key;
  }

  // ...........................................................................
  void _add(Tree<Json> parent, List<Tree<Json>> children) {
    if (children.isEmpty) {
      return;
    }
    _undo.add(() {
      for (final child in children) {
        _evenIfReadOnly(child, () => child.parent = null);
      }
    });
    parent.addChildren(children);
  }

  // ...........................................................................
  void _remove(Tree<Json> child) {
    // A listener can have removed it already
    if (child.parent case final parent?) {
      final index = _indexOf(child, parent);
      _undo.add(() => _insert(parent, index, child));
      child.parent = null;
    }
  }

  // ...........................................................................
  /// Moves the children that stand at the wrong place only, because each move
  /// looks at all siblings
  void _sort(Tree<Json> parent, List<Tree<Json>> order) {
    var index = 0;
    for (final child in order) {
      if (!identical(child.parent, parent)) {
        continue; // A listener has taken it away
      }
      if (!identical(parent.children.elementAt(index), child)) {
        final before = _indexOf(child, parent, start: index);
        _undo.add(() => _insert(parent, before, child));
        parent.insertChild(index, child);
      }
      index++;
    }
  }

  // ...........................................................................
  static int _indexOf(Tree<Json> child, Tree<Json> parent, {int start = 0}) {
    var index = start;
    while (!identical(parent.children.elementAt(index), child)) {
      index++;
    }
    return index;
  }

  // ...........................................................................
  static void _insert(Tree<Json> parent, int index, Tree<Json> child) {
    // A listener can have removed siblings meanwhile
    final others = parent.children.where((e) => !identical(e, child)).length;
    _evenIfReadOnly(
      child,
      () => parent.insertChild(index < others ? index : others, child),
    );
  }

  // ...........................................................................
  /// What was done is taken back also when a listener has locked the node
  static void _evenIfReadOnly(Tree<Json> node, void Function() action) {
    final isReadOnly = node.isReadOnly;
    node.isReadOnly = false;
    action();
    node.isReadOnly = isReadOnly;
  }
}

// .............................................................................
/// Tells if [a] and [b] give the same JSON text. `deeplEquals` would not do:
/// it takes 1 for 1.0 and ignores the order of the keys.
bool _isSame(Object? a, Object? b) => switch ((a, b)) {
  (final Map<Object?, Object?> a, final Map<Object?, Object?> b) =>
    _isSame([...a.keys], [...b.keys]) && _isSame([...a.values], [...b.values]),
  (final List<Object?> a, final List<Object?> b) =>
    a.length == b.length &&
        a.indexed.every((element) => _isSame(element.$2, b[element.$1])),
  (final num a, final num b) => a == b && (a is int) == (b is int),
  _ => a == b,
};
