record MessagePack::Node, tokens : Array(Token::T) = [] of Token::T do
  # :nodoc:
  def self.new(initial_capacity : Int32)
    new(Array(Token::T).new(initial_capacity: initial_capacity))
  end

  def to_unpacker
    MessagePack::NodeUnpacker.new(self)
  end

  def self.new(pull : MessagePack::Unpacker)
    pull.read_node
  end
end
