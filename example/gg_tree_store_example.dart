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
