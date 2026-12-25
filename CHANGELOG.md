# Changelog

## Unreleased

### Changed

- Save a node with the nodes below it as a document

Add SubtreeStore, which saves keys, order and values of all nodes
Add TreeDirectory to list and delete documents
Write with a delay
Choose what happens when a document is missing

## 1.0.0 - 2026-12-24

### Added

- Add the initial version

### Changed

- Save the values of a tree node as a document
- Load, save once per turn, exchange and reload a document
- Lead old documents to the current format with steps
- Add a storage interface and a storage in memory
