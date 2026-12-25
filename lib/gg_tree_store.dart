// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

/// Saves the values of a gg_tree node, or the node with all nodes below it, as
/// a JSON document: load, save once per turn or with a delay, exchange, and
/// lead old formats to the current one.
library;

export 'src/subtree_exchange.dart' show TreeNodeBuilder;
export 'src/subtree_store.dart';
export 'src/tree_storage.dart';
export 'src/tree_store.dart';
