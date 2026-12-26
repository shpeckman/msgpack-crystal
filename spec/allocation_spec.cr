require "./spec_helper"

private def allocated(&) : UInt64
  before = GC.stats.total_bytes
  yield
  GC.stats.total_bytes - before
end

private LIMIT = 4_000_000

# Hides the remaining size, like a socket.
private class StreamIO < IO
  def initialize(bytes : Bytes)
    @io = IO::Memory.new(bytes)
  end

  def read(slice : Bytes)
    @io.read(slice[0, Math.min(slice.size, 1000)])
  end

  def write(slice : Bytes) : Nil
    raise IO::Error.new("read only")
  end
end

describe "claimed lengths" do
  {65_535, 65_536, 65_537, 131_072, 300_001}.each do |size|
    it "reads #{size} bytes of string, binary and ext" do
      string = String.build { |io| size.times { |i| io << ('a' + i % 26) } }
      String.from_msgpack(string.to_msgpack).should eq(string)
      String.from_msgpack(StreamIO.new(string.to_msgpack)).should eq(string)
      Bytes.from_msgpack(string.to_slice.to_msgpack).should eq(string.to_slice)
      Bytes.from_msgpack(StreamIO.new(string.to_slice.to_msgpack)).should eq(string.to_slice)

      io = IO::Memory.new
      io.write_byte(0xc9_u8)
      io.write_bytes(size.to_u32, IO::ByteFormat::BigEndian)
      io.write_byte(5_u8)
      io.write(string.to_slice)
      token = MessagePack::Lexer.new(io.rewind).read_token.as(MessagePack::Token::ExtT)
      token.type_id.should eq(5)
      token.bytes.should eq(string.to_slice)
    end
  end

  it "reads containers above the reserved capacity" do
    array = (0...5000).to_a
    hash = array.to_h { |i| {i, i} }
    Array(Int32).from_msgpack(array.to_msgpack).should eq(array)
    Hash(Int32, Int32).from_msgpack(hash.to_msgpack).should eq(hash)
    MessagePack::Any.from_msgpack(array.to_msgpack).should eq(array)
    MessagePack::Any.from_msgpack(hash.to_msgpack).should eq(hash)
  end

  {
    "string" => UInt8[0xdb, 0x7f, 0xff, 0xff, 0xff, 0x61],
    "binary" => UInt8[0xc6, 0x7f, 0xff, 0xff, 0xff, 0x61],
    "ext"    => UInt8[0xc9, 0x7f, 0xff, 0xff, 0xff, 0x05, 0x61],
  }.each do |name, bytes|
    it "does not allocate the length a truncated #{name} claims" do
      data = Bytes.new(bytes.to_unsafe, bytes.size)
      allocated do
        expect_raises(IO::EOFError) { MessagePack::Lexer.new(IO::Memory.new(data)).read_token }
        expect_raises(IO::EOFError) { MessagePack::Lexer.new(StreamIO.new(data)).read_token }
      end.should be < LIMIT
    end

    it "rejects a #{name} longer than Int32::MAX" do
      data = Bytes.new(bytes.size) { |i| i == 1 ? 0xff_u8 : bytes[i] }
      expect_raises(MessagePack::UnpackError, "too large") do
        MessagePack::Lexer.new(IO::Memory.new(data)).read_token
      end
    end
  end

  it "does not allocate the size a truncated array or map claims" do
    array = Bytes[0xdd, 0xff, 0xff, 0xff, 0xff, 0x01]
    map = Bytes[0xdf, 0xff, 0xff, 0xff, 0xff, 0x01, 0x01]
    allocated do
      expect_raises(MessagePack::EofError) { Array(Int32).from_msgpack(array) }
      expect_raises(MessagePack::EofError) { MessagePack::Any.from_msgpack(array) }
      expect_raises(MessagePack::EofError) { Hash(Int32, Int32).from_msgpack(map) }
      expect_raises(MessagePack::EofError) { MessagePack::Any.from_msgpack(map) }
    end.should be < LIMIT
  end
end
