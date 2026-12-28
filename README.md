# MessagePack

MessagePack implementation in Crystal.

A fork of [crystal-community/msgpack-crystal](https://github.com/crystal-community/msgpack-crystal), with these changes since 1.3.5:

- Decoding from `Bytes` and `String` reads the input directly instead of through an `IO`.
- Lengths claimed by the input no longer decide how much memory is allocated.
- Truncated, malformed and too deeply nested input raises instead of misbehaving.
- `MessagePack::Any` compares and hashes by its raw value.

See the [changelog](CHANGELOG.md) for details.

## Installation

Add this to your application's `shard.yml`:

```yaml
dependencies:
  msgpack:
    github: shpeckman/msgpack-crystal
```

The shard is still called `msgpack` and is required the same way. A project cannot use both: if another dependency asks for the original, point `msgpack` to this fork in a `shard.override.yml`.

## Usage

```crystal
require "msgpack"

class Location
  include MessagePack::Serializable

  property lat : Float64
  property lng : Float64
end

class House
  include MessagePack::Serializable

  property address : String
  property location : Location?
end

house = House.from_msgpack({address: "Road12", location: {lat: 12.3, lng: 34.5}}.to_msgpack)
p house
# => <House:0x1b06de0 @address="Road12", @location=#<Location:0x1b06dc0 @lat=12.3, @lng=34.5>>

p house.to_msgpack
# => Bytes[130, 167, 97, 100, 100, 114, 101, 115, 115, 166, 82, 111, 97, 100, ...

house.address = "Something"
house = House.from_msgpack(house.to_msgpack)
p house
# => #<House:0x13f0d80 @address="Something", @location=#<Location:0x13f0d60 @lat=12.3, @lng=34.5>>

house = House.from_msgpack({"address" => "Crystal Road 1234"}.to_msgpack)
p house
# => <House:0x1b06d80 @address="Crystal Road 1234", @location=nil>
```

## Guides

- [Serialization](guides/serialization.md): field options, arrays instead of maps, untyped values, streams and extension types
- [Untrusted input](guides/untrusted-input.md): limits, errors and what to check yourself
- [Development](guides/development.md): checks, fuzzer and benchmarks

The [examples](examples) folder has complete programs.

## Msgpack-RPC

[implemented by simple_rpc shard](https://github.com/kostya/simple_rpc)

## License

Copyright 2015 Benoist Claassen and contributors.

Licensed under either the [MIT License](LICENSE-MIT) or the [Apache License 2.0](LICENSE-APACHE), at your option. The original project names Apache 2.0 in its README and MIT in its `shard.yml`; this fork passes on both.
