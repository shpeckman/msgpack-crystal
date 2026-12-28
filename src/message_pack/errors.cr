class MessagePack::Error < Exception; end

# Raised on invalid MessagePack strings.
class MessagePack::UnpackError < MessagePack::Error
  # The byte number where the invalid MessagePack was detected.
  getter byte_number : Int32

  # Creates a ParseException with the given message and byte number.
  def initialize(message, @byte_number = 0)
    super "#{message} at #{@byte_number}"
  end
end

class MessagePack::PackError < MessagePack::Error; end

class MessagePack::UnexpectedByteError < MessagePack::UnpackError; end

class MessagePack::TypeCastError < MessagePack::UnpackError; end

# :nodoc:
class MessagePack::ExtensionError < MessagePack::TypeCastError
  getter token : Token::ExtT

  def initialize(@token : Token::ExtT)
    super("Unexpected token #{Token.to_s(token)}", token.byte_number)
  end
end

class MessagePack::EofError < MessagePack::UnpackError
  def initialize(byte_number)
    super("Read after EOF", byte_number)
  end
end
