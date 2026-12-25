// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'package:gg_json/gg_json.dart';
import 'package:gg_tree/gg_tree.dart';

// #############################################################################
/// Returns the values [node] keeps below the key or path [within]
Json readValues(Tree<Json> node, String within) =>
    node.getOrNull<Json>('./#$within') ?? {};

// #############################################################################
/// Replaces the values [node] keeps below [within] as a whole by [values],
/// in one change
void writeValues(Tree<Json> node, String within, Json values) {
  _unifyTypes(node, within, values);
  node.set<Json>('./#$within', values, extend: true);
}

// .............................................................................
/// The tree replaces a map only by one of the same type. A literal in the
/// data of a node often has another one, e.g. `Map<String, int>`, and so
/// have the maps around it. They are exchanged for equal maps first, which
/// is no change to report.
void _unifyTypes(Tree<Json> node, String within, Json values) {
  var parent = node.data;
  for (final key in within.split(RegExp('[/.]'))) {
    final child = parent[key];
    if (child is! Json) {
      return;
    }
    final hasOtherType = child.runtimeType != values.runtimeType;
    parent = hasOtherType ? parent[key] = <String, dynamic>{...child} : child;
  }
}
