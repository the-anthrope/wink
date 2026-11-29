# How units move

Everything here lives in `game/sim/world.gd` unless another file is named.
The rules are the same for every side, the opponent included. Tests are in
`game/tests/test_sim.gd`.

## The ground and the clock

- The map is a grid of cells. The simulation runs 10 ticks a second.
- A cell holds **up to 4 soldiers** (each in a slot of its own) **or 1
  vehicle**, never both.
- A unit moves one cell at a time, in any of 8 directions, never cutting a
  corner past blocked ground.
- A step takes the unit's period (`Tables.UNITS[...]["period"]`, in tenths
  of a tick: a Rifleman's is 70, so 7 ticks a cell). Rough ground adds to
  it, a road takes 15% off, a diagonal step takes 1.4 times as long.
- A unit enters its next cell at once and spends the step walking into it;
  the view draws the walk.

## One order, three ways to carry it out

A move or attack-move order goes to `_do_move`. It sorts the units ordered
into three kinds and gives every one a place of its own at the far end:

| Who | How they go | Where they end |
|---|---|---|
| A packed bundle | **March**: the whole shape shifts as one | Its shape, set down at the point, then closed up |
| Three or more others of one kind | A shared **flow field** to the point, then a short path each | A place in the bundle at the point |
| Anyone else | A **path** of its own (A*) | A place in the bundle at the point |

If you ordered a point the units cannot reach (across water, inside
walls), the order goes to the nearest point they can reach instead, and
nobody marches.

## What counts as a packed bundle

`_march_plan` sorts the units ordered into clumps, then keeps only the
clumps that are real bundles. A bundle must be all of these:

- **Touching**: its units stand in the same or neighbouring cells. Any gap
  breaks a clump in two (`MARCH_LINK`).
- **Tight**: it takes up no more cells than it needs (4 soldiers to a
  cell, a vehicle to itself), give or take one cell in five
  (`_march_tight`).
- **Not a line**: a row, column or diagonal three times as long as it is
  wide is a file, not a bundle (`_march_line`).
- **A real share**: at least a quarter of the units ordered, and at least 2.

And the selection as a whole marches only if **at least half of it** stands
in bundles. A mostly scattered selection does not march at all: everyone
makes their own way, they pack at the point, and the *next* order is a
march.

One selection can hold several bundles. Each is a march of its own.

## The march

- **The largest bundle takes the point**: its middle is set on the point
  ordered. Every unit keeps its offset from that middle.
- **Each other bundle is set down whole beside it**, on the side it comes
  from, at the nearest spot that holds all of it (`_march_fit`).
- **One line of steps for the whole body**, so everyone turns and steps
  alike. A soldier also keeps his slot inside his cell.
- **One pace**: the body moves at its slowest member's pace (`u_slow`).
- **One start**: everyone steps off in the same tick. Units already on a
  step finish it first; the body waits for them, at most 8 ticks
  (`MARCH_WAIT`). So a body already moving takes a new order as one.
- **No ripple**: when a unit's next cell is held by a mate on the same
  march, the mate steps first, then the unit, in the same tick
  (`_march_pull`).

Who drops out of the march:

- A unit whose place at the far end is rock, water or a building is sent
  to the point the usual way.
- A unit whose straight line is barred keeps its place and finds its own
  way to it.
- A unit blocked on the way by someone outside the march looks for a way
  round and goes on at its own pace.

## Closing up when a march ends

When a body's march ends, it closes up round the point (`_close_up`). Each
body does this when its own march ends, so bodies arriving at different
times each close up in turn.

- Its units are taken nearest the point first.
- Each takes the free place nearest the point, if that is nearer than
  where the march set it down.
- A place counts as free only if no one stands on it or is bound for it.

So a bundle set down beside another closes the gap, a shape that was not
round becomes so, and several bundles end as one close group. A bundle
that is already round and tight does not move again.

## Packing at the point

Units that did not march are given places by `_pack_plan`:

- **Exactly the room needed**: the cells nearest the point, as many as the
  group needs standing close.
- **Only ground joined to the point** (`_joined`): never a place behind a
  wall or a rock face that happens to be near.
- **Shared places** (`_held_cells`): every unit knows where every other
  stands or is bound, so no place is given twice. This holds across
  separate orders too: a unit sent later joins the group at its edge.
- **Nearest reserves first**: the unit that will arrive first (by distance
  and speed) reserves first and takes the free place nearest the point.
  The bundle fills from its middle outwards.
- Vehicles get the cells on the side the vehicles come from, soldiers
  theirs.

A unit kept off its place (`_resettle`, up to 4 times an order):

1. If the place is still its own, it goes round whoever stands between,
   or waits a moment for someone crossing it.
2. If the place is another's now, or cannot be got onto, it takes the
   nearest place that is free and no one's.

It never simply stops two cells short.

## Paths, fields and crowds

- **Paths**: A* over the grid (`pathfinder.gd`), at most 4 new paths a
  tick, so a big group does not stall the game.
- **Flow fields**: a group of 3 or more shares one field of distances to
  the point. A unit follows it until it is within 3 cells of its own place
  or 5 of the point, then finishes on a short path.
- **Blocked by a friend**: a unit waits a few ticks. If the friend is
  idle, it is asked to make room (`_make_way`). After that the unit looks
  for a way round the crowd.
- **A goal that cannot be reached**: after several tries the unit goes as
  near as it can and stops there.

## In a fight

- **Move** orders keep moving; the unit fires on the way if it can.
- **Attack-move** orders stop to fight anything in range, then go on to
  where they were sent. The order is never forgotten.
- **Idle units** chase up to 7 cells from their post, then go back to it.
- **Stepping up** (`_press_forward`): a unit firing from where it stands,
  with a friend held up behind it, steps one cell nearer its target so
  the friend can come into range. At most 2 cells for one target, and only
  while its health is over 60%: the fresh go forward, the hurt hold.
  Artillery never steps up.

## The numbers

| Constant | Value | Meaning |
|---|---|---|
| `INF_SLOTS` | 4 | Soldiers to a cell |
| `MARCH_LINK` | 1 | Cells apart, at most, for units of one clump |
| `MARCH_SLACK` | 3 | Cells beyond a clump's own room that still count as part of it |
| `MARCH_WAIT` | 8 | Ticks at most a body waits to step off together |
| `MARCH_RINGS` | 14 | How far from the point a second bundle may be set down |
| `SETTLE_TRIES` | 4 | Tries a unit kept off its place gets, for one order |
| `FIELD_GROUP` | 3 | Units of one kind that share a flow field |
| `PATHS_PER_TICK` | 4 | New paths worked out a tick |
| `PRESS_CELLS` | 2 | Cells a fighting unit steps up, for one target |
| `PRESS_HEALTH_PCT` | 60 | Health a unit needs to step up |
| `Tables.LEASH` | 7 | Cells an idle unit chases from its post |

## Where to look

| Function | What it does |
|---|---|
| `_do_move` | Takes an order apart: marches, seats, fields |
| `_march_plan`, `_march_core`, `_march_tight`, `_march_line` | Finds the bundles |
| `_march_body`, `_march_fit` | Plans a bundle's shift and where a second one lands |
| `_march_pull`, `_march_mate_in` | Keeps a body stepping in one tick |
| `_close_up` | Closes a body up when its march ends |
| `_pack_plan`, `_joined`, `_held_cells` | Hands out places at the point |
| `_resettle` | Finds a unit another place when it is kept off its own |
| `_advance`, `_follow_field`, `_compute_path` | One unit's step, tick by tick |
| `_make_way`, `_press_forward` | Friends making room, and the front stepping up |
