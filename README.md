<!--
@license
Copyright (c) ggsuite

Use of this source code is governed by terms that can be
found in the LICENSE file in the root of this package.
-->

# gg_tree_store

[![pub package](https://img.shields.io/pub/v/gg_tree_store.svg)](https://pub.dev/packages/gg_tree_store)

Saves the values of a gg_tree node, or the node with all nodes below it, as a
JSON document: load, save once per turn or with a delay, exchange, and lead
old formats to the current one.

## Motivation

An app that keeps its settings in a `gg_tree` wants them back after a
restart. Saving each value on its own needs code for each of them, and a key
that never changes again. This package saves what lies below one key of a
node as one document instead:

- New values are saved without any code for them
- Many changes in one turn of the event loop are written once, and only if
  the text has changed
- One node can show one document after another, e.g. one per project
- A node can be saved together with the nodes below it: their keys, their
  order and their values
- Each document carries its format version. Pure functions lead it from one
  version to the next

## Installation

```bash
dart pub add gg_tree_store
```

## Usage

Load a document, change a value and exchange the document:

```dart
// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

import 'package:gg_json/gg_json.dart';
import 'package:gg_tree/gg_tree.dart';
import 'package:gg_tree_store/gg_tree_store.dart';

void main() {
  final storage = MemoryTreeStorage({
    'bed/roses': '{"version": 1, "values": {"height": 40}}',
  });
  final bed = Tree<Json>(key: 'bed', data: {});

  final store = TreeStore(
    node: bed,
    storage: storage,
    document: 'bed/roses',
    steps: [
      // From nothing to version 1
      (values, source) => {'height': source['height']},
      // From version 1 to 2: the height is kept in millimeters
      (values, source) => {'height': (values['height'] as int) * 10},
    ],
    source: (document) => {'height': 15},
  );
  print('Roses: ${bed.data['values']}');

  // Is saved at the end of the turn, or before the document is exchanged
  bed.set('./#values/height', 600);
  store.load('bed/tulips');
  print('Tulips: ${bed.data['values']}');

  store.dispose();
  storage.texts.forEach((document, text) => print('$document: $text'));
}
```

It prints:

```text
Roses: {height: 400}
Tulips: {height: 150}
bed/roses: {"version":2,"values":{"height":600}}
bed/tulips: {"version":2,"values":{"height":150}}
```

### Save the nodes below too

`SubtreeStore` saves a node with all nodes below it, also those that are added,
moved, renamed or removed while the app runs:

```dart
void main() {
  final storage = MemoryTreeStorage({
    'border': '''
      {
        "version": 1,
        "values": {},
        "nodes": [{"key": "roses", "values": {"height": 40}}]
      }''',
  });
  final bed = Tree<Json>(key: 'bed', data: {});

  final store = SubtreeStore(
    node: bed,
    storage: storage,
    document: 'border',
    create: (key, values, children) =>
        Tree<Json>(key: key, data: {}, children: children),
    delay: const Duration(milliseconds: 300),
  );
  print('Border: ${bed.ls()}');

  // Nodes are saved like values: what is added, moved, renamed or removed
  final tulips = Tree<Json>(key: 'tulips', data: {});
  bed.insertChild(0, tulips);
  tulips.set('./#values/height', 20, extend: true);
  store.dispose();

  for (final document in storage.documents()) {
    print('$document: ${storage.read(document)}');
  }
}
```

It prints:

```text
Border: [., ./roses]
border: {"version":1,"values":{},"nodes":[{"key":"tulips","values":{"height":20},"nodes":[]},{"key":"roses","values":{"height":40},"nodes":[]}]}
```

- `create` builds the nodes a document has and the tree has not. The store
  writes the values into them
- When another document is loaded, a node whose key it has at the same parent
  stays the same object. The others are exchanged
- `isSaved` tells which nodes belong to the document. The others are left alone
- When something throws, the tree is as it was before
- `steps` work as above, on a map with the `values` and `nodes` of the document

### Choose when to write, and what a missing document means

Both stores have the same two parameters:

- `delay` is how long the first change waits until it is written. Further
  changes are written with it and do not move it. Call `save()` when the app is
  paused, so that nothing waits any more
- `missing` tells what to do without a document: start `empty`, `keep` what the
  node holds and write that, or `fail`

### Bring your own storage

Implement `TreeStorage` to keep the documents where you need them. It has two
methods, `read` and `write`, and reads synchronously: the values are there
when the constructor of the store returns. `TreeDirectory` adds `documents` and
`delete`, to list the documents and to delete one. `MemoryTreeStorage` has them
all.

After somebody else has written to the storage, `reload()` takes over what is
there.

## Limitations

- `TreeStore` saves the values of the node itself only. Use `SubtreeStore` for
  those of the nodes below it
- `SubtreeStore` encodes the whole document for each write. Give a large one a
  `delay`
- Sorting many siblings takes time: 2,000 in the opposite order about 60 ms on a
  laptop, because the tree looks at all of them for each move
- A document that is deleted while a store holds it comes back with the next
  write. Load another one or dispose the store first
- A document that is damaged throws a `FormatException` and stays as it is.
  Whether to start with an empty one is up to you
- Every value must be known to JSON. A `DateTime` throws when it is saved
- A list or map changed in place is not reported by the tree, so it is only
  saved with the next change. Set a new one
- A history kept by `gg_tree_undo` does not know that the document was
  exchanged. Empty it, or undo changes the new document

## Documentation

- [API reference](https://pub.dev/documentation/gg_tree_store/latest/)
- [Changelog](CHANGELOG.md)

## Status

New. The API is used by few apps so far. Breaking changes come with a new
major version.

## License

MIT — see [LICENSE](LICENSE).
