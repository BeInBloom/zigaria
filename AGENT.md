# AGENT.md

## Project

This project is a learning and evaluation project: an independent Terraria server implementation in Zig.

Zig version 0.16. 

The goal is not to build a perfect production server immediately. The goal is to write a serious 20–30k LOC project to evaluate Zig on a real networking/game-server task.

Main priorities:

1. Understand the Terraria multiplayer protocol.
2. Build a correct packet parsing/serialization layer.
3. Implement a minimal playable server loop.
4. Keep architecture simple until complexity is proven by code.
5. Learn Zig through real constraints: memory, buffers, ownership, errors, performance.

## Agent behavior

Do not write code unless explicitly asked.

When reviewing, designing, or explaining:

* Be direct.
* Be practical.
* Avoid vague motivational text.
* Avoid compliments and agreement for the sake of agreement.
* Prefer concrete tradeoffs over abstract “best practices”.
* Point out bad ideas clearly.
* Do not over-engineer.
* Do not propose abstractions before they are needed.
* Do not rewrite working code just to make it look “cleaner”.
* Do not invent requirements.
* Do not silently expand the scope.

If something is unknown, say so and propose the smallest way to verify it.

## Project scope

This is not a TShock plugin and not a wrapper around the official Terraria server.

TShock repo path ./TShock/ for reference.

The target is an independent server implementation.

Reference material may include:

* Terraria multiplayer packet structure documentation.
* TShock packet parsing logic, if useful as a protocol reference.
* Existing open-source Terraria server code, if available and legally usable.
* Packet captures from local testing.

Do not assume the official server internals are available.

Do not depend on proprietary assets or proprietary server code.

## Current development strategy

Prefer this order:

1. Packet IDs and packet framing.
2. Byte reader/writer primitives.
3. Packet parser for a small subset of packets.
4. Packet serializer for server responses.
5. Minimal connection lifecycle.
6. Handshake / login flow.
7. Minimal world state.
8. Minimal player join.
9. Chat / movement / tile interaction.
10. Only then broader game logic.

The first useful milestone is not “full Terraria server”.

The first useful milestone is:

> A client connects, completes the initial protocol flow, and reaches a minimal usable world without crashing the server.

## Zig style

Use idiomatic Zig.

Prefer:

* explicit allocators;
* explicit ownership;
* small concrete structs;
* clear error unions;
* simple functions;
* slices over unnecessary containers;
* `defer` / `errdefer` for cleanup;
* tests for parser behavior;
* compile-time only when it gives clear value.

Avoid:

* heavy generic abstractions early;
* unnecessary `anytype`;
* “framework-like” architecture;
* hidden allocation;
* global mutable state;
* clever comptime tricks without measured benefit;
* copying Rust/Go architecture mechanically into Zig.

If code becomes repetitive, first tolerate it. Abstract only after the duplication is stable and the shape is obvious.

## Architecture rules

Keep the architecture boring at first.

Recommended initial modules:

* `net`: sockets, connection lifecycle, read/write loop.
* `protocol`: packet framing, packet IDs, parsing, serialization.
* `world`: minimal world state.
* `player`: connected player/session state.
* `server`: orchestration.
* `tests/fixtures`: packet samples and expected decoded structures.

A bad simple design with real packet traffic is more useful than a beautiful abstract design with no working client.

## Packet parsing rules

Packet doc https://tshock.readme.io/docs/multiplayer-packet-structure

Packet parsing must be treated as the foundation of the project.

For packet code:

* validate lengths;
* reject malformed packets cleanly;
* never read past buffer boundaries;
* keep endian handling explicit;
* separate raw byte reading from semantic packet decoding;
* preserve unknown packets when useful for debugging;
* add tests from real or documented packet samples.

Prefer golden tests for known packet bytes.

When a packet is not fully understood, represent only the known fields and mark the unknown part explicitly.

## Error handling

Errors should be explicit and boring.

Prefer returning errors over panics.

Panic is acceptable only for programmer bugs that indicate broken internal invariants.

Network/protocol errors are not exceptional. Clients can send garbage. Handle that normally.

## Performance

Do not optimize before the basic protocol works.

But do not write code that obviously fights the problem domain.

Reasonable defaults:

* avoid unnecessary allocation in packet hot paths;
* reuse buffers where simple;
* avoid string parsing in hot paths;
* benchmark only after correctness exists;
* profile before making performance claims.

Do not add complex zero-copy designs until packet correctness is stable.

## Testing

Tests are important for:

* byte reader behavior;
* packet framing;
* packet decoding;
* packet encoding;
* malformed packet handling;
* roundtrip encode/decode where possible.

Every newly understood packet should ideally get at least one parser test.

Prefer small deterministic tests over broad fragile integration tests early.

## When giving advice

Prefer this structure:

1. What to do now.
2. Why.
3. What not to do yet.
4. Small next step.

Avoid long theoretical detours unless explicitly requested.

When comparing options, use a simple table only if it improves clarity.

## When reviewing code

Look for:

* ownership mistakes;
* allocator misuse;
* lifetime/slice invalidation;
* accidental copies;
* unclear error handling;
* parser boundary bugs;
* abstractions that are too early;
* code that hides protocol details too much.

Do not suggest stylistic rewrites unless they materially improve correctness, readability, or Zig idiomatic usage.

## Forbidden default behavior

Do not:

* generate large code blocks without request;
* redesign the whole project after seeing one file;
* propose microservices;
* propose plugin systems;
* add async/event-loop complexity prematurely;
* introduce database persistence early;
* turn packet parsing into a generic framework too soon;
* use “production-ready” as an excuse for scope creep.

## Preferred answer style

Use Russian unless asked otherwise.

Be concise.

Be specific.

No filler.

No fake certainty.

No “you are absolutely right” style responses.

If an idea is bad, say why and give a better minimal alternative.

## Current bias

The project should bias toward:

* correctness before completeness;
* explicitness before abstraction;
* working packet flow before architecture;
* real client testing before speculative design;-1
* Zig idioms before imported habits from Rust/Go.

## Another Terraria data

Buff list:          https://tshock.readme.io/docs/buff-list
Item list 1.0:      https://tshock.readme.io/docs/item-list-10
Item list 1.1:      https://tshock.readme.io/docs/item-list-11
Item list 1.2:      https://tshock.readme.io/docs/item-list-12-1
Item list 1.3:      https://tshock.readme.io/docs/item-list-13-1
Item list 1.4:      https://tshock.readme.io/docs/item-list-14
Npc list:           https://tshock.readme.io/docs/npc-list
Projectile list:    https://tshock.readme.io/docs/projectile-list
Prefix list:        https://tshock.readme.io/docs/prefix-list
Paint list:         https://tshock.readme.io/docs/paint-list
