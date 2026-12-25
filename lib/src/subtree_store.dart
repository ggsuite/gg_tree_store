// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'dart:async';
import 'dart:convert';

import 'package:gg_json/gg_json.dart';
import 'package:gg_tree/gg_tree.dart';

import 'node_values.dart';
import 'subtree_document.dart';
import 'subtree_exchange.dart';
import 'tree_storage.dart';
import 'tree_store.dart';

// #############################################################################
/// Leads the content of a document from one format version to the next.
///
/// It is a pure function: it returns the new content and has no other effect.
/// - [document] The `values` and `nodes` in the format of the version before
/// - [source] Further data the host provides for the document
typedef SubtreeStoreStep = Json Function(Json document, Json source);

// #############################################################################
/// Saves a tree node with the nodes below it as a JSON document.
///
/// ```json
/// {
///   "version": 1,
///   "values": {"label": "Border"},
///   "nodes": [{"key": "roses", "values": {"height": 40}, "nodes": []}]
/// }
/// ```
///
/// The keys, the order and the values of the nodes are saved, also of those
/// that are added, moved, renamed or removed later. Of every node only what
/// lies below one key is saved. The key of the node itself is not part of the
/// document.
class SubtreeStore {
  // ...........................................................................
  /// Loads [document] into [node] and saves what changes from then on
  /// - [node] The node the document is about
  /// - [storage] Where the documents are kept
  /// - [document] The name of the first document, see [load]
  /// - [create] Builds the nodes a document has and the tree has not
  /// - [within] The key of the node data the values of each node are kept
  ///   below. It can be a path such as `saved/plant`.
  /// - [isSaved] Tells if a node below [node] is part of the document. One it
  ///   refuses is left out with all below it, and loading leaves it alone. Its
  ///   answer must not change as long as the node is in the tree.
  /// - [steps] Lead older documents to the current format. The first step
  ///   leads from nothing to version 1, the second one from 1 to 2, and so on.
  ///   So their number is the current version. Without steps it is 1.
  /// - [source] Provides the data the steps of a document get. It is called
  ///   only when a document is converted.
  /// - [delay] How long the first change that is not saved waits until it is
  ///   written. Further changes are written with it and do not move it.
  /// - [missing] What to do when a document is not in the storage
  SubtreeStore({
    required this.node,
    required this.storage,
    required String document,
    required this.create,
    this.within = 'values',
    this.isSaved,
    this.steps = const [],
    this.source,
    this.delay = Duration.zero,
    this.missing = MissingDocument.empty,
  }) {
    // Other listeners can change the tree while the document is loaded
    node.addListener(_onChange);
    try {
      _open(document);
    } catch (_) {
      node.removeListener(_onChange);
      _cancel();
      rethrow;
    }
  }

  /// The node the document is about
  final Tree<Json> node;

  /// Where the documents are kept
  final TreeStorage storage;

  /// Builds the nodes a document has and the tree has not
  final TreeNodeBuilder create;

  /// The key of the node data the values of each node are kept below
  final String within;

  /// Tells if a node below [node] is part of the document
  final bool Function(Tree<Json> node)? isSaved;

  /// Lead older documents to the current format
  final List<SubtreeStoreStep> steps;

  /// Provides the data the steps of a document get
  final Json Function(String document)? source;

  /// How long a change waits until it is written, at most
  final Duration delay;

  /// What happens when a document is not in the storage
  final MissingDocument missing;

  /// The name of the document the node holds
  String get document => _current!.name;

  /// The version this store writes, except for documents that are newer
  int get version => steps.isEmpty ? 1 : steps.length;

  // ...........................................................................
  /// Exchanges the document: saves the one the tree holds, then replaces
  /// values and nodes by those of [document].
  ///
  /// - A node whose key [document] has at the same parent stays the same
  ///   object. The others are built with [create] or removed. New ones come
  ///   before old ones go.
  /// - Loading does not save. Only a document that was converted by the steps
  ///   is written at once
  /// - A newer document is not converted. It keeps its version and what is
  ///   unknown in it, in an entry as long as its node lives
  /// - Throws a [FormatException] when [document] is damaged
  /// - A missing document is handled as [missing] says
  /// - Throws a [StateError] when a listener calls it while a document is
  ///   being exchanged
  /// - When something throws, tree and store stay as they were
  void load(String document) {
    save();
    _open(document);
  }

  // ...........................................................................
  /// Writes what has changed, without waiting for the end of the turn or of
  /// the [delay].
  ///
  /// When a listener calls it while a document is being exchanged, it is done
  /// after that, so that no half document is written.
  void save() {
    _cancel();
    if (_isExchanging) {
      _timer = Timer(Duration.zero, save);
      return;
    }

    final current = _current!;
    final text = current.encode(_content);
    if (text != current.text) {
      storage.write(current.name, text);
      current.text = text;
    }
  }

  // ...........................................................................
  /// Reads the document again, e.g. after somebody else has written it.
  ///
  /// What was not saved yet is dropped, so that it does not overwrite what is
  /// in the storage now.
  void reload() => _open(document);

  // ...........................................................................
  /// Saves what has changed and stops listening to the tree. The store must
  /// not be used afterwards.
  void dispose() {
    node.removeListener(_onChange);
    save();
  }

  // ######################
  // Private
  // ######################

  SubtreeDocument? _current;
  Timer? _timer;
  bool _isExchanging = false;

  /// What is unknown in the entry of a node
  final Expando<Json> _unknown = Expando();

  // ...........................................................................
  void _cancel() {
    _timer?.cancel();
    _timer = null;
  }

  // ...........................................................................
  void _saveLater() => _timer ??= Timer(delay, save);

  // ...........................................................................
  void _onChange(TreeChange<Json> change) {
    if (_isOfInterest(change)) {
      _saveLater();
    }
  }

  // ...........................................................................
  bool _isOfInterest(TreeChange<Json> change) => switch (change) {
    TreeDataChange() => change.touches(within) && _isPart(change.node),

    // The key and the place of the node itself are not saved
    _ when identical(change.node, node) => false,

    // A removed node cannot be asked any more
    TreeRemoveChange() => _isPart(change.parent),
    _ => _isPart(change.node),
  };

  // ...........................................................................
  /// Tells if [changed] is the node or a saved one below it
  bool _isPart(Tree<Json> changed) {
    final isSaved = this.isSaved;
    if (isSaved == null) {
      return true;
    }
    for (
      Tree<Json>? part = changed;
      part != null && !identical(part, node);
      part = part.parent
    ) {
      if (!isSaved(part)) {
        return false;
      }
    }
    return true;
  }

  // ...........................................................................
  /// The rule of the tree for the keys of new nodes
  bool _isValidKey(String key) =>
      node.isValidJsonKey(key) &&
      !(node.isValidJsonKey == isValidJsonKey && key.startsWith('_'));

  // ...........................................................................
  Json get _content => {
    'values': readValues(node, within),
    'nodes': _entriesBelow(node),
  };

  // ...........................................................................
  List<Json> _entriesBelow(Tree<Json> parent) => [
    for (final child in parent.children)
      if (isSaved?.call(child) ?? true) _entryOf(child),
  ];

  // ...........................................................................
  Json _entryOf(Tree<Json> child) {
    if (!_isValidKey(child.key)) {
      throw StateError(
        '"${child.path}" is not saved: no new node could have its key, '
        'so the document could not be loaded again',
      );
    }
    return {
      'key': child.key,
      'values': readValues(child, within),
      'nodes': _entriesBelow(child),
      ...?_unknown[child],
    };
  }

  // ...........................................................................
  void _open(String name) {
    if (_isExchanging) {
      throw StateError('"$name" cannot be loaded: "$document" is being loaded');
    }
    final (next, content) = _read(name);
    final previous = _current;
    final wasWaiting = _timer != null;

    // The listeners of the tree are called while it is changed. They must
    // find the new document already, and what they change must be saved.
    _current = next;
    _cancel();
    if (content == null) {
      return;
    }

    _isExchanging = true;
    try {
      final entries = exchangeSubtree(
        node: node,
        content: content,
        create: create,
        within: within,
        isSaved: isSaved,
      );
      for (final (node, entry) in entries) {
        _unknown[node] = SubtreeDocument.unknownOf(entry);
      }
    } catch (_) {
      _current = previous;
      if (wasWaiting) {
        _saveLater();
      }
      rethrow;
    } finally {
      _isExchanging = false;
    }
  }

  // ...........................................................................
  /// Reads a document and leads it to the current format. The content is null
  /// when the tree keeps what it has.
  (SubtreeDocument, Json?) _read(String name) {
    final text = storage.read(name);
    if (text == null) {
      return _readMissing(name);
    }

    final (stored, content) = SubtreeDocument.parse(name, text, _isValidKey);
    return stored.version >= version
        ? (stored, content)
        : _convert(name, content, stored: stored);
  }

  // ...........................................................................
  (SubtreeDocument, Json?) _readMissing(String name) {
    switch (missing) {
      case MissingDocument.fail:
        throw StateError('Document "$name" is missing');

      case MissingDocument.keep:
        final (kept, _) = _parse(name, _content);
        storage.write(name, kept.text);
        return (kept, null);

      case MissingDocument.empty:
        final empty = <String, dynamic>{
          'values': <String, dynamic>{},
          'nodes': <Json>[],
        };
        return steps.isEmpty ? _parse(name, empty) : _convert(name, empty);
    }
  }

  // ...........................................................................
  /// Applies the steps a document lacks and writes it
  (SubtreeDocument, Json) _convert(
    String name,
    Json content, {
    SubtreeDocument? stored,
  }) {
    final data = source?.call(name) ?? {};
    final converted = steps
        .skip(stored?.version ?? 0)
        .fold(content, (content, step) => step(content, data));

    // Parsed again, so that the tree shares nothing with the source
    final result = _parse(name, converted, stored: stored);
    storage.write(name, result.$1.text);
    return result;
  }

  // ...........................................................................
  /// Returns the document of the current version with [content]
  (SubtreeDocument, Json) _parse(
    String name,
    Json content, {
    SubtreeDocument? stored,
  }) {
    final frame = {
      'version': version,
      'values': content['values'],
      'nodes': content['nodes'],
    };
    final text = stored?.encode(frame) ?? jsonEncode(frame);
    return SubtreeDocument.parse(name, text, _isValidKey);
  }
}
