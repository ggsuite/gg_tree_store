// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'package:gg_tree_store/gg_tree_store.dart';
import 'package:test/test.dart' show expect, group, test;

void main() {
  group('GgTreeStore', () {
    test('greets with the greeting', () {
      expect(const GgTreeStore(greeting: 'Hi').greet('Ada'), 'Hi, Ada!');
    });

    test('example() greets with Hello', () {
      expect(GgTreeStore.example().greet('Ada'), 'Hello, Ada!');
      expect(GgTreeStore.example(greeting: 'Hey').greeting, 'Hey');
    });
  });
}
