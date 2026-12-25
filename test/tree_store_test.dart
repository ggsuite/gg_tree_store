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

void main() {
  const roses = '{"version":1,"values":{"height":40,"color":"red"}}';
  const tulips = '{"version":1,"values":{"height":20}}';

  late Tree<Json> bed;
  late _Storage storage;
  late TreeStore store;

  TreeStore open(
    String document, {
    List<TreeStoreStep> steps = const [],
    Json Function(String document)? source,
  }) => store = TreeStore(
    node: bed,
    storage: storage,
    document: document,
    steps: steps,
    source: source,
  );

  Future<void> nextTurn() => Future<void>.delayed(Duration.zero);

  setUp(() {
    bed = Tree<Json>(
      key: 'bed',
      data: {'label': 'Bed'},
      children: [Tree<Json>(key: 'corner', data: {})],
    );
    storage = _Storage({'roses': roses, 'tulips': tulips});
  });

  group('TreeStore', () {
    group('load', () {
      test('replaces the values in one change and writes nothing', () async {
        open('roses');
        expect(store.document, 'roses');
        expect(bed.data, {
          'label': 'Bed',
          'values': {'height': 40, 'color': 'red'},
        });

        final changes = <TreeChange<Json>>[];
        bed.addListener(changes.add);
        store.load('tulips');
        expect(store.document, 'tulips');
        expect(bed.data, {
          'label': 'Bed',
          'values': {'height': 20},
        });
        expect(changes, hasLength(1));

        await nextTurn();
        expect(storage.writes, isEmpty);
      });

      test('does not take another notation for a change', () async {
        storage.texts['roses'] = '{ "values": {"height": 40},\n"version": 1 }';
        open('roses');
        await nextTurn();
        store.save();
        expect(storage.writes, isEmpty);
      });

      test('empties the node when there is no document', () async {
        bed.set('./#values', {'height': 1}, extend: true);
        open('lilies');
        expect(bed.data['values'], isEmpty);
        await nextTurn();
        expect(storage.writes, isEmpty);

        bed.set('./#values/height', 90, extend: true);
        await nextTurn();
        expect(storage.writes, [
          'lilies: {"version":1,"values":{"height":90}}',
        ]);
      });

      test('replaces initial values of any map type in one change', () {
        final changes = <TreeChange<Json>>[];
        for (final values in [
          <String, int>{'height': 1},
          const <String, dynamic>{'height': 1},
        ]) {
          changes.clear();
          bed = Tree<Json>(key: 'bed', data: {'values': values})
            ..addListener(changes.add);
          open('roses');
          final change = changes.single as TreeDataChange<Json>;
          expect(change.oldValue, {'height': 1});
          expect(change.newValue, {'height': 40, 'color': 'red'});
          store.dispose();
        }
      });

      test('replaces initial values of any map type below a path', () {
        bed = Tree<Json>(
          key: 'bed',
          data: {
            'saved': {
              'plant': {'height': 1},
            },
          },
        );
        store = TreeStore(
          node: bed,
          storage: storage,
          document: 'roses',
          within: 'saved/plant',
        );
        expect(bed.data, {
          'saved': {
            'plant': {'height': 40, 'color': 'red'},
          },
        });
      });

      test('saves the old document before it is exchanged', () async {
        open('roses');
        bed.set('./#values/height', 60);
        store.load('tulips');
        await nextTurn();

        expect(storage.writes, [
          'roses: {"version":1,"values":{"height":60,"color":"red"}}',
        ]);
        expect(storage.texts['tulips'], tulips);

        store.load('roses');
        expect(bed.get<int>('./#values/height'), 60);
      });

      test('of the same document keeps what was not saved yet', () {
        open('roses');
        bed.set('./#values/height', 60);
        store.load('roses');
        expect(bed.get<int>('./#values/height'), 60);
      });

      test('keeps the values somewhere else when told so', () async {
        store = TreeStore(
          node: bed,
          storage: storage,
          document: 'roses',
          within: 'saved/plant',
        );
        expect(bed.get<int>('./#saved/plant/height'), 40);
        bed.set('./#saved/plant/height', 50);
        await nextTurn();
        expect(storage.writes.single, contains('"height":50'));
      });
    });

    group('save', () {
      test('happens once per turn of the event loop', () async {
        open('roses');
        bed.set('./#values/height', 50);
        bed.set('./#values/deep/count', 1, extend: true);
        scheduleMicrotask(() {
          bed.set('./#values/height', 60);
          scheduleMicrotask(() => bed.remove('./#values/color'));
        });
        await nextTurn();
        expect(storage.writes, [
          'roses: {"version":1,"values":{"height":60,"deep":{"count":1}}}',
        ]);

        bed.set('./#values/height', 70);
        await nextTurn();
        expect(storage.writes, hasLength(2));
      });

      test('writes nothing when the text is the same again', () async {
        open('roses');
        bed.set('./#values/height', 50);
        bed.set('./#values/height', 40);
        await nextTurn();
        expect(storage.writes, isEmpty);
      });

      test('can be done at once', () async {
        open('roses');
        bed.set('./#values/height', 50);
        store.save();
        expect(storage.writes, hasLength(1));
        await nextTurn();
        expect(storage.writes, hasLength(1));
      });

      test('only concerns the values of the node itself', () async {
        open('roses');
        bed.set('./#label', 'Border');
        bed.set('./corner#values', {'height': 5}, extend: true);
        await nextTurn();
        store.save();
        expect(storage.writes, isEmpty);
      });

      test('notices that all data of the node were replaced', () async {
        open('roses');
        bed.data = {'label': 'Empty'};
        await nextTurn();
        expect(storage.writes, ['roses: {"version":1,"values":{}}']);
      });

      test('is tried again after the storage has failed', () async {
        final errors = <Object>[];
        await runZonedGuarded(() async {
          open('roses');
          storage.isBroken = true;
          bed.set('./#values/height', 50);
          await nextTurn();
        }, (error, _) => errors.add(error));
        expect(errors, [isA<StateError>()]);

        storage.isBroken = false;
        store.save();
        expect(storage.writes, hasLength(1));
      });
    });

    group('steps', () {
      late List<String> sourceCalls;

      Json source(String document) {
        sourceCalls.add(document);
        return {
          'height': 15,
          'soil': {'sand': 1},
        };
      }

      final steps = <TreeStoreStep>[
        (values, source) => {'height': source['height']},
        (values, source) => {...values, 'soil': source['soil']},
        (values, source) => {
          ...values,
          'height': (values['height'] as int) * 10,
        },
      ];

      setUp(() => sourceCalls = []);

      test('build a missing document, which is written at once', () async {
        open('lilies', steps: steps, source: source);
        expect(store.version, 3);
        expect(bed.data['values'], {
          'height': 150,
          'soil': {'sand': 1},
        });
        const expected =
            'lilies: {"version":3,"values":{"height":150,"soil":{"sand":1}}}';
        expect(storage.writes, [expected]);
        expect(sourceCalls, ['lilies']);

        await nextTurn();
        store.load('lilies');
        expect(storage.writes, [expected]);
        expect(sourceCalls, ['lilies']);
      });

      test('lead an older document to the current version', () {
        storage.texts['roses'] =
            '{"version":1,"note":"mine","values":{"height":40}}';
        const expected =
            '{"version":3,"note":"mine",'
            ' "values":{"height":400,"soil":{"sand":1}}}';
        open('roses', steps: steps, source: source);
        expect(storage.writes, ['roses: ${expected.replaceAll(' ', '')}']);
        expect(sourceCalls, ['roses']);
      });

      test('are not needed for a current document', () {
        open('roses', steps: steps.sublist(0, 1), source: source);
        expect(store.version, 1);
        expect(bed.get<int>('./#values/height'), 40);
        expect(storage.writes, isEmpty);
        expect(sourceCalls, isEmpty);
      });

      test('get empty data when there is no source', () {
        late Json received;
        open(
          'lilies',
          steps: [
            (values, source) => received = {...values, ...source},
          ],
        );
        expect(received, isEmpty);
        expect(storage.writes, ['lilies: {"version":1,"values":{}}']);
      });

      test('share nothing with the source', () {
        final data = source('');
        open('lilies', steps: steps, source: (_) => data);
        bed.set('./#values/soil/sand', 2);
        expect(data['soil'], {'sand': 1});
      });

      test('leave a newer document as it is', () async {
        storage.texts['roses'] =
            '{"version":9,"new":[1],"values":{"height":40,"later":true}}';
        open('roses', steps: steps, source: source);
        await nextTurn();
        expect(storage.writes, isEmpty);

        bed.set('./#values/height', 50);
        await nextTurn();
        expect(storage.writes, [
          'roses: {"version":9,"new":[1],"values":{"height":50,"later":true}}',
        ]);
        expect(sourceCalls, isEmpty);
      });
    });

    group('keeps node, document and storage', () {
      late Map<String, String> texts;

      void expectUnchanged() {
        expect(store.document, 'roses');
        expect(bed.data['values'], {'height': 40, 'color': 'red'});
        expect(storage.texts, texts);
      }

      test('when a document is damaged', () async {
        for (final text in [
          'no json',
          '[]',
          '{"values":{}}',
          '{"version":0,"values":{}}',
          '{"version":"1","values":{}}',
          '{"version":1}',
          '{"version":1,"values":[]}',
        ]) {
          storage.texts['lilies'] = text;
          texts = {...storage.texts};
          open('roses');
          expect(
            () => store.load('lilies'),
            throwsA(
              isA<FormatException>().having(
                (e) => e.message,
                'message',
                contains('"lilies"'),
              ),
            ),
            reason: text,
          );
          await nextTurn();
          expectUnchanged();
          store.dispose();
        }
      });

      test('when a step throws', () {
        texts = {...storage.texts};
        open('roses', steps: [(_, _) => throw StateError('step')]);
        expect(() => store.load('lilies'), throwsStateError);
        expectUnchanged();
      });

      test('when a converted document cannot be written', () {
        texts = {...storage.texts};
        open('roses', steps: [(values, _) => values]);
        storage.isBroken = true;
        expect(() => store.load('lilies'), throwsStateError);
        expectUnchanged();
      });

      test('when the node is read only', () {
        texts = {...storage.texts};
        open('roses');
        bed.isReadOnly = true;
        expect(() => store.load('tulips'), throwsException);
        expectUnchanged();
      });
    });

    test('does not exchange a document that cannot be saved', () {
      open('roses');
      final planted = DateTime(2026);
      bed.set('./#values/planted', planted, extend: true);
      expect(() => store.load('tulips'), throwsA(isA<Error>()));
      expect(store.document, 'roses');
      expect(bed.get<DateTime>('./#values/planted'), planted);
      expect(storage.writes, isEmpty);

      bed.remove('./#values/planted');
      store.load('tulips');
      expect(store.document, 'tulips');
    });

    group('reload', () {
      test('takes the storage and drops what was not saved', () async {
        open('roses');
        bed.set('./#values/height', 60);
        storage.texts['roses'] = tulips;
        store.reload();
        expect(bed.data['values'], {'height': 20});
        await nextTurn();
        expect(storage.writes, isEmpty);
        expect(storage.texts['roses'], tulips);
      });

      test('keeps what was not saved when the document is damaged', () async {
        open('roses');
        bed.set('./#values/height', 60);
        storage.texts['roses'] = 'no json';
        expect(store.reload, throwsFormatException);
        expect(bed.get<int>('./#values/height'), 60);
        await nextTurn();
        expect(storage.writes, hasLength(1));
      });
    });

    group('a listener of the node', () {
      test('can change values while a document is loaded', () async {
        open('roses');
        bed.addListener((_) {
          if (bed.get<int>('./#values/height') == 20) {
            bed.set('./#values/height', 21);
          }
        });
        store.load('tulips');
        await nextTurn();
        expect(storage.writes, [
          'tulips: {"version":1,"values":{"height":21}}',
        ]);
      });

      test('can load another document', () async {
        open('roses');
        bed.addListener((_) {
          if (store.document == 'roses') {
            store.load('tulips');
          }
        });
        bed.set('./#values/height', 60);
        await nextTurn();
        expect(store.document, 'tulips');
        expect(bed.data['values'], {'height': 20});
        expect(storage.writes, [
          'roses: {"version":1,"values":{"height":60,"color":"red"}}',
        ]);
      });
    });

    group('delay', () {
      const delay = Duration(milliseconds: 300);

      void openDelayed() => store = TreeStore(
        node: bed,
        storage: storage,
        document: 'roses',
        delay: delay,
      );

      test('writes many changes once, counted from the first', () {
        fakeAsync((async) {
          openDelayed();
          for (var i = 1; i <= 50; i++) {
            bed.set('./#values/height', 100 + i);
            async.elapse(const Duration(milliseconds: 5));
          }
          async.elapse(const Duration(milliseconds: 49));
          expect(storage.writes, isEmpty);
          async.elapse(const Duration(milliseconds: 1));
          expect(storage.writes.single, contains('"height":150'));

          bed.set('./#values/height', 200);
          async.elapse(const Duration(milliseconds: 299));
          expect(storage.writes, hasLength(1));
          async.elapse(const Duration(milliseconds: 1));
          expect(storage.writes, hasLength(2));
        });
      });

      test('is not waited for by save, load and dispose', () {
        fakeAsync((async) {
          openDelayed();
          for (final (i, write) in [
            store.save,
            () => store.load('tulips'),
            store.dispose,
          ].indexed) {
            bed.set('./#values/height', 100 + i);
            write();
            expect(storage.writes, hasLength(i + 1));
            if (i != 1) {
              expect(async.pendingTimers, isEmpty);
            }
          }
        });
      });
    });

    group('missing', () {
      void openMissing(MissingDocument missing, String document) =>
          store = TreeStore(
            node: bed,
            storage: storage,
            document: document,
            missing: missing,
            steps: [
              (_, _) => throw StateError('no step'),
              (_, _) => throw StateError('no step'),
            ],
          );

      setUp(() {
        bed.set('./#values', <String, dynamic>{'height': 1}, extend: true);
        storage.texts['roses'] = roses.replaceFirst('1', '2');
      });

      test('keep writes what the node holds and changes nothing', () async {
        final changes = <TreeChange<Json>>[];
        bed.addListener(changes.add);
        openMissing(MissingDocument.keep, 'lilies');
        expect(changes, isEmpty);
        expect(storage.writes, ['lilies: {"version":2,"values":{"height":1}}']);

        store.load('asters');
        storage.texts.remove('asters');
        store.reload();
        await nextTurn();
        expect(storage.writes.skip(1), [
          'asters: {"version":2,"values":{"height":1}}',
          'asters: {"version":2,"values":{"height":1}}',
        ]);

        store.load('roses');
        expect(bed.get<int>('./#values/height'), 40);
      });

      test('fail throws and changes nothing', () {
        final isMissing = throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'Document "lilies" is missing',
          ),
        );
        expect(() => openMissing(MissingDocument.fail, 'lilies'), isMissing);
        expect(bed.data['values'], {'height': 1});

        openMissing(MissingDocument.fail, 'roses');
        expect(() => store.load('lilies'), isMissing);
        expect(store.document, 'roses');
        expect(bed.get<int>('./#values/height'), 40);

        storage.texts.remove('roses');
        expect(store.reload, throwsStateError);
        expect(bed.get<int>('./#values/height'), 40);
        expect(storage.writes, isEmpty);
      });
    });

    test('dispose saves and stops listening', () async {
      open('roses');
      bed.set('./#values/height', 60);
      store.dispose();
      expect(storage.writes, hasLength(1));

      bed.set('./#values/height', 70);
      await nextTurn();
      expect(storage.writes, hasLength(1));
    });
  });
}
