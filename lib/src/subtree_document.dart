// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'dart:convert';

import 'package:gg_json/gg_json.dart';

// #############################################################################
/// The document of a node and the nodes below it.
///
/// ```json
/// {
///   "version": 1,
///   "values": {"label": "Border"},
///   "nodes": [{"key": "roses", "values": {"height": 40}, "nodes": []}]
/// }
/// ```
class SubtreeDocument {
  SubtreeDocument._(this.name, this.version, this._frame, this.text);

  // ...........................................................................
  /// Reads [text] and returns the document with its content: a map with the
  /// `values` of the node and the entries of the `nodes` below it.
  ///
  /// Missing `nodes`, and missing `values` of an entry, are taken for empty.
  /// Every entry returned has all three keys, and what is unknown behind them.
  /// - [name] The name the document has in the storage
  /// - [isValidKey] Tells if a node can have a key
  ///
  /// Throws a [FormatException] that names the document and the place when
  /// something is damaged.
  static (SubtreeDocument, Json content) parse(
    String name,
    String text,
    bool Function(String key) isValidKey,
  ) {
    final reader = _Reader(name, isValidKey);
    final json = reader.object(reader.decode(text), 'the document');
    final version = json['version'];
    if (version is! int || version < 1) {
      reader.fail('version', 'is no number from 1');
    }

    final content = <String, dynamic>{
      'values': reader.object(json['values'], 'values'),
      'nodes': reader.nodes(json, ''),
    };
    final frame = {..._topKeys, ...json, 'values': null, 'nodes': null};

    // Encoded again, so that another notation is not taken for a change
    final sameText = jsonEncode({...frame, ...content});
    return (SubtreeDocument._(name, version, frame, sameText), content);
  }

  // ...........................................................................
  /// Returns what the package does not know in an [entry] of `nodes`
  static Json unknownOf(Json entry) => {
    for (final MapEntry(:key, :value) in entry.entries)
      if (!_entryKeys.containsKey(key)) key: value,
  };

  /// The name the document has in the storage
  final String name;

  /// Its format version
  final int version;

  /// The text that was read or written last, as [encode] writes it
  String text;

  // ...........................................................................
  /// Returns the text of the document with another [content]
  String encode(Json content) => jsonEncode({..._frame, ...content});

  // ######################
  // Private
  // ######################

  /// Everything but the content, in the order it is written
  final Json _frame;

  static const Json _topKeys = {'version': null, 'values': null, 'nodes': null};
}

/// The keys of an entry, in the order they are written
const Json _entryKeys = {'key': null, 'values': null, 'nodes': null};

// #############################################################################
/// Reads the parts of a document and names the place of what is damaged
class _Reader {
  const _Reader(this.name, this.isValidKey);

  final String name;
  final bool Function(String key) isValidKey;

  // ...........................................................................
  Never fail(String place, String problem) =>
      throw FormatException('Document "$name" is damaged: $place $problem');

  // ...........................................................................
  Object? decode(String text) {
    try {
      return jsonDecode(text);
    } on FormatException catch (e) {
      throw FormatException('Document "$name" is no JSON: ${e.message}');
    }
  }

  // ...........................................................................
  Json object(Object? json, String place) =>
      json is Json ? json : fail(place, 'is no object');

  // ...........................................................................
  /// Returns the entries of [parent], which stands at [place]
  List<Json> nodes(Json parent, String place) {
    final nodes = parent.containsKey('nodes') ? parent['nodes'] : <Json>[];
    if (nodes is! List) {
      fail('${place}nodes', 'is no list');
    }
    final keys = <String>{};
    return [
      for (final (i, node) in nodes.indexed)
        _entry(node, '${place}nodes[$i]', keys),
    ];
  }

  // ...........................................................................
  Json _entry(Object? json, String place, Set<String> siblingKeys) {
    final entry = object(json, place);
    final key = entry['key'];
    if (key is! String || !isValidKey(key)) {
      fail(place, 'has no valid key');
    }
    if (!siblingKeys.add(key)) {
      fail(place, 'has the key "$key" of another node');
    }
    return {
      ..._entryKeys,
      ...entry,
      'values': entry.containsKey('values')
          ? object(entry['values'], '$place/values')
          : <String, dynamic>{},
      'nodes': nodes(entry, '$place/'),
    };
  }
}
