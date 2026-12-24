// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'package:gg_tree_store/gg_tree_store.dart';
import 'package:test/test.dart';

void main() {
  group('MemoryTreeStorage', () {
    test('returns what was written last', () {
      final storage = MemoryTreeStorage({'a': '1'});
      expect(storage.read('a'), '1');
      expect(storage.read('b'), isNull);

      storage
        ..write('a', '2')
        ..write('b', '3');
      expect(storage.texts, {'a': '2', 'b': '3'});
    });

    test('does not change the texts it was created with', () {
      final texts = {'a': '1'};
      MemoryTreeStorage(texts).write('a', '2');
      expect(texts, {'a': '1'});
    });
  });
}
