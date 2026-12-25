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

    group('lists its documents', () {
      final storage = MemoryTreeStorage({
        'bedding': '1',
        'bed/tulips': '2',
        'bed/roses': '3',
      });

      test('sorted', () {
        expect(storage, isA<TreeDirectory>());
        expect(storage.documents(), ['bed/roses', 'bed/tulips', 'bedding']);
      });

      test('that start with a prefix', () {
        expect(storage.documents(prefix: 'bed/'), ['bed/roses', 'bed/tulips']);
        expect(storage.documents(prefix: 'lawn/'), isEmpty);
      });
    });

    group('deletes', () {
      test('a document, also one that is missing', () {
        final storage = MemoryTreeStorage({'a': '1', 'b': '2'});
        storage
          ..delete('a')
          ..delete('a');
        expect(storage.read('a'), isNull);
        expect(storage.documents(), ['b']);
      });

      test('while the documents are walked', () {
        final storage = MemoryTreeStorage({'a': '1', 'b': '2'});
        storage.documents().forEach(storage.delete);
        expect(storage.texts, isEmpty);
      });
    });
  });
}
