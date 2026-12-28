---
title: Untrusted input
description: Built-in limits, the errors to rescue, and what the application has to check
tags: [security, errors]
---

# Untrusted input

## What is limited

- **Memory:** the lengths that the input claims do not decide how much is allocated. Buffers grow with the data that arrives.
- **Nesting:** arrays and maps nested deeper than `MessagePack::MAX_NESTING` (512) raise `MessagePack::UnpackError`.

The total size is not limited. Reading from a socket, set a limit yourself:

```crystal
require "msgpack"

def read_limited(io : IO) : MessagePack::Any
  MessagePack.unpack(IO::Sized.new(io, 1_048_576))
end

read_limited(IO::Memory.new({a: 1}.to_msgpack)) # => {"a" => 1}
```

A longer value then fails like a truncated one.

## Errors

Not every failure is a `MessagePack::Error`:

| Input                                             | Raises                                                |
|---------------------------------------------------|-------------------------------------------------------|
| wrong type, missing or unknown key                | `MessagePack::TypeCastError`                          |
| invalid byte, too deep, binary too long           | `MessagePack::UnpackError` or a subclass              |
| ends before a value                               | `MessagePack::EofError`, a `MessagePack::UnpackError` |
| ends within a string, number, binary or extension | `IO::EOFError`                                        |
| number too large for the type                     | `OverflowError`                                       |
| text that is no valid time                        | `Time::Format::Error`                                 |
| unknown name or value of an enum                  | `ArgumentError`                                       |

```crystal
require "msgpack"

def parse(bytes : Bytes) : Array(Int8)?
  Array(Int8).from_msgpack(bytes)
rescue MessagePack::Error | IO::EOFError | OverflowError | ArgumentError | Time::Format::Error
  nil
end

parse([1, 2].to_msgpack) # => [1, 2]
parse([300].to_msgpack)  # => nil
parse(Bytes[0x91])       # => nil
```

## What is not checked

- Strings may hold invalid UTF-8. Check with `String#valid_encoding?`.
- Of a key that appears twice in a map, the last value wins.
- Bytes after the first value are ignored.
