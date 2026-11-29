# data

`tables.gd` holds every balance number: economy constants, terrain,
weapons, unit classes, buildings, research and opponent levels.

Rules for this folder:

- Named columns, one table per kind of thing. Integers only.
- `Tables.validate()` checks every table; a test runs it.
- Research text is generated from the numbers, so it cannot drift.
