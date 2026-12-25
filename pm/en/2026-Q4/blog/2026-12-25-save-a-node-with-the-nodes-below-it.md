<!--
@license
Copyright (c) ggsuite

Use of this source code is governed by terms that can be
found in the LICENSE file in the root of this package.
-->

# Save a node with the nodes below it

## Motivation

- `TreeStore` saves the values of one node. A tree whose nodes come and go, e.g.
  a bed with its plants, needs more: which nodes there are, and in which order
- One store per node would leave a document behind for each removed node, and
  nothing would say where a node belongs
- Large documents should not be written with every turn, and an app wants to
  list and delete its documents

## Strategy

- Add a class beside `TreeStore` instead of an option in it. The two have
  different documents and different ways to load
- Leave the building of nodes to the app. The store knows keys, order and values
  only
- Break nothing: new parameters keep the old behavior by default, and listing is
  an interface of its own

## One document for a subtree

- The document has the `values` of the node and a list of `nodes`. Each entry
  has a `key`, `values` and `nodes` of its own. A list, because it has an order
- Every added, moved, renamed or removed node is a change to save, like a value
- What a newer version has put into an entry survives, as long as its node lives

```mermaid
flowchart LR
  D[document] -- known key --> K[node stays,<br/>gets the values]
  D -- new key --> C[create builds it]
  T[tree] -- key is not in the document --> R[node is removed]
```

## Exchange all or nothing

- Loading first makes a plan and builds the new nodes. Nothing has changed until
  then, so a damaged document or a failing builder leaves no trace
- Then the tree is changed, and each step notes how to take it back. When
  something throws, the steps run backwards
- New nodes are added before old ones are removed, so a selection among them
  never falls on nothing
- Equal values are not written again: loading the same document reports nothing

## A delay, and three ways to miss a document

- `delay` counts from the first change that is not saved. Later changes do not
  move it, so a long drag is written while it lasts
- `missing` starts `empty` as before, can `keep` what the app has built, or
  `fail`

## What the tests have found

- The tree numbers siblings that were given the same key, by their order. When
  they were sorted, they exchanged their keys. The store makes their keys
  permanent first
- `deeplEquals` takes 1 for 1.0 and ignores the order of keys. The store
  compares what would be written instead
- A listener that saves in the middle of an exchange would write half a
  document. Saving now waits for the end, and loading is refused
- A node can be renamed to a key that no new node may have. Its document could
  not be opened again, so it is not written

## Open Points

- The whole document is encoded for each write
- Sorting 2,000 siblings takes about 60 ms, because each move looks at all
