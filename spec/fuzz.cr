# Fuzzes the unpackers and `MessagePack::Copy`:
#
#   crystal run --release spec/fuzz.cr -- [SECONDS] [SEED]
require "../src/message_pack"

enum Color
  Red
  Green
end

class Point
  include MessagePack::Serializable
  property x : Int32
  property name : String?
  property tags : Hash(String, Int32?) = {} of String => Int32?
  property child : Point?

  def initialize(@x, @name, @child = nil)
  end
end

class Row
  include MessagePack::ArraySerializable
  property a : Int64
  property b : Array(String)
  property c : Row?

  def initialize(@a, @b, @c = nil)
  end
end

# Hides the size of its data and returns few bytes per read.
class Trickle < IO
  def initialize(bytes : Bytes)
    @io = IO::Memory.new(bytes)
  end

  def read(slice : Bytes) : Int32
    @io.read(slice[0, Math.min(slice.size, 3)])
  end

  def write(slice : Bytes) : Nil
    raise "read only"
  end
end

class Fuzzer
  HEADERS = Bytes[0xc1, 0xc4, 0xc5, 0xc6, 0xc7, 0xc8, 0xc9, 0xca, 0xcb, 0xcf, 0xd3, 0xd4, 0xd8, 0xd9, 0xda, 0xdb, 0xdc, 0xdd, 0xde, 0xdf, 0xff, 0x7f, 0x80, 0x91]

  getter cases = 0

  def initialize(seed : UInt64)
    @random = Random::PCG32.new(seed)
  end

  def value(depth = 0) : MessagePack::Type
    result = case @random.rand(depth > 5 ? 9 : 12)
             when 0 then nil
             when 1 then @random.next_bool
             when 2 then @random.rand(Int64::MIN..Int64::MAX) >> @random.rand(64)
             when 3 then @random.rand(UInt64) >> @random.rand(64)
             when 4 then @random.rand
             when 5 then @random.rand.to_f32.to_f64
             when 6 then "é" * size
             when 7 then @random.random_bytes(size)
             when 8 then @random.rand(-40..200).to_i64
             when 9, 10
               Array(MessagePack::Type).new(@random.rand(20)) { value(depth + 1) }
             else
               hash = {} of MessagePack::Type => MessagePack::Type
               @random.rand(20).times { hash[value(depth + 2)] = value(depth + 1) }
               hash
             end
    result.as(MessagePack::Type)
  end

  private def size
    @random.rand(50) == 0 ? @random.rand(70_000) : @random.rand(40)
  end

  private def point(depth = 0) : Point
    result = Point.new(@random.rand(Int32), @random.next_bool ? "n" : nil, depth < 3 && @random.next_bool ? point(depth + 1) : nil)
    result.tags["a"] = nil if @random.next_bool
    result
  end

  private def row(depth = 0) : Row
    Row.new(@random.rand(Int64), ["x"] * @random.rand(4), depth < 3 && @random.next_bool ? row(depth + 1) : nil)
  end

  private def input : Bytes
    case @random.rand(8)
    when 0 then point.to_msgpack
    when 1 then row.to_msgpack
    when 2 then {"a" => 1, "b" => nil}.to_msgpack
    when 3 then @random.random_bytes(@random.rand(1..40))
    when 4 then Bytes[0xc7, 2, 5, 1, 2] + value(4).to_msgpack
    else        value.to_msgpack
    end
  end

  private def mutate(bytes : Bytes) : Bytes
    bytes = bytes.dup
    @random.rand(4).times do
      break if bytes.empty?
      at = @random.rand(bytes.size)
      case @random.rand(5)
      when 0 then bytes[at] = @random.rand(UInt8)
      when 1 then bytes[at] = HEADERS.sample(@random)
      when 2 then bytes = bytes[0, at]
      when 3 then bytes = bytes[0, at] + Bytes[HEADERS.sample(@random)] + bytes[at..]
      else        bytes = bytes[0, at] + bytes[(at + 1)..]
      end
    end
    bytes
  end

  # Returns the packed result and the position after it, or `nil` for an expected error.
  private def attempt(io : IO, typed = false, &)
    result = yield
    {result, io.is_a?(IO::Memory) ? io.pos : 0}
  rescue MessagePack::UnpackError | IO::EOFError
    nil
  rescue ex : OverflowError | ArgumentError | Time::Format::Error
    raise ex unless typed
    nil
  end

  private def check(condition, message)
    raise message unless condition
  end

  def run_one
    @cases += 1
    generated = value.to_msgpack
    check MessagePack::IOUnpacker.new(generated).read.to_msgpack == generated, "round trip" if @cases % 4 == 0
    verify mutate(input)
  end

  def verify(bytes : Bytes)
    io = IO::Memory.new(bytes)
    read = attempt(io) { MessagePack::IOUnpacker.new(io).read.to_msgpack }
    io = IO::Memory.new(bytes)
    node = attempt(io) { MessagePack::IOUnpacker.new(io).read_node }
    io = IO::Memory.new(bytes)
    skip = attempt(io) { MessagePack::IOUnpacker.new(io).skip_value }
    io = IO::Memory.new(bytes)
    zero = attempt(io) { MessagePack::IOUnpacker.new(io, true).read.to_msgpack }
    io = Trickle.new(bytes)
    slow = attempt(io) { MessagePack::IOUnpacker.new(io).read.to_msgpack }
    io = IO::Memory.new(bytes)
    copy = attempt(io) do
      target = IO::Memory.new
      MessagePack::Copy.new(io, target).copy_object
      target.to_slice
    end

    check read == zero, "zero copy differs from read"
    check read.try(&.[0]) == slow.try(&.[0]), "stream differs from memory"
    check node.nil? == skip.nil?, "read_node and skip_value disagree"
    if node && skip
      check node[1] == skip[1], "read_node and skip_value end apart"
      check copy == {bytes[0, node[1]], node[1]}, "copy differs from its source"
    end
    if read
      check node && node[1] == read[1], "read and read_node end apart"
      check MessagePack::IOUnpacker.new(read[0]).read.to_msgpack == read[0], "repacked value is unstable"
    end

    {% for type in ["Point", "Row", "Color", "Array(Int32)", "Hash(String, Int32?)", "Hash(Int32, String)", "Tuple(Int32, String)", "NamedTuple(a: Int32, b: Int32?)", "Array(Point | Row | Int32)", "Set(String)", "MessagePack::Any", "Bytes", "Float64", "Time"] %}
      io = IO::Memory.new(bytes)
      if result = attempt(io, true) { ({{ type.id }}).from_msgpack(io) }
        packed = result[0].to_msgpack
        check ({{ type.id }}).from_msgpack(packed).to_msgpack == packed, "{{ type.id }} does not round trip"
      end
    {% end %}
  rescue ex
    STDERR.puts "input: #{bytes.size > 400 ? "#{bytes.size} bytes, #{bytes[0, 400].hexstring}..." : bytes.hexstring}"
    raise ex
  end
end

seconds = (ARGV[0]? || "10").to_i
seed = (ARGV[1]? || Random.rand(UInt32).to_s).to_u64
fuzzer = Fuzzer.new(seed)
start = Time.instant
begin
  while (Time.instant - start).total_seconds < seconds
    fuzzer.run_one
  end
rescue ex
  STDERR.puts "seed #{seed}, case #{fuzzer.cases}: #{ex.inspect_with_backtrace}"
  exit 1
end
puts "seed #{seed}: #{fuzzer.cases} cases, no failures"
