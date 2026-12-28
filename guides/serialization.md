---
title: Serialization
description: Mapping types to maps and arrays, field options, untyped values, streams and extension types
tags: [serialization, streams]
---

# Serialization

## Types as maps

`MessagePack::Serializable` writes an object as a map from variable names to values. `MessagePack::Field` changes single variables:

```crystal
require "msgpack"

struct Event
  include MessagePack::Serializable

  @[MessagePack::Field(key: "n")]
  getter name : String

  @[MessagePack::Field(converter: Time::Format.new("%F"))]
  getter day : Time

  @[MessagePack::Field(emit_null: true)]
  getter note : String?

  @[MessagePack::Field(ignore: true)]
  getter cached : Bool = false

  getter seats : Int32 = 10
end

event = Event.from_msgpack({n: "Launch", day: "2026-01-02"}.to_msgpack)
event.seats                          # => 10
MessagePack.unpack(event.to_msgpack) # => {"n" => "Launch", "day" => "2026-01-02", "note" => nil, "seats" => 10}
```

| Option      | Effect                                                               |
|-------------|----------------------------------------------------------------------|
| `key`       | name in the map, instead of the variable's name                      |
| `converter` | object with `from_msgpack(unpacker)` and `to_msgpack(value, packer)` |
| `emit_null` | writes `nil` instead of leaving the key out                          |
| `ignore`    | neither reads nor writes the variable                                |

`@[MessagePack::Serializable::Options(emit_nulls: true)]` on the type turns on `emit_null` for all its variables.

A missing key uses the default value, or `nil` if the type allows it. Otherwise it raises `MessagePack::TypeCastError`. Unknown keys are skipped, unless the type includes one of these modules:

| Module                                | Effect                                                        |
|---------------------------------------|---------------------------------------------------------------|
| `MessagePack::Serializable::Strict`   | unknown keys raise `MessagePack::TypeCastError`               |
| `MessagePack::Serializable::Unmapped` | unknown keys are kept in `msgpack_unmapped` and written again |
| `MessagePack::Serializable::Presence` | `key_present?(:name)` tells a missing key from a `nil` value  |

## Choosing a type by a field

```crystal
require "msgpack"

abstract class Shape
  include MessagePack::Serializable

  use_msgpack_discriminator "type", {circle: Circle, square: Square}
end

class Circle < Shape
  getter radius : Int32
end

class Square < Shape
  getter side : Int32
end

Shape.from_msgpack({type: "circle", radius: 2}.to_msgpack).class # => Circle
```

The field itself is not written back, unless the type declares it as a variable.

## Types as arrays

`MessagePack::ArraySerializable` leaves out the names, which is smaller. Both sides must agree on the order, which is the order of declaration or the `id` of each field:

```crystal
require "msgpack"

struct Point
  include MessagePack::ArraySerializable

  @[MessagePack::Field(id: 1)]
  getter lat : Float64

  @[MessagePack::Field(id: 0)]
  getter lng : Float64
end

Point.from_msgpack([12.5, 34.5].to_msgpack).lat # => 34.5
```

## Untyped values

`MessagePack.unpack` returns a `MessagePack::Any`:

```crystal
require "msgpack"

data = MessagePack.unpack({name: "x", list: [1, 2]}.to_msgpack)
data["name"].as_s          # => "x"
data.dig("list", 1).as_i   # => 2
data["none"]?              # => nil
```

## Streams

An unpacker reads one value after another from an `IO`. `MessagePack::Copy` passes a value on without building it:

```crystal
require "msgpack"

io = IO::Memory.new
{1, "two", [3]}.each(&.to_msgpack(io))
io.rewind

unpacker = MessagePack::IOUnpacker.new(io)
unpacker.read           # => 1
String.new(unpacker)    # => "two"

target = IO::Memory.new
MessagePack::Copy.new(IO::Memory.new([3].to_msgpack), target).copy_object
target.to_slice # => Bytes[145, 3]
```

## Binary data without copying

`from_msgpack(bytes, zero_copy: true)` returns binaries that point into *bytes*. Changing *bytes* later changes them too.

## Extension types

`Packer#write_ext` and `Unpacker#read_ext` write and read application-defined types. [examples/ext.cr](../examples/ext.cr) shows a complete type.
