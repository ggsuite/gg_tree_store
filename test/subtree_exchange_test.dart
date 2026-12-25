// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'package:gg_json/gg_json.dart';
import 'package:gg_tree/gg_tree.dart';
import 'package:gg_tree_store/src/subtree_exchange.dart';
import 'package:test/test.dart';

/// Returns the entry of a node
Json entry(String key, {Json? values, List<Json> nodes = const []}) => {
  'key': key,
  'values': values ?? <String, dynamic>{},
  'nodes': nodes,
};

void main() {
  late Tree<Json> bed;
  late List<TreeChange<Json>> changes;

  Tree<Json> build(String key, Json values, List<Tree<Json>> children) =>
      Tree<Json>(key: key, data: {'label': 'new'}, children: children);

  Tree<Json> plant(
    String key, {
    int height = 1,
    bool isSaved = true,
    List<Tree<Json>> children = const [],
  }) => Tree<Json>(
    key: key,
    data: {
      'isSaved': isSaved,
      'values': <String, dynamic>{'height': height},
    },
    children: children,
  );

  List<(Tree<Json>, Json)> exchange(
    List<Json> nodes, {
    Json? values,
    TreeNodeBuilder? create,
    String within = 'values',
  }) => exchangeSubtree(
    node: bed,
    content: {'values': values ?? <String, dynamic>{}, 'nodes': nodes},
    create: create ?? build,
    within: within,
    isSaved: (node) => node.data['isSaved'] != false,
  );

  Json one(String key, [int height = 1]) =>
      entry(key, values: {'height': height});

  List<String> keys([Tree<Json>? node]) => [
    for (final child in (node ?? bed).children) child.key,
  ];

  /// Everything there is to know about the tree, with the objects themselves
  List<Object?> snapshot() => [
    for (final node in bed.lsNodes()) ...[
      identityHashCode(node),
      node.path,
      node.originalKey,
      node.data.deepCopy(),
    ],
  ];

  void fill(List<Tree<Json>> children) {
    bed = Tree<Json>(
      key: 'bed',
      data: {'label': 'Bed', 'values': <String, dynamic>{}},
      children: children,
    );
    changes = [];
    bed.addListener(changes.add);
  }

  setUp(
    () => fill([
      plant('roses', children: [plant('bud'), plant('leaf')]),
      plant('tulips'),
      plant('lilies'),
    ]),
  );

  group('exchangeSubtree', () {
    test('keeps, builds, removes and sorts nodes', () {
      final roses = bed.childByKey('roses')!;
      final bud = roses.childByKey('bud')!;
      final lilies = bed.childByKey('lilies')!;

      final entries = exchange([
        one('lilies', 5),
        entry('asters', values: {'height': 6}, nodes: [one('stem', 7)]),
        entry('roses', nodes: [one('thorn'), one('bud', 8)]),
      ]);

      expect(keys(), ['lilies', 'asters', 'roses']);
      expect(keys(roses), ['thorn', 'bud']);
      expect(bed.childByKey('lilies'), same(lilies));
      expect(bed.childByKey('roses'), same(roses));
      expect(roses.childByKey('bud'), same(bud));
      expect(lilies.data['values'], {'height': 5});
      expect(roses.data['values'], isEmpty);
      expect(bud.data['values'], {'height': 8});
      expect(bed.childByPath('asters/stem').data, {
        'label': 'new',
        'values': {'height': 7},
      });
      expect(
        [for (final (node, entry) in entries) (node.key, entry['key'])],
        unorderedEquals([
          for (final key in [
            'lilies',
            'asters',
            'stem',
            'roses',
            'thorn',
            'bud',
          ])
            (key, key),
        ]),
      );
    });

    test('adds the new children of a parent before the old ones go', () {
      exchange([one('asters'), one('daisies')]);
      expect(
        [
          for (final change in changes)
            if (change is TreeAddChange || change is TreeRemoveChange)
              change.runtimeType,
        ],
        [
          TreeAddChange<Json>,
          TreeAddChange<Json>,
          TreeRemoveChange<Json>,
          TreeRemoveChange<Json>,
          TreeRemoveChange<Json>,
        ],
      );
    });

    test('reports nothing when nothing differs', () {
      exchange([
        entry('roses', values: {'height': 1}, nodes: [one('bud'), one('leaf')]),
        one('tulips'),
        one('lilies'),
      ]);
      expect(changes, isEmpty);
    });

    test('tells 1 from 1.0 and one order of values from another', () {
      fill([]);
      Json values(num a) => {
        'a': a,
        'list': [
          1,
          {'b': true},
        ],
      };
      exchange([], values: values(1));
      changes.clear();
      exchange([], values: values(1));
      expect(changes, isEmpty);

      exchange([], values: values(1.0));
      expect(bed.data['values'], containsPair('a', isA<double>()));
      expect(changes, hasLength(1));

      exchange([], values: {'list': values(1)['list'], 'a': 1.0});
      expect((bed.data['values'] as Json).keys, ['list', 'a']);
      expect(changes, hasLength(2));
    });

    group('children that are not saved', () {
      late Tree<Json> corner;
      setUp(() {
        corner = plant('corner', isSaved: false, children: [plant('stone')]);
      });

      test('keep their order around the others', () {
        fill([
          plant('gate', isSaved: false),
          plant('roses'),
          corner,
          plant('tulips'),
        ]);
        exchange([one('asters'), one('tulips'), one('roses')]);
        expect(keys(), ['gate', 'asters', 'tulips', 'roses', 'corner']);
        expect(keys(corner), ['stone']);
      });

      test('stay when the document has no nodes', () {
        fill([plant('roses'), corner]);
        exchange([]);
        expect(keys(), ['corner']);
        expect(corner.childByKey('stone')!.data['values'], {'height': 1});
        exchange([one('roses')]);
        expect(keys(), ['corner', 'roses']);
      });

      test('must not hold a key of the document', () {
        fill([plant('roses'), corner]);
        final before = snapshot();
        expect(
          () => exchange([one('asters'), one('corner')]),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              contains('"/corner"'),
            ),
          ),
        );
        expect(snapshot(), before);
        expect(changes, isEmpty);
      });
    });

    group('siblings the tree has numbered', () {
      setUp(() {
        fill([plant('rose', height: 0), plant('rose', height: 1)]);
        expect(keys(), ['rose0', 'rose1']);
      });

      test('keep their keys when they are sorted', () {
        final [first, second] = [...bed.children];
        exchange([one('rose1', 1), one('rose0', 0)]);
        expect(keys(), ['rose1', 'rose0']);
        expect([...bed.children], [same(second), same(first)]);
        expect(changes.whereType<TreeKeyChange<Json>>(), isEmpty);
      });

      test('do not rename a new node with the key they were given', () {
        exchange([one('rose')]);
        expect(keys(), ['rose']);
      });
    });

    group('create', () {
      test('can return a node with typed values', () {
        exchange(
          [one('asters', 9)],
          create: (key, _, children) => Tree<Json>(
            key: key,
            data: {
              'values': {'height': 1},
            },
            children: children,
          ),
        );
        expect(bed.get<int>('./asters#values/height'), 9);
      });

      test('can forget the children', () {
        exchange([
          entry('asters', nodes: [one('stem')]),
        ], create: (key, _, _) => Tree<Json>(key: key, data: {}));
        expect(keys(bed.childByKey('asters')), ['stem']);
      });

      test('gets the values to choose from', () {
        final heights = <Object?>[];
        exchange(
          [one('asters', 9)],
          create: (key, values, children) {
            heights.add(values['height']);
            return build(key, values, children);
          },
        );
        expect(heights, [9]);
      });

      test('changes nothing when it throws or returns a wrong node', () {
        final before = snapshot();
        for (final create in <TreeNodeBuilder>[
          (key, values, children) => key == 'c'
              ? throw StateError('no c')
              : build(key, values, children),
          (key, values, children) => build('${key}x', values, children),
          (key, values, children) =>
              build(key, values, children)..isReadOnly = true,
          (key, values, children) => build(key, values, [
            ...children,
            Tree<Json>(key: 'stem', data: {}),
          ]),
        ]) {
          expect(
            () => exchange([
              one('a'),
              entry('b', nodes: [one('stem')]),
              one('c'),
            ], create: create),
            throwsStateError,
          );
          expect(snapshot(), before);
          expect(changes, isEmpty);
        }
      });
    });

    group('leaves everything as it was', () {
      test('when a node to be changed or removed is read only', () {
        for (final path in ['roses', 'roses/bud', 'tulips']) {
          final node = bed.childByPath(path)..isReadOnly = true;
          final before = snapshot();
          expect(
            () => exchange(
              [
                one('asters'),
                entry('roses', nodes: [one('bud', 2)]),
              ],
              values: {'a': 1},
            ),
            throwsStateError,
          );
          expect(snapshot(), before);
          expect(changes, isEmpty);
          node.isReadOnly = false;
        }
      });

      test('when something throws after much has changed', () {
        // Moving a node that is read only is refused at the very end
        fill([
          plant('rose'),
          plant('rose'),
          plant('gone', children: [plant('stem')]),
          plant('tulips', children: [plant('bud'), plant('leaf')]),
        ]);
        bed.childByKey('rose1')!.isReadOnly = true;
        bed.childByKey('tulips')!.data.remove('values');
        final before = snapshot();

        expect(
          () => exchange(
            [
              one('tulips', 3)
                ..['nodes'] = [one('leaf', 4), one('thorn'), one('bud')],
              one('asters'),
              one('rose1'),
              one('rose0', 2),
            ],
            values: {'a': 1},
          ),
          throwsException,
        );
        expect(changes, isNotEmpty);
        expect(snapshot(), before);
        expect(bed.childByKey('rose1')!.isReadOnly, isTrue);
      });

      test('when a listener has locked and removed nodes meanwhile', () {
        final roses = bed.childByKey('roses')!;
        final tulips = bed.childByKey('tulips')!;
        bed.addListener((change) {
          if (change is TreeAddChange<Json>) {
            roses.isReadOnly = true;
            tulips.isReadOnly = true;
            bed.childByKey('lilies')?.parent = null;
          }
        });
        expect(
          () => exchange([one('asters'), one('tulips'), one('roses', 5)]),
          throwsException,
        );
        expect(keys(), ['roses', 'tulips']);
        expect(bed.children.first, same(roses));
        expect(bed.children.last, same(tulips));
        expect(roses.data['values'], {'height': 1});
        expect(keys(roses), ['bud', 'leaf']);
        expect(roses.isReadOnly, isTrue);
      });
    });

    group('a listener', () {
      test('can change values meanwhile', () {
        bed.addListener((_) {
          if (bed.getOrNull<int>('./roses#values/height') == 5) {
            bed.set('./roses#values/height', 6);
          }
        });
        exchange([one('roses', 5), one('asters')]);
        expect(bed.get<int>('./roses#values/height'), 6);
        expect(keys(), ['roses', 'asters']);
      });

      test('can take nodes away meanwhile', () {
        bed.addListener((change) {
          if (change is TreeAddChange<Json>) {
            for (final key in ['roses', 'tulips']) {
              bed.childByKey(key)?.parent = null;
            }
          }
        });
        exchange([one('asters'), one('roses')]);
        expect(keys(), ['asters']);
      });
    });

    test('keeps the values below a path', () {
      fill([plant('roses')]);
      exchange([one('roses', 7)], within: 'saved/plant', values: {'a': 1});
      expect(bed.get<int>('./#saved/plant/a'), 1);
      expect(bed.get<int>('./roses#saved/plant/height'), 7);
      expect(bed.get<int>('./roses#values/height'), 1);
    });
  });
}
