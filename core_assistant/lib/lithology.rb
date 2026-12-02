# frozen_string_literal: true

# 岩性描述的确定性规则：定名、颜色排序、含量合计校验。
# 这些规则不交给模型，全部由代码执行，保证结果可复核。
module Lithology
  MAIN_THRESHOLD = 50.0 # 超过一半（>50%）的成分作主名
  ZHI_MIN = 25.0        # 四分之一到一半（25%~50%）冠以"质"
  HAN_MIN = 1.0         # 一到四分之一（1%~25%）冠以"含"；不足 1% 不入名

  Component = Struct.new(:name, :pct)

  # 一层岩芯的结构化描述。
  class Layer
    attr_accessor :colors, :structure, :texture, :components

    # colors: [{ "name" => "灰", "primary" => false }, ...]
    def initialize(colors:, structure:, texture:, components:)
      @colors = colors
      @structure = structure
      @texture = texture
      @components = components
    end

    def self.from_model_output(hash)
      new(
        colors: hash["colors"] || [],
        structure: hash["structure"],
        texture: hash["texture"],
        components: (hash["minerals"] || []).map { |m| Component.new(m["name"], m["pct"]) }
      )
    end
  end

  # 颜色定名：主色在后，次色在前，如"灰绿色"（绿为主色）。
  def self.color_name(colors)
    return "颜色未描述" if colors.empty?

    primary = colors.select { |c| c["primary"] }
    secondary = colors.reject { |c| c["primary"] }
    (secondary + primary).map { |c| c["name"] }.join + "色"
  end

  # 按含量规则定名：
  #   >50%      主名
  #   25%~50%   冠以"质"，如"长石质"
  #   1%~25%    冠以"含"，如"含云母"
  #   <1%       不入名
  # 名称按 含→质→主名 顺序拼接，如"含云母长石质石英砂岩"。
  # 没有成分超过一半时，以含量最高者作主名（warnings 里会注明）。
  def self.rock_name(components)
    return { name: "未命名", warnings: ["无矿物含量数据，无法定名"] } if components.empty?

    warnings = []
    sorted = components.sort_by { |c| -c.pct }
    mains = sorted.select { |c| c.pct > MAIN_THRESHOLD }
    main = mains.first
    unless main
      main = sorted.first
      warnings << "无成分超过 50%，以含量最高的#{main.name}（#{fmt(main.pct)}%）作主名，请地质员复核"
    end

    rest = sorted - [main]
    zhi = rest.select { |c| c.pct >= ZHI_MIN && c.pct <= MAIN_THRESHOLD }
    han = rest.select { |c| c.pct >= HAN_MIN && c.pct < ZHI_MIN }

    name = han.map { |c| "含#{c.name}" }.join +
           zhi.map { |c| "#{c.name}质" }.join +
           main.name
    { name: name, warnings: warnings }
  end

  # 含量合计校验：不到或超过 100% 都要标出。
  def self.sum_warning(components)
    return nil if components.empty?

    total = components.sum(&:pct)
    return nil if (total - 100.0).abs < 1e-6

    "⚠ 含量合计 #{fmt(total)}%，#{total < 100 ? '不足' : '超出'} 100%，请核对"
  end

  def self.fmt(num)
    num == num.to_i ? num.to_i.to_s : num.to_s
  end
end
