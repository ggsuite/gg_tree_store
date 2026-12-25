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
import 'tree_storage.dart';

// #############################################################################
/// What a store does when its document is not in the storage
enum MissingDocument {
  /// It starts without values. All steps are applied.
  empty,

  /// It keeps what the node holds, and writes that at once. No step is
  /// applied: what the host has built has the current format.
  keep,

  /// It throws a [StateError] that names the document
  fail,
}

// #############################################################################
/// Leads the values of a document from one format version to the next.
///
/// It is a pure function: it returns the new values and has no other effect.
/// - [values] The values in the format of the version before
/// - [source] Further data the host provides for the document
typedef TreeStoreStep = Json Function(Json values, Json source);

// #############################################################################
/// Saves the values of one tree node as a JSON document.
///
/// ```json
/// {"version": 1, "values": {"height": 40}}
/// ```
///
/// Only what lies below one key of the node itself is saved. Its children and
/// its other data are not part of the document.
class TreeStore {
  // ...........................................................................
  /// Loads [document] into [node] and saves what changes from then on
  /// - [node] The node that holds the values
  /// - [storage] Where the documents are kept
  /// - [document] The name of the first document, see [load]
  /// - [within] The key of the node data the values are kept below. It can
  ///   be a path such as `saved/plant`.
  /// - [steps] Lead older documents to the current format. The first step
  ///   leads from nothing to version 1, the second one from 1 to 2, and so on.
  ///   So their number is the current version. Without steps it is 1.
  /// - [source] Provides the data the steps of a document get. It is called
  ///   only when a document is converted.
  /// - [delay] How long the first change that is not saved waits until it is
  ///   written. Further changes are written with it and do not move it.
  /// - [missing] What to do when a document is not in the storage
  TreeStore({
    required this.node,
    required this.storage,
    required String document,
    this.within = 'values',
    this.steps = const [],
    this.source,
    this.delay = Duration.zero,
    this.missing = MissingDocument.empty,
  }) {
    _open(document);
    node.addListener(_onChange);
  }

  /// The node that holds the values
  final Tree<Json> node;

  /// Where the documents are kept
  final TreeStorage storage;

  /// The key of the node data the values are kept below
  final String within;

  /// Lead older documents to the current format
  final List<TreeStoreStep> steps;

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
  /// Exchanges the document: saves the one the node holds, then replaces the
  /// values as a whole by those of [document].
  ///
  /// - A value [document] does not have is gone
  /// - Loading does not save. Only a document that was converted by the steps
  ///   is written at once
  /// - A newer document is not converted. It keeps its version and what is
  ///   unknown in it
  /// - Throws a [FormatException] when [document] is damaged
  /// - A missing document is handled as [missing] says
  /// - When something throws, the node keeps its values and its document
  void load(String document) {
    save();
    _open(document);
  }

  // ...........................................................................
  /// Writes what has changed, without waiting for the end of the turn or of
  /// the [delay]
  void save() {
    _cancel();
    final current = _current!;
    final text = current.encode(_values);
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
  /// Saves what has changed and stops listening to the node. The store must
  /// not be used afterwards.
  void dispose() {
    node.removeListener(_onChange);
    save();
  }

  // ######################
  // Private
  // ######################

  _Document? _current;
  Timer? _timer;

  Json get _values => readValues(node, within);

  // ...........................................................................
  void _cancel() {
    _timer?.cancel();
    _timer = null;
  }

  // ...........................................................................
  /// A microtask would not do: changes that follow each other in microtasks
  /// belong to the same turn.
  void _onChange(TreeChange<Json> change) {
    final isOfInterest =
        identical(change.node, node) &&
        change is TreeDataChange<Json> &&
        change.touches(within);
    if (isOfInterest) {
      _timer ??= Timer(delay, save);
    }
  }

  // ...........................................................................
  void _open(String name) {
    final (next, values) = _read(name);

    // The listeners of the node are called while it is written. They must
    // find the new document already, and what they change must be saved.
    final previous = _current;
    _current = next;
    _cancel();
    try {
      if (values != null) {
        writeValues(node, within, values);
      }
    } catch (_) {
      _current = previous;
      rethrow;
    }
  }

  // ...........................................................................
  /// Reads a document and leads it to the current format. The values are null
  /// when the node keeps those it has.
  (_Document, Json?) _read(String name) {
    final text = storage.read(name);
    if (text == null && missing == MissingDocument.fail) {
      throw StateError('Document "$name" is missing');
    }
    if (text == null && missing == MissingDocument.keep) {
      final kept = jsonEncode({'version': version, 'values': _values});
      storage.write(name, kept);
      return (_Document.parse(name, kept).$1, null);
    }
    if (text == null && steps.isEmpty) {
      return _Document.parse(
        name,
        jsonEncode({'version': version, 'values': <String, dynamic>{}}),
      );
    }

    final (stored, values) = text == null
        ? (null, <String, dynamic>{})
        : _Document.parse(name, text);
    final from = stored?.version ?? 0;
    if (stored != null && from >= version) {
      return (stored, values);
    }

    final data = source?.call(name) ?? {};
    final converted = steps
        .skip(from)
        .fold(values, (values, step) => step(values, data));
    final newText = jsonEncode({
      ...?stored?.frame,
      'version': version,
      'values': converted,
    });

    // Parsed again, so that the node shares nothing with the source
    final result = _Document.parse(name, newText);
    storage.write(name, newText);
    return result;
  }
}

// #############################################################################
/// What is known about the document a node holds
class _Document {
  _Document(this.name, this.version, this.frame, this.text);

  // ...........................................................................
  /// Returns the document and its values
  static (_Document, Json) parse(String name, String text) {
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException catch (e) {
      throw FormatException('Document "$name" is no JSON: ${e.message}');
    }

    if (json is Json) {
      final version = json['version'];
      final values = json['values'];
      if (version is int && version > 0 && values is Json) {
        // Encoded again, so that another notation is not taken for a change
        final frame = {...json, 'values': null};
        return (_Document(name, version, frame, jsonEncode(json)), values);
      }
    }
    throw FormatException('Document "$name" has no version or no values');
  }

  /// The name the document has in the storage
  final String name;

  /// Its format version
  final int version;

  /// Everything but the values
  final Json frame;

  /// The text that was read or written last
  String text;

  // ...........................................................................
  /// Returns the text of the document with other [values]
  String encode(Json values) => jsonEncode({...frame, 'values': values});
}
