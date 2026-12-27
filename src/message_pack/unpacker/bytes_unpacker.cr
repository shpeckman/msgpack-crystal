# Reads MessagePack tokens directly from a byte slice.
#
# With *raw_strings*, string tokens borrow slices of the input; materializing them through
# `MessagePack::Unpacker#read` or `MessagePack::Unpacker#read_string` still returns owned strings.
class MessagePack::BytesUnpacker < MessagePack::Unpacker
  getter pos = 0

  @token : Token::T

  def initialize(@bytes : Bytes, @zero_copy : Bool = false, *, @raw_strings : Bool = false)
    @current_byte_number = 0
    @token = Token::NullT.new(0)
    @token_finished = true
  end

  # Restarts at *bytes*, clearing all token and nesting state.
  # :nodoc:
  def reset(@bytes : Bytes) : Nil
    @pos = 0
    @current_byte_number = 0
    @token = Token::NullT.new(0)
    @token_finished = true
    @depth = 0
  end

  @[AlwaysInline]
  def current_token : Token::T
    if @token_finished
      @token = next_token
      @token_finished = false
    end
    @token
  end

  @[AlwaysInline]
  def finish_token!
    @token_finished = true
  end

  @[AlwaysInline]
  def read_token : Token::T
    if @token_finished
      @token = next_token
    else
      finish_token!
    end
    @token
  end

  private def next_token
    @current_byte_number = @pos
    current_byte = next_byte

    case current_byte
    when 0xC0
      Token::NullT.new(@current_byte_number)
    when 0xC2
      Token::BoolT.new(@current_byte_number, false)
    when 0xC3
      Token::BoolT.new(@current_byte_number, true)
    when 0xA0..0xBF
      consume_string(current_byte - 0xA0)
    when 0xE0..0xFF
      Token::IntT.new(@current_byte_number, current_byte.to_i8!)
    when 0x00..0x7F
      Token::IntT.new(@current_byte_number, current_byte)
    when 0x80..0x8F
      Token::HashT.new(@current_byte_number, (current_byte - 0x80).to_u32)
    when 0x90..0x9F
      Token::ArrayT.new(@current_byte_number, (current_byte - 0x90).to_u32)
    when 0xC4
      consume_binary(read(UInt8))
    when 0xC5
      consume_binary(read(UInt16))
    when 0xC6
      consume_binary(read(UInt32))
    when 0xC7
      consume_ext(read(UInt8))
    when 0xC8
      consume_ext(read(UInt16))
    when 0xC9
      consume_ext(read(UInt32))
    when 0xCA
      Token::FloatT.new(@current_byte_number, read(Float32).to_f64)
    when 0xCB
      Token::FloatT.new(@current_byte_number, read(Float64))
    when 0xCC
      Token::IntT.new(@current_byte_number, read(UInt8))
    when 0xCD
      Token::IntT.new(@current_byte_number, read(UInt16))
    when 0xCE
      Token::IntT.new(@current_byte_number, read(UInt32))
    when 0xCF
      Token::IntT.new(@current_byte_number, read(UInt64))
    when 0xD0
      Token::IntT.new(@current_byte_number, read(Int8))
    when 0xD1
      Token::IntT.new(@current_byte_number, read(Int16))
    when 0xD2
      Token::IntT.new(@current_byte_number, read(Int32))
    when 0xD3
      Token::IntT.new(@current_byte_number, read(Int64))
    when 0xD4..0xD8
      consume_ext(1 << (current_byte - 0xD4))
    when 0xD9
      consume_string(read(UInt8))
    when 0xDA
      consume_string(read(UInt16))
    when 0xDB
      consume_string(read(UInt32))
    when 0xDC
      Token::ArrayT.new(@current_byte_number, read(UInt16).to_u32)
    when 0xDD
      Token::ArrayT.new(@current_byte_number, read(UInt32))
    when 0xDE
      Token::HashT.new(@current_byte_number, read(UInt16).to_u32)
    when 0xDF
      Token::HashT.new(@current_byte_number, read(UInt32))
    else
      raise UnexpectedByteError.new("Unexpected byte '#{current_byte}'", @current_byte_number)
    end
  end

  private def next_byte : UInt8
    raise EofError.new(@pos) if @pos >= @bytes.size
    byte = @bytes[@pos]
    @pos += 1
    byte
  end

  private def read(type : T.class) : T forall T
    bytes = take(sizeof(T))
    IO::ByteFormat::BigEndian.decode(type, bytes)
  end

  private def consume_string(size) : Token::StringT | Token::RawStringT
    bytes = take(checked_size(size))
    if @raw_strings
      Token::RawStringT.new(@current_byte_number, bytes)
    else
      Token::StringT.new(@current_byte_number, String.new(bytes))
    end
  end

  private def consume_binary(size) : Token::BytesT
    bytes = take(checked_size(size))
    bytes = bytes.dup unless @zero_copy
    Token::BytesT.new(@current_byte_number, bytes)
  end

  private def consume_ext(size) : Token::ExtT
    type_id = read(Int8)
    bytes = take(checked_size(size))
    bytes = bytes.dup unless @zero_copy
    Token::ExtT.new(@current_byte_number, type_id, bytes.size.to_u32, bytes)
  end

  private def checked_size(size) : UInt32
    if size > Int32::MAX
      raise UnpackError.new("Length #{size} is too large", @current_byte_number)
    end
    size.to_u32
  end

  private def take(size : Int32) : Bytes
    raise IO::EOFError.new if size > @bytes.size - @pos
    bytes = @bytes[@pos, size]
    @pos += size
    bytes
  end

  private def take(size : UInt32) : Bytes
    take(size.to_i)
  end
end
