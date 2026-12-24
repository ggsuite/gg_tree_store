<!--
@license
Copyright (c) ggsuite

Use of this source code is governed by terms that can be
found in the LICENSE file in the root of this package.
-->

# gg_tree_store

[![pub package](https://img.shields.io/pub/v/gg_tree_store.svg)](https://pub.dev/packages/gg_tree_store)

Saves the values of a gg_tree node as a JSON document: load, save once per
turn, exchange, and lead old formats to the current one.

## Motivation

An app that keeps its settings in a `gg_tree` wants them back after a
restart. Saving each value on its own needs code for each of them, and a key
that never changes again. This package saves what lies below one key of a
node as one document instead:

- New values are saved without any code for them
- Many changes in one turn of the event loop are written once, and only if
  the text has changed
- One node can show one document after another, e.g. one per project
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

Implement `TreeStorage` to keep the documents where you need them. It has two
methods, `read` and `write`, and reads synchronously: the values are there
when the constructor of `TreeStore` returns.

After somebody else has written to the storage, `reload()` takes over what is
there.

## Limitations

- Only the values of the node itself are saved, not those of its children.
  Use one store per node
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
