module MessagePack
  VERSION = {{ read_file("#{__DIR__}/../shard.yml").lines.find(&.starts_with?("version:")).gsub(/^version:\s*/, "").strip }}

  # :nodoc:
  #
  # Caps the capacity reserved for a claimed number of entries.
  def self.initial_capacity(size) : Int32
    Math.min(size, 1024_u32).to_i32
  end

  # Deepest nesting of arrays and maps that can be read or copied.
  MAX_NESTING = 512

  # Represents MessagePack Type
  alias Type = Nil | Bool | Float64 | String | Bytes | Array(Type) | Hash(Type, Type) | Int8 | UInt8 | Int16 | UInt16 | Int32 | UInt32 | Int64 | UInt64

  # A MessagePack Table. Just a convenience alias.
  alias Table = Hash(String, Type)

  def self.pack(value : Type)
    Packer.new.write(value).to_slice
  end

  def self.unpack(string_or_io : String | IO | Bytes) : Any
    Any.from_msgpack(string_or_io)
  end
end

require "./message_pack/*"
