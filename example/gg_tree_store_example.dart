#!/usr/bin/env dart

// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

// ignore_for_file: avoid_print

import 'package:gg_json/gg_json.dart';
import 'package:gg_tree/gg_tree.dart';
import 'package:gg_tree_store/gg_tree_store.dart';

void main() {
  _saveValues();
  _saveNodes();
}

// .............................................................................
/// Saves the values of one node
void _saveValues() {
  final storage = MemoryTreeStorage({
    'bed/roses': '{"version": 1, "values": {"height": 40}}',
  });
  final bed = Tree<Json>(key: 'bed', data: {});

  final store = TreeStore(
    node: bed,
    storage: storage,
    document: 'bed/roses',
    steps: [
      // From nothing to version 1
      (values, source) => {'height': source['height']},
      // From version 1 to 2: the height is kept in millimeters
      (values, source) => {'height': (values['height'] as int) * 10},
    ],
    source: (document) => {'height': 15},
  );
  print('Roses: ${bed.data['values']}');

  // Is saved at the end of the turn, or before the document is exchanged
  bed.set('./#values/height', 600);
  store.load('bed/tulips');
  print('Tulips: ${bed.data['values']}');

  store.dispose();
  storage.texts.forEach((document, text) => print('$document: $text'));
}

// .............................................................................
/// Saves a node with the nodes below it
void _saveNodes() {
  final storage = MemoryTreeStorage({
    'border': '''
      {
        "version": 1,
        "values": {},
        "nodes": [{"key": "roses", "values": {"height": 40}}]
      }''',
  });
  final bed = Tree<Json>(key: 'bed', data: {});

  final store = SubtreeStore(
    node: bed,
    storage: storage,
    document: 'border',
    create: (key, values, children) =>
        Tree<Json>(key: key, data: {}, children: children),
    delay: const Duration(milliseconds: 300),
  );
  print('Border: ${bed.ls()}');

  // Nodes are saved like values: what is added, moved, renamed or removed
  final tulips = Tree<Json>(key: 'tulips', data: {});
  bed.insertChild(0, tulips);
  tulips.set('./#values/height', 20, extend: true);
  store.dispose();

  for (final document in storage.documents()) {
    print('$document: ${storage.read(document)}');
  }
}
