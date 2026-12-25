// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'package:gg_json/gg_json.dart';
import 'package:gg_tree/gg_tree.dart';
import 'package:gg_tree_store/src/node_values.dart';
import 'package:test/test.dart';

void main() {
  test('readValues returns an empty map when there are none', () {
    final bed = Tree<Json>(key: 'bed', data: {});
    expect(readValues(bed, 'values'), isEmpty);
    expect(bed.data, isEmpty);
  });

  test('writeValues replaces maps of any type in one change', () {
    final bed = Tree<Json>(
      key: 'bed',
      data: {
        'saved': {
          'plant': {'height': 1},
        },
      },
    );
    final changes = <TreeChange<Json>>[];
    bed.addListener(changes.add);
    writeValues(bed, 'saved/plant', {'color': 'red'});
    expect(readValues(bed, 'saved/plant'), {'color': 'red'});
    expect(changes, hasLength(1));
  });
}
