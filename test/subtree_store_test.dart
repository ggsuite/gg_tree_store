// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:gg_json/gg_json.dart';
import 'package:gg_tree/gg_tree.dart';
import 'package:gg_tree_store/gg_tree_store.dart';
import 'package:test/test.dart';

/// Counts what is written, and fails when it is told to
class _Storage extends MemoryTreeStorage {
  _Storage(super.texts);

  final List<String> writes = [];
  bool isBroken = false;

  @override
  void write(String document, String text) {
    if (isBroken) {
      throw StateError('broken');
    }
    super.write(document, text);
    writes.add('$document: $text');
  }
}

/// Returns the text of an entry
String entry(String key, [String values = '', String nodes = '']) =>
    '{"key":"$key","values":{$values},"nodes":[$nodes]}';

/// Returns the text of a document
String text(String nodes, {String values = '', int version = 1}) =>
    '{"version":$version,"values":{$values},"nodes":[$nodes]}';

void main() {
  final roses = entry('roses', '"height":40', entry('bud'));
  final tulips = entry('tulips', '"height":20');
  final border = text('$roses,$tulips', values: '"label":"Border"');
  final lawn = text(entry('daisies'));

  late Tree<Json> bed;
  late _Storage storage;
  late SubtreeStore store;
  late List<String> built;

  Tree<Json> create(String key, Json values, List<Tree<Json>> children) {
    built.add(key);
    return Tree<Json>(key: key, data: {'kind': 'plant'}, children: children);
  }

  SubtreeStore open(
    String document, {
    List<SubtreeStoreStep> steps = const [],
    Json Function(String document)? source,
    Duration delay = Duration.zero,
    MissingDocument missing = MissingDocument.empty,
    bool Function(Tree<Json> node)? isSaved,
  }) => store = SubtreeStore(
    node: bed,
    storage: storage,
    document: document,
    create: create,
    steps: steps,
    source: source,
    delay: delay,
    missing: missing,
    isSaved: isSaved,
  );

  Future<void> nextTurn() => Future<void>.delayed(Duration.zero);

  List<String> keys() => [for (final child in bed.children) child.key];

  setUp(() {
    built = [];
    bed = Tree<Json>(key: 'bed', data: {'kind': 'bed'});
    storage = _Storage({'border': border, 'lawn': lawn});
  });

  group('SubtreeStore', () {
    group('load', () {
      test('builds the nodes and writes nothing', () async {
        open('border');
        expect(store.document, 'border');
        expect(store.version, 1);
        expect(bed.data, {
          'kind': 'bed',
          'values': {'label': 'Border'},
        });
        expect(bed.childByPath('roses').data, {
          'kind': 'plant',
          'values': {'height': 40},
        });
        expect(built, ['bud', 'roses', 'tulips']);
        await nextTurn();
        expect(storage.writes, isEmpty);
      });

      test('exchanges the document and saves the old one before', () async {
        open('border');
        bed.set('./roses#values/height', 60);
        store.load('lawn');
        expect(store.document, 'lawn');
        expect(bed.data['values'], isEmpty);
        expect(keys(), ['daisies']);

        store.load('border');
        await nextTurn();
        expect(bed.get<int>('./roses#values/height'), 60);
        expect(storage.writes, ['border: ${border.replaceFirst('40', '60')}']);
      });

      test('keeps a node both documents have', () {
        open('border');
        final roses = bed.childByKey('roses');
        storage.texts['lawn'] = text('$tulips,${entry('roses')}');
        store.load('lawn');
        expect(bed.childByKey('roses'), same(roses));
        expect(keys(), ['tulips', 'roses']);
        expect(built, hasLength(3));
      });

      test('of the same document keeps what was not saved yet', () {
        open('border');
        bed.childByKey('tulips')!.parent = null;
        store.load('border');
        expect(keys(), ['roses']);
        expect(storage.writes, hasLength(1));
      });

      test('does not take another notation for a change', () async {
        storage.texts['lawn'] =
            '{"nodes": [{"key": "daisies"}], "values": {}, "version": 1}';
        open('lawn');
        await nextTurn();
        store.save();
        expect(storage.writes, isEmpty);
      });
    });

    group('save', () {
      late Tree<Json> tulips;

      Future<void> expectWrite(String nodes) async {
        storage.writes.clear();
        await nextTurn();
        expect(storage.writes, [
          'border: ${text(nodes, values: '"label":"Border"')}',
        ]);
      }

      setUp(() {
        open('border');
        tulips = bed.childByKey('tulips')!;
      });

      test('follows a value, once per turn', () async {
        bed.set('./roses/bud#values/open', true, extend: true);
        bed.set('./tulips#values/height', 21);
        await expectWrite(
          '${entry('roses', '"height":40', entry('bud', '"open":true'))},'
          '${entry('tulips', '"height":21')}',
        );
      });

      test('follows a node that is added', () async {
        bed.addChildren([create('asters', {}, [])]);
        await expectWrite(
          '$roses,${entry('tulips', '"height":20')},${entry('asters')}',
        );
      });

      test('follows a node that is moved among its siblings', () async {
        bed.insertChild(0, tulips);
        await expectWrite('${entry('tulips', '"height":20')},$roses');
      });

      test('follows a node that gets another parent', () async {
        tulips.parent = bed.childByPath('roses/bud');
        await expectWrite(
          entry(
            'roses',
            '"height":40',
            entry('bud', '', entry('tulips', '"height":20')),
          ),
        );
      });

      test('follows a node that is removed', () async {
        tulips.parent = null;
        await expectWrite(roses);
      });

      test('follows a node that is renamed', () async {
        tulips.key = 'lilies';
        await expectWrite('$roses,${entry('lilies', '"height":20')}');
      });

      test('ignores what is not in the document', () async {
        final garden = Tree<Json>(key: 'garden', data: {}, children: [bed]);
        bed.set('./#kind', 'border');
        bed.set('./roses#kind', 'shrub');
        bed.key = 'other';
        garden.addChildren([create('hedge', {}, [])]);
        garden.insertChild(1, bed);
        bed.parent = null;
        await nextTurn();
        store.save();
        expect(storage.writes, isEmpty);
      });

      test('writes nothing when the tree is the same again', () async {
        tulips.parent = null;
        bed.addChildren([tulips]);
        bed.set('./roses#values/height', 41);
        bed.set('./roses#values/height', 40);
        await nextTurn();
        expect(storage.writes, isEmpty);
      });

      test('refuses a key no document can have', () {
        tulips.key = '_tulips';
        expect(
          store.save,
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              contains('"/_tulips"'),
            ),
          ),
        );
        expect(storage.texts['border'], border);
        tulips.key = 'lilies';
        store.save();
        expect(storage.writes, hasLength(1));
      });

      test('is tried again after the storage has failed', () async {
        final errors = <Object>[];
        await runZonedGuarded(() async {
          store.dispose();
          open('border');
          storage.isBroken = true;
          bed.childByKey('tulips')!.parent = null;
          await nextTurn();
        }, (error, _) => errors.add(error));
        expect(errors, [isA<StateError>()]);
        storage.isBroken = false;
        store.save();
        expect(storage.writes, hasLength(1));
      });
    });

    test('follows the own key rule of the node', () {
      bed = Tree<Json>(
        key: 'bed',
        data: {},
        isValidJsonKey: (key) => key.startsWith('_') || key == 'bed',
      );
      storage.texts['lawn'] = text(entry('_a'));
      store = SubtreeStore(
        node: bed,
        storage: storage,
        document: 'lawn',
        create: (key, _, children) => Tree<Json>(
          key: key,
          data: {},
          children: children,
          isValidJsonKey: (_) => true,
        ),
      );
      expect(keys(), ['_a']);
      expect(() => store.load('border'), throwsFormatException);
    });

    group('isSaved', () {
      late Tree<Json> corner;

      setUp(() {
        corner = Tree<Json>(
          key: 'corner',
          data: {'kind': 'stone'},
          children: [Tree<Json>(key: 'moss', data: {})],
        );
        bed.addChildren([corner]);
        open('border', isSaved: (node) => node.data['kind'] != 'stone');
      });

      test('leaves a node out with all below it', () async {
        expect(keys(), ['corner', 'roses', 'tulips']);
        corner.set('./#values/a', 1, extend: true);
        corner.set('./moss#values/a', 1, extend: true);
        corner.addChildren([create('fern', {}, [])]);
        corner.childByKey('moss')!.key = 'lichen';
        bed.insertChild(2, corner);
        corner.parent = null;
        await nextTurn();
        store.save();
        expect(storage.writes, isEmpty);

        bed.set('./roses/bud#values/a', 1, extend: true);
        await nextTurn();
        expect(storage.writes.single, isNot(contains('corner')));
      });

      test('keeps it when another document is loaded', () {
        store.load('lawn');
        expect(keys(), ['corner', 'daisies']);
        store.load('nothing');
        expect(keys(), ['corner']);
        expect(corner.childByKey('moss'), isNotNull);
      });
    });

    group('delay', () {
      const delay = Duration(milliseconds: 300);

      test('writes 50 changes of 2,500 nodes once', () {
        final plants = [
          for (var i = 0; i < 50; i++)
            entry(
              'row$i',
              '"i":$i',
              [for (var j = 0; j < 49; j++) entry('p$j', '"h":$j')].join(','),
            ),
        ];
        storage.texts['field'] = text(plants.join(','));
        fakeAsync((async) {
          open('field', delay: delay);
          expect(bed.lsNodes(), hasLength(2501));
          async.elapse(delay);
          expect(storage.writes, isEmpty);

          for (var i = 0; i < 50; i++) {
            bed.set('./row$i/p7#values/h', 100 + i);
            async.elapse(const Duration(milliseconds: 5));
          }
          async.elapse(const Duration(milliseconds: 49));
          expect(storage.writes, isEmpty);
          async.elapse(const Duration(milliseconds: 1));
          expect(storage.writes.single, contains('"h":149'));
          expect(async.pendingTimers, isEmpty);
        });
      });

      test('is not waited for by save, load and dispose', () {
        fakeAsync((async) {
          open('border', delay: delay);
          bed.set('./roses#values/height', 1);
          store.save();
          expect(storage.writes, hasLength(1));
          bed.set('./roses#values/height', 2);
          store.load('lawn');
          expect(storage.writes, hasLength(2));
          bed.set('./daisies#values/height', 3, extend: true);
          store.dispose();
          expect(storage.writes, hasLength(3));
          expect(async.pendingTimers, isEmpty);
        });
      });
    });

    group('a missing document', () {
      test('empties the tree by default', () async {
        open('border');
        store.load('nothing');
        expect(bed.data['values'], isEmpty);
        expect(keys(), isEmpty);
        await nextTurn();
        expect(storage.writes, isEmpty);

        bed.addChildren([create('asters', {}, [])]);
        await nextTurn();
        expect(storage.writes, ['nothing: ${text(entry('asters'))}']);
      });

      test('gets what was built with keep, without steps', () async {
        final asters = create('asters', {}, [])
          ..set('./#values/height', 5, extend: true);
        bed.addChildren([asters]);
        final changes = <TreeChange<Json>>[];
        bed.addListener(changes.add);
        open(
          'nothing',
          missing: MissingDocument.keep,
          steps: [(_, _) => throw StateError('no step')],
        );
        expect(storage.writes, [
          'nothing: ${text(entry('asters', '"height":5'))}',
        ]);
        expect(bed.childByKey('asters'), same(asters));
        expect(changes, isEmpty);
        await nextTurn();
        expect(storage.writes, hasLength(1));
      });

      test('throws with fail', () {
        final isMissing = throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'Document "nothing" is missing',
          ),
        );
        expect(() => open('nothing', missing: MissingDocument.fail), isMissing);
        open('border', missing: MissingDocument.fail);
        expect(() => store.load('nothing'), isMissing);
        expect(store.document, 'border');
        expect(keys(), ['roses', 'tulips']);
        expect(storage.writes, isEmpty);
      });
    });

    group('steps', () {
      late List<String> sourceCalls;

      Json source(String document) {
        sourceCalls.add(document);
        return {
          'soil': {'sand': 1},
        };
      }

      final steps = <SubtreeStoreStep>[
        (document, source) => {'values': source['soil'], 'nodes': <Json>[]},
        (document, source) => {
          ...document,
          'nodes': [
            ...document['nodes'] as List<Json>,
            {'key': 'asters', 'values': source['soil']},
          ],
        },
      ];

      final soil = entry('asters', '"sand":1');

      setUp(() => sourceCalls = []);

      test('build a missing document, which is written at once', () async {
        open('nothing', steps: steps, source: source);
        expect(store.version, 2);
        expect(keys(), ['asters']);
        final expected = text(soil, values: '"sand":1', version: 2);
        expect(storage.writes, ['nothing: $expected']);
        expect(sourceCalls, ['nothing']);

        await nextTurn();
        store.load('nothing');
        expect(storage.writes, hasLength(1));
        expect(sourceCalls, hasLength(1));
      });

      test('lead an older document to the current version', () async {
        storage.texts['lawn'] =
            '{"by":"me","version":1,"values":{},'
            '"nodes":[{"key":"daisies","new":1}]}';
        open('lawn', steps: steps, source: source);
        expect(keys(), ['daisies', 'asters']);
        const daisies = '{"key":"daisies","values":{},"nodes":[],"new":1}';
        final expected = text('$daisies,$soil', version: 2);
        expect(storage.writes, [
          'lawn: ${expected.replaceFirst(RegExp(r'}$'), ',"by":"me"}')}',
        ]);
        expect(sourceCalls, ['lawn']);
        await nextTurn();
        expect(storage.writes, hasLength(1));
      });

      test('are not needed for a current document', () {
        open('border', steps: steps.sublist(0, 1), source: source);
        expect(keys(), ['roses', 'tulips']);
        expect(storage.writes, isEmpty);
        expect(sourceCalls, isEmpty);
      });

      test('get empty data when there is no source', () {
        late Json received;
        open(
          'nothing',
          steps: [
            (document, source) {
              received = source;
              return document;
            },
          ],
        );
        expect(received, isEmpty);
        expect(storage.writes, ['nothing: ${text('')}']);
      });

      test('share nothing with the source', () {
        final data = source('');
        open('nothing', steps: steps, source: (_) => data);
        bed.set('./#values/sand', 2);
        bed.set('./asters#values/sand', 3);
        expect(data['soil'], {'sand': 1});
      });

      test('leave a newer document as it is', () async {
        String newer(int height) =>
            '{"version":9,"values":{},"nodes":['
            '{"key":"roses","values":{"height":$height},"nodes":['
            '{"key":"bud","values":{},"nodes":[],"x":[1]}],"y":2},'
            '{"key":"tulips","values":{},"nodes":[],"z":3}],"by":"me"}';
        storage.texts['newer'] = newer(1);
        open('newer', steps: steps, source: source);
        await nextTurn();
        expect(storage.writes, isEmpty);

        bed.set('./roses#values/height', 2);
        await nextTurn();
        expect(storage.writes, ['newer: ${newer(2)}']);
        expect(sourceCalls, isEmpty);

        // What is unknown goes with the document, also when a node stays
        store.load('border');
        store.load('newer');
        expect(storage.texts['newer'], newer(2));
        storage.texts['border'] = text(
          '${entry('roses')},${entry('tulips')}',
          version: 2,
        );
        store.load('border');
        bed.childByKey('tulips')!.parent = null;
        store.save();
        expect(storage.texts['border'], text(entry('roses'), version: 2));
      });
    });

    group('keeps tree, document and storage', () {
      late Map<String, String> texts;
      late List<Tree<Json>> nodes;

      setUp(() {
        storage.texts['nothing'] = 'no json';
        texts = {...storage.texts};
      });

      void openBorder({List<SubtreeStoreStep> steps = const []}) {
        open('border', steps: steps);
        nodes = [...bed.lsNodes()];
      }

      Future<void> expectUnchanged() async {
        await nextTurn();
        expect(store.document, 'border');
        expect(bed.lsNodes(), nodes);
        expect(bed.get<int>('./roses#values/height'), 40);
        expect(storage.texts, texts);
        expect(storage.writes, isEmpty);
      }

      test('when a document is damaged', () async {
        openBorder();
        expect(() => store.load('nothing'), throwsFormatException);
        await expectUnchanged();
      });

      test('when a step throws or returns no content', () async {
        storage.texts.remove('nothing');
        texts = {...storage.texts};
        for (final (step, matcher) in <(SubtreeStoreStep, Matcher)>[
          ((_, _) => throw StateError('step'), throwsStateError),
          ((_, _) => {}, throwsFormatException),
          ((_, _) => {'values': <String, dynamic>{}}, throwsFormatException),
        ]) {
          openBorder(steps: [step]);
          expect(() => store.load('nothing'), matcher);
          await expectUnchanged();
          store.dispose();
        }
      });

      test('when a converted document cannot be written', () async {
        storage.texts.remove('nothing');
        texts = {...storage.texts};
        openBorder(steps: [(document, _) => document]);
        storage.isBroken = true;
        expect(() => store.load('nothing'), throwsStateError);
        await expectUnchanged();
      });

      test('when a node far below is read only', () async {
        openBorder();
        bed.childByPath('roses/bud').isReadOnly = true;
        storage.texts['lawn'] = text(entry('roses', '', entry('bud', '"a":1')));
        texts = {...storage.texts};
        expect(() => store.load('lawn'), throwsStateError);
        await expectUnchanged();
      });

      test('when the constructor throws', () async {
        expect(() => open('nothing'), throwsFormatException);
        bed.set('./#values/a', 1, extend: true);
        await nextTurn();
        expect(storage.writes, isEmpty);
      });
    });

    group('reload', () {
      test('takes the storage and drops what was not saved', () async {
        open('border');
        bed.childByKey('tulips')!.parent = null;
        storage.texts['border'] = lawn;
        store.reload();
        expect(keys(), ['daisies']);
        await nextTurn();
        expect(storage.writes, isEmpty);
      });

      test('keeps what was not saved when it throws', () async {
        open('border');
        for (final (i, damaged) in [
          'no json',
          text(entry('tulips', '"height":1')),
        ].indexed) {
          bed.set('./roses#values/height', 60 + i);
          bed.childByKey('tulips')!.isReadOnly = true;
          storage.texts['border'] = damaged;
          expect(store.reload, throwsA(anything));
          expect(bed.get<int>('./roses#values/height'), 60 + i);
          await nextTurn();
          expect(storage.writes, hasLength(i + 1));
        }
      });
    });

    group('a listener', () {
      test('can change the tree while a document is loaded', () async {
        bed.addListener((change) {
          if (change is TreeAddChange<Json> && change.node.key == 'daisies') {
            bed.set('./daisies#values/height', 7, extend: true);
          }
        });
        open('lawn');
        await nextTurn();
        final expected = text(entry('daisies', '"height":7'));
        expect(storage.writes, ['lawn: $expected']);
      });

      test('cannot make the store write half a document', () async {
        open('border');
        bed.addListener((_) => store.save());
        store.load('lawn');
        expect(storage.writes, isEmpty);
        await nextTurn();
        expect(storage.writes, isEmpty);
        expect(storage.texts, {'border': border, 'lawn': lawn});
      });

      test('cannot load while a document is exchanged', () async {
        final errors = <Object>[];
        runZonedGuarded(() {
          open('border');
          bed.addListener((change) {
            if (change is TreeAddChange<Json>) {
              store.load('border');
            }
          });
          store.load('lawn');
        }, (error, _) => errors.add(error));
        expect(errors, [isA<StateError>()]);
        expect(store.document, 'lawn');
        expect(keys(), ['daisies']);
        await nextTurn();
        expect(storage.writes, isEmpty);
      });

      test('can load another document otherwise', () async {
        open('border');
        bed.addListener((_) {
          if (store.document == 'border') {
            store.load('lawn');
          }
        });
        bed.set('./roses#values/height', 60);
        await nextTurn();
        expect(keys(), ['daisies']);
        expect(storage.writes, hasLength(1));
      });
    });

    test('dispose saves and stops listening', () async {
      open('border');
      bed.childByKey('roses')!.parent = null;
      store.dispose();
      expect(storage.writes, hasLength(1));
      bed.childByKey('tulips')!.parent = null;
      await nextTurn();
      expect(storage.writes, hasLength(1));
    });
  });
}
