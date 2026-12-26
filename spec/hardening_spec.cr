require "./spec_helper"

class ShortArray
  include MessagePack::ArraySerializable

  @[MessagePack::ArraySerializable::Options(variables: 5)]
  class Fields
    include MessagePack::ArraySerializable

    property a : Int32
    property b : Int32
  end
end

abstract class Toggle
  include MessagePack::Serializable

  property on : Bool

  use_msgpack_discriminator "on", {true => ToggleOn, false => ToggleOff}
end

class ToggleOn < Toggle
end

class ToggleOff < Toggle
end

enum Level
  Low
  High
end

class NestedNode
  include MessagePack::ArraySerializable

  property child : NestedNode?
end

private def copied(bytes : Bytes) : Bytes
  io = IO::Memory.new
  MessagePack::Copy.new(IO::Memory.new(bytes), io).copy_object
  io.to_slice
end

private def nested(depth : Int32) : Bytes
  Bytes.new(depth + 1) { |i| i == depth ? 0xc0_u8 : 0x91_u8 }
end

private def unpacker(bytes : Bytes, zero_copy = false)
  MessagePack::IOUnpacker.new(IO::Memory.new(bytes), zero_copy)
end

describe "MessagePack hardening" do
  describe MessagePack::Copy do
    it "copies ext values of the largest size of a header" do
      {Bytes[0xc7, 0xff] => 0xff, Bytes[0xc8, 0xff, 0xff] => 0xffff}.each do |header, size|
        bytes = header + Bytes.new(size + 1, 7_u8)
        copied(bytes).should eq(bytes)
      end
    end

    it "copies maps with more than 32767 entries" do
      bytes = Bytes[0xde, 0x80, 0x00] + Bytes.new(0x8000 * 2, 1_u8)
      copied(bytes).should eq(bytes)
    end

    it "raises on truncated values" do
      expect_raises(IO::EOFError) { copied(Bytes[0xa3, 0x61]) }
      expect_raises(IO::EOFError) { copied(Bytes[0xc7, 3, 1, 0]) }
    end
  end

  describe "nesting" do
    it "accepts the maximum" do
      bytes = nested(MessagePack::MAX_NESTING)
      unpacker(bytes).read.to_msgpack.should eq(bytes)
      unpacker(bytes).skip_value
      unpacker(bytes).read_node
      copied(bytes).should eq(bytes)
    end

    it "raises past the maximum" do
      bytes = nested(MessagePack::MAX_NESTING + 1)
      expect_raises(MessagePack::UnpackError, "Nesting") { unpacker(bytes).read }
      expect_raises(MessagePack::UnpackError, "Nesting") { unpacker(bytes).skip_value }
      expect_raises(MessagePack::UnpackError, "Nesting") { unpacker(bytes).read_node }
      expect_raises(MessagePack::UnpackError, "Nesting") { copied(bytes) }
      expect_raises(MessagePack::UnpackError, "Nesting") { NestedNode.from_msgpack(bytes) }
    end

    it "does not count siblings" do
      Array(Array(Int32)).from_msgpack(Array.new(2000) { [1] }.to_msgpack).size.should eq(2000)
    end
  end

  it "does not return a stale token after an error" do
    pull = unpacker(Bytes[1])
    pull.read_int.should eq(1)
    2.times { expect_raises(MessagePack::EofError) { pull.current_token } }
  end

  it "raises on truncated binaries in zero copy mode" do
    expect_raises(IO::EOFError) { unpacker(Bytes[0xc4, 5, 1], true).read_bytes }
  end

  it "keeps nil values in hashes of nilable values" do
    bytes = {"a" => nil, "b" => 1}.to_msgpack
    Hash(String, Int32?).from_msgpack(bytes).should eq({"a" => nil, "b" => 1})
    Hash(String, Int32).from_msgpack(bytes).should eq({"b" => 1})
    Hash(String, MessagePack::Any).from_msgpack(bytes).size.should eq(2)
  end

  it "accepts false as a discriminator" do
    Toggle.from_msgpack({"on" => false}.to_msgpack).should be_a(ToggleOff)
    Toggle.from_msgpack({"on" => true}.to_msgpack).should be_a(ToggleOn)
  end

  it "reads arrays shorter than the declared variables" do
    (2..7).each do |size|
      pull = unpacker((1..size).to_a.to_msgpack + Bytes[42])
      value = ShortArray::Fields.new(pull)
      {value.a, value.b}.should eq({1, 2})
      pull.read_int.should eq(42)
    end
  end

  it "tries every type of a union" do
    (Array(Int8) | Array(Int32)).from_msgpack([300].to_msgpack).should eq([300])
    (Array(Int32) | Array(Int8)).from_msgpack([300].to_msgpack).should eq([300])
    (Level | String).from_msgpack("other".to_msgpack).should eq("other")
    (Level | Array(Int32)).from_msgpack([7].to_msgpack).should eq([7])
    (Array(Time) | Array(String)).from_msgpack(["other"].to_msgpack).should eq(["other"])
    (Int8 | Int32).from_msgpack(300.to_msgpack).should eq(300)
    (Int8 | UInt64).from_msgpack(UInt64::MAX.to_msgpack).should eq(UInt64::MAX)
    expect_raises(OverflowError) { (Int8 | Int16).from_msgpack(70_000.to_msgpack) }
    (Array(Level) | Array(String)).from_msgpack(["other"].to_msgpack).should eq(["other"])
  end
end
