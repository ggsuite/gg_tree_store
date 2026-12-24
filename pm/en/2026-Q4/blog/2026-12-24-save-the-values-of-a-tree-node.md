<!--
@license
Copyright (c) ggsuite

Use of this source code is governed by terms that can be
found in the LICENSE file in the root of this package.
-->

# Save the values of a tree node as a document

## Motivation

- A `gg_tree` holds the settings of an app, but only while the app runs. To
  have them back after a restart, they must be saved
- Saving value by value needs code and a key for each one. Whoever adds a
  setting has to think of it, and old keys stay forever

## Strategy

- Save what lies below one key of one node as one JSON document. A new value
  is part of it without any code
- Give each document its own format version, so that it can be converted when
  it is opened, however old it is
- Leave the place of the documents to the app: the storage is an interface
  with two methods

## Load, save, exchange

- `TreeStore` loads its first document in the constructor. The storage reads
  synchronously, so the values are there when it returns
- Loading replaces all values in one change and never saves
- Saving waits for the end of the turn of the event loop. It uses a timer and
  no microtask, because values often follow each other in microtasks
- The text is compared with the last known one. Setting a value and setting
  it back writes nothing
- `load` exchanges the document. The old one is saved first, then the new one
  is read and converted, and only then the node is written. When something
  throws, the node keeps its values

```mermaid
flowchart LR
  S[(storage)] -- text --> C[steps<br/>old to current format]
  C -- values, in one change --> N[tree node]
  N -- once per turn,<br/>if the text differs --> S
```

## Format versions

- The steps are a list. The first one builds version 1 from nothing, the
  second one leads from 1 to 2. No step can be missing, and their number is
  the current version
- Each step gets the values and further data of the host, e.g. settings that
  were kept somewhere else before. The data are only fetched when a document
  is converted
- What was converted is written at once
- A document of a newer version is left as it is. Its version and what is
  unknown in it survive, also when an older app saves it

## What the tests have found

- The tree replaces a map only by one of the same type. A literal such as
  `{'height': 1}` is a `Map<String, int>`, and loading over it failed. The
  store now exchanges it for an equal map first

## Open Points

- A damaged document throws. The app decides what to do with it
- Documents cannot be listed or deleted
- A history kept for undo must be emptied when the document is exchanged
