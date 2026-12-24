# SoA and Arena Patterns

Patterns for storing bulk data contiguously and replacing pointer links with indices.

## AoS vs SoA

**Array of Structs (AoS):** one vector of records.

```rust
struct Particle { x: f32, y: f32, vx: f32, vy: f32, mass: f32, color: u32 }
let mut particles: Vec<Particle> = Vec::new();
```

**Struct of Arrays (SoA):** one vector per field.

```rust
#[derive(Default)]
struct Particles {
    x: Vec<f32>,
    y: Vec<f32>,
    vx: Vec<f32>,
    vy: Vec<f32>,
    mass: Vec<f32>,
    color: Vec<u32>,
}

impl Particles {
    fn len(&self) -> usize { self.x.len() }

    fn push(&mut self, x: f32, y: f32, vx: f32, vy: f32, mass: f32, color: u32) {
        self.x.push(x); self.y.push(y); self.vx.push(vx); self.vy.push(vy);
        self.mass.push(mass); self.color.push(color);
    }

    fn step(&mut self, dt: f32) {
        for ((x, vx), (y, vy)) in self.x.iter_mut().zip(&self.vx).zip(self.y.iter_mut().zip(&self.vy)) {
            *x += vx * dt;
            *y += vy * dt;
        }
    }
}
```

`step` touches only position and velocity columns; `mass` and `color` are never loaded.

### Decision guide

| Access pattern | Prefer |
|---|---|
| Loop reads 1–2 fields of many elements | SoA |
| Loop reads/writes whole records | AoS |
| Frequent insertion/removal of individual records | AoS, or SoA with `swap_remove` applied to every column |
| Needs SIMD-friendly contiguous lanes | SoA |
| Records passed around individually | AoS |
| Mixed: some fields hot together, others cold | Hybrid: split hot fields into their own arrays, keep cold fields in a side array |

### Keeping SoA consistent

- Encapsulate columns in one struct; expose `push`, `swap_remove`, `len`.
- Debug-assert equal lengths after bulk operations.
- Removing with `swap_remove` changes indices; update external indices or use handles.

## Arena with index handles

Replace pointer links with indices into contiguous storage.

```rust
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct NodeId(u32);

pub struct Node {
    pub value: i64,
    pub children: Vec<NodeId>,
}

#[derive(Default)]
pub struct Arena {
    nodes: Vec<Node>,
}

impl Arena {
    pub fn insert(&mut self, value: i64) -> NodeId {
        let id = NodeId(self.nodes.len() as u32);
        self.nodes.push(Node { value, children: Vec::new() });
        id
    }

    pub fn get(&self, id: NodeId) -> &Node { &self.nodes[id.0 as usize] }
    pub fn get_mut(&mut self, id: NodeId) -> &mut Node { &mut self.nodes[id.0 as usize] }

    pub fn add_child(&mut self, parent: NodeId, child: NodeId) {
        self.nodes[parent.0 as usize].children.push(child);
    }
}
```

Benefits:

- Nodes live in one contiguous allocation, improving locality during traversal in insertion order.
- Handles are `Copy`, small, and avoid `Rc<RefCell<_>>` borrow checks and reference counting.
- Cycles and parent links are easy and safe, because handles are plain data.
- Serialization is straightforward.

Costs:

- Every access goes through the arena, so APIs take `&Arena` or `&mut Arena`.
- Removing nodes leaves holes; indices must stay valid or be checked.

## Generational handles for removal

When nodes are removed and slots reused, a stale handle could refer to a new node in the same slot. Add a generation counter.

```rust
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct Handle { index: u32, generation: u32 }

struct Slot<T> { generation: u32, value: Option<T> }

#[derive(Default)]
pub struct GenArena<T> { slots: Vec<Slot<T>>, free: Vec<u32> }

impl<T> GenArena<T> {
    pub fn insert(&mut self, value: T) -> Handle {
        if let Some(index) = self.free.pop() {
            let slot = &mut self.slots[index as usize];
            slot.value = Some(value);
            Handle { index, generation: slot.generation }
        } else {
            let index = self.slots.len() as u32;
            self.slots.push(Slot { generation: 0, value: Some(value) });
            Handle { index, generation: 0 }
        }
    }

    pub fn get(&self, h: Handle) -> Option<&T> {
        let slot = self.slots.get(h.index as usize)?;
        if slot.generation == h.generation { slot.value.as_ref() } else { None }
    }

    pub fn remove(&mut self, h: Handle) -> Option<T> {
        let slot = self.slots.get_mut(h.index as usize)?;
        if slot.generation != h.generation { return None; }
        let value = slot.value.take()?;
        slot.generation = slot.generation.wrapping_add(1);
        self.free.push(h.index);
        Some(value)
    }
}
```

Notes:

- Removal creates holes; iteration over all live nodes must skip empty slots. If removal is frequent and iteration is hot, consider compaction with handle remapping.
- Wrapping generations can theoretically alias after billions of reuse cycles of one slot; for long-running systems, retire slots instead of reusing them after wrap-around.
- Check bounds and generation on every lookup; returning `Option` makes stale handles safe.

## Checklist

- [ ] Hot loop access pattern identified (which fields, how many elements)
- [ ] AoS/SoA choice based on that pattern and measured
- [ ] SoA invariants encapsulated
- [ ] Pointer links replaced by indices only where traversal locality or safety improves
- [ ] Removal semantics defined (holes, `swap_remove`, generations)
- [ ] Before/after profile or counter data recorded
