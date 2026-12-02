# frozen_string_literal: true

require_relative "lithology"

# 一个钻孔的层序记录。同一钻孔相邻层定名要连贯：
# 若新层与上一层主名成分相同、"质"级成分也相同（仅"含"级有差异），
# 则沿用上一层的全名，避免相邻层因微量成分不同而名字跳变。
class BoreholeLog
  Entry = Struct.new(:depth, :layer, :rock_name, :notes)

  attr_reader :hole_id, :entries

  def initialize(hole_id)
    @hole_id = hole_id
    @entries = []
  end

  # 返回定名结果；notes 里会说明是否为连贯性沿用了上层名称。
  def add_layer(depth:, layer:, proposed_name:)
    notes = []
    final_name = proposed_name

    prev = @entries.last
    if prev && coherent?(prev.layer, layer)
      final_name = prev.rock_name
      notes << "与上一层（#{prev.depth}m）成分相近，定名沿用「#{final_name}」以保持层序连贯"
    end

    @entries << Entry.new(depth, layer, final_name, notes)
    { name: final_name, notes: notes }
  end

  private

  # 主名成分相同且"质"级成分集合相同，视为连贯。
  def coherent?(prev_layer, layer)
    prev_main = prev_layer.components.max_by(&:pct)
    curr_main = layer.components.max_by(&:pct)
    return false unless prev_main && curr_main
    return false unless prev_main.name == curr_main.name

    prev_zhi = zhi_set(prev_layer)
    curr_zhi = zhi_set(layer)
    prev_zhi == curr_zhi
  end

  def zhi_set(layer)
    layer.components
         .select { |c| c.pct >= Lithology::ZHI_MIN && c.pct <= Lithology::MAIN_THRESHOLD }
         .map(&:name)
         .sort
  end
end
