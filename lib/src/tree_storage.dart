// @license
// Copyright (c) ggsuite
//
// Use of this source code is governed by terms that can be
// found in the LICENSE file in the root of this package.

// #############################################################################
/// Where the documents of a `TreeStore` are kept
abstract interface class TreeStorage {
  // ...........................................................................
  /// Returns the text of [document], or null if there is none.
  ///
  /// It must return what was written last, also while a storage that writes
  /// later is still busy.
  String? read(String document);

  // ...........................................................................
  /// Writes the [text] of [document].
  ///
  /// A storage that writes later keeps the order and handles its errors
  /// itself.
  void write(String document, String text);
}

// #############################################################################
/// Keeps the documents in memory, e.g. for tests
class MemoryTreeStorage implements TreeStorage {
  /// Constructor
  /// - [texts] The text of each document that is there from the start
  MemoryTreeStorage([Map<String, String> texts = const {}])
    : texts = {...texts};

  /// The text of each document
  final Map<String, String> texts;

  @override
  String? read(String document) => texts[document];

  @override
  void write(String document, String text) => texts[document] = text;
}
