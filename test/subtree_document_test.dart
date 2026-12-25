// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'package:gg_json/gg_json.dart';
import 'package:gg_tree_store/src/subtree_document.dart';
import 'package:test/test.dart';

void main() {
  (SubtreeDocument, Json) parse(String text) =>
      SubtreeDocument.parse('border', text, (key) => !key.startsWith('_'));

  const text =
      '{"version":2,"values":{"label":"Border"},"nodes":['
      '{"key":"roses","values":{"height":40},"nodes":['
      '{"key":"bud","values":{},"nodes":[]}]},'
      '{"key":"tulips","values":{},"nodes":[]}]}';

  group('SubtreeDocument', () {
    test('reads and writes the same text', () {
      final (document, content) = parse(text);
      expect(document.name, 'border');
      expect(document.version, 2);
      expect(document.text, text);
      expect(document.encode(content), text);
      expect(content.keys, ['values', 'nodes']);
      expect(
        document.encode({'values': <String, dynamic>{}, 'nodes': <Json>[]}),
        '{"version":2,"values":{},"nodes":[]}',
      );
    });

    test('gives another notation and another order the same text', () {
      final (document, _) = parse('''
        {
          "nodes": [
            {"nodes": [{"key": "bud"}], "values": {"height": 40},
             "key": "roses"},
            {"values": {}, "key": "tulips"}
          ],
          "values": {"label": "Border"},
          "version": 2
        }''');
      expect(document.text, text);
    });

    test('takes missing nodes and values of an entry for empty', () {
      final (document, content) = parse('{"version":1,"values":{}}');
      expect(content['nodes'], isEmpty);
      expect(document.text, '{"version":1,"values":{},"nodes":[]}');
    });

    test('keeps what is unknown behind what is known', () {
      final (document, content) = parse(
        '{"by":"me","version":1,"values":{},'
        '"nodes":[{"new":[1],"key":"roses"}]}',
      );
      expect(
        document.text,
        '{"version":1,"values":{},'
        '"nodes":[{"key":"roses","values":{},"nodes":[],"new":[1]}],'
        '"by":"me"}',
      );
      final entry = (content['nodes'] as List<Json>).single;
      expect(SubtreeDocument.unknownOf(entry), {
        'new': [1],
      });
    });

    group('names the place of what is damaged:', () {
      void expectDamaged(String text, String message) => expect(
        () => parse(text),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            startsWith('Document "border" $message'),
          ),
        ),
        reason: text,
      );

      test('at the top', () {
        const isDamaged = 'is damaged:';
        for (final (text, message) in [
          ('no json', 'is no JSON'),
          ('[]', '$isDamaged the document is no object'),
          ('{"values":{}}', '$isDamaged version is no number from 1'),
          ('{"version":0,"values":{}}', '$isDamaged version is'),
          ('{"version":1.5,"values":{}}', '$isDamaged version is'),
          ('{"version":"1","values":{}}', '$isDamaged version is'),
          ('{"version":1}', '$isDamaged values is no object'),
          ('{"version":1,"values":[]}', '$isDamaged values is no object'),
        ]) {
          expectDamaged(text, message);
        }
      });

      test('in the nodes, at the top and below', () {
        for (final (nodes, place, problem) in [
          ('null', 'nodes', 'is no list'),
          ('{}', 'nodes', 'is no list'),
          ('[1]', 'nodes[0]', 'is no object'),
          ('[{}]', 'nodes[0]', 'has no valid key'),
          ('[{"key":1}]', 'nodes[0]', 'has no valid key'),
          ('[{"key":"_a"}]', 'nodes[0]', 'has no valid key'),
          (
            '[{"key":"a"},{"key":"b"},{"key":"a"}]',
            'nodes[2]',
            'has the key "a" of another node',
          ),
          ('[{"key":"a","values":null}]', 'nodes[0]/values', 'is no object'),
          ('[{"key":"a","nodes":1}]', 'nodes[0]/nodes', 'is no list'),
        ]) {
          expectDamaged(
            '{"version":1,"values":{},"nodes":$nodes}',
            'is damaged: $place $problem',
          );
          expectDamaged(
            '{"version":1,"values":{},"nodes":[{"key":"x"},{"key":"y",'
                '"nodes":[{"key":"z","nodes":$nodes}]}]}',
            'is damaged: nodes[1]/nodes[0]/$place $problem',
          );
        }
      });
    });
  });
}
