require "./spec_helper"

abstract struct RawDiscriminator::Message
  include MessagePack::Serializable

  use_msgpack_discriminator "type", {created: Created}

  getter id : Int32
end

struct RawDiscriminator::Created < RawDiscriminator::Message
end

describe MessagePack::BytesUnpacker do
  it "materializes raw strings as strings when read" do
    packed = {"key" => "é"}.to_msgpack
    unpacker = MessagePack::BytesUnpacker.new(packed, raw_strings: true)
    unpacker.read.should eq({"key" => "é"})

    unpacker.reset(packed)
    unpacker.read_token.should be_a(MessagePack::Token::HashT)
    token = unpacker.current_token
    token.should be_a(MessagePack::Token::RawStringT)
    unpacker.read_string.should eq("key")
    unpacker.read_string.should eq("é")
  end

  it "reads raw strings through nodes" do
    unpacker = MessagePack::BytesUnpacker.new(["a", "é"].to_msgpack, raw_strings: true)
    node = unpacker.read_node
    node.to_unpacker.read.should eq(["a", "é"])
  end

  it "resets input, token, and nesting state" do
    unpacker = MessagePack::BytesUnpacker.new([1, 2].to_msgpack)
    unpacker.read
    unpacker.reset([3, 4].to_msgpack)
    unpacker.pos.should eq(0)
    unpacker.read.should eq([3, 4])
    unpacker.pos.should eq([3, 4].to_msgpack.size)
  end

  it "consumes the enclosing value after an extension error" do
    ext = Bytes[0xd6, 0xff, 0, 0, 0, 1]
    packed = Bytes[0x92] + ext + 1.to_msgpack + 2.to_msgpack
    unpacker = MessagePack::BytesUnpacker.new(packed)
    expect_raises(MessagePack::TypeCastError) { unpacker.read }
    unpacker.read.should eq(2)

    packed = Bytes[0x81, 0xa1, 0x61] + ext + 3.to_msgpack
    unpacker.reset(packed)
    expect_raises(MessagePack::TypeCastError) { unpacker.read }
    unpacker.read.should eq(3)
  end

  it "deserializes raw-string discriminators" do
    packed = {type: "created", id: 1}.to_msgpack
    pull = MessagePack::BytesUnpacker.new(packed, raw_strings: true)
    value = RawDiscriminator::Message.new(pull)
    value.should be_a(RawDiscriminator::Created)
    value.id.should eq(1)
  end

  it "keeps binary copy and zero-copy behavior" do
    source = "abc".to_slice.to_msgpack
    copied = MessagePack::BytesUnpacker.new(source)
    copied_value = copied.read_bytes
    copied_value.to_unsafe.should_not eq(source.to_unsafe + 2)

    borrowed = MessagePack::BytesUnpacker.new(source, zero_copy: true)
    borrowed_value = borrowed.read_bytes
    borrowed_value.to_unsafe.should eq(source.to_unsafe + 2)
  end
end
