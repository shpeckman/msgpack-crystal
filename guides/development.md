---
title: Development
description: Running the checks, the fuzzer and the benchmarks
tags: [development]
---

# Development

[Packager](https://github.com/shpeckman/Packager) checks the formatting, runs the specs and compiles the examples:

```sh
packager run test
```

After changes to an unpacker or to `MessagePack::Copy`, also run the fuzzer, here for 30 seconds:

```sh
crystal run --release spec/fuzz.cr -- 30
```

`bench/` holds the benchmarks. From within that folder, `sh run.sh` compiles and runs them. It also runs the Ruby versions, which need Ruby with the `msgpack` gem.
