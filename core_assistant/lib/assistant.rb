# frozen_string_literal: true

require_relative "lithology"
require_relative "borehole_log"

# 岩芯描述助手：口述 → 模型结构化 → 规则定名 → 规范描述文本。
class Assistant
  PROMPT_TEMPLATE = <<~PROMPT
    你是岩性描述整理助手。请把地质员的口述整理成结构化数据：
    颜色（标出主色）、结构、构造、矿物成分及百分含量。
    口述原文：%<dictation>s
  PROMPT

  def initialize(model_client:)
    @model_client = model_client
    @holes = {}
  end

  # 录入一层。hole_id 钻孔号，depth 孔深（米），dictation 口述原文。
  # 返回规范描述文本（含定名与各项警告）。
  def describe_layer(hole_id:, depth:, dictation:)
    prompt = format(PROMPT_TEMPLATE, dictation: dictation)
    structured = @model_client.complete(prompt)
    layer = Lithology::Layer.from_model_output(structured)

    named = Lithology.rock_name(layer.components)
    log = (@holes[hole_id] ||= BoreholeLog.new(hole_id))
    final = log.add_layer(depth: depth, layer: layer, proposed_name: named[:name])

    warnings = named[:warnings].dup
    sum_msg = Lithology.sum_warning(layer.components)
    warnings << sum_msg if sum_msg

    format_description(hole_id, depth, layer, final[:name], final[:notes], warnings)
  end

  private

  def format_description(hole_id, depth, layer, rock_name, notes, warnings)
    lines = []
    lines << "【#{hole_id} 孔 #{Lithology.fmt(depth)}m】"
    lines << "颜色：#{Lithology.color_name(layer.colors)}"
    lines << "结构：#{layer.structure}　构造：#{layer.texture}"
    unless layer.components.empty?
      parts = layer.components.map { |c| "#{c.name} #{Lithology.fmt(c.pct)}%" }
      lines << "矿物含量：#{parts.join('、')}"
    end
    lines << "定名：#{rock_name}"
    notes.each { |n| lines << "（#{n}）" }
    warnings.each { |w| lines << w }
    lines.join("\n")
  end
end
