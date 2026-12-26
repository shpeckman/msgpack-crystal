module MessagePack
  # Fast copy msgpack objects from IO to IO, without full parse, without create temp objects
  # this is usefull for streaming apis
  # MessagePack::Copy.new(io1, io2).copy_objects(1)
  # This is from 40% to 700% faster than `MessagePack::IOUnpacker.new(io1).read.to_msgpack(io2)`
  struct Copy
    getter io_dst, io_src

    def initialize(@io_src : IO, @io_dst : IO)
    end

    def copy_objects(n)
      copy_objects(n, 0)
    end

    def copy_object
      copy_object(0)
    end

    protected def copy_objects(n, depth : Int32)
      n.times { copy_object(depth) }
      self
    end

    # Copies the entries of a container that sits at *depth*.
    protected def copy_nested(n, depth : Int32)
      raise UnpackError.new("Nesting is deeper than #{MAX_NESTING}", 0) if depth >= MAX_NESTING
      copy_objects(n, depth + 1)
    end

    protected def copy_object(depth : Int32)
      cb = @io_src.read_byte
      raise EofError.new(0) unless cb
      @io_dst.write_byte(cb)
      copy_token(cb, depth)
      self
    end

    protected def copy_token(current_byte : UInt8, depth : Int32)
      case current_byte
      when 0xA0..0xBF
        copy(current_byte - 0xA0)
      when 0x80..0x8F
        copy_nested((current_byte - 0x80) * 2, depth)
      when 0x90..0x9F
        copy_nested(current_byte - 0x90, depth)
      when 0xC4, 0xD9
        size = read(UInt8)
        write_bytes(size)
        copy(size)
      when 0xC5, 0xDA
        size = read(UInt16)
        write_bytes(size)
        copy(size)
      when 0xC6, 0xDB
        size = read(UInt32)
        write_bytes(size)
        copy(size)
      when 0xC7
        size = read(UInt8)
        write_bytes(size)
        copy(size.to_i64 + 1)
      when 0xC8
        size = read(UInt16)
        write_bytes(size)
        copy(size.to_i64 + 1)
      when 0xC9
        size = read(UInt32)
        write_bytes(size)
        copy(size.to_i64 + 1)
      when 0xCC, 0xD0
        copy_static_1
      when 0xCD, 0xD1
        copy_static_2
      when 0xCE, 0xD2, 0xCA
        copy_static_4
      when 0xCF, 0xD3, 0xCB
        copy_static_8
      when 0xD4..0xD8
        size = 1 << (current_byte - 0xD4) # 1, 2, 4, 8, 16
        copy(size.to_i64 + 1)
      when 0xDC
        size = read UInt16
        write_bytes(size)
        copy_nested(size, depth)
      when 0xDD
        size = read UInt32
        write_bytes(size)
        copy_nested(size, depth)
      when 0xDE
        size = read UInt16
        write_bytes(size)
        copy_nested(size.to_i64 * 2, depth)
      when 0xDF
        size = read UInt32
        write_bytes(size)
        copy_nested(size.to_i64 * 2, depth)
        # else
        # just one byte copy
        # one bytes: 0xC0, 0xC2, 0xC3, 0xE0..0xFF, 0x00..0x7F
        # 0xC1 invalid symbol copied also, buy this is doesnot matter
      end
    end

    protected def write_bytes(v)
      @io_dst.write_bytes(v, IO::ByteFormat::BigEndian)
    end

    protected def copy(size)
      raise IO::EOFError.new if IO.copy(@io_src, @io_dst, size) != size
    end

    protected def read(type : T.class) forall T
      @io_src.read_bytes(T, IO::ByteFormat::BigEndian)
    end

    {% for size in [1, 2, 4, 8] %}
      protected def copy_static_{{size}}
        buf = uninitialized UInt8[{{size}}]
        io_src.read_fully(buf.to_slice)
        io_dst.write(buf.to_slice)
      end
    {% end %}
  end
end
